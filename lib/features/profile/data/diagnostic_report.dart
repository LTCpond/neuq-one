import 'dart:convert';
import 'dart:io';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/services.dart';

import '../../../core/diagnostics/diagnostics.dart';
import '../../../core/storage/picker_cache.dart';

const _channel = MethodChannel('org.neuqone.neuq_one/app_version');
final _safeLabel = RegExp(r'^[A-Za-z0-9_.,+() -]{1,64}$');
String _label(String? value) =>
    value != null && _safeLabel.hasMatch(value) ? value : '未知';

Future<String> diagnosticReport(List<DiagnosticEntry> entries) async {
  String? version;
  Map<String, String>? device;
  try {
    version = await _channel.invokeMethod<String>('getVersion');
    device = await _channel.invokeMapMethod<String, String>(
      'getDiagnosticEnvironment',
    );
  } catch (error, stack) {
    diagnostics.record(
      DiagnosticModule.application,
      DiagnosticStage.export,
      error: error,
      stack: stack,
    );
  }
  final environment = {
    'appVersion': _label(version),
    'platform': Platform.operatingSystem,
    'systemVersion': _label(device?['system']),
    'model': _label(device?['model']),
  };
  return [
    jsonEncode(environment),
    ...entries.map((entry) => entry.line),
  ].join('\n');
}

Future<bool> saveDiagnosticReport(List<DiagnosticEntry> entries) async {
  final report = await diagnosticReport(entries);
  return await pickerCache.run(
        () => FilePicker.saveFile(
          dialogTitle: '导出诊断报告',
          fileName: 'neuq-one-diagnostics.jsonl',
          mimeType: 'text/plain',
          bytes: utf8.encode(report),
        ),
      ) !=
      null;
}
