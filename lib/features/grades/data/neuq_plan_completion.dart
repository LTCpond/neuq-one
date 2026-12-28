import 'package:html/dom.dart';
import 'package:html/parser.dart' as html;

import '../../../core/diagnostics/diagnostics.dart';
import '../../../core/diagnostics/parse_report.dart';
import '../../../core/network/visible_page.dart';
import '../../../core/auth/neuq_login_protocol.dart';
import '../../../core/network/neuq_client.dart';
import '../domain/plan_completion.dart';

PlanCompletion readNeuqPlanCompletion(String source, String expectedSubject) =>
    ParseReport(
      DiagnosticModule.planCompletion,
      DiagnosticEndpoint.planCompletion,
      _courseColumns.values.toSet(),
    ).run((log) {
      final page = html.parse(source);
      Map<String, String>? summary;
      final groups = <PlanGroup>[];
      final extraCourses = <PlanCourse>[];
      var foundExtraCourses = false;

      final visible = visiblePageText(page);
      final tables = page.querySelectorAll('table');
      log.tables = tables.length;
      var mainGrid = false;
      String? account;
      for (final table in tables) {
        final rows = table
            .querySelectorAll('tr')
            .where((row) => row.parent == table || row.parent?.parent == table)
            .map(_cells)
            .where((row) => row.isNotEmpty)
            .toList();
        final labels = <String, String>{
          for (final row in rows)
            for (var i = 0; i + 1 < row.length; i++)
              if (row[i].classes.contains('title') &&
                  row[i + 1].classes.contains('content'))
                _text(row[i]).replaceFirst(RegExp(r'[:：]$'), ''): _text(
                  row[i + 1],
                ),
        };
        if (labels.containsKey('学号')) {
          account = schoolSubjectForStudentCode(labels['学号']!);
          if (account == null) {
            log.invalid(
              DiagnosticField.identity,
              DiagnosticReason.missingField,
            );
          }
          if (account != expectedSubject) {
            throw SchoolRequestFailure.differentAccount;
          }
          if (!labels.containsKey('必修课门数')) {
            log.invalid(DiagnosticField.summary, DiagnosticReason.missingField);
          }
          if (summary != null) throw _invalidReport;
          summary = labels;
          continue;
        }

        final headings = rows.map((row) => row.map(_text).toList()).toList();
        final header = headings.indexWhere((row) {
          log.header(
            row.map((key) => _courseColumns[key]).whereType<DiagnosticField>(),
          );
          return _courseColumns.keys.every(row.contains);
        });
        if (header < 0) {
          if (headings.any(
            (row) => row.contains('课程名称') || row.contains('计划学分'),
          )) {
            log.invalid(
              DiagnosticField.columns,
              DiagnosticReason.missingHeader,
            );
          }
          continue;
        }
        final columns = headings[header];
        if (columns.toSet().length != columns.length) throw _invalidReport;
        log.page = DiagnosticPage.planGrid;
        final data = rows.indexed.skip(header + 1).map((pair) {
          log.row = pair.$1 + 1;
          log.field = DiagnosticField.columns;
          if (_emptyRow(pair.$2)) {
            log.skipped++;
          }
          return pair.$2;
        });
        if (headings.take(header).any((row) => row.contains('计划外课程'))) {
          if (foundExtraCourses) throw _invalidReport;
          foundExtraCourses = true;
          extraCourses.addAll(_courseRows(data, columns, log));
        } else if (columns.contains('计划学期')) {
          if (mainGrid) {
            log.invalid(DiagnosticField.columns, DiagnosticReason.duplicate);
          }
          mainGrid = true;
          groups.addAll(_readGroups(data, columns, log));
        } else {
          log.invalid(DiagnosticField.semester, DiagnosticReason.missingHeader);
        }
      }

      log.row = null;
      log.field = DiagnosticField.summary;
      final explicit = RegExp(
        r'^(?:培养方案(?:完成情况)?)?\s*(?:当前|您)?(?:暂无|尚无|没有|无|未查询到|没有查询到)(?:相关|可用的)?(?:培养方案(?:完成情况|数据)?|计划课程|记录|数据)[。！!.]?$',
      ).hasMatch(visible);
      if (groups.isEmpty && extraCourses.isEmpty && (mainGrid || explicit)) {
        log.page = explicit
            ? DiagnosticPage.explicitEmpty
            : DiagnosticPage.emptyTable;
        if (summary == null) return _emptyPlan;
      }
      if (summary == null || !mainGrid) {
        log.invalid(DiagnosticField.summary, DiagnosticReason.incomplete);
      }
      final internalGpa = _optional(summary['校内专用绩点'] ?? '');
      return PlanCompletion(
        credits: _summaryProgress(summary['学分']),
        compulsoryCredits: _summaryProgress(summary['必修课学分']),
        compulsoryCourses: _summaryProgress(summary['必修课门数']),
        internalGpa: internalGpa == null ? null : _amount(internalGpa),
        groups: groups,
        extraCourses: extraCourses,
      );
    });

const _zero = PlanProgress(required: 0, completed: 0);
const _emptyPlan = PlanCompletion(
  credits: _zero,
  compulsoryCredits: _zero,
  compulsoryCourses: _zero,
  groups: [],
  extraCourses: [],
);

