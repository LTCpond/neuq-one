import 'dart:async';
import 'dart:convert';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:uuid/uuid.dart';

import '../../features/grades/domain/grades.dart';
import '../../features/grades/domain/plan_completion.dart';
import '../../features/timetable/domain/timetable.dart';
import '../../features/timetable/domain/course_colors.dart';
import '../auth/neuq_login_protocol.dart';
import '../auth/school_auth.dart';
import '../diagnostics/diagnostics.dart';
import '../network/data_failure.dart';
import '../time/campus_clock.dart';
import '../time/neuq_periods.dart';
import 'app_database.dart';
import 'neuq_school_data_source.dart';
import 'school_data_source.dart';

export 'school_data_source.dart';

enum SchoolDataSet { timetable, grades, planCompletion }

final schoolDataSourceProvider = Provider<SchoolDataSource?>((ref) {
  final supported = ref.watch(schoolAuthRepositoryProvider).available;
  final subject = ref.watch(
    schoolSessionProvider.select((value) => value.asData?.value?.subject),
  );
  if (!supported || subject == null || !isStoredSchoolSubject(subject)) {
    return null;
  }
  return NeuqSchoolDataSource(ref.watch(neuqClientProvider), subject);
});

bool isSchoolRecord(String id) => id.startsWith('school:');

class SchoolCache<T> {
  const SchoolCache(
    this.data,
    this.syncedAt, {
    this.revision,
    this.fetchedSemesters = const {},
  });
  final T data;
  final DateTime syncedAt;
  final String? revision;

  /// School terms whose courses were read into this snapshot. Terms missing
  /// from the set still have their catalog entry and can be read on demand.
  final Set<String> fetchedSemesters;
}

final schoolTimetableCacheStreamProvider = StreamProvider.autoDispose
    .family<SchoolCache<Timetable>?, String>((ref, subject) {
      if (ref.watch(
            schoolSessionProvider.select(
              (state) => state.asData?.value?.subject,
            ),
          ) !=
          subject) {
        return const Stream.empty();
      }
      return ref.watch(schoolDataRepositoryProvider).watchTimetable();
    });

final schoolTimetableCacheProvider =
    Provider.autoDispose<AsyncValue<SchoolCache<Timetable>?>>((ref) {
      final subject = ref.watch(
        schoolSessionProvider.select((state) => state.asData?.value?.subject),
      );
      if (subject == null || !isStoredSchoolSubject(subject)) {
        return const AsyncData(null);
      }
      return ref.watch(schoolTimetableCacheStreamProvider(subject));
    });

final schoolGradesCacheProvider =
    StreamProvider.autoDispose<SchoolCache<SchoolGradeBook>?>((ref) {
      if (ref.watch(schoolDataSourceProvider) == null) {
        return Stream.value(null);
      }
      return ref.watch(schoolDataRepositoryProvider).watchGrades();
    });

final schoolPlanCompletionCacheProvider =
    StreamProvider.autoDispose<SchoolCache<PlanCompletion>?>((ref) {
      if (ref.watch(schoolDataSourceProvider) == null) {
        return Stream.value(null);
      }
      return ref.watch(schoolDataRepositoryProvider).watchPlanCompletion();
    });

final schoolRefreshProvider = FutureProvider.autoDispose
    .family<void, SchoolDataSet>((ref, section) async {
      final source = ref.watch(schoolDataSourceProvider);
      if (source == null) return;
      final repository = ref.watch(schoolDataRepositoryProvider);
      await repository.refresh(section, source);
    }, retry: (_, _) => null);

typedef SchoolTimetableTermRequest = ({String semesterId, int generation});

/// Reads one school term on demand. The catalog is refreshed together with the
/// active term, so history stays available offline once a term was read.
/// [SchoolTimetableTermRequest.generation] starts a new read for a cached term.
final schoolTimetableTermRefreshProvider = FutureProvider.autoDispose
    .family<void, SchoolTimetableTermRequest>((ref, request) async {
      final source = ref.watch(schoolDataSourceProvider);
      if (source == null) return;
      await ref
          .watch(schoolDataRepositoryProvider)
          .refreshTimetableTerm(source, request.semesterId);
    }, retry: (_, _) => null);

