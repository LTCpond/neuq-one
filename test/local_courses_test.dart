import 'dart:convert';

import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:neuq_one/core/database/app_database.dart';
import 'package:neuq_one/core/database/school_data.dart';
import 'package:neuq_one/core/time/neuq_periods.dart';
import 'package:neuq_one/features/timetable/data/local_timetable.dart';
import 'package:neuq_one/features/timetable/domain/course_colors.dart';
import 'package:neuq_one/features/timetable/domain/local_course.dart';
import 'package:neuq_one/features/timetable/domain/timetable.dart';
import 'package:neuq_one/features/timetable/presentation/timetable_palette.dart';

final _term = Semester(
  id: 'term',
  name: '2026-2027 秋季学期',
  start: DateTime.utc(2026, 8, 31),
  weeks: 16,
);

List<int> get _allWeeks => [
  for (var week = 1; week <= _term.weeks; week++) week,
];

CourseSession _session({
  int weekday = DateTime.monday,
  int startPeriod = 1,
  int endPeriod = 2,
  List<int>? weeks,
  String room = '',
  String teacher = '',
}) => CourseSession(
  weekday: weekday,
  startMinute: neuqPeriods[startPeriod - 1].start,
  endMinute: neuqPeriods[endPeriod - 1].end,
  weeks: weeks ?? _allWeeks,
  room: room,
  teacher: teacher,
);

LocalCourse _localCourse({
  String id = 'local:course',
  String name = '高等数学',
  CourseColor color = const CourseColor.preset(2),
  List<CourseSession>? sessions,
}) => LocalCourse(
  id: id,
  semesterId: _term.id,
  name: name,
  color: color,
  sessions:
      sessions ??
      [
        _session(room: '工学馆 101', teacher: '张老师'),
        _session(
          weekday: DateTime.wednesday,
          startPeriod: 3,
          endPeriod: 4,
          weeks: [for (var week = 1; week <= 8; week++) week],
          room: '科技楼 202',
        ),
      ],
);

