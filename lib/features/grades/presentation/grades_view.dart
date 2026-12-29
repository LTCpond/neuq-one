import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/auth/school_auth.dart';
import '../../../core/database/school_data.dart';
import '../../timetable/data/local_timetable.dart';
import '../../timetable/domain/timetable.dart';
import '../../timetable/presentation/timetable_date.dart';
import '../data/local_grades.dart';
import '../domain/grades.dart';

/// The grades section keeps its own semester scope so switching academic
/// sections never changes the plan or exam views.
class GradesSemesterSelection {
  const GradesSemesterSelection({this.semesterId, this.allSemesters = false});

  final String? semesterId;
  final bool allSemesters;
}

final gradesSemesterSelectionProvider =
    NotifierProvider<
      GradesSemesterSelectionController,
      GradesSemesterSelection
    >(GradesSemesterSelectionController.new);

class GradesSemesterSelectionController
    extends Notifier<GradesSemesterSelection> {
  @override
  GradesSemesterSelection build() {
    ref.watch(
      schoolSessionProvider.select((state) => state.asData?.value?.subject),
    );
    return const GradesSemesterSelection();
  }

  void selectSemester(String id) {
    if (!state.allSemesters && state.semesterId == id) return;
    state = GradesSemesterSelection(semesterId: id);
  }

  void selectAll() {
    if (state.allSemesters) return;
    state = const GradesSemesterSelection(allSemesters: true);
  }
}

/// Keep legacy published-calendar IDs attached to their grade attempts.
List<Semester> mergeGradeTerms(
  Iterable<Semester> local,
  Iterable<Semester> school,
  Iterable<Semester> grades,
) {
  final terms = {
    for (final semester in [...local, ...school]) semester.id: semester,
  };
  final byName = {for (final term in school) term.name: term};
  for (final term in grades) {
    if (term.id.startsWith('school:calendar-')) {
      final alias = byName[term.name];
      if (alias != null) terms.remove(alias.id);
    }
    terms.putIfAbsent(term.id, () => term);
  }
  return terms.values.toList()..sort((a, b) {
    final date = b.start.compareTo(a.start);
    if (date != 0) return date;
    if (isSchoolRecord(a.id) != isSchoolRecord(b.id)) {
      return isSchoolRecord(a.id) ? -1 : 1;
    }
    return a.id.compareTo(b.id);
  });
}

final gradeSemestersProvider = Provider.autoDispose<List<Semester>>((ref) {
  final gradeBook = ref.watch(schoolGradesCacheProvider).value?.data;
  final timetable = ref.watch(timetableProvider).value;
  final school = ref.watch(schoolTimetableCacheProvider).value?.data;
  return mergeGradeTerms(
    timetable?.semesters ?? [],
    school?.semesters ?? [],
    gradeBook?.semesters ?? [],
  );
});

final gradeRowsProvider = Provider.autoDispose<List<Grade>>((ref) {
  final school = ref.watch(schoolGradesCacheProvider).value?.data;
  final local = ref.watch(gradesProvider).value;
  return [...?school?.grades, ...?local].where((grade) => !grade.demo).toList();
});

/// Null means all semesters. Only explicit choices live in the controller,
/// so an automatic fallback can follow arriving grades without overriding taps.
final selectedGradeSemesterProvider = Provider.autoDispose<Semester?>((ref) {
  final selection = ref.watch(gradesSemesterSelectionProvider);
  if (selection.allSemesters) return null;
  final semesters = ref.watch(gradeSemestersProvider);
  if (selection.semesterId != null) {
    return semesters
        .where((term) => term.id == selection.semesterId)
        .firstOrNull;
  }

  final today = ref.watch(timetableDateProvider);
  final active = semesters.where((term) => term.weekFor(today) != null);
  final current =
      active.where((term) => isSchoolRecord(term.id)).firstOrNull ??
      active.firstOrNull;
  if (current == null) return null;
  final rows = ref.watch(gradeRowsProvider);
  return rows.any((grade) => grade.semesterId == current.id) ? current : null;
});
