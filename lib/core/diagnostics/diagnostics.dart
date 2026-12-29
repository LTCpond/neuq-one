import 'dart:async';
import 'dart:collection';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/services.dart';
import 'package:http/http.dart' as http;
import 'package:path_provider/path_provider.dart';
import 'package:uuid/uuid.dart';

import '../network/campus_access/campus_resource.dart';

part 'diagnostic_store.dart';

enum DiagnosticOperation {
  general,
  timetable,
  exams,
  grades,
  planCompletion,
  signIn,
  recover,
  publicDownload,
  updates,
  classrooms,
  policies,
  campusMap,
  employment,
  mail,
  campusAccess,
  application,
  export,
}

enum DiagnosticField {
  semester,
  examDate,
  examTime,
  room,
  course,
  code,
  credit,
  completedCredit,
  score,
  compulsory,
  passed,
  note,
  summary,
  group,
  weeks,
  period,
  columns,
  identity,
  calendar,
  gpa,
}

enum DiagnosticMetric {
  bytes,
  retry,
  tables,
  matched,
  accepted,
  skipped,
  failed,
  row,
  before,
  after,
  terms,
  duplicates,
  year,
  season,
  attempt,
}

enum DiagnosticPage {
  unknown,
  login,
  verification,
  restricted,
  gradeGrid,
  examGrid,
  planGrid,
  explicitEmpty,
  emptyTable,
  unpublished,
  calendar,
  schedule,
  timetableEntry,
  redirect,
  employment,
  json,
}

enum DiagnosticReason {
  missingHeader,
  missingField,
  unknownSemester,
  invalidNumber,
  invalidScore,
  invalidRow,
  invalidGroup,
  duplicate,
  incomplete,
  unexpectedRedirect,
  accessDenied,
  emptyMarker,
  unsupported,
  noRecords,
  unpublished,
  invalidCalendar,
  nonSuccess,
  invalidEncoding,
  tooLarge,
  fallback,
}

enum DiagnosticMethod { get, post }

enum DiagnosticMedia {
  html,
  json,
  pdf,
  png,
  text,
  other;

  static DiagnosticMedia from(String? value) =>
      switch (value?.split(';').first.trim().toLowerCase()) {
        'text/html' => html,
        'application/json' => json,
        'application/pdf' => pdf,
        'image/png' => png,
        'text/plain' => text,
        _ => other,
      };
}

enum DiagnosticSeverity { debug, info, warn, error }

enum DiagnosticEndpoint {
  cas,
  landing,
  timetable,
  calendar,
  schedule,
  grades,
  examBatches,
  examTable,
  planCompletion,
  campusCard,
  employment,
  dataPrimary,
  dataBackup,
  assetsPrimary,
  assetsBackup,
}

enum DiagnosticModule {
  application,
  mail,
  widgets,
  classrooms,
  policies,
  campusMap,
  employment,
  timetable,
  exams,
  grades,
  planCompletion,
  schoolAuth,
  academics,
  reminders,
  publicData,
  updates,
  cache,
  campusCard,
  campusAccess,
  webVpn,
}

enum DiagnosticStage {
  render,
  validate,
  merge,
  headers,
  body,
  redirect,
  parse,
  export,
  restore,
  foregroundRecovery,
  manualRecovery,
  academicRecovery,
  campusCardRecovery,
  signIn,
  renew,
  request,
  decode,
  sync,
  initialize,
  permission,
  schedule,
  cancel,
  show,
  read,
  write,
  clear,
  check,
}

enum DiagnosticCode {
  started,
  cacheHit,
  cacheMiss,
  retained,
  loading,
  empty,
  retry,
  parsed,
  cacheRead,
  cacheWrite,
  invalidCredentials,
  differentAccount,
  unsupportedLogin,
  completed,
  network,
  timeout,
  invalidData,
  permissionDenied,
  sessionExpired,
  rejected,
  storage,
  platform,
  missingResource,
  unavailable,
  unexpected,
  automaticCheck,
  manualCheck,
  checkInterval,
  retryBackoff,
  recoveryStarted,
  recoveryJoined,
  recoveryCancelled,
  stableChannel,
  betaChannel,
  noPublishedRelease,
  upToDate,
  updateAvailable,
  promptAlreadyShown,
  promptDeferred,
  promptShown,
  dnsFailure,
  connectionFailed,
  connectionTimeout,
  responseTimeout,
  readIdleTimeout,
  downloadDeadline,
  rateLimited,
  serverError,
  responseTooLarge,
  sourceCoolingDown,
  sourceProbe,
  sourceSwitch,
  vpnExpired,
  verificationRequired,
  unsafeEndpoint,
  unsupportedProtocol,
  idleRelease,
}

