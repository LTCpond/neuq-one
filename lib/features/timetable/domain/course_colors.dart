import 'package:flutter/foundation.dart';

import 'timetable.dart';

const courseColorCount = 12;

/// The lowest integer reserved for an explicitly selected ARGB color. Presets
/// use 0–11, so cached color maps that stored plain indexes stay readable.
const _customColorFloor = 0x1000000;

/// A course color is either one of the twelve presets or an arbitrary ARGB
/// value selected by the user.
@immutable
class CourseColor {
  const CourseColor.preset(int index) : presetIndex = index, argb = null;

  /// Stores an opaque color. Transparent input still needs a readable block, so
  /// the alpha channel is forced to opaque.
  const CourseColor.custom(int value)
    : presetIndex = null,
      argb = 0xFF000000 | (value & 0xFFFFFF);

  final int? presetIndex;
  final int? argb;

  bool get isCustom => argb != null;

  int get value => argb ?? presetIndex!;

  @override
  bool operator ==(Object other) =>
      other is CourseColor &&
      other.presetIndex == presetIndex &&
      other.argb == argb;

  @override
  int get hashCode => Object.hash(presetIndex, argb);

  @override
  String toString() => isCustom
      ? 'CourseColor.custom(0x${argb!.toRadixString(16).padLeft(8, '0')})'
      : 'CourseColor.preset($presetIndex)';
}

CourseColor courseColorOf(Course course) {
  final custom = course.customColor;
  if (custom != null) return CourseColor.custom(custom);
  return CourseColor.preset(course.colorIndex.clamp(0, courseColorCount - 1));
}

int encodeCourseColor(CourseColor color) => color.value;

CourseColor? decodeCourseColor(int? value) {
  if (value == null) return null;
  if (value >= 0 && value < courseColorCount) {
    return CourseColor.preset(value);
  }
  if (value >= _customColorFloor && value <= 0xFFFFFFFF) {
    return CourseColor.custom(value);
  }
  return null;
}

// The school response exposes no subject-level course code, and activity ids
// can change when teaching slots are split or moved. A saved color therefore
// prefers the stable course-id alias, then falls back to the semester (the
// outer map key) plus the normalized subject label. The label survives slot
// changes and groups lectures, labs and teaching weeks of one subject.
String courseSubjectKey(Course course) =>
    course.name.trim().replaceAll(RegExp(r'\s+'), ' ').toLowerCase();

String courseColorKey(Course course) => courseSubjectKey(course);

/// Stable aliases are stored next to the subject fallback. A school course id
/// that survives a response change keeps its saved color even when the display
/// name changes; a changed id falls back to the semester + normalized name.
String stableCourseColorKey(String courseId) => 'id:$courseId';

String courseStableColorKey(Course course) => stableCourseColorKey(course.id);

int? _storedColor(Map<String, int>? colors, Course course) {
  if (colors == null) return null;
  final stable = colors[courseStableColorKey(course)];
  if (decodeCourseColor(stable) != null) return stable;
  return colors[courseColorKey(course)];
}