final refreshSchoolDataProvider = Provider<void Function()>(
  (ref) => () {
    for (final section in SchoolDataSet.values) {
      ref.invalidate(schoolRefreshProvider(section));
    }
  },
);

final schoolDataRepositoryProvider = Provider.autoDispose(
  (ref) => SchoolDataRepository(
    ref.watch(databaseProvider),
    ref.watch(schoolTracesProvider),
  ),
);

final schoolTracesProvider = Provider.autoDispose((ref) {
  ref.watch(
    schoolSessionProvider.select((state) => state.asData?.value?.subject),
  );
  return SchoolTraces();
});

class SchoolTraces {
  final _latest = <(SchoolDataSet, String?), DiagnosticTrace>{};
  final _shown = <(SchoolDataSet, String?), Object>{};
  DiagnosticTrace begin(SchoolDataSet section, String? term) {
    final trace = DiagnosticTrace(
      DiagnosticOperation.values.byName(section.name),
    );
    _latest[(section, term)] = trace;
    return trace;
  }

  void render(
    SchoolDataSet section,
    AsyncValue<void> refresh, {
    String? requestTerm,
    String? selected,
    bool cacheError = false,
    bool loading = false,
    required int count,
    DateTime? termStart,
  }) {
    final key = (section, requestTerm);
    final trace = _latest[key] ??= DiagnosticTrace(
      DiagnosticOperation.values.byName(section.name),
    );
    final code = cacheError
        ? DiagnosticCode.cacheRead
        : refresh.isLoading || loading
        ? DiagnosticCode.loading
        : refresh.hasError
        ? DataFailure.of(refresh.error).code
        : count == 0
        ? DiagnosticCode.empty
        : DiagnosticCode.completed;
    final state = (trace, code, count, selected);
    if (_shown[key] == state) return;
    _shown[key] = state;
    diagnostics.record(
      DiagnosticModule.values.byName(section.name),
      DiagnosticStage.render,
      trace: trace,
      code: code,
      level: cacheError || refresh.hasError
          ? DiagnosticSeverity.warn
          : DiagnosticSeverity.info,
      metrics: {
        DiagnosticMetric.after: count,
        if (termStart != null) ...{
          DiagnosticMetric.year: termStart.year,
          DiagnosticMetric.season: termStart.month,
        },
      },
    );
  }
}

typedef _TimetableSnapshot = ({
  Timetable timetable,
  Set<String> fetchedSemesters,
  Map<String, Map<String, int>> colors,
  Map<String, Set<String>> manualColors,
});

class SchoolDataRepository {
  SchoolDataRepository(this._db, [SchoolTraces? traces])
    : _traces = traces ?? SchoolTraces();
  final SchoolTraces _traces;
  final _committed = <SchoolDataSet, DiagnosticTrace>{};
  final _counts = <SchoolDataSet, int>{};
  final AppDatabase _db;
  final _inFlight = <SchoolDataSet, Future<void>>{};
  Future<void> _timetableQueue = Future.value();

  Future<void> refresh(SchoolDataSet section, SchoolDataSource source) =>
      _inFlight.putIfAbsent(
        section,
        () =>
            _guard(
              () => switch (section) {
                SchoolDataSet.timetable => _enqueueTimetable(
                  () async => _saveTimetable(await source.fetchTimetable()),
                ),
                _ => _refresh(section, source),
              },
              section,
            ).whenComplete(() {
              _inFlight.remove(section);
            }),
      );

  /// Reads one school term without dropping the terms already cached. History
  /// reads share the timetable queue so a concurrent refresh cannot lose them.
  Future<void> refreshTimetableTerm(
    SchoolDataSource source,
    String semesterId,
  ) => _guard(
    () => _enqueueTimetable(
      () async =>
          _saveTimetable(await source.fetchTimetable(semesterId: semesterId)),
    ),
    SchoolDataSet.timetable,
    semesterId,
  );

