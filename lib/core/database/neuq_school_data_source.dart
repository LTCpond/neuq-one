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

class NeuqSchoolDataSource implements SchoolDataSource {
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