Map<String, Map<String, int>> assignCourseColors(
  Timetable timetable, [
  Map<String, Map<String, int>> saved = const {},
]) {
  // Every saved value is treated as an explicit choice: a user may deliberately
  // pick a color another course already uses, so duplicates are never silently
  // reassigned. Invalid legacy values are dropped and regenerated.
  final result = <String, Map<String, int>>{};
  for (final entry in saved.entries) {
    final colors = <String, int>{};
    for (final color in entry.value.entries) {
      final decoded = decodeCourseColor(color.value);
      if (decoded != null) colors[color.key] = encodeCourseColor(decoded);
    }
    result[entry.key] = colors;
  }

  final byTerm = <String, Map<String, Set<DateTime>>>{};
  final terms = {for (final term in timetable.semesters) term.id: term};
  for (final course in timetable.courses) {
    final term = terms[course.semesterId];
    if (term == null) continue;
    final subjects = byTerm.putIfAbsent(term.id, () => {});
    final dates = subjects.putIfAbsent(courseColorKey(course), () => {});
    for (final week in course.weeks) {
      if (term.includes(week, course.weekday)) {
        dates.add(term.dateFor(week, course.weekday));
      }
    }
  }

  for (final entry in byTerm.entries) {
    final subjects = entry.value;
    final colors = result.putIfAbsent(entry.key, () => {});
    final keys = subjects.keys.toList()..sort();
    final assigned = List.generate(courseColorCount, (_) => <String>[]);
    final unassigned = <String>[];
    for (final key in keys) {
      final color = decodeCourseColor(colors[key]);
      if (color == null) {
        unassigned.add(key);
      } else {
        colors[key] = encodeCourseColor(color);
        if (color.presetIndex case final preset?) assigned[preset].add(key);
      }
    }
    for (final key in unassigned) {
      final preferred = courseColorSeed(key);
      var best = preferred;
      var bestOverlap = subjects[key]!.length * subjects.length + 1;
      var bestUsage = subjects.length + 1;
      for (var offset = 0; offset < courseColorCount; offset++) {
        final color = (preferred + offset) % courseColorCount;
        final users = assigned[color];
        final overlap = users.fold(
          0,
          (count, other) =>
              count + subjects[key]!.where(subjects[other]!.contains).length,
        );
        if (overlap < bestOverlap ||
            (overlap == bestOverlap && users.length < bestUsage)) {
          best = color;
          bestOverlap = overlap;
          bestUsage = users.length;
        }
      }
      colors[key] = best;
      assigned[best].add(key);
    }
  }
  return result;
}

int courseColorSeed(String subject) =>
    subject.runes.fold(0, (sum, rune) => (sum * 31 + rune) % courseColorCount);

Timetable withCourseColors(
  Timetable timetable,
  Map<String, Map<String, int>> colors,
) => Timetable(timetable.semesters, [
  for (final course in timetable.courses)
    if (decodeCourseColor(_storedColor(colors[course.semesterId], course))
        case final color?)
      course.withCourseColorValue(
        color.presetIndex ?? course.colorIndex,
        color.argb,
      )
    else
      course,
]);

/// Picks the least conflicting preset for a new local course. A color already
/// used on the same actual dates is avoided first, then overall usage and the
/// deterministic seed break ties.
CourseColor automaticCourseColor({
  required Timetable timetable,
  required String semesterId,
  required Iterable<int> weekdays,
  required Iterable<int> weeks,
  String? excludeGroupId,
  String seed = '',
}) {
  final term = timetable.semesters
      .where((term) => term.id == semesterId)
      .firstOrNull;
  final dates = <DateTime>{};
  if (term != null) {
    for (final weekday in weekdays) {
      for (final week in weeks) {
        if (term.includes(week, weekday)) {
          dates.add(term.dateFor(week, weekday));
        }
      }
    }
  }
  final usage = List.filled(courseColorCount, 0);
  final overlap = List.filled(courseColorCount, 0);
  for (final course in timetable.forSemester(semesterId)) {
    if (excludeGroupId != null &&
        (course.groupId == excludeGroupId || course.id == excludeGroupId)) {
      continue;
    }
    final color = courseColorOf(course);
    final preset = color.presetIndex;
    if (preset == null || term == null) continue;
    usage[preset]++;
    for (final week in course.weeks) {
      if (term.includes(week, course.weekday) &&
          dates.contains(term.dateFor(week, course.weekday))) {
        overlap[preset]++;
      }
    }
  }
  final preferred = courseColorSeed(seed);
  var best = preferred;
  for (var offset = 0; offset < courseColorCount; offset++) {
    final color = (preferred + offset) % courseColorCount;
    if (overlap[color] < overlap[best] ||
        (overlap[color] == overlap[best] && usage[color] < usage[best])) {
      best = color;
    }
  }
  return CourseColor.preset(best);
}
