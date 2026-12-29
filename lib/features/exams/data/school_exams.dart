import 'dart:convert';

import 'package:drift/drift.dart' show StringExpressionOperators;
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/auth/school_auth.dart';
import '../../../core/database/app_database.dart';
import '../../../core/database/school_data.dart';
import '../../../core/network/data_failure.dart';
import '../../../core/time/campus_clock.dart';
import '../../timetable/domain/timetable.dart';
import '../../timetable/presentation/timetable_date.dart';
import '../domain/exam.dart';

final schoolExamSourceProvider = Provider.autoDispose<SchoolExamSource?>((ref) {
  final source = ref.watch(schoolDataSourceProvider);
  return source is SchoolExamSource ? source as SchoolExamSource : null;
});

typedef ExamSnapshot = ({Semester term, List<Exam> exams, DateTime syncedAt});

/// One complete result per semester in the signed-in account's database.
/// No HTTP response or seat-map link is persisted.
class SchoolExamStore {
  SchoolExamStore(this.db);
  final AppDatabase db;
  static const _prefix = 'exams:';
  static const _timetableCheck = 'timetableExamCheck';
  final _pending = <String, Future<void>>{};

  Stream<List<ExamSnapshot>> watch() =>
      (db.select(db.schoolCacheRows)..where((row) => row.id.like('$_prefix%')))
          .watch()
          .map((rows) => rows.map(_decode).toList());

  ExamSnapshot _decode(SchoolCacheRow row) {
    final data = jsonDecode(row.payload) as Map<String, dynamic>;
    final term = Semester.fromJson(data['term'] as Map<String, dynamic>);
    final exams = (data['exams'] as List)
        .map((item) => Exam.fromJson(item as Map<String, dynamic>))
        .toList();
    if (row.id != _prefix + term.id ||
        exams.any((e) => e.school?.semesterId != term.id)) {
      throw DataFailure.cacheRead;
    }
    return (term: term, exams: exams, syncedAt: row.syncedAt.toUtc());
  }

  Future<void> refresh(SchoolExamSource source, Semester term) =>
      _pending.putIfAbsent(
        term.id,
        () => _refresh(source, term).whenComplete(() {
          _pending.remove(term.id);
        }),
      );

  /// Reserve the day's background attempt before starting any network I/O.
  /// Keep it separate from successful snapshots so failure never changes their
  /// contents or freshness, and the exams page can still refresh immediately.
  Future<void> refreshFromTimetable(
    SchoolExamSource source,
    Semester term,
    DateTime today,
  ) async {
    final due = await db.transaction(() async {
      final rows =
          await (db.select(db.schoolCacheRows)..where(
                (row) => row.id.isIn([_timetableCheck, _prefix + term.id]),
              ))
              .get();
      if (rows.any((row) => campusDateAt(row.syncedAt) == today)) return false;
      await db
          .into(db.schoolCacheRows)
          .insertOnConflictUpdate(
            SchoolCacheRow(
              id: _timetableCheck,
              payload: term.id,
              syncedAt: campusInstant(today, 0),
            ),
          );
      return true;
    });
    if (due) await refresh(source, term);
  }

  Future<void> _refresh(SchoolExamSource source, Semester term) async {
    final exams = await source.fetchExams(term.id);
    if (exams.any(
      (exam) =>
          exam.school?.semesterId != term.id ||
          !isSchoolRecord(exam.id) ||
          examTimeValidation(exam.at, exam.endsAt) != null,
    )) {
      throw DataFailure.parse;
    }
    try {
      await db
          .into(db.schoolCacheRows)
          .insertOnConflictUpdate(
            SchoolCacheRow(
              id: _prefix + term.id,
              syncedAt: DateTime.now().toUtc(),
              payload: jsonEncode({'term': term, 'exams': exams}),
            ),
          );
    } catch (_) {
      throw DataFailure.cacheWrite;
    }
  }
}

final schoolExamStoreProvider = Provider.autoDispose(
  (ref) => SchoolExamStore(ref.watch(databaseProvider)),
);

final schoolExamStreamProvider = StreamProvider.autoDispose
    .family<List<ExamSnapshot>, String>((ref, subject) {
      if (ref.watch(
            schoolSessionProvider.select((s) => s.asData?.value?.subject),
          ) !=
          subject) {
        return const Stream.empty();
      }
      return ref.watch(schoolExamStoreProvider).watch();
    }, retry: (_, _) => null);

