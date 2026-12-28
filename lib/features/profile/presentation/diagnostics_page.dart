import 'dart:async';

import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../../../core/widgets/responsive.dart';
import '../../../core/diagnostics/diagnostics.dart';
import '../../../core/widgets/screen.dart';
import '../data/diagnostic_report.dart';

class DiagnosticsPage extends StatefulWidget {
  const DiagnosticsPage({super.key});
  @override
  State<DiagnosticsPage> createState() => _DiagnosticsPageState();
}

class _DiagnosticsPageState extends State<DiagnosticsPage> {
  DiagnosticSeverity? _level;
  DiagnosticModule? _module;
  String _query = '';
  late final StreamSubscription<DiagnosticEntry?> _subscription;
  final _entries = <DiagnosticEntry>[];
  final _searchText = Expando<String>();
  bool _matches(DiagnosticEntry entry) {
    if (_query.isEmpty) return true;
    final text = _searchText[entry.metrics] ??= entry.line.toLowerCase();
    return text.contains(_query);
  }

  bool _loading = true;
  bool _saving = false;
  int _generation = 0;

  @override
  void initState() {
    super.initState();
    _subscription = diagnostics.changes.listen((entry) {
      if (!mounted) return;
      setState(() {
        if (entry == null) {
          _generation++;
          _entries.clear();
          _loading = false;
        } else {
          _entries.add(entry);
        }
      });
    });
    _load();
  }

  Future<void> _load() async {
    final generation = ++_generation;
    final history = await diagnostics.history();
    if (!mounted || generation != _generation) return;
    setState(() {
      final boundary = history.lastOrNull?.time;
      final tail = _entries
          .where((e) => boundary != null && e.time.isAfter(boundary))
          .toList();
      _entries
        ..clear()
        ..addAll(history)
        ..addAll(tail);
      _loading = false;
    });
  }

  @override
  void dispose() {
    _subscription.cancel();
    super.dispose();
  }

  Future<void> _save(List<DiagnosticEntry> entries, bool export) async {
    setState(() => _saving = true);
    try {
      if (export) {
        if (!await saveDiagnosticReport(entries)) return;
      } else {
        await Clipboard.setData(
          ClipboardData(text: entries.map((e) => e.line).join('\n')),
        );
      }
      if (mounted) showMessage(context, export ? '诊断报告已导出' : '已复制诊断信息');
    } catch (error, stack) {
      diagnostics.record(
        DiagnosticModule.application,
        DiagnosticStage.export,
        error: error,
        stack: stack,
      );
      if (mounted) showMessage(context, export ? '导出失败，请重试' : '复制失败，请重试');
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final entries = _entries.reversed
        .where(
          (e) =>
              (_level == null || e.level == _level) &&
              (_module == null || e.module == _module) &&
              _matches(e),
        )
        .toList();
    final enabled = entries.isNotEmpty && !_saving;
    return Scaffold(
      appBar: AppBar(
        title: const Text('诊断信息'),
        actions: [
          IconButton(
            onPressed: _loading ? null : _load,
            icon: const Icon(Icons.refresh),
            tooltip: '刷新记录',
          ),
        ],
      ),
      body: CampusContentWidth(
        maxWidth: 760,
        child: ListView.builder(
          padding: const EdgeInsets.all(16),
          itemCount: entries.length + 1,
          itemBuilder: (context, index) {
            if (index == 0) {
              return Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  const Text('仅保存在本机，实时更新。最多保留 7 天、10 MB。复制和导出仅包含筛选结果。'),
                  if (diagnostics.storageFailed)
                    const Text('诊断文件读写失败，目前仅显示内存中的记录。'),
                  SwitchListTile(
                    contentPadding: EdgeInsets.zero,
                    title: const Text('详细诊断模式'),
                    subtitle: const Text('本次运行显示更多应用堆栈和请求阶段。'),
                    value: diagnostics.detailed,
                    onChanged: (value) =>
                        setState(() => diagnostics.detailed = value),
                  ),
                  TextField(
                    decoration: const InputDecoration(
                      prefixIcon: Icon(Icons.search),
                      hintText: '关键词或 Trace ID',
                    ),
                    onChanged: (text) =>
                        setState(() => _query = text.trim().toLowerCase()),
                  ),
                  Wrap(
                    spacing: 16,
                    children: [
                      DropdownButton<DiagnosticSeverity>(
                        value: _level,
                        hint: const Text('全部级别'),
                        items: [
                          const DropdownMenuItem(child: Text('全部级别')),
                          for (final value in DiagnosticSeverity.values)
                            DropdownMenuItem(
                              value: value,
                              child: Text(value.name.toUpperCase()),
                            ),
                        ],
                        onChanged: (value) => setState(() => _level = value),
                      ),
                      DropdownButton<DiagnosticModule>(
                        value: _module,
                        hint: const Text('全部模块'),
                        items: [
                          const DropdownMenuItem(child: Text('全部模块')),
                          for (final value in DiagnosticModule.values)
                            DropdownMenuItem(
                              value: value,
                              child: Text(value.name),
                            ),
                        ],
                        onChanged: (value) => setState(() => _module = value),
                      ),
                    ],
                  ),
                  Wrap(
                    children: [
                      TextButton(
                        onPressed: enabled ? () => _save(entries, false) : null,
                        child: const Text('复制诊断信息'),
                      ),
                      TextButton(
                        onPressed: enabled ? () => _save(entries, true) : null,
                        child: const Text('导出报告'),
                      ),
                      TextButton(
                        onPressed: _entries.isEmpty ? null : diagnostics.clear,
                        child: const Text('清除全部记录'),
                      ),
                    ],
                  ),
                  if (_loading || _saving) const LinearProgressIndicator(),
                  if (!_loading)
                    Text(
                      entries.isEmpty ? '暂无诊断记录' : '共 ${entries.length} 条记录',
                    ),
                ],
              );
            }
            final entry = entries[index - 1];
            return Card(
              key: ObjectKey(entry.metrics),
              child: ExpansionTile(
                title: Text(
                  '${entry.module.name}.${entry.stage.name} · ${entry.code.name}',
                ),
                subtitle: Text(
                  '${entry.time.toLocal()}  ${entry.level.name.toUpperCase()}\n${entry.traceId}',
                ),
                children: [
                  Padding(
                    padding: const EdgeInsets.all(12),
                    child: SelectableText(entry.line),
                  ),
                ],
              ),
            );
          },
        ),
      ),
    );
  }
}
