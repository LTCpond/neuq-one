import 'dart:io';

import 'package:drift/native.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:neuq_one/core/auth/school_auth.dart';
import 'package:neuq_one/core/database/app_database.dart';
import 'package:neuq_one/core/diagnostics/diagnostics.dart';
import 'package:neuq_one/core/time/campus_clock.dart';
import 'package:neuq_one/features/exams/data/local_exams.dart';
import 'package:neuq_one/features/exams/data/neuq_exams.dart';
import 'package:neuq_one/features/exams/data/school_exams.dart';
import 'package:neuq_one/features/exams/domain/exam.dart';
import 'package:neuq_one/features/timetable/domain/timetable.dart';
import 'package:neuq_one/features/timetable/presentation/timetable_date.dart';

import 'fixtures/school_exams.dart';

final term = Semester(
  id: 'school:42',
  name: '测试学期',
  start: DateTime.utc(2026, 9),
  weeks: 20,
);
final other = Semester(
  id: 'school:43',
  name: '另一学期',
  start: DateTime.utc(2027, 3),
  weeks: 20,
);

class _Source implements SchoolExamSource {
  String rows = examRowHtml;
  int requests = 0;

  @override
  Future<List<Semester>> fetchExamSemesters() async => [term, other];

  @override
  Future<List<Exam>> fetchExams(String semesterId) async {
    requests++;
    return readExamTable(examGrid(rows), semesterId);
  }
}