typedef DiagnosticEntry = ({
  DateTime time,
  DiagnosticSeverity level,
  DiagnosticModule module,
  DiagnosticStage stage,
  DiagnosticCode code,
  String? exceptionType,
  DiagnosticEndpoint? endpoint,
  int? elapsedMs,
  int? httpStatus,
  CampusResourceId? resource,
  CampusAccessRoute? route,

  String traceId,
  String? requestId,
  DiagnosticOperation operation,
  DiagnosticPage? page,
  DiagnosticReason? reason,
  DiagnosticField? field,
  DiagnosticMethod? method,
  DiagnosticMedia? media,
  List<DiagnosticField> expected,
  List<DiagnosticField> recognized,
  Map<DiagnosticMetric, int> metrics,
  List<String> stack,
});

extension DiagnosticText on DiagnosticEntry {
  Map<String, Object> get json => {
    'time': time.toIso8601String(),
    'level': level.name.toUpperCase(),
    'module': module.name,
    'operation': operation.name,
    'stage': stage.name,
    'code': code.name,
    'traceId': traceId,
    'requestId': ?requestId,
    'exceptionType': ?exceptionType,
    'endpoint': ?endpoint?.name,
    'elapsedMs': ?elapsedMs,
    'httpStatus': ?httpStatus,
    'resource': ?resource?.name,
    'route': ?route?.name,
    'method': ?method?.name,
    'media': ?media?.name,
    'page': ?page?.name,
    'reason': ?reason?.name,
    'field': ?field?.name,
    if (expected.isNotEmpty) 'expected': expected.map((f) => f.name).toList(),
    if (recognized.isNotEmpty)
      'recognized': recognized.map((f) => f.name).toList(),
    if (metrics.isNotEmpty)
      'metrics': metrics.map((key, value) => MapEntry(key.name, value)),
    if (stack.isNotEmpty) 'stack': stack,
  };
  String get line => jsonEncode(json);
}

final diagnostics = Diagnostics();

class DiagnosticTrace {
  DiagnosticTrace(this.operation) : id = const Uuid().v4();
  final DiagnosticOperation operation;
  final String id;
  static DiagnosticTrace? get current =>
      Zone.current[DiagnosticTrace] as DiagnosticTrace?;
  T run<T>(T Function() body) =>
      runZoned(body, zoneValues: {DiagnosticTrace: this});
}

class DiagnosticRequest {
  final id = const Uuid().v4();
  final watch = Stopwatch()..start();
  int bytes = 0;
  int? status;
  DiagnosticMedia? media;
  final DiagnosticEndpoint? endpoint;
  final DiagnosticMethod method;
  final int retry;
  DiagnosticRequest(
    this.endpoint, {
    this.method = DiagnosticMethod.get,
    this.retry = 0,
  });
  void received(int statusCode, Map<String, String> headers) {
    status = statusCode;
    media = DiagnosticMedia.from(headers['content-type']);
  }
}

class Diagnostics {
  Diagnostics({DateTime Function()? clock}) : _clock = clock ?? DateTime.now;
  final DateTime Function() _clock;
  static const capacity = 150;
  final _entries = Queue<DiagnosticEntry>();
  final _changes = StreamController<DiagnosticEntry?>.broadcast();
  Stream<DiagnosticEntry?> get changes => _changes.stream;
  bool detailed = false;
  bool storageFailed = false;
  DiagnosticStore? _store;
  Future<void> _pending = Future.value();
  Future<void> get flushed => _pending;
  DateTime get _now => _clock().toUtc();
  List<DiagnosticEntry> get entries => List.unmodifiable(
    _entries.where(
      (entry) => entry.time.isAfter(_now.subtract(DiagnosticStore.retention)),
    ),
  );

  Future<void> initialize({
    Directory? directory,
    int maxBytes = 10 * 1024 * 1024,
  }) {
    if (_started) return flushed;
    _started = true;
    final epoch = _epoch;
    final initial = entries;
    _entries.clear();
    _schedule(() async {
      final root = directory ?? await getApplicationSupportDirectory();
      final store = DiagnosticStore(
        Directory.fromUri(root.uri.resolve('diagnostics/')),
        maxBytes,
      );
      await store.open(_now);
      _store = store;
      final previous = await store.read(_now, limit: capacity);
      if (epoch != _epoch) return;
      for (final item in previous.reversed) {
        if (_entries.length >= capacity) break;
        _entries.addFirst(item);
      }
      if (store.rejected > 0) {
        record(
          DiagnosticModule.cache,
          DiagnosticStage.decode,
          code: DiagnosticCode.invalidData,
          metrics: {DiagnosticMetric.failed: store.rejected},
        );
      }
    });
    for (final entry in initial) {
      _add(entry);
    }
    return flushed;
  }

  void _schedule(Future<void> Function() task) {
    _pending = _pending.then((_) => task()).catchError((
      Object error,
      StackTrace stack,
    ) {
      storageFailed = true;
      _add(
        _entry(
          DiagnosticModule.cache,
          DiagnosticStage.write,
          DiagnosticSeverity.error,
          DiagnosticCode.storage,
          error,
          stack,
        ),
        persist: false,
      );
    });
  }

