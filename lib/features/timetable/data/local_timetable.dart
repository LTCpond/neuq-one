import 'dart:async';
import 'dart:convert';

import 'package:drift/drift.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:uuid/uuid.dart';

import '../../../core/auth/school_auth.dart';
import '../../../core/database/app_database.dart';
import '../../../core/database/school_data.dart';
import '../../../core/time/campus_clock.dart';
import '../../../core/time/neuq_periods.dart';
import '../domain/course_colors.dart';
import '../domain/local_course.dart';
import '../domain/timetable.dart';

final localTimetableRepositoryProvider = Provider<LocalTimetableRepository>(
  (ref) => LocalTimetableRepository(ref.watch(databaseProvider)),
);

final timetableRepositoryProvider = Provider<TimetableRepository>(
  (ref) => ref.watch(localTimetableRepositoryProvider),
);

/// Returns [repository] when it supports multi-slot local course management.
/// Existing single-course implementations and test doubles return null.
LocalCourseStore? localCourseStoreOf(TimetableRepository repository) =>
    repository is LocalCourseStore ? repository as LocalCourseStore : null;

final timetableStreamProvider = StreamProvider.autoDispose
    .family<Timetable, String>((ref, subject) {
      if (ref.watch(
            schoolSessionProvider.select(
              (state) => state.asData?.value?.subject,
            ),
          ) !=
          subject) {
        return const Stream.empty();
      }
      return ref.watch(timetableRepositoryProvider).watch();
    });

final timetableProvider = Provider.autoDispose<AsyncValue<Timetable>>((ref) {
  final subject = ref.watch(
    schoolSessionProvider.select((state) => state.asData?.value?.subject),
  );
  return subject == null
      ? const AsyncLoading()
      : ref.watch(timetableStreamProvider(subject));
});

final visibleTimetableProvider = Provider<AsyncValue<Timetable>>((ref) {
  final local = ref.watch(timetableProvider);
  final school = ref.watch(
    schoolTimetableCacheProvider.select((value) => value.value?.data),
  );
  if (school == null) return local;
  final data = local.value;
  return AsyncData(data == null ? school : mergeTimetable(data, school));
});

/// Combines the local database and the school snapshot into the single
/// timetable used by every consumer. Terms are de-duplicated by id and local
/// courses always win on an id collision, so a school refresh can never remove
/// or overwrite a local course.
Timetable mergeTimetable(Timetable local, Timetable? school) {
  if (school == null) return local;
  final terms = <String, Semester>{
    for (final term in local.semesters) term.id: term,
  };
  for (final term in school.semesters) {
    terms[term.id] = term;
  }
  final courses = <String, Course>{
    for (final course in school.courses) course.id: course,
  };
  for (final course in local.courses) {
    courses[course.id] = course;
  }
  final merged = courses.values.toList()
    ..sort((a, b) {
      final byDay = a.weekday.compareTo(b.weekday);
      if (byDay != 0) return byDay;
      final byTime = a.startMinute.compareTo(b.startMinute);
      return byTime == 0 ? a.id.compareTo(b.id) : byTime;
    });
  return Timetable(
    terms.values.toList()..sort((a, b) {
      final byStart = b.start.compareTo(a.start);
      return byStart == 0 ? a.name.compareTo(b.name) : byStart;
    }),
    merged,
  );
}