void main() {
  test(
    'daily timetable check shares the campus day with an empty manual sync',
    () async {
      final db = AppDatabase(NativeDatabase.memory());
      addTearDown(db.close);
      final store = SchoolExamStore(db);
      final source = _Source()..rows = emptyBatchRow;
      await store.refresh(source, term);
      final snapshot = await db.select(db.schoolCacheRows).getSingle();
      // Midnight on December 29 in Beijing.
      await db
          .update(db.schoolCacheRows)
          .replace(snapshot.copyWith(syncedAt: DateTime.utc(2026, 12, 28, 16)));
      await store.refreshFromTimetable(
        source,
        term,
        DateTime.utc(2026, 12, 29),
      );
      expect(source.requests, 1);
      final nextDay = DateTime.utc(2026, 12, 30);
      await Future.wait([
        store.refreshFromTimetable(source, term, nextDay),
        SchoolExamStore(db).refreshFromTimetable(source, term, nextDay),
      ]);
      expect(source.requests, 2);
      expect((await store.watch().first).single.exams, isEmpty);
    },
  );

  test(
    'failed daily check survives reopening without blocking manual refresh',
    () async {
      final directory = await Directory.systemTemp.createTemp(
        'neuq_exam_test_',
      );
      addTearDown(() => directory.delete(recursive: true));
      final file = File('${directory.path}/test.sqlite');
      final db = AppDatabase(NativeDatabase(file));
      final store = SchoolExamStore(db);
      final source = _Source();
      await store.refresh(source, term);
      final before = (await store.watch().first).single;
      final tomorrow = campusDateAt(before.syncedAt)
          .add(const Duration(days: 1));
      source.rows = '<tr><td>不完整</td></tr>';
      await expectLater(
        store.refreshFromTimetable(source, term, tomorrow),
        throwsFormatException,
      );
      await db.close();
      final reopenedDb = AppDatabase(NativeDatabase(file));
      addTearDown(reopenedDb.close);
      final reopened = SchoolExamStore(reopenedDb);
      await reopened.refreshFromTimetable(source, term, tomorrow);
      expect(source.requests, 2);
      final retained = (await reopened.watch().first).single;
      expect(retained.syncedAt, before.syncedAt);
      expect(retained.exams.single.id, before.exams.single.id);
      source.rows = emptyBatchRow;
      await reopened.refresh(source, term);
      expect(source.requests, 3);
      expect((await reopened.watch().first).single.exams, isEmpty);
    },
  );

  for (final (label, date, age, expected) in [
    (
      'fresh empty results',
      DateTime.utc(2026, 12),
      const Duration(minutes: 4),
      0,
    ),
    ('expired results', DateTime.utc(2026, 12), const Duration(minutes: 6), 1),
    ('between terms', DateTime.utc(2027, 2), const Duration(days: 1), 0),
  ]) {
    test('automatic exam sync with $label', () async {
      final db = AppDatabase(NativeDatabase.memory());
      addTearDown(db.close);
      final source = _Source();
      final container = ProviderContainer.test(
        overrides: [
          schoolAuthRepositoryProvider.overrideWithValue(
            const UnavailableSchoolAuthRepository(),
          ),
          timetableDateProvider.overrideWithValue(date),
          examSemestersProvider.overrideWithValue([other, term]),
          schoolExamSourceProvider.overrideWithValue(source),
          schoolExamStoreProvider.overrideWithValue(SchoolExamStore(db)),
          schoolExamSnapshotsProvider.overrideWithValue(
            AsyncData([
              (
                term: term,
                exams: const <Exam>[],
                syncedAt: DateTime.now().toUtc().subtract(age),
              ),
            ]),
          ),
        ],
      );
      container.listen(examRefreshProvider, (_, _) {});
      await container.read(examRefreshProvider.future);
      expect(
        container.read(examSemesterProvider),
        term.weekFor(date) == null ? isNull : same(term),
      );
      expect(source.requests, expected);
    });
  }

  test('exam grids accept alternate headers and optional code and room', () {
    const grid = '''
      <table><tr><td>课程 名称</td><td>考试日期</td><td>考试时间</td>
      <td>座位号</td></tr>
      <tr><td>示例课程</td><td>2027-01-08</td><td>09:00～11:00</td>
      <td>A01</td></tr></table>''';
    final exam = readExamTable(grid, term.id).single;
    expect(exam.seat, 'A01');
    expect(exam.room, isEmpty);
    expect(exam.school!.courseCode, isEmpty);
    expect(exam.campusTimeRange, '09:00–11:00');
    final event = diagnostics.entries.last;
    expect(event.page, DiagnosticPage.examGrid);
    expect(event.metrics[DiagnosticMetric.accepted], 1);
    expect(event.line, isNot(contains('示例课程')));
    expect(event.line, isNot(contains('A01')));
  });

  test('an explicit empty notice differs from an unrecognized response', () {
    expect(readExamTable('<p>该批次暂无考试安排。</p>', term.id), isEmpty);
    expect(diagnostics.entries.last.page, DiagnosticPage.explicitEmpty);
    for (final response in [
      '<script>暂无考试安排</script>',
      '<span hidden>暂无考试安排</span>',
      '<p>系统提示</p>',
      '<form><input type="password"></form>',
    ]) {
      expect(() => readExamTable(response, term.id), throwsFormatException);
      final event = diagnostics.entries.last;
      expect(event.reason, DiagnosticReason.missingHeader);
      expect(event.metrics[DiagnosticMetric.tables], 0);
    }
    expect(
      () => readExamTable('<table><tr><th>课程名称</th></tr></table>', term.id),
      throwsFormatException,
    );
    final partial = diagnostics.entries.last;
    expect(partial.metrics[DiagnosticMetric.tables], 1);
    expect(partial.recognized, [DiagnosticField.course]);
  });

  test('only a recognized table can confirm a batch is empty', () {
    expect(readExamTable(examGrid(emptyBatchRow), term.id), isEmpty);
    expect(readExamTable(examGrid(''), term.id), isEmpty);
    final form = readExamBatches(examBatchesHtml, '42');
    expect(form.ids, ['31', '32', '33']);
    expect(form.selected, '31');
    expect(() => readExamBatches(examBatchesHtml, '43'), throwsFormatException);
    expect(
      () => readExamBatches('<html>登录</html>', '42'),
      throwsFormatException,
    );
    for (final body in [
      '<html>登录</html>',
      examBatchesHtml,
      examGrid('<tr><td>错误</td></tr>'),
      examGrid(examRowHtml.replaceAll('01-08', '02-30')),
      examGrid(examRowHtml.replaceAll('11:00', '08:00')),
    ]) {
      expect(() => readExamTable(body, term.id), throwsFormatException);
    }
  });

  test(
    'per-term snapshot replaces only complete reads and keeps local exams',
    () async {
      final db = AppDatabase(NativeDatabase.memory());
      addTearDown(db.close);
      final store = SchoolExamStore(db);
      final source = _Source();
      final local = LocalExamRepository(db);
      await local.save(
        Exam(
          id: 'manual',
          name: '手动考试',
          at: DateTime.utc(2026, 9, 7, 1),
          endsAt: DateTime.utc(2026, 9, 7, 2),
        ),
      );
      await Future.wait([
        store.refresh(source, term),
        store.refresh(source, term),
      ]);
      expect(source.requests, 1);
      final before = (await store.watch().first).single;
      expect(before.exams.single.seat, '007');
      expect(before.exams.single.school!.category, '期末考试');
      await expectLater(local.save(before.exams.single), throwsFormatException);
      await expectLater(
        local.delete(before.exams.single.id),
        throwsFormatException,
      );

      source.rows = '$examRowHtml<tr><td>不完整</td></tr>';
      await expectLater(store.refresh(source, term), throwsFormatException);
      final preserved = (await store.watch().first).single;
      expect(preserved.syncedAt, before.syncedAt);
      expect(preserved.exams.single.id, before.exams.single.id);

      source.rows = examRowHtml.replaceAll('2027-01-08', '2027-03-08');
      await store.refresh(source, other);
      source.rows = emptyBatchRow;
      await store.refresh(source, term);
      final snapshots = await store.watch().first;
      expect(snapshots.singleWhere((s) => s.term.id == term.id).exams, isEmpty);
      expect(
        snapshots.singleWhere((s) => s.term.id == other.id).exams,
        hasLength(1),
      );
      expect((await local.watch().first).single.id, 'manual');
    },
  );

  test('v4 manual exams retain their time and get an empty seat', () async {
    final db = AppDatabase(
      NativeDatabase.memory(
        setup: (sqlite) {
          sqlite.execute('''
        CREATE TABLE exam_rows (
          id TEXT NOT NULL PRIMARY KEY, name TEXT NOT NULL,
          at INTEGER NOT NULL, ends_at INTEGER NOT NULL, room TEXT NOT NULL
        );
        INSERT INTO exam_rows VALUES ('old','历史考试',1700000000,1700007200,'示例楼');
        PRAGMA user_version = 4;
      ''');
        },
      ),
    );
    addTearDown(db.close);
    final exam = (await LocalExamRepository(db).watch().first).single;
    expect(exam.seat, isEmpty);
    expect(exam.room, '示例楼');
    expect(exam.endsAt.difference(exam.at), const Duration(hours: 2));
  });
}
