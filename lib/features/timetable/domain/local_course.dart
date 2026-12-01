import '../../../core/time/campus_clock.dart';
import '../../../core/time/neuq_periods.dart';
import 'course_colors.dart';
import 'timetable.dart';

/// One teaching slot of a local course. A local course may contain several
/// independent slots that share its name and color.
class CourseSession {
  const CourseSession({
    this.id,
    required this.weekday,
    required this.startMinute,
    required this.endMinute,
    required this.weeks,
    this.room = '',
    this.teacher = '',
  });

  final String? id;
  final int weekday;
  final int startMinute;
  final int endMinute;
  final List<int> weeks;
  final String room;
  final String teacher;

  CourseSession copyWith({
    String? id,
    int? weekday,
    int? startMinute,
    int? endMinute,
    List<int>? weeks,
    String? room,
    String? teacher,
  }) => CourseSession(
    id: id ?? this.id,
    weekday: weekday ?? this.weekday,
    startMinute: startMinute ?? this.startMinute,
    endMinute: endMinute ?? this.endMinute,
    weeks: weeks ?? this.weeks,
    room: room ?? this.room,
    teacher: teacher ?? this.teacher,
  );

  Course toCourse(LocalCourse course, int index) => Course(
    id: id ?? '${course.id}:$index',
    groupId: course.id,
    semesterId: course.semesterId,
    name: course.name,
    teacher: teacher,
    room: room,
    weekday: weekday,
    startMinute: startMinute,
    endMinute: endMinute,
    weeks: weeks,
    colorIndex: course.color.presetIndex ?? courseColorSeed(course.name),
    customColor: course.color.argb,
  );
}

/// A user-created course whose slots are edited and saved as one unit.
class LocalCourse {
  const LocalCourse({
    required this.id,
    required this.semesterId,
    required this.name,
    required this.color,
    required this.sessions,
  });

  final String id;
  final String semesterId;
  final String name;
  final CourseColor color;
  final List<CourseSession> sessions;

  LocalCourse copyWith({
    String? id,
    String? semesterId,
    String? name,
    CourseColor? color,
    List<CourseSession>? sessions,
  }) => LocalCourse(
    id: id ?? this.id,
    semesterId: semesterId ?? this.semesterId,
    name: name ?? this.name,
    color: color ?? this.color,
    sessions: sessions ?? this.sessions,
  );

  List<Course> toCourses() => [
    for (final (index, session) in sessions.indexed)
      session.toCourse(this, index),
  ];
}

LocalCourse localCourseFromCourse(Course course, {String? id}) => LocalCourse(
  id: id ?? course.groupId ?? course.id,
  semesterId: course.semesterId,
  name: course.name,
  color: courseColorOf(course),
  sessions: [
    CourseSession(
      id: course.id,
      weekday: course.weekday,
      startMinute: course.startMinute,
      endMinute: course.endMinute,
      weeks: course.weeks,
      room: course.room,
      teacher: course.teacher,
    ),
  ],
);

String periodRangeLabel(int start, int end) =>
    start == end ? '第$start节' : '第$start–$end节';

String coursePeriodLabel(int startMinute, int endMinute) {
  final start = periodAtStart(startMinute);
  final end = periodAtEnd(endMinute);
  if (start == null || end == null) {
    return '${clockLabel(startMinute)}–${clockLabel(endMinute)}';
  }
  return periodRangeLabel(start, end);
}

String sessionLabel({
  required int weekday,
  required int startMinute,
  required int endMinute,
  required List<int> weeks,
  int? semesterWeeks,
}) =>
    '${weekdayLabel(weekday)} ${coursePeriodLabel(startMinute, endMinute)} · '
    '${formatWeeks(weeks, semesterWeeks: semesterWeeks)}';

String courseSessionLabel(Course course, {int? semesterWeeks}) => sessionLabel(
  weekday: course.weekday,
  startMinute: course.startMinute,
  endMinute: course.endMinute,
  weeks: course.weeks,
  semesterWeeks: semesterWeeks,
);

class CourseConflict {
  const CourseConflict({
    required this.existing,
    required this.session,
    required this.weeks,
  });

  final Course existing;
  final CourseSession session;
  final List<int> weeks;

  String describe({int? semesterWeeks}) =>
      '「${existing.name}」${weekdayLabel(existing.weekday)} '
      '${coursePeriodLabel(existing.startMinute, existing.endMinute)}；'
      '当前时段 ${weekdayLabel(session.weekday)} '
      '${coursePeriodLabel(session.startMinute, session.endMinute)} · '
      '${formatWeeks(weeks, semesterWeeks: semesterWeeks)}';
}

class CourseConflictException implements Exception {
  const CourseConflictException(this.conflicts, {this.semesterWeeks});

  final List<CourseConflict> conflicts;
  final int? semesterWeeks;

  String get message => conflicts
      .take(3)
      .map((conflict) => conflict.describe(semesterWeeks: semesterWeeks))
      .join('；');

  @override
  String toString() => '课程时间冲突：$message';
}

/// Storage operations for local course groups. Kept separate from
/// `TimetableRepository` so existing single-course callers and test doubles do
/// not need to implement multi-slot operations.
abstract interface class LocalCourseStore {
  Future<void> saveLocalCourse(
    LocalCourse course, {
    bool allowConflicts = false,
  });

  Future<void> deleteLocalCourse(String groupId);

  Future<LocalCourse?> findLocalCourse(String groupId);
}

/// Finds real timetable overlaps between [course] and every other course of
/// [semester]. Overlaps are based on teaching weeks, weekday and the actual
/// minute range, so adjacent periods do not conflict.
List<CourseConflict> findCourseConflicts({
  required LocalCourse course,
  required Semester semester,
  required Timetable timetable,
}) {
  final conflicts = <CourseConflict>[];
  final existing = timetable.forSemester(semester.id);
  for (final session in course.sessions) {
    final seen = <String>{};
    for (final other in existing) {
      if (other.id == course.id || other.id == session.id) continue;
      if (other.groupId == course.id) continue;
      if (other.weekday != session.weekday) continue;
      if (other.startMinute >= session.endMinute ||
          session.startMinute >= other.endMinute) {
        continue;
      }
      final weeks = [
        for (final week in other.weeks)
          if (session.weeks.contains(week) &&
              semester.includes(week, session.weekday))
            week,
      ]..sort();
      if (weeks.isEmpty) continue;
      final key = '${other.id}:${weeks.join(',')}';
      if (!seen.add(key)) continue;
      conflicts.add(
        CourseConflict(existing: other, session: session, weeks: weeks),
      );
    }
  }
  conflicts.sort((a, b) {
    final byDay = a.session.weekday.compareTo(b.session.weekday);
    if (byDay != 0) return byDay;
    final byStart = a.session.startMinute.compareTo(b.session.startMinute);
    if (byStart != 0) return byStart;
    return a.existing.name.compareTo(b.existing.name);
  });
  return conflicts;
}