  Future<List<DiagnosticEntry>> history() async {
    if (!_started) return entries;
    List<DiagnosticEntry>? result;
    _schedule(() async {
      final store = _store;
      if (store != null && !storageFailed) {
        await store._trim(_now, 0);
        result = await store.read(_now);
      }
    });
    await flushed;
    return result ?? entries;
  }

  bool _started = false;
  int _epoch = 0;
  void _add(DiagnosticEntry entry, {bool persist = true}) {
    if (_entries.length == capacity) _entries.removeFirst();
    _entries.add(entry);
    if (_changes.hasListener) _changes.add(entry);
    if (persist && _started) {
      _schedule(() async {
        await _store?.append(entry);
      });
    }
  }

  void clear() {
    _epoch++;
    _entries.clear();
    if (_started) {
      _schedule(() async {
        await _store?.clear();
        storageFailed = _store == null;
      });
    }
    _changes.add(null);
  }

  void record(
    DiagnosticModule module,
    DiagnosticStage stage, {
    DiagnosticSeverity level = DiagnosticSeverity.warn,
    DiagnosticCode? code,
    Object? error,
    StackTrace? stack,
    DiagnosticEndpoint? endpoint,
    int? elapsedMs,
    int? httpStatus,
    CampusResourceId? resource,
    CampusAccessRoute? route,
    DiagnosticTrace? trace,
    DiagnosticRequest? request,
    DiagnosticPage? page,
    DiagnosticReason? reason,
    DiagnosticField? field,
    Iterable<DiagnosticField> expected = const [],
    Iterable<DiagnosticField> recognized = const [],
    Map<DiagnosticMetric, int> metrics = const {},
  }) {
    _add(
      _entry(
        module,
        stage,
        level,
        code ?? _classify(error),
        error,
        stack ?? (error is Error ? error.stackTrace : null),
        trace: trace,
        request: request,
        page: page,
        reason: reason,
        field: field,
        expected: expected,
        recognized: recognized,
        metrics: metrics,
        endpoint: endpoint,
        elapsedMs: elapsedMs,
        httpStatus: httpStatus,
        resource: resource,
        route: route,
      ),
    );
  }

  DiagnosticEntry _entry(
    DiagnosticModule module,
    DiagnosticStage stage,
    DiagnosticSeverity level,
    DiagnosticCode code,
    Object? error,
    StackTrace? stack, {
    DiagnosticEndpoint? endpoint,
    int? elapsedMs,
    int? httpStatus,
    CampusResourceId? resource,
    CampusAccessRoute? route,
    DiagnosticTrace? trace,
    DiagnosticRequest? request,
    DiagnosticPage? page,
    DiagnosticReason? reason,
    DiagnosticField? field,
    Iterable<DiagnosticField> expected = const [],
    Iterable<DiagnosticField> recognized = const [],
    Map<DiagnosticMetric, int> metrics = const {},
  }) {
    final context =
        trace ??
        DiagnosticTrace.current ??
        DiagnosticTrace(DiagnosticOperation.general);
    return (
      time: _now,
      level: level,
      module: module,
      stage: stage,
      code: code,
      exceptionType: _safeType(error?.runtimeType.toString()),
      endpoint: endpoint ?? request?.endpoint,
      elapsedMs: elapsedMs ?? request?.watch.elapsedMilliseconds,
      httpStatus: httpStatus ?? request?.status,
      resource: resource,
      route: route,
      traceId: context.id,
      operation: context.operation,
      requestId: request?.id,
      method: request?.method,
      media: request?.media,
      page: page,
      reason: reason,
      field: field,
      expected: List<DiagnosticField>.unmodifiable(expected),
      recognized: List<DiagnosticField>.unmodifiable(recognized),
      metrics: Map<DiagnosticMetric, int>.unmodifiable({
        if (request != null) ...{
          DiagnosticMetric.bytes: request.bytes,
          DiagnosticMetric.retry: request.retry,
        },
        ...metrics,
      }),
      stack: List<String>.unmodifiable(
        _frames
            .allMatches(stack?.toString() ?? '')
            .map((m) => m[0]!)
            .take(detailed ? 12 : 4),
      ),
    );
  }

  static DiagnosticCode _classify(Object? error) => switch (error) {
    TimeoutException() => DiagnosticCode.timeout,
    FormatException() || TypeError() => DiagnosticCode.invalidData,
    FileSystemException() => DiagnosticCode.storage,
    SocketException() ||
    HandshakeException() ||
    HttpException() ||
    http.ClientException() => DiagnosticCode.network,
    PlatformException(code: 'invalid_icon') => DiagnosticCode.missingResource,
    PlatformException(code: 'exact_alarms_not_permitted') =>
      DiagnosticCode.permissionDenied,
    PlatformException() || MissingPluginException() => DiagnosticCode.platform,
    null => DiagnosticCode.completed,
    _ => DiagnosticCode.unexpected,
  };
}
