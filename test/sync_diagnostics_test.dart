import 'dart:convert';

import 'package:flutter/services.dart';
import 'package:neuq_one/features/profile/data/diagnostic_report.dart';

import 'dart:io';

import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:neuq_one/core/diagnostics/diagnostics.dart';
import 'package:neuq_one/core/network/neuq_client.dart';
import 'package:neuq_one/core/widgets/school_sync_status.dart';
import 'package:neuq_one/features/grades/data/neuq_grades.dart';
import 'package:neuq_one/features/grades/data/neuq_plan_completion.dart';
import 'package:neuq_one/features/profile/presentation/diagnostics_page.dart';
import 'package:neuq_one/features/timetable/data/neuq_timetable.dart';

void main() {
  const header =
      '<table><tr><th>学期</th><th>课程名称</th><th>学分</th><th>成绩</th></tr>';
  test('empty grades require evidence and preserve the calendar without GPA', () {
    final term = neuqPublishedTerms.values.first;
    for (final source in [
      '<p>暂无成绩</p>',
      '$header</table>',
      '$header<tr><td>2024-2025 1</td><td>示例课</td><td>2</td><td>未公布</td></tr></table>累计平均学分绩点：0',
    ]) {
      final book = readNeuqGrades(source, [term]);
      expect(book.semesters.single.id, term.id);
      expect(book.grades, isEmpty);
      expect(book.semesterGpa, isEmpty);
      expect(book.cumulativeGpa, isNull);
    }
    for (final source in [
      '<script>暂无成绩</script>',
      '<div style="display:none">暂无数据</div>',
      '<table></table>',
      header.replaceFirst('学分', '其他'),
      '$header<tr><td>断行</td></tr></table>',
    ]) {
      expect(() => readNeuqGrades(source, []), throwsFormatException);
    }
    expect(diagnostics.entries.last.metrics[DiagnosticMetric.row], 2);
    expect(diagnostics.entries.last.field, DiagnosticField.columns);
  });
  test('empty plan accepts an explicit notice or its own empty grid only', () {
    const header =
        '<table><tr><th>课程代码</th><th>课程名称</th><th>是否必修</th><th>计划学分</th><th>完成学分</th><th>成绩</th><th>通过否</th><th>备注</th><th>计划学期</th></tr></table>';
    for (final source in ['暂无培养方案数据', header]) {
      expect(readNeuqPlanCompletion(source, 'test').groups, isEmpty);
    }
    expect(
      () => readNeuqPlanCompletion(header.replaceFirst('成绩', '变更'), 'test'),
      throwsFormatException,
    );
  });
  test(
    'local rolling log survives restart, expires, clears and excludes payloads',
    () async {
      final root = await Directory.systemTemp.createTemp('diagnostic-test-');
      addTearDown(() => root.delete(recursive: true));
      var now = DateTime.utc(2026, 2);
      Diagnostics create() => Diagnostics(clock: () => now);
      final first = create();
      await first.initialize(directory: root, maxBytes: 4096);
      for (var i = 0; i < 40; i++) {
        now = now.add(const Duration(seconds: 1));
        first.record(
          DiagnosticModule.grades,
          DiagnosticStage.parse,
          error: const FormatException(
            'Cookie=Secret Token=Secret 00001234 <html>',
          ),
          stack: StackTrace.fromString(
            'Secret (package:neuq_one/features/grades/data/neuq_grades.dart:42:8)\nC:/Secret',
          ),
        );
      }
      await first.flushed;
      expect(first.storageFailed, isFalse);
      final files = await root
          .list(recursive: true)
          .where((item) => item is File)
          .cast<File>()
          .toList();
      var bytes = 0;
      for (final file in files) {
        bytes += await file.length();
        expect(
          await file.readAsString(),
          isNot(matches(RegExp('Secret|Cookie|00001234|html'))),
        );
      }
      expect(bytes, inInclusiveRange(1, 4096));
      final next = create();
      await next.initialize(directory: root, maxBytes: 4096);
      expect(next.entries.length, inInclusiveRange(1, 39));
      expect(next.entries.last.stack.single, contains('neuq_grades.dart:42:8'));
      expect(next.entries.last.traceId, first.entries.last.traceId);
      now = now.add(const Duration(days: 8));
      expect(await next.history(), isEmpty);
      next.record(DiagnosticModule.cache, DiagnosticStage.read);
      next.clear();
      await next.flushed;
      expect(await next.history(), isEmpty);
    },
  );
  testWidgets(
    'status keeps cache time and only offers recovery for connection issues',
    (tester) async {
      for (final (error, label, action) in <(Object, String, bool)>[
        (const FormatException(), '无法解析', false),
        (SchoolRequestFailure.denied, '教务限制访问', false),
        (SchoolRequestFailure.notOpen, '教务暂未开放', false),
        (SchoolRequestFailure.rateLimited, '请求过于频繁', false),
        (SchoolRequestFailure.expired, '重新连接教务', true),
        (SchoolRequestFailure.timeout, '检查教务连接', true),
      ]) {
        await tester.pumpWidget(
          MaterialApp(
            home: Scaffold(
              body: SchoolSyncStatus(
                available: true,
                refresh: AsyncError<void>(error, StackTrace.current),
                syncedAt: DateTime.utc(2026, 1, 1, 1),
                label: '成绩',
                reconnect: const Text('恢复按钮'),
              ),
            ),
          ),
        );
        expect(find.textContaining(label), findsOneWidget);
        expect(find.textContaining('09:00'), findsOneWidget);
        expect(find.text('恢复按钮'), action ? findsOneWidget : findsNothing);
      }
    },
  );
  testWidgets(
    'report exports only allowlisted environment fields and sanitized events',
    (tester) async {
      const channel = MethodChannel('org.neuqone.neuq_one/app_version');
      final messenger = tester.binding.defaultBinaryMessenger;
      messenger.setMockMethodCallHandler(
        channel,
        (call) async => call.method == 'getVersion'
            ? '1.2.3'
            : {'system': '16', 'model': 'Test Device', 'serial': 'Secret'},
      );
      addTearDown(() => messenger.setMockMethodCallHandler(channel, null));
      final log = Diagnostics();
      log.record(
        DiagnosticModule.mail,
        DiagnosticStage.request,
        error: const FormatException('Secret'),
      );
      final text = await diagnosticReport(log.entries);
      final lines = text.split('\n');
      expect(lines, hasLength(2));
      expect(jsonDecode(lines.first), containsPair('model', 'Test Device'));
      expect(jsonDecode(lines.first), containsPair('appVersion', '1.2.3'));
      expect(jsonDecode(lines.last), containsPair('module', 'mail'));
      expect(text, isNot(contains('Secret')));
    },
  );

  testWidgets('diagnostics updates live and searches by trace', (tester) async {
    diagnostics.clear();
    await tester.pumpWidget(const MaterialApp(home: DiagnosticsPage()));
    await tester.pump();
    expect(find.text('暂无诊断记录'), findsOneWidget);
    diagnostics.record(
      DiagnosticModule.grades,
      DiagnosticStage.parse,
      code: DiagnosticCode.empty,
    );
    final trace = diagnostics.entries.last.traceId;
    diagnostics.record(DiagnosticModule.cache, DiagnosticStage.write);
    await tester.pumpAndSettle();
    expect(find.textContaining('grades.parse'), findsOneWidget);
    await tester.enterText(find.byType(TextField), trace);
    await tester.pumpAndSettle();
    expect(find.textContaining('cache.write'), findsNothing);
    expect(find.textContaining('grades.parse'), findsOneWidget);
  });
}