class LocalTimetableRepository
    implements TimetableRepository, LocalCourseStore {
  LocalTimetableRepository(this.db);

  final AppDatabase db;

  static Semester semesterFromRow(SemesterRow row) => Semester(
    id: row.id,
    name: row.name,
    start: row.start.toUtc(),
    weeks: row.weeks,
  );

  static Course courseFromRow(CourseRow row) => Course(
    id: row.id,
    groupId: row.groupId,
    semesterId: row.semesterId,
    name: row.name,
    teacher: row.teacher,
    room: row.room,
    weekday: row.weekday,
    startMinute: row.startMinute,
    endMinute: row.endMinute,
    weeks: row.weeks
        .split(',')
        .where((value) => value.isNotEmpty)
        .map(int.parse)
        .toList(),
    colorIndex: row.colorIndex,
    customColor: row.customColor,
  );

  @override
  Stream<Timetable> watch() {
    final termQuery = db.select(db.semesterRows)
      ..orderBy([
        (row) => OrderingTerm.desc(row.start),
        (row) => OrderingTerm.asc(row.name),
      ]);
    final courseQuery = db.select(db.courseRows)
      ..orderBy([
        (row) => OrderingTerm.asc(row.sortOrder),
        (row) => OrderingTerm.asc(row.weekday),
        (row) => OrderingTerm.asc(row.startMinute),
        (row) => OrderingTerm.asc(row.id),
      ]);
    List<SemesterRow>? termRows;
    List<CourseRow>? courseRows;
    StreamSubscription<List<SemesterRow>>? termSubscription;
    StreamSubscription<List<CourseRow>>? courseSubscription;
    late final StreamController<Timetable> controller;

    void emit() {
      final terms = termRows;
      final courses = courseRows;
      if (terms == null || courses == null) return;
      controller.add(
        Timetable(
          [for (final row in terms) semesterFromRow(row)],
          [for (final row in courses) courseFromRow(row)],
        ),
      );
    }

    controller = StreamController<Timetable>(
      onListen: () {
        termSubscription = termQuery.watch().listen((rows) {
          termRows = rows;
          emit();
        }, onError: controller.addError);
        courseSubscription = courseQuery.watch().listen((rows) {
          courseRows = rows;
          emit();
        }, onError: controller.addError);
      },
      onCancel: () async {
        await termSubscription?.cancel();
        await courseSubscription?.cancel();
      },
    );
    return controller.stream;
  }

  @override
  Future<void> saveSemester(Semester semester) => db.transaction(() async {
    if (semester.name.trim().isEmpty ||
        semester.weeks < 1 ||
        semester.weeks > 30 ||
        semester.start.year < 2000 ||
        semester.start.year > 2100 ||
        semester.id.trim().isEmpty ||
        isSchoolRecord(semester.id) ||
        semester.start != calendarDate(semester.start)) {
      throw const FormatException('请输入有效的学期名称、开学日期和教学周数（1–30）');
    }
    final courses = await _courses(semester.id);
    for (final course in courses) {
      if (course.weeks.any((week) => week > semester.weeks) ||
          !course.weeks.any(
            (week) => semester.includes(week, course.weekday),
          )) {
        throw FormatException('学期修改会使「${course.name}」的周次失效，请先调整课程');
      }
    }
    await db
        .into(db.semesterRows)
        .insertOnConflictUpdate(
          SemesterRow(
            id: semester.id,
            name: semester.name.trim(),
            start: semester.start,
            weeks: semester.weeks,
          ),
        );
  });

  @override
  Future<void> saveCourse(Course course) => db.transaction(() async {
    final semester = await _term(course.semesterId);
    if (semester == null) throw const FormatException('找不到课程所属学期');
    final groupId = course.groupId?.trim().isNotEmpty == true
        ? course.groupId!.trim()
        : course.id;
    _validateCourse(
      course.id,
      groupId,
      course.name,
      course.weekday,
      course.startMinute,
      course.endMinute,
      course.weeks,
      course.colorIndex,
      course.customColor,
      semester,
      requireOfficialPeriods: false,
    );
    final conflicts = (await _courses(course.semesterId))
        .where(
          (other) =>
              other.groupId != groupId && course.conflictsWith(other, semester),
        )
        .toList();
    if (conflicts.isNotEmpty) {
      throw FormatException('与「${conflicts.first.name}」时间重叠');
    }
    final normalizedWeeks = course.weeks.toSet().toList()..sort();
    await db
        .into(db.courseRows)
        .insertOnConflictUpdate(
          CourseRow(
            id: course.id,
            groupId: groupId,
            semesterId: course.semesterId,
            name: course.name.trim(),
            teacher: course.teacher.trim(),
            room: course.room.trim(),
            weekday: course.weekday,
            startMinute: course.startMinute,
            endMinute: course.endMinute,
            weeks: normalizedWeeks.join(','),
            colorIndex: course.colorIndex,
            customColor: course.customColor,
            sortOrder: 0,
          ),
        );
  });

  @override
  Future<void> saveLocalCourse(
    LocalCourse course, {
    bool allowConflicts = false,
  }) => db.transaction(() async {
    final semester = await _term(course.semesterId);
    if (semester == null) throw const FormatException('找不到课程所属学期');
    if (course.id.trim().isEmpty || isSchoolRecord(course.id)) {
      throw const FormatException('本地课程标识无效');
    }
    if (course.sessions.isEmpty) {
      throw const FormatException('请至少添加一个上课时段');
    }
    if (course.name.trim().isEmpty) {
      throw const FormatException('请输入课程名称');
    }
    final preset = course.color.presetIndex;
    if (preset != null && (preset < 0 || preset >= courseColorCount)) {
      throw const FormatException('课程颜色无效');
    }
    final ids = <String>{};
    final rows = <CourseRow>[];
    for (final (index, session) in course.sessions.indexed) {
      _validateCourse(
        'session',
        course.id,
        course.name,
        session.weekday,
        session.startMinute,
        session.endMinute,
        session.weeks,
        preset ?? 0,
        course.color.argb,
        semester,
        requireOfficialPeriods: true,
      );
      var id = session.id?.trim();
      if (id == null || id.isEmpty || isSchoolRecord(id) || !ids.add(id)) {
        id = 'local-session:${const Uuid().v4()}';
        if (!ids.add(id)) continue;
      }
      rows.add(
        CourseRow(
          id: id,
          groupId: course.id,
          semesterId: course.semesterId,
          name: course.name.trim(),
          teacher: session.teacher.trim(),
          room: session.room.trim(),
          weekday: session.weekday,
          startMinute: session.startMinute,
          endMinute: session.endMinute,
          weeks: (session.weeks.toSet().toList()..sort()).join(','),
          colorIndex: preset ?? courseColorSeed(course.name),
          customColor: course.color.argb,
          sortOrder: index,
        ),
      );
    }
    if (rows.isEmpty) throw const FormatException('请至少添加一个上课时段');
    if (!allowConflicts) {
      final local = await _courses(course.semesterId);
      final conflicts = findCourseConflicts(
        course: course,
        semester: semester,
        timetable: Timetable([semester], local),
      );
      if (conflicts.isNotEmpty) {
        throw CourseConflictException(conflicts, semesterWeeks: semester.weeks);
      }
    }
    await (db.delete(db.courseRows)..where(
          (row) => row.groupId.equals(course.id) | row.id.equals(course.id),
        ))
        .go();
    await db.batch((batch) {
      batch.insertAll(db.courseRows, rows);
    });
  });

  void _validateCourse(
    String id,
    String groupId,
    String name,
    int weekday,
    int startMinute,
    int endMinute,
    List<int> weeks,
    int colorIndex,
    int? customColor,
    Semester semester, {
    required bool requireOfficialPeriods,
  }) {
    final startPeriod = periodAtStart(startMinute);
    final endPeriod = periodAtEnd(endMinute);
    if (id.trim().isEmpty ||
        isSchoolRecord(id) ||
        groupId.trim().isEmpty ||
        isSchoolRecord(groupId) ||
        name.trim().isEmpty ||
        weekday < 1 ||
        weekday > 7 ||
        startMinute < 0 ||
        endMinute > 1439 ||
        endMinute <= startMinute ||
        colorIndex < 0 ||
        colorIndex >= courseColorCount ||
        (customColor != null &&
            (customColor < 0 || customColor > 0xFFFFFFFF))) {
      throw const FormatException('请检查课程名称、时间和教学周');
    }
    if (weeks.isEmpty) {
      throw const FormatException('请至少选择一个教学周');
    }
    if (weeks.any((week) => week < 1 || week > semester.weeks)) {
      throw FormatException('周次必须在 1–${semester.weeks} 周内');
    }
    if (!weeks.any((week) => semester.includes(week, weekday))) {
      throw FormatException('所选周次在${weekdayLabel(weekday)}没有教学安排，请调整周数或星期');
    }
    if (requireOfficialPeriods &&
        (startPeriod == null || endPeriod == null || startPeriod > endPeriod)) {
      throw const FormatException('请选择有效的东秦上课节次');
    }
  }

  Future<List<Course>> _courses(String id) async {
    final rows =
        await (db.select(db.courseRows)
              ..where((row) => row.semesterId.equals(id))
              ..orderBy([
                (row) => OrderingTerm.asc(row.sortOrder),
                (row) => OrderingTerm.asc(row.weekday),
                (row) => OrderingTerm.asc(row.startMinute),
              ]))
            .get();
    return rows.map(courseFromRow).toList();
  }

  /// Looks a term up in the local semester table first and then in the cached
  /// school catalog, which lets local courses attach to school terms without
  /// creating a duplicate local semester.
  Future<Semester?> _term(String id) async {
    final local = await (db.select(
      db.semesterRows,
    )..where((row) => row.id.equals(id))).getSingleOrNull();
    if (local != null) return semesterFromRow(local);
    if (!isSchoolRecord(id)) return null;
    final cache =
        await (db.select(db.schoolCacheRows)
              ..where((row) => row.id.equals(SchoolDataSet.timetable.name)))
            .getSingleOrNull();
    if (cache == null) return null;
    try {
      final data = jsonDecode(cache.payload) as Map<String, dynamic>;
      final semesters = data['semesters'];
      if (semesters is! List) return null;
      for (final item in semesters) {
        if (item is! Map<String, dynamic>) continue;
        final term = Semester.fromJson(item);
        if (term.id == id) return term;
      }
    } on Object {
      return null;
    }
    return null;
  }

  @override
  Future<LocalCourse?> findLocalCourse(String groupId) async {
    var rows =
        await (db.select(db.courseRows)
              ..where((row) => row.groupId.equals(groupId))
              ..orderBy([
                (row) => OrderingTerm.asc(row.sortOrder),
                (row) => OrderingTerm.asc(row.weekday),
                (row) => OrderingTerm.asc(row.startMinute),
              ]))
            .get();
    if (rows.isEmpty) {
      rows = await (db.select(
        db.courseRows,
      )..where((row) => row.id.equals(groupId))).get();
    }
    if (rows.isEmpty) return null;
    final first = rows.first;
    return LocalCourse(
      id: first.groupId,
      semesterId: first.semesterId,
      name: first.name,
      color: first.customColor == null
          ? CourseColor.preset(first.colorIndex)
          : CourseColor.custom(first.customColor!),
      sessions: [
        for (final row in rows)
          CourseSession(
            id: row.id,
            weekday: row.weekday,
            startMinute: row.startMinute,
            endMinute: row.endMinute,
            weeks: row.weeks
                .split(',')
                .where((value) => value.isNotEmpty)
                .map(int.parse)
                .toList(),
            room: row.room,
            teacher: row.teacher,
          ),
      ],
    );
  }

  @override
  Future<void> deleteLocalCourse(String groupId) => db.transaction(
    () =>
        (db.delete(db.courseRows)..where(
              (row) => row.groupId.equals(groupId) | row.id.equals(groupId),
            ))
            .go(),
  );

  @override
  Future<void> deleteCourse(String id) =>
      (db.delete(db.courseRows)..where((row) => row.id.equals(id))).go();
}