const _invalidReport = FormatException('无法读取完整的培养方案完成情况');
const _courseColumns = {
  '课程代码': DiagnosticField.code,
  '课程名称': DiagnosticField.course,
  '是否必修': DiagnosticField.compulsory,
  '计划学分': DiagnosticField.credit,
  '完成学分': DiagnosticField.completedCredit,
  '成绩': DiagnosticField.score,
  '通过否': DiagnosticField.passed,
  '备注': DiagnosticField.note,
};

List<PlanGroup> _readGroups(
  Iterable<List<Element>> rows,
  List<String> columns,
  ParseReport log,
) {
  final groups = <PlanGroup>[];
  for (final row in rows) {
    if (_emptyRow(row)) continue;
    if (row.first.attributes['colspan'] == '4') {
      final values = _courseValues(row, columns);
      final heading = _text(row.first).split('缺少选修课学分').first.trim();
      final isSubgroup = _subgroup.hasMatch(heading);
      final name = heading
          .replaceFirst(isSubgroup ? _subgroup : _groupNumber, '')
          .trim();
      if (name.isEmpty || name == heading) {
        log.invalid(DiagnosticField.group, DiagnosticReason.invalidGroup);
      }
      groups.add(
        PlanGroup(
          name: name,
          isSubgroup: isSubgroup,
          credits: _credits(values, log),
          result: values['通过否']!,
          courses: [],
        ),
      );
    } else {
      if (groups.isEmpty) throw _invalidReport;
      groups.last.courses.add(_readCourse(row, columns, log));
    }
  }
  return groups;
}

final _subgroup = RegExp(r'^[(（][一二三四五六七八九十]+[)）]\s*');
final _groupNumber = RegExp(r'^[一二三四五六七八九十]+[、\s]+');
final _emptyCourses = RegExp(r'^(?:暂无|没有|无)(?:课程|记录|数据)[。.]?$');

bool _emptyRow(List<Element> row) =>
    row.length == 1 && _emptyCourses.hasMatch(_text(row.single));

Iterable<PlanCourse> _courseRows(
  Iterable<List<Element>> rows,
  List<String> columns,
  ParseReport log,
) => rows
    .where((row) => !_emptyRow(row))
    .map((row) => _readCourse(row, columns, log));

PlanCourse _readCourse(
  List<Element> row,
  List<String> columns,
  ParseReport log,
) {
  if (row.length != columns.length) throw _invalidReport;
  final values = _courseValues(row, columns);
  final name = values['课程名称']!;
  final code = values['课程代码']!;
  log.field = DiagnosticField.compulsory;
  final compulsory = _yesNo(values['是否必修']!);
  if (name.isEmpty || code.isEmpty || compulsory == null) {
    log.invalid(
      name.isEmpty
          ? DiagnosticField.course
          : code.isEmpty
          ? DiagnosticField.code
          : DiagnosticField.compulsory,
      DiagnosticReason.missingField,
    );
  }
  final credits = _credits(values, log);
  log.field = DiagnosticField.passed;
  final passed = _yesNo(values['通过否']!);
  log.accepted++;
  return PlanCourse(
    code: code,
    name: name,
    compulsory: compulsory,
    credits: credits,
    passed: passed,
    semester: _optional(values['计划学期'] ?? ''),
    score: _optional(values['成绩']!),
    remark: _optional(values['备注']!),
  );
}

Map<String, String> _courseValues(List<Element> row, List<String> columns) {
  final values = <String>[];
  for (final cell in row) {
    final span = int.tryParse(cell.attributes['colspan'] ?? '1');
    if (span == null || span < 1 || values.length + span > columns.length) {
      throw _invalidReport;
    }
    values.addAll(List.filled(span, _text(cell)));
  }
  if (values.length != columns.length) throw _invalidReport;
  return Map.fromIterables(columns, values);
}

PlanProgress _credits(Map<String, String> cells, ParseReport log) {
  log.field = DiagnosticField.credit;
  final required = _amount(cells['计划学分']!);
  log.field = DiagnosticField.completedCredit;
  return PlanProgress(required: required, completed: _amount(cells['完成学分']!));
}

final _requiredCompleted = RegExp(
  r'^要求\s*([0-9]+(?:\.[0-9]+)?)\s*(?:门|学分)?\s*[/／]\s*'
  r'完成\s*([0-9]+(?:\.[0-9]+)?)\s*(?:门|学分)?$',
);

PlanProgress _summaryProgress(String? text) {
  final match = _requiredCompleted.firstMatch(text ?? '');
  if (match == null) throw _invalidReport;
  return PlanProgress(
    required: _amount(match[1]!),
    completed: _amount(match[2]!),
  );
}

double _amount(String text) {
  final value = double.tryParse(text);
  if (value == null || !value.isFinite || value < 0) throw _invalidReport;
  return value;
}

bool? _yesNo(String text) => switch (text) {
  '是' => true,
  '否' => false,
  '' || '--' || '—' => null,
  _ => throw _invalidReport,
};

String? _optional(String text) =>
    const {'', '-', '--', '—'}.contains(text) ? null : text;

List<Element> _cells(Element row) => [
  for (final cell in row.children)
    if (cell.localName == 'td' || cell.localName == 'th') cell,
];

final _whitespace = RegExp(r'[\s\u00a0]+');
String _text(Element cell) => cell.text.replaceAll(_whitespace, ' ').trim();