  Future<void> _guard(
    Future<void> Function() action, [
    SchoolDataSet section = SchoolDataSet.timetable,
    String? term,
  ]) {
    final trace = _traces.begin(section, term);
    final module = DiagnosticModule.values.byName(section.name);
    return trace.run(() async {
      final timer = Stopwatch()..start();
      diagnostics.record(
        module,
        DiagnosticStage.sync,
        level: DiagnosticSeverity.info,
        code: DiagnosticCode.started,
      );
      try {
        await action();
        diagnostics.record(
          module,
          DiagnosticStage.sync,
          level: DiagnosticSeverity.info,
          elapsedMs: timer.elapsedMilliseconds,
        );
      } catch (error, stack) {
        final failure = DataFailure.of(error);
        diagnostics.record(
          module,
          DiagnosticStage.sync,
          level: DiagnosticSeverity.error,
          code: failure.code,
          error: error,
          stack: stack,
          elapsedMs: timer.elapsedMilliseconds,
        );
        diagnostics.record(
          module,
          DiagnosticStage.write,
          code: DiagnosticCode.retained,
        );
        rethrow;
      }
    });
  }

  Future<void> _enqueueTimetable(Future<void> Function() action) {
    final previous = _timetableQueue;
    final result = previous.then((_) => action());
    _timetableQueue = result.then<void>(
      (_) {},
      onError: (Object _, StackTrace _) {},
    );
    return result;
  }

  Future<void> _refresh(SchoolDataSet section, SchoolDataSource source) async {
    final Map<String, Object?> data;
    switch (section) {
      case SchoolDataSet.timetable:
        throw StateError('课表快照按学期单独写入');
      case SchoolDataSet.grades:
        final result = await source.fetchGrades();
        final terms = _terms(result.semesters);
        final graded = {for (final grade in result.grades) grade.semesterId};
        if (result.semesterGpa.entries.any(
              (entry) =>
                  !terms.containsKey(entry.key) || !_validGpa(entry.value),
            ) ||
            (result.cumulativeGpa != null &&
                !_validGpa(result.cumulativeGpa!))) {
          throw const FormatException('教务系统返回了无效的绩点');
        }
        _checkIds(result.grades.map((grade) => grade.id));
        for (final grade in result.grades) {
          if (!terms.containsKey(grade.semesterId) ||
              grade.name.trim().isEmpty ||
              grade.demo ||
              !grade.validScore ||
              !grade.credit.isFinite ||
              grade.credit < 0 ||
              grade.credit > 50) {
            throw const FormatException('教务成绩包含无效的考核记录');
          }
        }
        data = {
          'semesters': result.semesters.map((term) => term.toJson()).toList(),
          'grades': result.grades.map((grade) => grade.toJson()).toList(),
          'semesterGpa': {
            for (final e in result.semesterGpa.entries)
              if (graded.contains(e.key)) e.key: e.value,
          },
          'cumulativeGpa': result.grades.isEmpty ? null : result.cumulativeGpa,
        };
      case SchoolDataSet.planCompletion:
        data = (await source.fetchPlanCompletion()).toJson();
    }
    diagnostics.record(
      DiagnosticModule.academics,
      DiagnosticStage.validate,
      level: DiagnosticSeverity.info,
      metrics: {DiagnosticMetric.accepted: _count(data)},
    );
    await _save(section, data);
  }

