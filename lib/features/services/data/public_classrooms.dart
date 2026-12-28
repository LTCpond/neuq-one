import '../../../core/network/data_failure.dart';

import 'dart:io' show HttpDate, HttpException;

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/network/public_data_client.dart';
import '../../../core/diagnostics/diagnostics.dart';
import '../../../core/storage/cache_files.dart';
import '../../../core/time/campus_clock.dart';
import '../domain/classrooms.dart';
import 'classroom_cache.dart';
import 'classroom_week_json.dart';

final classroomsClockProvider = Provider<DateTime Function()>(
  (ref) => DateTime.now,
);
final classroomsProvider = NotifierProvider<Classrooms, ClassroomsState>(
  Classrooms.new,
);

class ClassroomsState {
  const ClassroomsState({
    this.snapshot,
    this.isLoading = false,
    this.refreshFailed = false,
    this.failure,
  });

  final ClassroomWeek? snapshot;
  final bool isLoading;
  final bool refreshFailed;
  final DataFailure? failure;
}

class Classrooms extends Notifier<ClassroomsState> {
  static const _path = '/api/v1/classrooms/week.json';
  static const refreshInterval = Duration(minutes: 5);
  final _writes = CacheWrites();
  ClassroomCacheEntry? _cached;
  DateTime? _lastAttempt;
  Future<void>? _inFlight;
  bool _loadedCache = false;
  int _consecutiveFailures = 0;

  @override
  ClassroomsState build() => const ClassroomsState(isLoading: true);

  Future<void> refresh({bool force = false}) {
    final version = _writes.version;
    if (version == null) return Future.value();
    return _inFlight ??= DiagnosticTrace(DiagnosticOperation.classrooms)
        .run(() => _refresh(force, version))
        .whenComplete(() {
          if (_writes.current(version)) _inFlight = null;
        });
  }

  Future<void> clearCache() {
    final cache = ref.read(classroomCacheProvider);
    final clearing = _writes.clear(cache.removeWeek);
    _cached = null;
    _lastAttempt = null;
    _inFlight = null;
    _loadedCache = false;
    _consecutiveFailures = 0;
    state = const ClassroomsState();
    return clearing;
  }

  Future<void> _refresh(bool force, int version) async {
    bool current() => ref.mounted && _writes.current(version);
    final cache = ref.read(classroomCacheProvider);
    final clock = ref.read(classroomsClockProvider);
    DataFailure? cacheError;
    if (!_loadedCache) {
      _loadedCache = true;
      try {
        final stored = await cache.readWeek();
        if (!current()) return;
        if (stored != null) {
          final snapshot = readClassroomWeek(stored.payload);
          _cached = stored;
          _lastAttempt = stored.checkedAt;
          state = ClassroomsState(snapshot: snapshot);
        }
      } catch (error) {
        cacheError = DataFailure.cacheRead;
        diagnostics.record(
          DiagnosticModule.cache,
          DiagnosticStage.read,
          error: error,
        );
      }
    }
    if (!current()) return;
    final now = clock().toUtc();
    final previous = state.snapshot;
    final previousAttempt = _lastAttempt;
    final newDay =
        previousAttempt != null &&
        campusDateAt(now) != campusDateAt(previousAttempt);
    if (!force && !_shouldRefresh(now, previousAttempt, previous, newDay)) {
      return;
    }
    _lastAttempt = now;
    state = ClassroomsState(snapshot: previous, isLoading: true);

    final cached = _cached;
    final resource = Uri.tryParse(cached?.resource ?? '');
    final validators = resource != null && resource.hasAuthority
        ? PublicDataValidators(
            resource,
            etag: cached?.etag,
            lastModified: cached?.lastModified,
          )
        : null;
    final (response, history, failure) = await _fetch(
      force || newDay || previousAttempt != null,
      previous,
      validators,
      clock,
    );
    if (!current()) return;
    if (response == null) {
      _consecutiveFailures = (_consecutiveFailures + 1).clamp(0, 4);
      state = ClassroomsState(
        snapshot: history ?? previous,
        refreshFailed: true,
        failure: cacheError ?? failure,
      );
      return;
    }
    final (payload, snapshot) = response.body ?? (cached!.payload, previous!);
    final headers = response.headers;
    final updatedValidators = response.validators(previous: validators);
    _consecutiveFailures = 0;
    final checkedAt = clock().toUtc();
    final cacheControl =
        headers['cache-control'] ??
        (response.notModified ? cached?.cacheControl : null);
    final policy = _cachePolicy(cacheControl);
    final entry = ClassroomCacheEntry(
      id: 1,
      payload: payload,
      checkedAt: checkedAt,
      resource: updatedValidators.resource.toString(),
      etag: updatedValidators.etag,
      lastModified: updatedValidators.lastModified,
      cacheControl: cacheControl,
      freshUntil: _serverFreshUntil(headers, policy, checkedAt),
    );
    final noStore = policy.containsKey('no-store');
    _cached = noStore ? null : entry;
    _lastAttempt = checkedAt;
    state = ClassroomsState(snapshot: snapshot);
    try {
      await _writes.write(
        version,
        () => noStore ? cache.removeWeek() : cache.writeWeek(entry),
      );
    } catch (error) {
      diagnostics.record(
        DiagnosticModule.cache,
        DiagnosticStage.write,
        error: error,
      );
    }
  }