final schoolExamSnapshotsProvider =
    Provider.autoDispose<AsyncValue<List<ExamSnapshot>>>((ref) {
      final subject = ref.watch(
        schoolSessionProvider.select((s) => s.asData?.value?.subject),
      );
      if (subject == null || ref.watch(schoolExamSourceProvider) == null) {
        return const AsyncData([]);
      }
      return ref.watch(schoolExamStreamProvider(subject));
    });

final _schoolTermId = RegExp(r'^school:\d{1,12}$');

/// Only the visible timetable subscribes. Use its school calendar independently
/// of the semester the user is browsing on either page.
final timetableExamRefreshProvider = FutureProvider.autoDispose
    .family<void, DateTime>((ref, today) async {
      final source = ref.watch(schoolExamSourceProvider);
      if (source == null) return;
      final id = ref.watch(
        schoolTimetableCacheProvider.select(
          (cache) => cache.value?.data.semesters
              .where(
                (term) =>
                    _schoolTermId.hasMatch(term.id) &&
                    term.weekFor(today) != null,
              )
              .firstOrNull
              ?.id,
        ),
      );
      if (id == null) return;
      final term = ref
          .read(schoolTimetableCacheProvider)
          .requireValue!
          .data
          .semesters
          .firstWhere((term) => term.id == id);
      final store = ref.watch(schoolExamStoreProvider);
      await store.refreshFromTimetable(source, term, today);
    }, retry: (_, _) => null);

final examCalendarProvider = FutureProvider.autoDispose<List<Semester>>((
  ref,
) async {
  final source = ref.watch(schoolExamSourceProvider);
  if (source == null) return [];
  final cached = ref.watch(schoolTimetableCacheProvider);
  if (cached.isLoading && !cached.hasValue) return [];
  final terms = cached.value?.data.semesters
      .where((term) => _schoolTermId.hasMatch(term.id))
      .toList();
  if (terms != null && terms.isNotEmpty) return terms;
  return source.fetchExamSemesters();
}, retry: (_, _) => null);

final examSemestersProvider = Provider.autoDispose<List<Semester>>((ref) {
  final snapshots = ref.watch(schoolExamSnapshotsProvider).value;
  final calendar = ref.watch(examCalendarProvider).value;
  final terms = <String, Semester>{
    for (final snapshot in snapshots ?? const <ExamSnapshot>[])
      snapshot.term.id: snapshot.term,
    for (final term in calendar ?? const <Semester>[]) term.id: term,
  };
  return terms.values.toList()..sort((a, b) => b.start.compareTo(a.start));
});

final examSemesterChoiceProvider =
    NotifierProvider.autoDispose<ExamSemesterChoice, String?>(
      ExamSemesterChoice.new,
    );

/// Null follows the campus calendar. An empty ID is an explicit choice of all
/// semesters, just as in the semester menu. Real IDs always start with school:.
class ExamSemesterChoice extends Notifier<String?> {
  @override
  String? build() {
    ref.watch(schoolSessionProvider.select((s) => s.asData?.value?.subject));
    return null;
  }

  void select(String id) => state = id;
  void selectAll() => state = '';
}

final examSemesterProvider = Provider.autoDispose<Semester?>((ref) {
  final choice = ref.watch(examSemesterChoiceProvider);
  if (choice == '') return null;
  final terms = ref.watch(examSemestersProvider);
  if (choice != null) {
    return terms.where((term) => term.id == choice).firstOrNull;
  }
  final today = ref.watch(timetableDateProvider);
  return terms.where((term) => term.weekFor(today) != null).firstOrNull;
});

/// A successful write rebuilds the catalog. Only changing the semester ID
/// should trigger another query. The refresh button bypasses the freshness check.
final examRefreshProvider = FutureProvider.autoDispose<void>((ref) async {
  final id = ref.watch(examSemesterProvider.select((term) => term?.id));
  final source = ref.watch(schoolExamSourceProvider);
  if (id == null || source == null) return;
  final loading = ref.watch(
    schoolExamSnapshotsProvider.select(
      (cache) => cache.isLoading && !cache.hasValue,
    ),
  );
  if (loading) return;
  if (!ref.isRefresh) {
    final lastSync = ref
        .read(schoolExamSnapshotsProvider)
        .value
        ?.where((snapshot) => snapshot.term.id == id)
        .firstOrNull
        ?.syncedAt;
    if (lastSync != null) {
      final age = DateTime.now().difference(lastSync);
      if (!age.isNegative && age < const Duration(minutes: 5)) return;
    }
  }
  final term = ref.read(examSemesterProvider)!;
  await ref.watch(schoolExamStoreProvider).refresh(source, term);
}, retry: (_, _) => null);