  /// Merges a single verified term read into the cached snapshot. The school's
  /// catalog and the terms that were already read stay available, while the
  /// courses of [read]'s term are replaced by the fresh response.
  Future<void> _saveTimetable(SchoolTermTimetable read) async {
    final catalog = _terms(read.semesters);
    final term = catalog[read.semester.id];
    if (term == null) throw const FormatException('教务课表缺少所属学期');
    _checkIds(read.courses.map((course) => course.id));
    for (final course in read.courses) {
      _checkCourse(course, term);
    }
    await _db.transaction(() async {
      final previous =
          await (_db.select(_db.schoolCacheRows)
                ..where((row) => row.id.equals(SchoolDataSet.timetable.name)))
              .getSingleOrNull();
      final snapshot = previous == null
          ? null
          : _readTimetableSnapshot(previous.payload);
      if (read.blankResponse &&
          snapshot?.timetable.courses.any(
                (course) => course.semesterId == term.id,
              ) ==
              true) {
        throw DataFailure.unavailable;
      }
      final terms = <String, Semester>{
        for (final stored
            in snapshot?.timetable.semesters ?? const <Semester>[])
          stored.id: stored,
        ...catalog,
      };
      final courses = <Course>[
        for (final stored in snapshot?.timetable.courses ?? const <Course>[])
          if (stored.semesterId != term.id) stored,
        ...read.courses,
      ]..sort(_compareCourses);
      final merged = Timetable(
        terms.values.toList()..sort((a, b) {
          final byStart = b.start.compareTo(a.start);
          return byStart == 0 ? a.name.compareTo(b.name) : byStart;
        }),
        courses,
      );
      final fetched = {...?snapshot?.fetchedSemesters, term.id};
      diagnostics.record(
        DiagnosticModule.timetable,
        DiagnosticStage.merge,
        level: DiagnosticSeverity.info,
        metrics: {
          DiagnosticMetric.year: term.start.year,
          DiagnosticMetric.season: term.start.month,
          DiagnosticMetric.accepted: read.courses.length,
          DiagnosticMetric.terms: terms.length,
          DiagnosticMetric.duplicates:
              catalog.length +
              (snapshot?.timetable.semesters.length ?? 0) -
              terms.length,
        },
      );
      await _save(SchoolDataSet.timetable, {
        'semesters': merged.semesters.map((item) => item.toJson()).toList(),
        'courses': merged.courses.map((item) => item.toJson()).toList(),
        'fetched': fetched.toList()..sort(),
        'colors': assignCourseColors(merged, snapshot?.colors ?? const {}),
        'manual': _encodeManualColors(snapshot?.manualColors ?? const {}),
        'revision': const Uuid().v4(),
      }, before: snapshot?.timetable.courses.length ?? 0);
    });
  }

  /// Persists one subject color separately from the school response. Passing
  /// null removes the override so automatic assignment is used again. The
  /// cached sync timestamp and revision are intentionally kept: changing a
  /// color is a local preference, not a new school read.
  Future<void> setTimetableCourseColor({
    required String semesterId,
    required String subjectKey,
    required CourseColor? color,
    Iterable<String> courseIds = const [],
  }) => _guard(
    () => _db.transaction(() async {
      final row =
          await (_db.select(_db.schoolCacheRows)
                ..where((row) => row.id.equals(SchoolDataSet.timetable.name)))
              .getSingleOrNull();
      if (row == null) throw const FormatException('课表尚未缓存');
      final data = jsonDecode(row.payload) as Map<String, dynamic>;
      final timetable = _readTimetable(data);
      final term = timetable.semesters
          .where((term) => term.id == semesterId)
          .firstOrNull;
      if (term == null) throw const FormatException('找不到课程所属学期');
      final group = timetable.courses
          .where(
            (course) =>
                course.semesterId == semesterId &&
                courseColorKey(course) == subjectKey,
          )
          .toList();
      if (group.isEmpty) {
        throw const FormatException('找不到需要修改颜色的教务课程');
      }
      final ids = {...courseIds, for (final course in group) course.id};
      final colors = assignCourseColors(
        timetable,
        _readColors(data) ?? const {},
      );
      final manual = _readManualColors(data);
      final termColors = colors.putIfAbsent(semesterId, () => {});
      final termManual = manual.putIfAbsent(semesterId, () => <String>{});
      if (color == null) {
        termColors.remove(subjectKey);
        termManual.remove(subjectKey);
        for (final id in ids) {
          termColors.remove(stableCourseColorKey(id));
          termManual.remove(stableCourseColorKey(id));
        }
      } else {
        final encoded = encodeCourseColor(color);
        termColors[subjectKey] = encoded;
        termManual.add(subjectKey);
        for (final id in ids) {
          final stable = stableCourseColorKey(id);
          termColors[stable] = encoded;
          termManual.add(stable);
        }
      }
      data['colors'] = colors;
      data['manual'] = _encodeManualColors(manual);
      await (_db.update(
        _db.schoolCacheRows,
      )..where((row) => row.id.equals(SchoolDataSet.timetable.name))).write(
        SchoolCacheRow(
          id: SchoolDataSet.timetable.name,
          payload: jsonEncode(data),
          syncedAt: row.syncedAt,
        ),
      );
    }),
  );

