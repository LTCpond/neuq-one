import 'diagnostics.dart';
import '../network/data_failure.dart';

/// Only fixed field identifiers and counts leave a parser.
class ParseReport {
  ParseReport(this.module, this.endpoint, this.expected);
  final DiagnosticModule module;
  final DiagnosticEndpoint endpoint;
  final Set<DiagnosticField> expected;
  Set<DiagnosticField> recognized = {};
  DiagnosticPage page = DiagnosticPage.unknown;
  DiagnosticReason? reason;
  DiagnosticField? field;
  int? row;
  int tables = 0, matched = 0, accepted = 0, skipped = 0;
  void header(Iterable<DiagnosticField> fields) {
    final found = fields.toSet();
    if (found.length > recognized.length) recognized = found;
    if (found.containsAll(expected)) matched++;
  }

  Never invalid(DiagnosticField key, DiagnosticReason cause) {
    field = key;
    reason = cause;
    throw const FormatException('无法解析教务数据');
  }

  T run<T>(T Function(ParseReport) parse) {
    final watch = Stopwatch()..start();
    Object? failure;
    StackTrace? stack;
    try {
      return parse(this);
    } catch (error, trace) {
      failure = error;
      stack = trace;
      rethrow;
    } finally {
      diagnostics.record(
        module,
        DiagnosticStage.parse,
        endpoint: endpoint,
        level: failure == null
            ? DiagnosticSeverity.info
            : DiagnosticSeverity.error,
        code: failure != null
            ? DataFailure.of(failure).code
            : accepted == 0
            ? DiagnosticCode.empty
            : DiagnosticCode.parsed,
        error: failure,
        stack: stack,
        page: page,
        expected: expected,
        recognized: recognized,
        field: failure == null ? null : field,
        reason:
            reason ??
            (failure != null
                ? (matched == 0
                      ? DiagnosticReason.missingHeader
                      : DiagnosticReason.invalidRow)
                : accepted == 0
                ? DiagnosticReason.noRecords
                : null),
        elapsedMs: watch.elapsedMilliseconds,
        metrics: {
          DiagnosticMetric.tables: tables,
          DiagnosticMetric.matched: matched,
          DiagnosticMetric.accepted: accepted,
          DiagnosticMetric.skipped: skipped,
          DiagnosticMetric.failed: failure == null ? 0 : 1,
          if (failure != null && row != null) DiagnosticMetric.row: row!,
        },
      );
    }
  }
}
