import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../../core/network/official_browser.dart';
import '../../../core/theme/liquid_glass.dart';
import '../data/app_updates.dart';

const aboutAppWebsite = 'https://neuq.one';
const aboutAppRepository = 'https://github.com/LTCpond/neuq-one';
const aboutAppIssues = 'https://github.com/LTCpond/neuq-one/issues';
const aboutAppLicense = 'https://github.com/LTCpond/neuq-one/blob/main/LICENSE';

/// Shared about sheet for the login page and the profile page. It stays a
/// modal sheet so both entry points present the same information without
/// requiring a school session.
Future<void> showAboutAppSheet(BuildContext context) {
  final isGlass = Theme.of(context).extension<GlassPalette>() != null;
  return showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    useSafeArea: true,
    showDragHandle: !isGlass,
    backgroundColor: glassModalSheetBackground(context),
    barrierColor: glassModalBarrierColor(context),
    builder: (_) =>
        LiquidGlassSheet(showDragHandle: isGlass, child: const AboutAppSheet()),
  );
}

class AboutAppSheet extends ConsumerWidget {
  const AboutAppSheet({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final version = ref.watch(installedAppVersionProvider);
    final developmentBuild = ref.watch(androidDebugBuildProvider);
    return SafeArea(
      top: false,
      child: ConstrainedBox(
        constraints: BoxConstraints(
          maxHeight: MediaQuery.sizeOf(context).height * .86,
        ),
        child: SingleChildScrollView(
          padding: EdgeInsets.fromLTRB(
            20,
            0,
            20,
            24 + MediaQuery.viewInsetsOf(context).bottom,
          ),
          child: Center(
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 520),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Row(
                    children: [
                      Expanded(
                        child: Text(
                          developmentBuild
                              ? '关于 NEUQ One · DEV'
                              : '关于 NEUQ One',
                          style: theme.textTheme.titleLarge,
                        ),
                      ),
                      IconButton(
                        tooltip: '关闭',
                        onPressed: () => Navigator.pop(context),
                        icon: const Icon(Icons.close),
                      ),
                    ],
                  ),
                  const SizedBox(height: 4),
                  Text(
                    'NEUQ One 是面向东北大学秦皇岛分校学生的非官方开源校园工作台，'
                    '提供课表、学业、校园服务与个人设置等能力。',
                    style: TextStyle(
                      fontSize: 14,
                      height: 1.65,
                      color: colors.onSurfaceVariant,
                    ),
                  ),
                  const SizedBox(height: 18),
                  _AboutTile(
                    icon: Icons.info_outline,
                    title: '当前版本',
                    value: version.when(
                      data: (value) => 'v$value',
                      loading: () => '正在读取…',
                      error: (_, _) => '无法读取',
                    ),
                  ),
                  _AboutTile(
                    icon: Icons.language,
                    title: '官方网站',
                    value: aboutAppWebsite,
                    onTap: () => openOfficialPage(context, aboutAppWebsite),
                  ),
                  _AboutTile(
                    icon: Icons.code,
                    title: 'GitHub 开源仓库',
                    value: aboutAppRepository,
                    onTap: () => openOfficialPage(context, aboutAppRepository),
                  ),
                  _AboutTile(
                    icon: Icons.bug_report_outlined,
                    title: '问题反馈',
                    value: aboutAppIssues,
                    onTap: () => openOfficialPage(context, aboutAppIssues),
                  ),
                  _AboutTile(
                    icon: Icons.description_outlined,
                    title: '开源许可证',
                    value: 'MIT License',
                    onTap: () => openOfficialPage(context, aboutAppLicense),
                  ),
                  const SizedBox(height: 18),
                  Text(
                    '本项目原创源码采用 MIT 许可证开源，依赖项目遵循各自的许可证。',
                    style: TextStyle(
                      fontSize: 12.5,
                      height: 1.6,
                      color: colors.onSurfaceVariant,
                    ),
                  ),
                  const SizedBox(height: 10),
                  Text(
                    'NEUQ One 为独立开发的非官方开源校园应用，与东北大学及东北大学秦皇岛分校无隶属关系。',
                    style: TextStyle(
                      fontSize: 12.5,
                      height: 1.6,
                      color: colors.onSurfaceVariant,
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _AboutTile extends StatelessWidget {
  const _AboutTile({
    required this.icon,
    required this.title,
    required this.value,
    this.onTap,
  });

  final IconData icon;
  final String title;
  final String value;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    return ListTile(
      contentPadding: EdgeInsets.zero,
      leading: Icon(icon, color: colors.onSurfaceVariant),
      title: Text(
        title,
        style: const TextStyle(fontSize: 14.5, fontWeight: FontWeight.w600),
      ),
      subtitle: Text(
        value,
        maxLines: 2,
        overflow: TextOverflow.ellipsis,
        style: TextStyle(fontSize: 12, color: colors.onSurfaceVariant),
      ),
      trailing: onTap == null ? null : const Icon(Icons.open_in_new, size: 18),
      onTap: onTap,
    );
  }
}