  /// Whether the user explicitly chose the color of a school subject. Courses
  /// using the automatic assignment are not present in this set, so the color
  /// picker can offer "restore automatic" without pinning an auto result.
  Future<bool> timetableCourseColorIsManual({
    required String semesterId,
    required String subjectKey,
    Iterable<String> courseIds = const [],
  }) async {
    final row =
        await (_db.select(_db.schoolCacheRows)
              ..where((row) => row.id.equals(SchoolDataSet.timetable.name)))
            .getSingleOrNull();
    if (row == null) return false;
    try {
      final data = jsonDecode(row.payload) as Map<String, dynamic>;
      final timetable = _readTimetable(data);
      final group = timetable.courses
          .where(
            (course) =>
                course.semesterId == semesterId &&
                courseColorKey(course) == subjectKey,
          )
          .map((course) => course.id);
      final keys = {
        subjectKey,
        for (final id in {...courseIds, ...group}) stableCourseColorKey(id),
      };
      final manual = _readManualColors(data)[semesterId] ?? const <String>{};
      return keys.any(manual.contains);
    } catch (error, stack) {
      diagnostics.record(
        DiagnosticModule.timetable,
        DiagnosticStage.read,
        error: error,
        stack: stack,
        code: DiagnosticCode.cacheRead,
      );
      Error.throwWithStackTrace(DataFailure.cacheRead, stack);
    }
  }

  int _count(Map<String, Object?> data) {
    final rows = data['courses'] ?? data['grades'];
    if (rows is List) return rows.length;
    return (data['extraCourses'] as List).length +
        (data['groups'] as List).fold<int>(
          0,
          (count, g) => count + ((g as Map)['courses'] as List).length,
        );
  }

  Future<void> _save(
    SchoolDataSet section,
    Map<String, Object?> data, {
    int? before,
  }) async {
    before ??= _counts[section];
    if (before == null) {
      try {
        final old = await (_db.select(
          _db.schoolCacheRows,
        )..where((row) => row.id.equals(section.name))).getSingleOrNull();
        before = old == null
            ? 0
            : _count(jsonDecode(old.payload) as Map<String, dynamic>);
      } catch (error, stack) {
        diagnostics.record(
          DiagnosticModule.cache,
          DiagnosticStage.read,
          error: error,
          stack: stack,
          code: DiagnosticCode.cacheRead,
        );
      }
    }
    final after = _count(data);
    final trace = DiagnosticTrace.current;
    final previous = _committed[section];
    if (trace != null) _committed[section] = trace;
    try {
      await _db
          .into(_db.schoolCacheRows)
          .insertOnConflictUpdate(
            SchoolCacheRow(
              id: section.name,
              payload: jsonEncode(data),
              syncedAt: DateTime.now().toUtc(),
            ),
          );
      _counts[section] = after;
      diagnostics.record(
        DiagnosticModule.cache,
        DiagnosticStage.write,
        level: DiagnosticSeverity.info,
        metrics: {
          DiagnosticMetric.before: ?before,
          DiagnosticMetric.after: after,
        },
      );
    } catch (error, stack) {
      if (previous != null) {
        _committed[section] = previous;
      } else {
        _committed.remove(section);
      }
      diagnostics.record(
        DiagnosticModule.cache,
        DiagnosticStage.write,
        code: DiagnosticCode.cacheWrite,
        error: error,
        stack: stack,
      );
      Error.throwWithStackTrace(DataFailure.cacheWrite, stack);
    }
  }

