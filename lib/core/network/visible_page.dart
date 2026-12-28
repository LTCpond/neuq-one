import 'package:html/dom.dart';

import '../auth/neuq_login_protocol.dart';

String visiblePageText(Document page) {
  for (final node in page.querySelectorAll(
    'script,style,template,noscript,[hidden], [aria-hidden="true"]',
  )) {
    node.remove();
  }
  for (final node in page.querySelectorAll(
    '[style], .hidden, .hide, .d-none',
  )) {
    if (!schoolElementVisible(node)) node.remove();
  }
  return (page.body?.text ?? '').replaceAll(RegExp(r'\s+'), ' ').trim();
}
