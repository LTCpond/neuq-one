part of 'diagnostics.dart';

// No exception messages, symbols, URIs, response text or absolute paths.
final _frames = RegExp(
  r'package:neuq_one/(?:[a-z_]+/)*[a-z_]+(?:\.g)?\.dart:\d{1,6}:\d{1,5}\b',
);
final _uuid = RegExp(r'^[a-f0-9]{8}-(?:[a-f0-9]{4}-){3}[a-f0-9]{12}$');
String? _safeType(String? type) => switch (type) {
  null => null,
  'FormatException' ||
  'TimeoutException' ||
  'SocketException' ||
  'ClientException' ||
  'HttpException' ||
  'HandshakeException' ||
  'PlatformException' ||
  'MissingPluginException' ||
  'FileSystemException' ||
  'PathNotFoundException' ||
  'SchoolRequestFailure' ||
  'PublicDataException' ||
  'DataFailure' ||
  'StateError' ||
  'ArgumentError' ||
  'RangeError' ||
  'SqliteException' ||
  'FlutterError' ||
  '_TypeError' ||
  'CampusAccessFailure' => type,
  _ => 'Other',
};

DiagnosticEntry _decodeEntry(String line) {
  final data = jsonDecode(line) as Map<String, dynamic>;
  T? option<T extends Enum>(String key, List<T> values) =>
      data[key] == null ? null : values.byName(data[key] as String);
  String id(String key) {
    final value = data[key] as String;
    if (!_uuid.hasMatch(value)) throw const FormatException();
    return value;
  }

  List<DiagnosticField> fields(String key) => [
    for (final name in data[key] as List? ?? [])
      DiagnosticField.values.byName(name as String),
  ];
  return (
    time: DateTime.parse(data['time'] as String).toUtc(),
    level: DiagnosticSeverity.values.byName(
      (data['level'] as String).toLowerCase(),
    ),
    module: option('module', DiagnosticModule.values)!,
    stage: option('stage', DiagnosticStage.values)!,
    code: option('code', DiagnosticCode.values)!,
    operation: option('operation', DiagnosticOperation.values)!,
    traceId: id('traceId'),
    requestId: data['requestId'] == null ? null : id('requestId'),
    endpoint: option('endpoint', DiagnosticEndpoint.values),
    resource: option('resource', CampusResourceId.values),
    route: option('route', CampusAccessRoute.values),
    exceptionType: _safeType(data['exceptionType'] as String?),
    elapsedMs: data['elapsedMs'] as int?,
    httpStatus: data['httpStatus'] as int?,
    page: option('page', DiagnosticPage.values),
    reason: option('reason', DiagnosticReason.values),
    field: option('field', DiagnosticField.values),
    method: option('method', DiagnosticMethod.values),
    media: option('media', DiagnosticMedia.values),
    expected: fields('expected'),
    recognized: fields('recognized'),
    metrics: {
      for (final e in (data['metrics'] as Map<String, dynamic>? ?? {}).entries)
        DiagnosticMetric.values.byName(e.key): e.value as int,
    },
    stack: [
      for (final frame in (data['stack'] as List? ?? []).whereType<String>())
        if (_frames.stringMatch(frame) == frame) frame,
    ],
  );
}

class _Segment {
  _Segment(this.file, this.start, this.size);
  final File file;
  final DateTime start;
  int size;
}

/// Only the oldest segments are removed. Rotate hourly or at 128 KiB to
/// avoid rewriting a multi-megabyte log on every append.
class DiagnosticStore {
  DiagnosticStore(this.directory, this.maxBytes);
  static const retention = Duration(days: 7);
  final Directory directory;
  final int maxBytes;
  final _files = Queue<_Segment>();
  int _size = 0;
  int rejected = 0;
  Future<void> open(DateTime now) async {
    await directory.create(recursive: true);
    final files = await directory
        .list(followLinks: false)
        .where(
          (e) =>
              e is File &&
              RegExp(r'^\d{14,18}\.jsonl$').hasMatch(e.uri.pathSegments.last),
        )
        .cast<File>()
        .toList();
    files.sort((a, b) => a.path.compareTo(b.path));
    for (final file in files) {
      final time = DateTime.fromMicrosecondsSinceEpoch(
        int.parse(file.uri.pathSegments.last.split('.').first),
        isUtc: true,
      );
      final size = await file.length();
      _files.add(_Segment(file, time, size));
      _size += size;
    }
    await _trim(now, 0);
  }

  Future<void> _trim(DateTime now, int incoming) async {
    while (_files.isNotEmpty &&
        (_size + incoming > maxBytes ||
            !_files.first.start.isAfter(now.subtract(retention)))) {
      final file = _files.first;
      if (await file.file.exists()) await file.file.delete();
      _size -= file.size;
      _files.removeFirst();
    }
  }

  Future<void> clear() => _trim(DateTime.now().toUtc(), maxBytes + 1);
  Future<void> append(DiagnosticEntry entry) async {
    final data = utf8.encode('${entry.line}\n');
    if (data.length > maxBytes) return;
    await _trim(entry.time, data.length);
    if (_files.isEmpty ||
        _files.last.size + data.length > 131072 ||
        _files.last.size + data.length > maxBytes ~/ 8 ||
        entry.time.difference(_files.last.start).inHours >= 1) {
      var stamp = entry.time.microsecondsSinceEpoch;
      if (_files.isNotEmpty &&
          stamp <= _files.last.start.microsecondsSinceEpoch) {
        stamp = _files.last.start.microsecondsSinceEpoch + 1;
      }
      _files.add(
        _Segment(
          File.fromUri(directory.uri.resolve('$stamp.jsonl')),
          DateTime.fromMicrosecondsSinceEpoch(stamp, isUtc: true),
          0,
        ),
      );
    }
    final segment = _files.last;
    await segment.file.writeAsBytes(data, mode: FileMode.append);
    segment.size += data.length;
    _size += data.length;
  }

  Future<List<DiagnosticEntry>> read(DateTime now, {int? limit}) async {
    final result = <DiagnosticEntry>[];
    for (final file in _files.toList().reversed) {
      final lines = const LineSplitter().convert(
        utf8.decode(await file.file.readAsBytes(), allowMalformed: true),
      );
      for (final line in lines.reversed) {
        try {
          final entry = _decodeEntry(line);
          if (entry.time.isAfter(now.subtract(retention))) result.add(entry);
        } on Object {
          // An interrupted append or an obsolete schema cannot be exported verbatim.
          rejected++;
        }
        if (limit != null && result.length >= limit) {
          return result.reversed.toList();
        }
      }
    }
    return result.reversed.toList();
  }
}