  Future<
    (PublicDataResponse<(String, ClassroomWeek)>?, ClassroomWeek?, DataFailure?)
  >
  _fetch(
    bool revalidate,
    ClassroomWeek? previous,
    PublicDataValidators? validators,
    DateTime Function() clock,
  ) async {
    ClassroomWeek? history;
    try {
      final response = await ref
          .read(publicDataClientProvider)
          .getJson(
            _path,
            source: PublicDataSource.data,
            validators: validators,
            canReuseCache: () =>
                previous != null && _hasCurrentSlots(previous, clock().toUtc()),
            revalidate: revalidate,
            decode: (body) {
              final parsed = readClassroomWeek(body);
              final now = clock().toUtc();
              if (parsed.generatedAt.isAfter(
                now.add(const Duration(minutes: 5)),
              )) {
                throw const FormatException('空教室快照不在有效期内');
              }
              if (previous != null &&
                  parsed.generatedAt.isBefore(previous.generatedAt)) {
                throw const FormatException('空教室快照早于当前数据');
              }
              if (!_hasCurrentSlots(parsed, now)) {
                // Prefer a fresh mirror. Keep a historical candidate for display
                // when neither source nor the device has a usable snapshot.
                final today = campusDateAt(now);
                final candidate = history;
                if (parsed.days.containsKey(today) &&
                    _hasDatedRecords(parsed, today) &&
                    (previous == null || !_hasDatedRecords(previous, today)) &&
                    (candidate == null ||
                        parsed.generatedAt.isAfter(candidate.generatedAt))) {
                  history = parsed;
                }
                throw const FormatException('空教室快照不在有效期内');
              }
              return (body, parsed);
            },
          );
      return (response, null, null);
    } on PublicDataException catch (error) {
      final failure = DataFailure.of(error);
      diagnostics.record(
        DiagnosticModule.classrooms,
        DiagnosticStage.sync,
        code: failure.code,
        error: error,
      );
      return (null, history, failure);
    }
  }

  bool _hasCurrentSlots(ClassroomWeek snapshot, DateTime now) {
    final today = campusDateAt(now);
    return snapshot.days.containsKey(today) &&
        snapshot.days.entries.any(
          (day) =>
              !day.key.isBefore(today) &&
              day.value.buildings.values.any(
                (slots) => slots.values.any((slot) => slot.isFreshAt(now)),
              ),
        );
  }

  bool _hasDatedRecords(ClassroomWeek snapshot, DateTime today) =>
      snapshot.days.entries.any(
        (day) =>
            !day.key.isBefore(today) &&
            day.value.buildings.values.any(
              (slots) => slots.values.any((slot) => slot.rooms != null),
            ),
      );

  bool _shouldRefresh(
    DateTime now,
    DateTime? previousAttempt,
    ClassroomWeek? previous,
    bool newDay,
  ) {
    if (previousAttempt == null || newDay || now.isBefore(previousAttempt)) {
      return true;
    }
    final elapsed = now.difference(previousAttempt);
    if (_consecutiveFailures > 0) {
      return elapsed >= Duration(minutes: 1 << (_consecutiveFailures - 1));
    }
    if (elapsed >= refreshInterval) return true;
    // A slot expiring since the last check makes an early revalidation useful.
    final today = campusDateAt(now);
    return previous?.days.entries.any(
          (day) =>
              !day.key.isBefore(today) &&
              day.value.buildings.values.any(
                (slots) => slots.values.any(
                  (slot) =>
                      slot.isFreshAt(previousAttempt) && !slot.isFreshAt(now),
                ),
              ),
        ) ??
        false;
  }
}

Map<String, String> _cachePolicy(String? value) {
  final directives = <String, String>{};
  for (final directive in value?.split(',') ?? const <String>[]) {
    final parts = directive.split('=');
    directives[parts.first.trim().toLowerCase()] = parts
        .skip(1)
        .join('=')
        .trim()
        .replaceAll('"', '');
  }
  return directives;
}

DateTime? _serverFreshUntil(
  Map<String, String> headers,
  Map<String, String> policy,
  DateTime now,
) {
  final seconds = int.tryParse(policy['max-age'] ?? '');
  if (seconds == null || seconds <= 0 || policy.containsKey('no-cache')) {
    return null;
  }
  var age = int.tryParse(headers['age'] ?? '') ?? 0;
  final date = headers['date'];
  if (date != null) {
    try {
      final apparentAge = now.difference(HttpDate.parse(date)).inSeconds;
      if (apparentAge > age) age = apparentAge;
    } on HttpException {
      // An invalid HTTP Date does not override the reported Age.
    }
  }
  if (age >= seconds) return null;
  const maxDeltaSeconds = 0x7fffffff;
  return now.add(
    Duration(
      seconds:
          seconds.clamp(0, maxDeltaSeconds) - age.clamp(0, maxDeltaSeconds),
    ),
  );
}
