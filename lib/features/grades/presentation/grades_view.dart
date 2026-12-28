import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/database/school_data.dart';
import '../../../core/auth/school_auth.dart';
import '../../../core/time/campus_clock.dart';
import '../../timetable/data/local_timetable.dart';
import '../../timetable/domain/timetable.dart';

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

Semester? selectedGradeSemester(
  List<Semester> semesters,
  GradesSemesterSelection selection,
) {
  if (selection.allSemesters) return null;
  final today = campusNow();
  return semesters
          .where((semester) => semester.id == selection.semesterId)
          .firstOrNull ??
      semesters
          .where(
            (term) => isSchoolRecord(term.id) && term.weekFor(today) != null,
          )
          .firstOrNull ??
      currentSemester(semesters, today);
}