  Stream<SchoolCache<T>?> _watch<T>(
    SchoolDataSet section,
    SchoolCache<T>? Function(SchoolCacheRow?) decode,
  ) {
    return _row(section)
        .map((row) {
          final value = decode(row);
          _counts[section] = switch (value?.data) {
            Timetable(:final courses) => courses.length,
            SchoolGradeBook(:final grades) => grades.length,
            PlanCompletion(:final groups, :final extraCourses) =>
              groups.fold<int>(
                extraCourses.length,
                (n, g) => n + g.courses.length,
              ),
            _ => 0,
          };
          diagnostics.record(
            DiagnosticModule.cache,
            DiagnosticStage.read,
            level: DiagnosticSeverity.info,
            trace: _committed[section] ?? _traces._latest[(section, null)],
            code: value == null
                ? DiagnosticCode.cacheMiss
                : DiagnosticCode.cacheHit,
          );
          return value;
        })
        .handleError((Object error, StackTrace stack) {
          diagnostics.record(
            DiagnosticModule.cache,
            DiagnosticStage.read,
            code: DiagnosticCode.cacheRead,
            error: error,
            stack: stack,
            trace: _traces._latest[(section, null)],
          );
          Error.throwWithStackTrace(DataFailure.cacheRead, stack);
        });
  }

  Stream<SchoolCache<Timetable>?> watchTimetable() {
    Timetable? previous;
    Set<String>? previousFetched;
    String? previousKey;
    return _watch(SchoolDataSet.timetable, (row) {
      if (row == null) {
        previous = null;
        previousFetched = null;
        previousKey = null;
        return null;
      }
      final data = jsonDecode(row.payload) as Map<String, dynamic>;
      final timetable = _readTimetable(data);
      final fetched = _readFetched(data, timetable.semesters);
      final colored = withCourseColors(
        timetable,
        assignCourseColors(timetable, _readColors(data) ?? const {}),
      );
      final key = jsonEncode([
        colored.semesters.map((term) => term.toJson()).toList(),
        colored.courses.map((course) => course.toJson()).toList(),
        fetched.toList()..sort(),
      ]);
      if (previousKey != key) {
        previousKey = key;
        previousFetched = fetched;
        previous = colored;
      }
      return SchoolCache(
        previous!,
        row.syncedAt.toUtc(),
        revision: data['revision'] as String?,
        fetchedSemesters: previousFetched!,
      );
    });
  }

  static Timetable _readTimetable(Map<String, dynamic> data) => Timetable(
    _list(data, 'semesters', Semester.fromJson),
    _list(data, 'courses', Course.fromJson)..sort(_compareCourses),
  );

  static int _compareCourses(Course a, Course b) {
    final byWeekday = a.weekday.compareTo(b.weekday);
    if (byWeekday != 0) return byWeekday;
    final byTime = a.startMinute.compareTo(b.startMinute);
    return byTime == 0 ? a.id.compareTo(b.id) : byTime;
  }

  static Map<String, Map<String, int>>? _readColors(Map<String, dynamic> data) {
    final colors = data['colors'];
    if (colors is! Map<String, dynamic>) return null;
    return {
      for (final term in colors.entries)
        if (term.value is Map<String, dynamic>)
          term.key: {
            for (final color in (term.value as Map<String, dynamic>).entries)
              if (color.value is int) color.key: color.value as int,
          },
    };
  }

  static Map<String, Set<String>> _readManualColors(Map<String, dynamic> data) {
    final manual = data['manual'];
    if (manual is! Map<String, dynamic>) return {};
    return {
      for (final term in manual.entries)
        if (term.value is List)
          term.key: {
            for (final key in term.value as List)
              if (key is String && key.isNotEmpty) key,
          },
    };
  }

  static Map<String, List<String>> _encodeManualColors(
    Map<String, Set<String>> manual,
  ) => {
    for (final term in manual.entries)
      if (term.value.isNotEmpty) term.key: term.value.toList()..sort(),
  };

  /// Snapshots written before per-term history only stored the one term they
  /// read, so every listed term counts as fetched when the marker is absent.
  static Set<String> _readFetched(
    Map<String, dynamic> data,
    List<Semester> semesters,
  ) {
    final fetched = data['fetched'];
    if (fetched is! List) return {for (final term in semesters) term.id};
    return {...fetched.whereType<String>()};
  }

