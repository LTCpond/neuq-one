import 'package:material_ui/material_ui.dart';

import '../../../core/widgets/responsive.dart';
import '../data/privacy_policy.dart';

/// Opens the bundled privacy policy. The page is local and does not require a
/// school session, so it is shared by the login page and the profile page.
Future<void> openPrivacyPolicy(BuildContext context) => Navigator.of(
  context,
  rootNavigator: true,
).push<void>(MaterialPageRoute(builder: (_) => const PrivacyPolicyPage()));

class PrivacyPolicyPage extends StatelessWidget {
  const PrivacyPolicyPage({super.key});

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final body = TextStyle(
      fontSize: 14.5,
      height: 1.7,
      color: colors.onSurface,
    );
    final muted = TextStyle(
      fontSize: 12.5,
      height: 1.6,
      color: colors.onSurfaceVariant,
    );
    return Scaffold(
      appBar: AppBar(title: const Text('隐私政策')),
      body: CampusContentWidth(
        maxWidth: 720,
        child: SelectionArea(
          child: ListView(
            padding: EdgeInsets.fromLTRB(
              20,
              4,
              20,
              28 + MediaQuery.paddingOf(context).bottom,
            ),
            children: [
              Text(privacyPolicyTitle, style: theme.textTheme.headlineSmall),
              const SizedBox(height: 10),
              Text('更新日期：$privacyPolicyUpdatedAt', style: muted),
              const SizedBox(height: 2),
              Text('生效日期：$privacyPolicyEffectiveAt', style: muted),
              const SizedBox(height: 20),
              for (final paragraph in privacyPolicyIntro) ...[
                Text(paragraph, style: body),
                const SizedBox(height: 10),
              ],
              for (final block in privacyPolicyBlocks)
                _PolicyBlockView(block: block, body: body),
            ],
          ),
        ),
      ),
    );
  }
}

class _PolicyBlockView extends StatelessWidget {
  const _PolicyBlockView({required this.block, required this.body});

  final PrivacyPolicyBlock block;
  final TextStyle body;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    switch (block.style) {
      case PrivacyPolicyBlockStyle.section:
        return Padding(
          padding: const EdgeInsets.only(top: 22, bottom: 8),
          child: Semantics(
            header: true,
            child: Text(
              block.text,
              style: theme.textTheme.titleMedium?.copyWith(fontSize: 16.5),
            ),
          ),
        );
      case PrivacyPolicyBlockStyle.subheading:
        return Padding(
          padding: const EdgeInsets.only(top: 12, bottom: 6),
          child: Text(
            block.text,
            style: const TextStyle(fontSize: 14.5, fontWeight: FontWeight.w700),
          ),
        );
      case PrivacyPolicyBlockStyle.body:
        return Padding(
          padding: const EdgeInsets.only(bottom: 9),
          child: Text(block.text, style: body),
        );
      case PrivacyPolicyBlockStyle.bullet:
        return Padding(
          padding: const EdgeInsets.only(left: 4, bottom: 7),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text('·', style: body.copyWith(color: colors.onSurfaceVariant)),
              const SizedBox(width: 8),
              Expanded(child: Text(block.text, style: body)),
            ],
          ),
        );
      case PrivacyPolicyBlockStyle.note:
        return Padding(
          padding: const EdgeInsets.only(top: 24),
          child: Text(
            block.text,
            style: TextStyle(
              fontSize: 12.5,
              height: 1.6,
              color: colors.onSurfaceVariant,
            ),
          ),
        );
    }
  }
}
