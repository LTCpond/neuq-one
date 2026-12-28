import 'dart:convert';

import 'package:html/dom.dart';
import 'package:html/parser.dart' as html;
import 'package:uuid/uuid.dart';

import '../../../core/diagnostics/diagnostics.dart';
import '../../../core/diagnostics/parse_report.dart';
import '../../../core/network/visible_page.dart';
import '../../timetable/data/neuq_timetable.dart';
import '../../timetable/domain/timetable.dart';
import '../domain/grades.dart';

SchoolGradeBook readNeuqGrades(String source, Iterable<Semester> catalog) =>
    ParseReport(DiagnosticModule.grades, DiagnosticEndpoint.grades, {
      DiagnosticField.course,
      DiagnosticField.credit,
      DiagnosticField.score,
    }).run((log) {
      final page = html.parse(source);
      final visibleText = visiblePageText(page);
      final known = {
        ...neuqPublishedTerms,
        for (final term in catalog) term.name: term,
      };
      final grades = <Grade>[];
      final terms = <String, Semester>{
        for (final term in catalog) term.id: term,
      };
      final gpa = <String, double>{};
      final attempts = <String, int>{};
      var foundGradeGrid = false;

      final tables = page.querySelectorAll('table');
      log.tables = tables.length;
      var pending = false;
      for (final table in tables) {
        final rows = table.querySelectorAll('tr').where((row) {
          final parent = row.parent;
          return parent == table || parent?.parent == table;
        }).toList();
        final header = rows.indexWhere((row) {
          final labels = _cells(row);
          final fields = {
            if (labels.contains('课程名称')) DiagnosticField.course,
            if (labels.contains('学分')) DiagnosticField.credit,
            if (labels.any(_gradeHeader.contains)) DiagnosticField.score,
          };
          log.header(fields);
          return labels.contains('课程名称') &&
              labels.contains('学分') &&
              labels.any(_gradeHeader.contains);
        });
        if (header == -1) {
          if (rows.any((r) => _cells(r).contains('课程名称'))) {
            log.invalid(
              DiagnosticField.columns,
              DiagnosticReason.missingHeader,
            );
          }
          continue;
        }
        log.page = DiagnosticPage.gradeGrid;
        foundGradeGrid = true;
        final columns = _cells(rows[header]);
        if (columns.where((c) => c == '课程名称').length != 1 ||
            columns.where((c) => c == '学分').length != 1) {
          log.invalid(DiagnosticField.columns, DiagnosticReason.duplicate);
        }
        final courseCol = columns.indexOf('课程名称');
        final creditCol = columns.indexOf('学分');
        final scoreCol = columns.indexWhere(_gradeHeader.contains);
        final termCol = columns.indexWhere({'学年学期', '学期', '开课学期'}.contains);
        final yearCol = columns.indexWhere({'学年', '开课学年'}.contains);
        final kindCols = columns.indexed
            .where(
              (column) => const {
                '课程性质',
                '课程类别',
                '课程属性',
                '课程类型',
                '课程分类',
                '课程模块',
              }.contains(column.$2),
            )
            .map((column) => column.$1);
        final codeCol = columns.indexWhere({'课程代码', '课程编号', '课程序号'}.contains);
        final attemptCol = columns.indexWhere(
          {'考试性质', '考试类型', '成绩类型', '修读方式'}.contains,
        );
        Semester? groupedTerm;
        for (final (rowIndex, row) in rows.indexed.skip(header + 1)) {
          log.row = rowIndex + 1;
          final cells = _cells(row);
          final text = cells.join(' ');
          if (cells.isEmpty ||
              (cells.length == 1 && _noGrades.hasMatch(text))) {
            log.skipped++;
            continue;
          }
          final label = _termIn(text);
          final named = label == null ? null : known[label];
          if (cells.length < columns.length ||
              row.querySelector('td[colspan]') != null) {
            if (label != null && named == null) {
              log.invalid(
                DiagnosticField.semester,
                DiagnosticReason.unknownSemester,
              );
            }
            if (row.querySelector('td[colspan]') == null ||
                (named == null && !RegExp(r'学期.*绩点|^合计|^小计').hasMatch(text))) {
              log.invalid(DiagnosticField.columns, DiagnosticReason.incomplete);
            }
            groupedTerm = named ?? groupedTerm;
            if (named != null) terms[named.id] = named;
            log.skipped++;
            final points = _gpaValue(text, r'(?:学期|本学期)(?:平均)?(?:学分)?绩点');
            if (points != null && groupedTerm != null) {
              gpa[groupedTerm.id] = points;
              terms[groupedTerm.id] = groupedTerm;
            }
            continue;
          }
          if (cells.length != columns.length) {
            log.invalid(DiagnosticField.columns, DiagnosticReason.invalidRow);
          }
          final scoreText = cells[scoreCol];
          final termLabel = termCol >= 0
              ? _termIn(cells[termCol]) ??
                    (yearCol >= 0
                        ? neuqTermKey(cells[yearCol], cells[termCol])
                        : null)
              : label;
          final term = termLabel == null
              ? (termCol < 0 || cells[termCol].isEmpty ? groupedTerm : null)
              : known[termLabel];
          final credit = double.tryParse(cells[creditCol]);
          if (term == null) {
            log.invalid(
              DiagnosticField.semester,
              DiagnosticReason.unknownSemester,
            );
          }
          if (credit == null || !credit.isFinite || credit < 0 || credit > 50) {
            log.invalid(DiagnosticField.credit, DiagnosticReason.invalidNumber);
          }
          if (cells[courseCol].isEmpty) {
            log.invalid(DiagnosticField.course, DiagnosticReason.missingField);
          }
          terms[term.id] = term;
          if (const {
            '待录入',
            '未录入',
            '未公布',
            '尚未公布',
            '',
            '--',
            '—',
          }.contains(scoreText)) {
            pending = true;
            log.skipped++;
            continue;
          }
          log.field = DiagnosticField.score;
          log.reason = DiagnosticReason.invalidScore;
          final (format, score) = _score(scoreText);
          if (!score.isFinite || score < 0 || score > 100) {
            log.invalid(DiagnosticField.score, DiagnosticReason.invalidScore);
          }
          log.reason = null;
          log.field = null;
          log.accepted++;
          final signature = jsonEncode([
            term.id,
            codeCol < 0 ? cells[courseCol] : cells[codeCol],
            attemptCol < 0 ? '' : cells[attemptCol],
          ]);
          final index = attempts.update(
            signature,
            (n) => n + 1,
            ifAbsent: () => 1,
          );
          final id = const Uuid().v5(Namespace.url.value, '$signature#$index');
          grades.add(
            Grade(
              id: 'school:$id',
              semesterId: term.id,
              name: cells[courseCol],
              credit: credit,
              score: score,
              format: format,
              kind: _kind(kindCols.map((index) => cells[index]).join(' ')),
            ),
          );
        }
      }

      if (!foundGradeGrid && !_noGrades.hasMatch(visibleText)) {
        log.invalid(DiagnosticField.columns, DiagnosticReason.missingHeader);
      }
      if (grades.isEmpty) {
        log.page = pending
            ? DiagnosticPage.unpublished
            : foundGradeGrid
            ? DiagnosticPage.emptyTable
            : DiagnosticPage.explicitEmpty;
        log.reason = pending
            ? DiagnosticReason.unpublished
            : foundGradeGrid
            ? DiagnosticReason.noRecords
            : DiagnosticReason.emptyMarker;
      }
      final graded = {for (final grade in grades) grade.semesterId};
      gpa.removeWhere((key, _) => !graded.contains(key));
      return SchoolGradeBook(
        terms.values.toList(),
        grades,
        semesterGpa: gpa,
        cumulativeGpa: grades.isEmpty
            ? null
            : _gpaValue(visibleText, r'(?:累计|总|主修)(?:平均)?(?:学分)?绩点') ??
                  _gpaValue(visibleText, r'(?:^|[\r\n])\s*平均学分绩点'),
      );
    });

