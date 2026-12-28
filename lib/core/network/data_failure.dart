import 'dart:async';
import 'dart:io';

import 'package:http/http.dart' as http;

import '../diagnostics/diagnostics.dart';
import 'neuq_client.dart';
import 'public_data_client.dart';

enum DataFailure implements Exception {
  parse('无法解析', DiagnosticCode.invalidData),
  network('检查教务连接', DiagnosticCode.network),
  timeout('检查教务连接（请求超时）', DiagnosticCode.timeout),
  authentication('重新连接教务', DiagnosticCode.sessionExpired),
  account('教务账号不一致，请重新连接教务', DiagnosticCode.differentAccount),
  verification('学校要求额外验证，请打开官方教务', DiagnosticCode.verificationRequired),
  unsupported('学校登录流程暂不受支持，请打开官方教务', DiagnosticCode.unsupportedLogin),
  restricted('教务限制访问', DiagnosticCode.rejected),
  notOpen('教务暂未开放此查询', DiagnosticCode.rejected),
  rateLimited('请求过于频繁，请稍后再试', DiagnosticCode.rateLimited),
  cacheRead('本地数据读取失败', DiagnosticCode.cacheRead),
  cacheWrite('本地数据保存失败', DiagnosticCode.cacheWrite),
  cancelled('操作已取消', DiagnosticCode.recoveryCancelled),
  unavailable('资源暂不可用', DiagnosticCode.missingResource),
  unexpected('处理数据时出现异常', DiagnosticCode.unexpected);

  const DataFailure(this.label, this.code);
  final String label;
  final DiagnosticCode code;
  bool get reconnect =>
      this == network ||
      this == timeout ||
      this == authentication ||
      this == account;
  String get publicLabel => switch (this) {
    network => '请检查网络连接',
    timeout => '请求超时，请检查网络连接',
    restricted => '服务限制访问',
    _ => label,
  };
  static DataFailure of(Object? error) => switch (error) {
    DataFailure value => value,
    SchoolRequestFailure.expired ||
    SchoolRequestFailure.sessionRejected ||
    SchoolRequestFailure.invalidCredentials => authentication,
    SchoolRequestFailure.differentAccount => account,
    SchoolRequestFailure.denied => restricted,
    SchoolRequestFailure.notOpen => notOpen,
    SchoolRequestFailure.rateLimited => rateLimited,
    SchoolRequestFailure.verificationRequired => verification,
    SchoolRequestFailure.unsupportedLogin => unsupported,
    SchoolRequestFailure.cancelled => cancelled,
    SchoolRequestFailure.timeout || TimeoutException() => timeout,
    SchoolRequestFailure.unavailable ||
    SocketException() ||
    HttpException() ||
    HandshakeException() ||
    http.ClientException() => network,
    FormatException() || TypeError() => parse,
    FileSystemException() => cacheRead,
    PublicDataException(:final code) => switch (code) {
      DiagnosticCode.invalidData || DiagnosticCode.responseTooLarge => parse,
      DiagnosticCode.rateLimited => rateLimited,
      DiagnosticCode.rejected => restricted,
      DiagnosticCode.missingResource => unavailable,
      DiagnosticCode.timeout ||
      DiagnosticCode.connectionTimeout ||
      DiagnosticCode.downloadDeadline ||
      DiagnosticCode.readIdleTimeout ||
      DiagnosticCode.responseTimeout => timeout,
      _ => network,
    },
    _ => unexpected,
  };
}
