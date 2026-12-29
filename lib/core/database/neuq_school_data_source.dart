import '../../features/exams/data/neuq_exams.dart';
import '../../features/exams/domain/exam.dart';
import '../../features/grades/data/neuq_grades.dart';
import '../../features/grades/data/neuq_plan_completion.dart';
import '../../features/grades/domain/grades.dart';
import '../../features/grades/domain/plan_completion.dart';
import '../../features/timetable/data/neuq_timetable.dart';
import '../../features/timetable/domain/timetable.dart';
import '../network/neuq_client.dart';
import '../diagnostics/diagnostics.dart';
import '../time/campus_clock.dart';
import 'school_data_source.dart';

class NeuqSchoolDataSource implements SchoolDataSource, SchoolExamSource {
  NeuqSchoolDataSource(this._client, this._subject);

  final NeuqClient _client;
  final String _subject;
  ({
    NeuqSession session,
    DateTime readAt,
    (NeuqTimetableEntry, Map<String, Semester>) data,
  })?
  _knownCalendar;

  Future<(NeuqTimetableEntry, Map<String, Semester>)> _calendar(
    NeuqSession session,
  ) async {
    final previous = _knownCalendar;
    if (previous != null &&
        identical(previous.session, session) &&
        DateTime.now().difference(previous.readAt) <
            const Duration(minutes: 30)) {
      diagnostics.record(
        DiagnosticModule.timetable,
        DiagnosticStage.read,
        endpoint: DiagnosticEndpoint.calendar,
        code: DiagnosticCode.cacheHit,
        level: DiagnosticSeverity.debug,
      );
      return previous.data;
    }
    final entry = readNeuqTimetableEntry(
      await session.request(NeuqPage.timetable),
    );
    final terms = readNeuqSemesters(
      await session.request(
        NeuqPage.calendar,
        form: {'tagId': entry.calendarTag, 'dataType': 'semesterCalendar'},
      ),
    );
    final data = (entry, terms);
    _knownCalendar = (session: session, readAt: DateTime.now(), data: data);
    return data;
  }

  @override
  Future<SchoolTermTimetable> fetchTimetable({
    String? semesterId,
  }) => _client.read(_subject, (session) async {
    final (entry, terms) = await _calendar(session);
    final today = calendarDate(campusNow());
    final ordered = terms.entries.toList()
      ..sort((a, b) => b.value.start.compareTo(a.value.start));
    final active =
        ordered
            .where((term) => term.value.weekFor(today) != null)
            .firstOrNull ??
        ordered.where((term) => !term.value.start.isAfter(today)).firstOrNull;
    final target = semesterId == null
        ? active
        : ordered.where((term) => term.value.id == semesterId).firstOrNull;
    if (target == null) {
      throw FormatException(
        semesterId == null ? '教务学期列表缺少当前学期' : '教务学期列表缺少所选学期',
      );
    }
    final response = await session.request(
      NeuqPage.schedule,
      form: {
        'ignoreHead': '1',
        'setting.kind': 'std',
        'startWeek': '',
        'semester.id': target.key,
        // EAMS supplies this internal ID on the verified student's own page.
        'ids': entry.student,
      },
    );
    return SchoolTermTimetable(
      semesters: [for (final term in ordered) term.value],
      semester: target.value,
      courses: readNeuqCourses(response, target.value),
      blankResponse: isBlankNeuqSchedule(response),
    );
  });

  @override
  Future<List<Semester>> fetchExamSemesters() =>
      _client.read(_subject, (session) async {
        final (_, terms) = await _calendar(session);
        return terms.values.toList();
      });

  @override
  Future<List<Exam>> fetchExams(
    String semesterId,
  ) => DiagnosticTrace(DiagnosticOperation.exams).run(
    () => _client.read(_subject, (session) async {
      final id = RegExp(r'^school:(\d{1,12})$').firstMatch(semesterId)?[1];
      if (id == null) throw const FormatException('无效的教务学期');
      Future<String> selectBatch([String? batch]) => session.request(
        NeuqPage.examBatches,
        form: {'semester.id': id, 'examBatch.id': ?batch},
      );
      final exams = <String, Exam>{};
      final catalog = readExamBatches(await selectBatch(), id);
      final batches = [
        ?catalog.selected,
        ...catalog.ids.where((batch) => batch != catalog.selected),
      ];
      diagnostics.record(
        DiagnosticModule.exams,
        DiagnosticStage.parse,
        endpoint: DiagnosticEndpoint.examBatches,
        code: batches.isEmpty ? DiagnosticCode.empty : DiagnosticCode.parsed,
        level: DiagnosticSeverity.info,
        metrics: {DiagnosticMetric.accepted: batches.length},
      );
      for (final (index, batch) in batches.indexed) {
        // Back-to-back switches can return HTTP 200 without an exam grid.
        // A valid empty grid still counts as a completed batch.
        if (index > 0) await Future<void>.delayed(const Duration(seconds: 1));
        // The browser submits semesterForm on each change before bg.Go loads
        // the corresponding grid. Only the initial selection is ready to read.
        if (batch != catalog.selected) {
          final switched = readExamBatches(await selectBatch(batch), id);
          if (switched.selected != batch) {
            throw const FormatException('教务未切换至所选考试批次');
          }
        }
        final response = await session.request(
          NeuqPage.examTable,
          query: {
            'examBatch.id': batch,
            '_': DateTime.now().millisecondsSinceEpoch.toString(),
          },
        );
        for (final exam in readExamTable(response, semesterId)) {
          exams[exam.id] = exam;
        }
      }
      return exams.values.toList()..sort((a, b) => a.at.compareTo(b.at));
    }),
  );

  @override
  Future<SchoolGradeBook> fetchGrades() =>
      _client.read(_subject, (session) async {
        final response = await session.request(
          NeuqPage.grades,
          query: const {'projectType': 'MAJOR'},
        );
        Iterable<Semester> catalog = const [];
        try {
          final (_, known) = await _calendar(session);
          catalog = known.values;
        } on FormatException catch (error, stack) {
          diagnostics.record(
            DiagnosticModule.grades,
            DiagnosticStage.read,
            endpoint: DiagnosticEndpoint.calendar,
            error: error,
            stack: stack,
            reason: DiagnosticReason.fallback,
          );
        } on SchoolRequestFailure catch (error) {
          if (error != SchoolRequestFailure.unavailable &&
              error != SchoolRequestFailure.timeout) {
            rethrow;
          }
          diagnostics.record(
            DiagnosticModule.grades,
            DiagnosticStage.read,
            endpoint: DiagnosticEndpoint.calendar,
            code: schoolFailureCode(error),
            error: error,
            reason: DiagnosticReason.fallback,
          );
        }
        return readNeuqGrades(response, catalog);
      });

  @override
  Future<PlanCompletion> fetchPlanCompletion() =>
      _client.read(_subject, (session) async {
        final response = await session.request(NeuqPage.planCompletion);
        return readNeuqPlanCompletion(response, _subject);
      });
}