const _gradeHeader = {'总评成绩', '最终成绩', '成绩', '课程成绩', '总评'};
final _noGrades = RegExp(
  r'^(?:历史成绩|成绩查询|课程成绩)?\s*(?:当前|本学期|您)?(?:暂无|尚无|没有|无|未查询到|没有查询到)(?:任何|相关|课程)?(?:成绩(?:记录|数据)?|记录|数据)[。！!.]?$',
);

List<String> _cells(Element row) => [
  for (final cell in row.children)
    if (cell.localName == 'td' || cell.localName == 'th')
      cell.text.trim().replaceAll(RegExp(r'\s+'), ' '),
];

String? _termIn(String label) {
  final match = RegExp(
    r'(\d{4}\s*[-—–－至]\s*\d{4})(?:学年)?\s*(?:第)?([12一二]|[秋春]季?|[上下])',
  ).firstMatch(label);
  return match == null ? null : neuqTermKey(match[1]!, match[2]!);
}

double? _gpaValue(String text, String label) {
  final value = RegExp('$label\\s*[：:]?\\s*([0-9]+(?:\\.[0-9]+)?)')
      .firstMatch(text)
      ?.group(1);
  return value == null ? null : double.tryParse(value);
}

(ScoreFormat, double) _score(String text) {
  final numeric = double.tryParse(text);
  if (numeric != null) return (ScoreFormat.numeric, numeric);
  return switch (text) {
    '优' || '优秀' => (ScoreFormat.fiveLevel, 95),
    '良' || '良好' => (ScoreFormat.fiveLevel, 85),
    '中' || '中等' => (ScoreFormat.fiveLevel, 75),
    '及格' => (ScoreFormat.fiveLevel, 65),
    '不及格' => (ScoreFormat.fiveLevel, 0),
    '合格' || '通过' => (ScoreFormat.binary, 60),
    '不合格' || '不通过' => (ScoreFormat.binary, 0),
    '缓考' => (ScoreFormat.deferred, 0),
    _ => throw const FormatException('教务成绩采用了未识别的计分方式'),
  };
}

GradeKind _kind(String text) {
  if (text.contains('文化素质')) return GradeKind.cultureElective;
  for (final kind in [
    GradeKind.microMajor,
    GradeKind.dualDegree,
    GradeKind.minor,
    GradeKind.extracurricular,
    GradeKind.general,
    GradeKind.required,
    GradeKind.elective,
  ]) {
    if (text.contains(kind.label)) return kind;
  }
  return GradeKind.other;
}