  static _TimetableSnapshot? _readTimetableSnapshot(String payload) {
    try {
      final data = jsonDecode(payload) as Map<String, dynamic>;
      final timetable = _readTimetable(data);
      return (
        timetable: timetable,
        fetchedSemesters: _readFetched(data, timetable.semesters),
        colors: _readColors(data) ?? assignCourseColors(timetable),
        manualColors: _readManualColors(data),
      );
    } catch (error, stack) {
      diagnostics.record(
        DiagnosticModule.cache,
        DiagnosticStage.read,
        error: error,
        stack: stack,
        code: DiagnosticCode.cacheRead,
      );
      // A valid refresh replaces an unreadable cache.
      return null;
    }
  }

  static void _checkCourse(Course course, Semester term) {
    if (course.semesterId != term.id ||
        course.name.trim().isEmpty ||
        course.weekday < 1 ||
        course.weekday > 7 ||
        course.colorIndex < 0 ||
        course.colorIndex >= courseColorCount ||
        periodAtStart(course.startMinute) == null ||
        periodAtEnd(course.endMinute) == null ||
        course.startMinute >= course.endMinute ||
        course.weeks.isEmpty ||
        course.weeks.toSet().length != course.weeks.length ||
        course.weeks.any((week) => week < 1 || week > term.weeks) ||
        !course.weeks.any((week) => term.includes(week, course.weekday))) {
      throw const FormatException('教务课表包含无效的课程安排');
    }
  }

  Stream<SchoolCache<SchoolGradeBook>?> watchGrades() =>
      _watch(SchoolDataSet.grades, (row) {
        if (row == null) return null;
        final data = jsonDecode(row.payload) as Map<String, dynamic>;
        return SchoolCache(
          SchoolGradeBook(
            _list(data, 'semesters', Semester.fromJson),
            _list(data, 'grades', Grade.fromJson),
            semesterGpa:
                (data['semesterGpa'] as Map<String, dynamic>?)?.map(
                  (key, value) => MapEntry(key, (value as num).toDouble()),
                ) ??
                const {},
            cumulativeGpa: (data['cumulativeGpa'] as num?)?.toDouble(),
          ),
          row.syncedAt.toUtc(),
        );
      });

  Stream<SchoolCache<PlanCompletion>?> watchPlanCompletion() =>
      _watch(SchoolDataSet.planCompletion, (row) {
        if (row == null) return null;
        return SchoolCache(
          PlanCompletion.fromJson(
            jsonDecode(row.payload) as Map<String, dynamic>,
          ),
          row.syncedAt.toUtc(),
        );
      });

  static bool _validGpa(double value) =>
      value.isFinite && value >= 0 && value <= 5;

  Stream<SchoolCacheRow?> _row(SchoolDataSet section) => (_db.select(
    _db.schoolCacheRows,
  )..where((row) => row.id.equals(section.name))).watchSingleOrNull();

  static List<T> _list<T>(
    Map<String, dynamic> data,
    String key,
    T Function(Map<String, dynamic>) fromJson,
  ) => (data[key] as List)
      .map((item) => fromJson(item as Map<String, dynamic>))
      .toList();

  static Map<String, Semester> _terms(List<Semester> semesters) {
    _checkIds(semesters.map((term) => term.id));
    if (semesters.any(
      (term) =>
          term.name.trim().isEmpty ||
          term.weeks < 1 ||
          term.weeks > 30 ||
          term.start != calendarDate(term.start) ||
          term.start.year < 2000 ||
          term.start.year > 2100,
    )) {
      throw const FormatException('教务系统返回了无效学期');
    }
    return {for (final term in semesters) term.id: term};
  }

  // A source must emit stable school-prefixed IDs for terms and records. Grade
  // IDs represent attempts, so retakes are retained as separate records.
  static void _checkIds(Iterable<String> ids) {
    if (ids.any((id) => !isSchoolRecord(id) || id.length == 'school:'.length) ||
        ids.toSet().length != ids.length) {
      throw const FormatException('教务系统返回了重复或无效的记录编号');
    }
  }
}