void main() {
  test('本地课程多时段可原子保存、更新、复制与删除', () async {
    final db = AppDatabase(NativeDatabase.memory());
    addTearDown(db.close);
    final repository = LocalTimetableRepository(db);
    await repository.saveSemester(_term);

    final course = _localCourse();
    await repository.saveLocalCourse(course);
    var snapshot = await repository.watch().first;
    expect(snapshot.semesters.single.id, _term.id);
    expect(snapshot.courses, hasLength(2));
    expect(snapshot.courses.map((row) => row.groupId).toSet(), {course.id});
    expect(snapshot.courses.map((row) => row.name).toSet(), {course.name});
    expect(snapshot.courses.map((row) => row.colorIndex).toSet(), {2});
    final stored = await repository.findLocalCourse(course.id);
    expect(stored, isNotNull);
    expect(stored!.sessions, hasLength(2));
    expect(stored.sessions.first.room, '工学馆 101');

    final copied = CourseSession(
      weekday: DateTime.friday,
      startMinute: stored.sessions.first.startMinute,
      endMinute: stored.sessions.first.endMinute,
      weeks: stored.sessions.first.weeks,
      room: stored.sessions.first.room,
      teacher: stored.sessions.first.teacher,
    );
    await repository.saveLocalCourse(
      course.copyWith(
        name: '线性代数',
        color: const CourseColor.custom(0xFF336699),
        sessions: [stored.sessions.first, copied],
      ),
    );
    snapshot = await repository.watch().first;
    expect(snapshot.courses, hasLength(2));
    expect(snapshot.courses.map((row) => row.name).toSet(), {'线性代数'});
    expect(snapshot.courses.map((row) => row.customColor).toSet(), {
      0xFF336699,
    });
    expect(snapshot.courses.map((row) => row.weekday).toSet(), {
      DateTime.monday,
      DateTime.friday,
    });

    // An invalid replacement must not delete the previous sessions.
    await expectLater(
      repository.saveLocalCourse(
        course.copyWith(
          name: '不应写入',
          sessions: [
            _session(weeks: [99]),
          ],
        ),
      ),
      throwsFormatException,
    );
    snapshot = await repository.watch().first;
    expect(snapshot.courses.map((row) => row.name).toSet(), {'线性代数'});
    expect(snapshot.courses, hasLength(2));

    await repository.deleteLocalCourse(course.id);
    expect((await repository.watch().first).courses, isEmpty);
  });

  test('本地课程冲突会报告具体课程和时段，并允许确认后保存', () async {
    final db = AppDatabase(NativeDatabase.memory());
    addTearDown(db.close);
    final repository = LocalTimetableRepository(db);
    await repository.saveSemester(_term);

    await repository.saveLocalCourse(
      _localCourse(
        name: '数据结构',
        sessions: [
          _session(startPeriod: 1, endPeriod: 2, weeks: [1, 2, 3]),
        ],
      ),
    );
    final overlapping = _localCourse(
      id: 'local:other',
      name: '操作系统',
      sessions: [
        _session(startPeriod: 2, endPeriod: 3, weeks: [2, 3, 4]),
      ],
    );
    try {
      await repository.saveLocalCourse(overlapping);
      fail('expected a conflict');
    } on CourseConflictException catch (error) {
      expect(error.conflicts, hasLength(1));
      final conflict = error.conflicts.single;
      expect(conflict.existing.name, '数据结构');
      expect(conflict.weeks, [2, 3]);
      expect(conflict.describe(semesterWeeks: 16), contains('数据结构'));
      expect(conflict.describe(semesterWeeks: 16), contains('当前时段'));
      expect(conflict.describe(semesterWeeks: 16), contains('第2–3周'));
    }
    await repository.saveLocalCourse(overlapping, allowConflicts: true);
    final snapshot = await repository.watch().first;
    expect(snapshot.courses, hasLength(2));
    expect(snapshot.courses.map((row) => row.name).toSet(), {'数据结构', '操作系统'});
  });

  test('确认后的重叠课程与同组时段不会阻止学期编辑', () async {
    final db = AppDatabase(NativeDatabase.memory());
    addTearDown(db.close);
    final repository = LocalTimetableRepository(db);
    await repository.saveSemester(_term);
    await repository.saveLocalCourse(
      _localCourse(
        id: 'local:a',
        name: '课程甲',
        sessions: [
          _session(weeks: [1, 2]),
        ],
      ),
    );
    await repository.saveLocalCourse(
      _localCourse(
        id: 'local:b',
        name: '课程乙',
        sessions: [
          _session(weeks: [1, 2]),
        ],
      ),
      allowConflicts: true,
    );
    await repository.saveSemester(
      Semester(
        id: _term.id,
        name: '改名后的学期',
        start: _term.start,
        weeks: _term.weeks,
      ),
    );
    expect((await repository.watch().first).semesters.single.name, '改名后的学期');

    await repository.saveLocalCourse(
      LocalCourse(
        id: 'local:c',
        semesterId: _term.id,
        name: '复制时段课程',
        color: const CourseColor.preset(3),
        sessions: [
          _session(weeks: [3]),
          _session(weeks: [3]),
        ],
      ),
    );
    await repository.saveSemester(
      Semester(
        id: _term.id,
        name: '再次改名',
        start: _term.start,
        weeks: _term.weeks,
      ),
    );
    expect((await repository.watch().first).semesters.single.name, '再次改名');
  });

  test('学期从周中开始时，周次没有该星期会给出明确提示', () async {
    final db = AppDatabase(NativeDatabase.memory());
    addTearDown(db.close);
    final repository = LocalTimetableRepository(db);
    final midweek = Semester(
      id: 'midweek',
      name: '周中开学学期',
      start: DateTime.utc(2026, 9, 2),
      weeks: 4,
    );
    await repository.saveSemester(midweek);
    LocalCourse course(List<int> weeks) => LocalCourse(
      id: 'local:midweek',
      semesterId: midweek.id,
      name: '周中课程',
      color: const CourseColor.preset(2),
      sessions: [_session(weekday: DateTime.monday, weeks: weeks)],
    );

    await expectLater(
      repository.saveLocalCourse(course([1])),
      throwsA(
        isA<FormatException>().having(
          (error) => error.message,
          'message',
          contains('没有教学安排'),
        ),
      ),
    );
    await repository.saveLocalCourse(course([2]));
    expect((await repository.watch().first).courses.single.weeks, [2]);
  });

  test('自动配色避开同一天已用颜色，手动重复颜色不会被覆盖', () {
    final mondayCourses = [
      for (final color in [0, 1, 2])
        Course(
          id: 'school:${color + 1}',
          semesterId: _term.id,
          name: '周一课程$color',
          teacher: '',
          room: '',
          weekday: DateTime.monday,
          startMinute: neuqPeriods.first.start,
          endMinute: neuqPeriods[1].end,
          weeks: _allWeeks,
          colorIndex: color,
        ),
    ];
    final timetable = Timetable([_term], mondayCourses);
    final automatic = automaticCourseColor(
      timetable: timetable,
      semesterId: _term.id,
      weekdays: const [DateTime.monday],
      weeks: _allWeeks,
      seed: '新课程',
    );
    expect({0, 1, 2}, isNot(contains(automatic.presetIndex)));

    final duplicate = assignCourseColors(timetable, {
      _term.id: {
        courseSubjectKey(mondayCourses[0]): 5,
        courseSubjectKey(mondayCourses[1]): 5,
      },
    });
    expect(duplicate[_term.id]![courseSubjectKey(mondayCourses[0])], 5);
    expect(duplicate[_term.id]![courseSubjectKey(mondayCourses[1])], 5);
  });

  test('课程颜色编码、稳定标识优先和深色模式对比度', () {
    expect(const CourseColor.custom(0x000000).argb, 0xFF000000);
    expect(encodeCourseColor(const CourseColor.preset(7)), 7);
    expect(decodeCourseColor(7), const CourseColor.preset(7));
    expect(decodeCourseColor(-1), isNull);
    expect(decodeCourseColor(0xFF123456), const CourseColor.custom(0xFF123456));

    final course = Course(
      id: 'school:stable',
      semesterId: _term.id,
      name: '课程旧名称',
      teacher: '',
      room: '',
      weekday: DateTime.monday,
      startMinute: neuqPeriods.first.start,
      endMinute: neuqPeriods[1].end,
      weeks: const [1],
      colorIndex: 0,
    );
    final colored = withCourseColors(Timetable([_term], [course]), {
      _term.id: {
        courseSubjectKey(course): 3,
        courseStableColorKey(course): encodeCourseColor(
          const CourseColor.custom(0xFFABCDEF),
        ),
      },
    });
    expect(colored.courses.single.customColor, 0xFFABCDEF);

    double contrast(Color a, Color b) {
      final first = a.computeLuminance();
      final second = b.computeLuminance();
      return first >= second
          ? (first + .05) / (second + .05)
          : (second + .05) / (first + .05);
    }

    for (final value in [
      0xFF000000,
      0xFFFFFFFF,
      0xFFE53935,
      0xFF1E88E5,
      0xFF43A047,
      0xFF7E57C2,
      0xFF757575,
      0xFFFFEB3B,
    ]) {
      for (final brightness in Brightness.values) {
        final (background, foreground) = customCourseBlockColors(
          Color(value),
          brightness,
        );
        expect(
          contrast(background, foreground),
          greaterThanOrEqualTo(4.5),
          reason: 'color $value $brightness',
        );
      }
    }
    for (var red = 0; red <= 255; red += 51) {
      for (var green = 0; green <= 255; green += 51) {
        for (var blue = 0; blue <= 255; blue += 51) {
          final value = 0xFF000000 | (red << 16) | (green << 8) | blue;
          for (final brightness in Brightness.values) {
            final (background, foreground) = customCourseBlockColors(
              Color(value),
              brightness,
            );
            expect(
              contrast(background, foreground),
              greaterThanOrEqualTo(4.5),
              reason: 'grid color $value $brightness',
            );
          }
        }
      }
    }
  });

  test('合并课表按学期 ID 去重，本地课程优先于同 ID 的教务数据', () {
    final schoolTerm = Semester(
      id: 'school:term',
      name: '教务学期',
      start: DateTime.utc(2026, 8, 31),
      weeks: 16,
    );
    final localTerm = Semester(
      id: 'school:term',
      name: '重复学期',
      start: DateTime.utc(2026, 9, 7),
      weeks: 8,
    );
    final schoolCourse = Course(
      id: 'school:course',
      semesterId: schoolTerm.id,
      name: '教务课程',
      teacher: '',
      room: '',
      weekday: DateTime.monday,
      startMinute: neuqPeriods.first.start,
      endMinute: neuqPeriods[1].end,
      weeks: const [1],
      colorIndex: 0,
    );
    final localCourse = schoolCourse.withColor(4);
    final merged = mergeTimetable(
      Timetable([localTerm], [localCourse]),
      Timetable([schoolTerm], [schoolCourse]),
    );
    expect(merged.semesters, hasLength(1));
    expect(merged.semesters.single.name, '教务学期');
    expect(merged.courses, hasLength(1));
    expect(merged.courses.single.colorIndex, 4);
  });

  test('版本 3 本地课表迁移保留课程，并允许关联教务学期', () async {
    const startSeconds = 1756598400; // 2025-08-31T00:00:00Z
    final db = AppDatabase(
      NativeDatabase.memory(
        setup: (sqlite) {
          sqlite.execute('''
            CREATE TABLE semester_rows (
              id TEXT NOT NULL PRIMARY KEY, name TEXT NOT NULL,
              start INTEGER NOT NULL, weeks INTEGER NOT NULL
            );
            INSERT INTO semester_rows VALUES ('old-term', '旧学期', $startSeconds, 16);
            CREATE TABLE course_rows (
              id TEXT NOT NULL PRIMARY KEY,
              semester_id TEXT NOT NULL REFERENCES semester_rows(id),
              name TEXT NOT NULL, teacher TEXT NOT NULL, room TEXT NOT NULL,
              weekday INTEGER NOT NULL, start_minute INTEGER NOT NULL,
              end_minute INTEGER NOT NULL, weeks TEXT NOT NULL,
              color_index INTEGER NOT NULL
            );
            INSERT INTO course_rows VALUES (
              'old-course', 'old-term', '旧课程', '老师', '教室',
              1, 480, 525, '1,2,3', 3
            );
            CREATE TABLE school_cache_rows (
              id TEXT NOT NULL PRIMARY KEY, payload TEXT NOT NULL,
              synced_at INTEGER NOT NULL
            );
            PRAGMA user_version = 3;
          ''');
        },
      ),
    );
    addTearDown(db.close);
    final repository = LocalTimetableRepository(db);
    var snapshot = await repository.watch().first;
    expect(snapshot.courses, hasLength(1));
    final migrated = snapshot.courses.single;
    expect(migrated.name, '旧课程');
    expect(migrated.groupId, 'old-course');
    expect(migrated.customColor, isNull);
    expect(migrated.colorIndex, 3);
    expect(snapshot.semesters.single.id, 'old-term');

    final foreignKeys = await db
        .customSelect('PRAGMA foreign_key_list(course_rows)')
        .get();
    expect(foreignKeys, isEmpty);

    final schoolTerm = Semester(
      id: 'school:history',
      name: '教务历史学期',
      start: DateTime.utc(2026, 8, 31),
      weeks: 16,
    );
    await db
        .into(db.schoolCacheRows)
        .insert(
          SchoolCacheRow(
            id: 'timetable',
            payload: jsonEncode({
              'semesters': [schoolTerm.toJson()],
              'courses': const [],
            }),
            syncedAt: DateTime.utc(2026, 9, 1),
          ),
        );
    await repository.saveLocalCourse(
      LocalCourse(
        id: 'local:after-migration',
        semesterId: schoolTerm.id,
        name: '关联教务学期',
        color: const CourseColor.preset(1),
        sessions: [
          _session(startPeriod: 1, endPeriod: 2, weeks: [1]),
        ],
      ),
    );
    snapshot = await repository.watch().first;
    expect(
      snapshot.courses.where((row) => row.id != migrated.id).single.semesterId,
      schoolTerm.id,
    );
  });

  test('教务颜色持久化、同步保留、稳定标识与自动配色切换', () async {
    final db = AppDatabase(NativeDatabase.memory());
    addTearDown(db.close);
    final repository = SchoolDataRepository(db);
    final term = Semester(
      id: 'school:term',
      name: '教务学期',
      start: DateTime.utc(2026, 8, 31),
      weeks: 16,
    );
    Course schoolCourse(String id, String name) => Course(
      id: id,
      semesterId: term.id,
      name: name,
      teacher: '老师',
      room: '教室',
      weekday: DateTime.monday,
      startMinute: neuqPeriods.first.start,
      endMinute: neuqPeriods[1].end,
      weeks: const [1, 2],
      colorIndex: 0,
    );
    var first = schoolCourse('school:stable', '高等数学');
    var second = schoolCourse('school:english', '大学英语');
    await repository.refresh(
      SchoolDataSet.timetable,
      _Source(Timetable([term], [first, second])),
    );
    var cache = (await repository.watchTimetable().first)!;
    expect(cache.data.courses, hasLength(2));
    expect(
      await repository.timetableCourseColorIsManual(
        semesterId: term.id,
        subjectKey: courseSubjectKey(first),
        courseIds: [first.id],
      ),
      isFalse,
    );

    await repository.setTimetableCourseColor(
      semesterId: term.id,
      subjectKey: courseSubjectKey(first),
      color: const CourseColor.custom(0xFF123456),
      courseIds: [first.id],
    );
    cache = (await repository.watchTimetable().first)!;
    expect(
      cache.data.courses.firstWhere((row) => row.id == first.id).customColor,
      0xFF123456,
    );
    expect(
      await repository.timetableCourseColorIsManual(
        semesterId: term.id,
        subjectKey: courseSubjectKey(first),
        courseIds: [first.id],
      ),
      isTrue,
    );

    // Two subjects may deliberately share a manual color.
    await repository.setTimetableCourseColor(
      semesterId: term.id,
      subjectKey: courseSubjectKey(second),
      color: const CourseColor.preset(6),
      courseIds: [second.id],
    );
    await repository.setTimetableCourseColor(
      semesterId: term.id,
      subjectKey: courseSubjectKey(first),
      color: const CourseColor.preset(6),
      courseIds: [first.id],
    );
    cache = (await repository.watchTimetable().first)!;
    expect(cache.data.courses.map((row) => row.colorIndex).toSet(), {6});

    // A sync that changes the display name but keeps the stable id must retain
    // the user's custom color, and a new course gets an automatic color.
    final renamed = schoolCourse('school:stable', '高等数学 A');
    final added = schoolCourse('school:new', '大学物理');
    await repository.refresh(
      SchoolDataSet.timetable,
      _Source(Timetable([term], [renamed, second, added])),
    );
    cache = (await repository.watchTimetable().first)!;
    final kept = cache.data.courses.firstWhere((row) => row.id == renamed.id);
    expect(kept.colorIndex, 6);
    expect(
      await repository.timetableCourseColorIsManual(
        semesterId: term.id,
        subjectKey: courseSubjectKey(renamed),
        courseIds: [renamed.id],
      ),
      isTrue,
    );
    final automatic = cache.data.courses.firstWhere(
      (row) => row.id == added.id,
    );
    expect(automatic.colorIndex, inInclusiveRange(0, 11));
    expect(
      await repository.timetableCourseColorIsManual(
        semesterId: term.id,
        subjectKey: courseSubjectKey(added),
        courseIds: [added.id],
      ),
      isFalse,
    );

    await repository.setTimetableCourseColor(
      semesterId: term.id,
      subjectKey: courseSubjectKey(renamed),
      color: null,
      courseIds: [renamed.id],
    );
    cache = (await repository.watchTimetable().first)!;
    expect(
      cache.data.courses.firstWhere((row) => row.id == renamed.id).customColor,
      isNull,
    );
    expect(
      await repository.timetableCourseColorIsManual(
        semesterId: term.id,
        subjectKey: courseSubjectKey(renamed),
        courseIds: [renamed.id],
      ),
      isFalse,
    );
  });

  test('教务同步不会删除本地课程，本地课程颜色独立持久化', () async {
    final db = AppDatabase(NativeDatabase.memory());
    addTearDown(db.close);
    final school = SchoolDataRepository(db);
    final local = LocalTimetableRepository(db);
    final term = Semester(
      id: 'school:term',
      name: '教务学期',
      start: DateTime.utc(2026, 8, 31),
      weeks: 16,
    );
    await school.refresh(
      SchoolDataSet.timetable,
      _Source(
        Timetable(
          [term],
          [
            Course(
              id: 'school:course',
              semesterId: term.id,
              name: '教务课程',
              teacher: '',
              room: '',
              weekday: DateTime.monday,
              startMinute: neuqPeriods.first.start,
              endMinute: neuqPeriods[1].end,
              weeks: const [1],
              colorIndex: 0,
            ),
          ],
        ),
      ),
    );
    await local.saveLocalCourse(
      LocalCourse(
        id: 'local:course',
        semesterId: term.id,
        name: '本地课程',
        color: const CourseColor.custom(0xFF00AAFF),
        sessions: [
          _session(startPeriod: 3, endPeriod: 4, weeks: [1]),
        ],
      ),
    );
    await school.refresh(
      SchoolDataSet.timetable,
      _Source(Timetable([term], const [])),
    );
    final localSnapshot = await local.watch().first;
    expect(localSnapshot.courses, hasLength(1));
    expect(localSnapshot.courses.single.customColor, 0xFF00AAFF);
    expect(localSnapshot.courses.single.semesterId, term.id);
  });

  test('不同账号的数据库保存各自的本地课程与颜色', () async {
    final alice = AppDatabase(NativeDatabase.memory());
    final bob = AppDatabase(NativeDatabase.memory());
    addTearDown(alice.close);
    addTearDown(bob.close);
    final aliceRepo = LocalTimetableRepository(alice);
    final bobRepo = LocalTimetableRepository(bob);
    await aliceRepo.saveSemester(_term);
    await bobRepo.saveSemester(_term);
    await aliceRepo.saveLocalCourse(
      _localCourse(
        color: const CourseColor.preset(1),
        sessions: [
          _session(weeks: [1]),
        ],
      ),
    );
    await bobRepo.saveLocalCourse(
      _localCourse(
        color: const CourseColor.custom(0xFFAA0000),
        sessions: [
          _session(weeks: [2]),
        ],
      ),
    );
    final aliceCourse = (await aliceRepo.watch().first).courses.single;
    final bobCourse = (await bobRepo.watch().first).courses.single;
    expect(aliceCourse.colorIndex, 1);
    expect(aliceCourse.customColor, isNull);
    expect(bobCourse.customColor, 0xFFAA0000);
    expect(bobCourse.weeks, [2]);
  });
}

class _Source implements SchoolDataSource {
  const _Source(this.timetable);

  final Timetable timetable;

  @override
  Future<SchoolTermTimetable> fetchTimetable({String? semesterId}) async {
    final term = semesterId == null
        ? timetable.semesters.first
        : timetable.semesters.firstWhere((term) => term.id == semesterId);
    return SchoolTermTimetable(
      semesters: timetable.semesters,
      semester: term,
      courses: [
        for (final course in timetable.courses)
          if (course.semesterId == term.id) course,
      ],
    );
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}
