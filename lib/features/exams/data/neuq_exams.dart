import 'package:html/dom.dart';
import 'package:html/parser.dart' as html;
import 'package:uuid/uuid.dart';

import '../../../core/diagnostics/diagnostics.dart';
import '../../../core/diagnostics/parse_report.dart';
import '../../../core/network/visible_page.dart';
import '../../../core/time/campus_clock.dart';
import '../domain/exam.dart';

final _batchId = RegExp(r'^\d{1,18}$');

/// The form lists all batches. Its selected option and the AJAX target
/// identify the batch EAMS has prepared in the current session.
({List<String> ids, String? selected}) readExamBatches(
  String source,
  String semester,
) {
  final page = html.parse(source);
  final menu = page.querySelector('select[name="examBatch.id"]');
  if (menu == null) throw const FormatException('未找到考试批次');
  final selected = page
      .querySelector('input[name="semester.id"]')
      ?.attributes['value'];
  final calendar = RegExp(
    r'''[.]semesterCalendar\s*\(\s*\{[^}]*?\bvalue\s*:\s*["']?(\d+)''',
  );
  for (final value in [
    selected,
    ...calendar.allMatches(source).map((match) => match[1]),
  ]) {
    if (value != null && value.isNotEmpty && value != semester) {
      throw const FormatException('教务返回的考试学期与所选学期不符');
    }
  }
  final ids = <String>{};
  String? selectedBatch;
  for (final option in menu.querySelectorAll('option')) {
    final id = option.attributes['value']?.trim();
    if (id == '' && RegExp('请选择|全部|暂无|没有').hasMatch(option.text)) continue;
    if (id == null || !_batchId.hasMatch(id)) {
      throw const FormatException('考试批次编号无效');
    }
    ids.add(id);
    if (option.attributes.containsKey('selected')) selectedBatch = id;
  }
  final target = RegExp(
    r'''bg\.Go\(\s*['"]/eams/stdExamTable!examTable\.action\?examBatch\.id=(\d+)(?=[&'"])''',
  ).firstMatch(source)?[1];
  if (target != null &&
      (!ids.contains(target) ||
          (selectedBatch != null && selectedBatch != target))) {
    throw const FormatException('教务考试批次与明细入口不一致');
  }
  return (ids: ids.toList(), selected: target ?? selectedBatch);
}

String _text(Element cell) => cell.text.replaceAll(RegExp(r'\s+'), ' ').trim();

String _column(String label) =>
    switch (label.replaceAll(RegExp(r'[\s\u200b\ufeff]+'), '')) {
      '科目名称' || '考试科目' => '课程名称',
      '课程编号' || '课程代码' => '课程序号',
      '考试时间' || '考试时段' => '考试安排',
      '考试教室' || '考场' || '考场地点' => '考试地点',
      '座位号' || '座位' => '考场座位号',
      '其他说明' => '其它说明',
      final name => name,
    };

final _emptyExamNotice = RegExp(
  r'^(?:本批次|该批次|当前批次)?(?:暂无|没有|无)(?:任何)?考试(?:数据|记录|安排|信息)?[。！!]?$',
);

List<Exam> readExamTable(String source, String semesterId) => ParseReport(
  DiagnosticModule.exams,
  DiagnosticEndpoint.examTable,
  {DiagnosticField.course, DiagnosticField.examDate, DiagnosticField.examTime},
).run((log) => _parseExamTable(source, semesterId, log));

List<Exam> _parseExamTable(String source, String semesterId, ParseReport log) {
  final page = html.parse(source);
  final visible = visiblePageText(page);
  final tables = page.querySelectorAll('table');
  log.tables = tables.length;
  if (_emptyExamNotice.hasMatch(visible.replaceAll(RegExp(r'\s+'), ''))) {
    log.page = DiagnosticPage.explicitEmpty;
    return [];
  }
  for (final table in tables) {
    // Only inspect rows belonging to this table, including grids whose first
    // row is rendered with td cells instead of a separate thead.
    final rows = table
        .querySelectorAll('tr')
        .where((row) => row.parent == table || row.parent?.parent == table)
        .toList();
    List<String> headers = [];
    final header = rows.indexWhere((row) {
      headers = row.children.map((cell) => _column(_text(cell))).toList();
      final fields = {
        if (headers.contains('课程名称')) DiagnosticField.course,
        if (headers.contains('考试日期')) DiagnosticField.examDate,
        if (headers.contains('考试安排')) DiagnosticField.examTime,
        if (headers.contains('课程序号')) DiagnosticField.code,
        if (headers.contains('考试地点')) DiagnosticField.room,
      };
      log.header(fields);
      return fields.containsAll(log.expected);
    });
    if (header < 0) continue;
    log.page = DiagnosticPage.examGrid;
    if (rows.length == header + 1 && table.querySelector('tbody') == null) {
      log.invalid(DiagnosticField.columns, DiagnosticReason.incomplete);
    }
    final exams = <Exam>[];
    for (final (index, row) in rows.indexed.skip(header + 1)) {
      log.row = index + 1;
      final cells = row.children.map(_text).toList();
      // EAMS emits a whitespace-only <tr> for an empty batch.
      if (_text(row).isEmpty ||
          (cells.length == 1 &&
              RegExp(r'^(暂无|没有|无).*(数据|记录|考试|安排)[。！!]?$')
                  .hasMatch(cells.single))) {
        log.skipped++;
        continue;
      }
      if (cells.length != headers.length) {
        log.invalid(DiagnosticField.columns, DiagnosticReason.incomplete);
      }
      String field(String key) {
        final index = headers.indexOf(key);
        return index < 0 ? '' : cells[index];
      }

      final name = field('课程名称');
      final code = field('课程序号');
      final date = field('考试日期');
      final range = RegExp(
        r'^([01]?\d|2[0-3]):([0-5]\d)\s*[~～至—–-]\s*([01]?\d|2[0-3]):([0-5]\d)$',
      ).firstMatch(field('考试安排').replaceAll('：', ':'));
      final day = DateTime.tryParse('${date}T00:00:00Z');
      if (name.isEmpty) {
        log.invalid(DiagnosticField.course, DiagnosticReason.missingField);
      }
      if (day == null || day.toIso8601String().split('T').first != date) {
        log.invalid(DiagnosticField.examDate, DiagnosticReason.invalidCalendar);
      }
      if (range == null) {
        log.invalid(DiagnosticField.examTime, DiagnosticReason.invalidRow);
      }
      int minutes(int i) =>
          int.parse(range[i]!) * 60 + int.parse(range[i + 1]!);
      final start = campusInstant(day, minutes(1));
      final end = campusInstant(day, minutes(3));
      if (!end.isAfter(start)) {
        log.invalid(DiagnosticField.examTime, DiagnosticReason.invalidRow);
      }
      final category = field('考试类别');
      // The same sitting may be published in a course and a general batch.
      final key = const Uuid().v5(
        Namespace.url.value,
        'neuq-exam:$semesterId:$code:$name:$category:$start:$end',
      );
      exams.add(
        Exam(
          id: 'school:exam:$key',
          name: name,
          at: start,
          endsAt: end,
          room: field('考试地点'),
          seat: field('考场座位号'),
          school: SchoolExamInfo(
            semesterId: semesterId,
            courseCode: code,
            category: category,
            status: field('考试情况'),
            note: field('其它说明'),
          ),
        ),
      );
      log.accepted++;
    }
    return exams;
  }
  log.invalid(DiagnosticField.columns, DiagnosticReason.missingHeader);
}
