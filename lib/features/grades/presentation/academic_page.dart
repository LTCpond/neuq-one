import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../../core/database/school_data.dart';
import '../../../core/theme/app_motion.dart';
import '../../../core/theme/liquid_glass.dart';
import '../../../core/widgets/campus_components.dart';
import '../../../core/widgets/campus_segmented_picker.dart';
import '../../../core/widgets/responsive.dart';
import '../../exams/data/local_exams.dart';
import '../../exams/presentation/exams_section.dart';
import '../../timetable/data/local_timetable.dart';
import '../data/local_grades.dart';
import 'grades_section.dart';
import 'grades_view.dart';
import 'plan_completion_section.dart';

enum AcademicSection {
  grades('成绩'),
  planCompletion('培养方案'),
  exams('考试安排');

  const AcademicSection(this.label);
  final String label;
}

/// The academic center keeps grades, the study plan and exams in one page.
/// Sections load lazily, stay alive after their first visit and own their own
/// data, filters and scroll position.
class AcademicPage extends ConsumerStatefulWidget {
  const AcademicPage({
    super.key,
    this.examRequest,
    this.addExam = false,
    this.examTarget,
  });

  final String? examRequest;
  final bool addExam;
  final ExamOpenRequest? examTarget;

  @override
  ConsumerState<AcademicPage> createState() => _AcademicPageState();
}

class _AcademicPageState extends ConsumerState<AcademicPage>
    with SingleTickerProviderStateMixin {
  late var _selection = widget.examRequest == null
      ? AcademicSection.grades
      : AcademicSection.exams;
  late final _visited = {AcademicSection.grades, _selection};
  String? _handledAddRequest;
  late final AnimationController _switchMotion = AnimationController(
    vsync: this,
    duration: CampusMotion.fastDuration,
    value: 1,
  );
  late final Animation<double> _switchCurve = CurvedAnimation(
    parent: _switchMotion,
    curve: CampusMotion.easeOutCurve,
  );

  @override
  void dispose() {
    _switchMotion.dispose();
    super.dispose();
  }

  @override
  void didUpdateWidget(covariant AcademicPage oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.examRequest != null &&
        widget.examRequest != oldWidget.examRequest) {
      _visited.add(AcademicSection.exams);
      _selection = AcademicSection.exams;
    }
  }

  void _select(AcademicSection section) {
    if (section == _selection) return;
    setState(() {
      _selection = section;
      _visited.add(section);
    });
    if (!CampusMotion.disabled(context)) {
      _switchMotion.forward(from: 0);
    }
  }

  @override
  Widget build(BuildContext context) {
    final request = widget.examRequest;
    if (widget.addExam && request != null && _handledAddRequest != request) {
      _handledAddRequest = request;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted || widget.examRequest != request || !widget.addExam) {
          return;
        }
        showExamEditor(
          context,
          repository: ref.read(examRepositoryProvider),
          subjects: currentSemesterSubjects(
            ref.read(visibleTimetableProvider).value,
          ),
        );
      });
    }
    final semesters = ref.watch(gradeSemestersProvider);
    final semesterSelection = ref.watch(gradesSemesterSelectionProvider);
    final term = selectedGradeSemester(semesters, semesterSelection);
    final showGradeEntry =
        _selection == AcademicSection.grades &&
        term != null &&
        !isSchoolRecord(term.id);
    return Scaffold(
      appBar: AppBar(
        automaticallyImplyLeading: false,
        toolbarHeight:
            72 + (MediaQuery.textScalerOf(context).scale(30) - 30).clamp(0, 36),
        actionsPadding: const EdgeInsets.only(right: 12),
        title: const FittedBox(
          alignment: Alignment.centerLeft,
          fit: BoxFit.scaleDown,
          child: CampusPageTitle('学业中心', eyebrow: 'NEUQ · ACADEMIC'),
        ),
        actions: [
          AnimatedSwitcher(
            duration: CampusMotion.duration(context, CampusMotion.fastDuration),
            child: KeyedSubtree(
              key: ValueKey(_selection),
              child: switch (_selection) {
                AcademicSection.grades => const GradesActions(),
                AcademicSection.planCompletion => const PlanCompletionActions(),
                AcademicSection.exams => const ExamActions(),
              },
            ),
          ),
        ],
      ),
      floatingActionButton: showGradeEntry
          ? Padding(
              padding: EdgeInsets.only(
                bottom: Theme.of(context).extension<GlassPalette>() != null
                    ? MediaQuery.paddingOf(context).bottom
                    : 0,
              ),
              child: FloatingActionButton.extended(
                onPressed: () => showGradeEditor(
                  context,
                  ref.read(gradesRepositoryProvider),
                  term,
                ),
                icon: const Icon(Icons.add),
                label: const Text('录入成绩'),
              ),
            )
          : null,
      body: Column(
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 6, 16, 8),
            child: Align(
              alignment: AlignmentDirectional.centerStart,
              child: ConstrainedBox(
                constraints: BoxConstraints(
                  maxWidth: CampusWindow.of(context).hasRail
                      ? 560
                      : double.infinity,
                ),
                child: CampusSegmentedPicker<AcademicSection>(
                  values: AcademicSection.values,
                  selected: _selection,
                  labelOf: (section) => section.label,
                  onChanged: _select,
                ),
              ),
            ),
          ),
          Expanded(
            child: AnimatedBuilder(
              animation: _switchCurve,
              builder: (context, child) {
                final t = _switchCurve.value;
                return Opacity(
                  opacity: .35 + .65 * t,
                  child: Transform.translate(
                    offset: Offset(0, 6 * (1 - t)),
                    child: child,
                  ),
                );
              },
              child: IndexedStack(
                index: _selection.index,
                children: [
                  for (final section in AcademicSection.values)
                    if (_visited.contains(section))
                      switch (section) {
                        AcademicSection.grades => const GradesSection(),
                        AcademicSection.planCompletion =>
                          const PlanCompletionSection(),
                        AcademicSection.exams => ExamSection(
                          target: widget.examTarget,
                        ),
                      }
                    else
                      const SizedBox.shrink(),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }
}
