import 'package:flutter/services.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../app/school_reconnect_button.dart';
import '../../../core/auth/guest_mode.dart';
import '../../../core/auth/school_auth.dart';
import '../../../core/diagnostics/diagnostics.dart';
import '../../../core/network/official_browser.dart';
import '../../../core/theme/app_motion.dart';
import '../../../core/theme/app_theme.dart';
import '../../../core/theme/liquid_glass.dart';
import '../../../core/widgets/campus_components.dart';
import '../../../core/widgets/screen.dart';
import '../../../core/widgets/responsive.dart';
import '../../desktop_widgets/data/desktop_widget_bridge.dart';
import '../../desktop_widgets/presentation/desktop_widgets_page.dart';
import '../../theme/data/theme_preferences.dart';
import '../../theme/presentation/theme_settings_page.dart';
import '../../timetable/presentation/timetable_settings_page.dart';
import '../data/app_updates.dart';
import 'about_app_sheet.dart';
import 'cache_management_page.dart';
import 'diagnostics_page.dart';
import 'privacy_policy_page.dart';
import 'update_prompt.dart';

const _repositoryUrl = String.fromEnvironment(
  'NEUQ_ONE_REPOSITORY_URL',
  defaultValue: 'https://github.com/LTCpond/neuq-one',
);

const _sectionStyle = TextStyle(fontSize: 16, fontWeight: FontWeight.w800);

class ProfilePage extends ConsumerStatefulWidget {
  const ProfilePage({super.key});

  @override
  ConsumerState<ProfilePage> createState() => _ProfilePageState();
}

class _ProfilePageState extends ConsumerState<ProfilePage> {
  bool _busy = false;
  bool _checkingForUpdate = false;

  Future<void> _run(Future<String?> Function() operation) async {
    if (_busy) return;
    setState(() => _busy = true);
    try {
      final message = await operation();
      if (message != null && mounted) showMessage(context, message);
    } on FormatException catch (error) {
      if (mounted) showMessage(context, error.message);
    } catch (error) {
      diagnostics.record(
        DiagnosticModule.schoolAuth,
        DiagnosticStage.clear,
        error: error,
      );
      if (mounted) showMessage(context, '操作失败，请检查设备设置后重试');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<String?> _openLoginFromGuest() async {
    await ref.read(guestModeProvider.notifier).exit();
    if (mounted) context.go('/login');
    return null;
  }

  Future<void> _forgetCredentials() => _run(() async {
    final deleted = await ref
        .read(schoolSessionProvider.notifier)
        .forgetPassword();
    if (deleted && mounted) ref.invalidate(rememberedSchoolPasswordProvider);
    return deleted ? '已删除本地保存的学号与密码' : null;
  });

  Future<void> _checkForUpdate() async {
    if (_checkingForUpdate) return;
    setState(() => _checkingForUpdate = true);
    try {
      await checkAndPresentAppUpdate(
        context,
        ref.read(appUpdateCoordinatorProvider),
        onChecked: () {
          if (mounted) setState(() => _checkingForUpdate = false);
        },
      );
    } catch (error) {
      diagnostics.record(
        DiagnosticModule.updates,
        DiagnosticStage.initialize,
        error: error,
      );
      if (mounted) showMessage(context, '检查更新失败，请稍后重试');
    } finally {
      if (mounted && _checkingForUpdate) {
        setState(() => _checkingForUpdate = false);
      }
    }
  }

  void _openSettings(Widget page) => Navigator.of(
    context,
    rootNavigator: true,
  ).push<void>(MaterialPageRoute(builder: (_) => page));

  @override
  Widget build(BuildContext context) {
    final appearance = ref.watch(themePreferencesProvider).value;
    final themeSummary = appearance == null
        ? null
        : '${appearance.preset.label} · ${themeModeLabel(appearance.mode)}';
    final connection = ref.watch(schoolConnectionProvider);
    final remembered = ref.watch(rememberedSchoolPasswordProvider);
    final installedVersion = ref.watch(installedAppVersionProvider);
    final availableUpdate = ref.watch(availableAppUpdateProvider).value;
    final developmentBuild = ref.watch(androidDebugBuildProvider);
    final colors = Theme.of(context).colorScheme;
    final dark = colors.brightness == Brightness.dark;
    final window = CampusWindow.of(context);
    final split = window.hasPanes;
    final tablet = window.hasRail;
    final admissionYear = split
        ? ref.watch(
            schoolSessionProvider.select((value) => value.value?.admissionYear),
          )
        : null;
    final header = _ProfileHeader(
      key: const ValueKey('profile-account-header'),
      standalone: split,
      connection: DataPanel(
        value: connection,
        retry: () => ref.invalidate(schoolConnectionProvider),
        builder: (status) => _AccountCard(
          status: status,
          admissionYear: admissionYear,
          onReconnect:
              !_busy &&
                  (status == SchoolConnection.restoring ||
                      status == SchoolConnection.expired ||
                      status == SchoolConnection.offline ||
                      status == SchoolConnection.unknown)
              ? const SchoolReconnectButton()
              : null,
          loginAction: !_busy && status == SchoolConnection.disconnected
              ? TextButton.icon(
                  onPressed: () => _run(_openLoginFromGuest),
                  style: TextButton.styleFrom(
                    foregroundColor:
                        Theme.of(context).extension<GlassPalette>() == null
                        ? const Color(0xFF293812)
                        : Theme.of(context).colorScheme.primary,
                  ),
                  icon: const Icon(Icons.login_rounded, size: 17),
                  label: const Text('登录学校账号'),
                )
              : null,
          onLogout:
              status != SchoolConnection.unavailable &&
                  status != SchoolConnection.disconnected &&
                  !_busy
              ? () => _run(() async {
                  await ref.read(schoolSessionProvider.notifier).disconnect();
                  return null;
                })
              : null,
        ),
      ),
    );
    Widget cards(List<Widget> children) => CampusCardGrid(
      minCardWidth: MediaQuery.textScalerOf(context).scale(15) > 20 ? 238 : 174,
      maxColumns: tablet ? 3 : 1,
      spacing: tablet ? 10 : 6,
      children: children,
    );
    final sectionGap = tablet ? 18.0 : 6.0;
    final preferences = Padding(
      padding: EdgeInsets.fromLTRB(
        16,
        15,
        16,
        20 + MediaQuery.paddingOf(context).bottom,
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          const Text('偏好设置', style: _sectionStyle),
          const SizedBox(height: 6),
          cards([
            _ProfileTile(
              icon: const Icon(Icons.palette_outlined),
              title: '主题',
              subtitle: themeSummary,
              accent: (colors.primaryContainer, colors.primary),
              onTap: () => _openSettings(const ThemeSettingsPage()),
            ),
            _ProfileTile(
              icon: const Icon(Icons.calendar_month_outlined),
              title: '课表设置',
              subtitle: '课程提醒、考试显示与冲突提醒',
              accent: (colors.primaryContainer, colors.primary),
              onTap: () => _openSettings(const TimetableSettingsPage()),
            ),
            if (supportsDesktopWidgets)
              _ProfileTile(
                icon: const Icon(Icons.widgets_outlined),
                title: '桌面小组件',
                subtitle: '预览 Android 桌面小组件',
                accent: (colors.primaryContainer, colors.primary),
                onTap: () => _openSettings(const DesktopWidgetsPage()),
              ),
          ]),
          SizedBox(height: sectionGap),
          const Text('数据管理', style: _sectionStyle),
          const SizedBox(height: 6),
          cards([
            if (remembered.value == true)
              _ProfileTile(
                icon: const Icon(Icons.lock_reset),
                title: '删除本地保存的学号与密码',
                subtitle: '清除用于自动续登的凭据',
                accent: (colors.errorContainer, colors.onErrorContainer),
                onTap: _busy || remembered.isLoading
                    ? null
                    : _forgetCredentials,
              ),
            _ProfileTile(
              icon: const Icon(Icons.delete_outline),
              title: '缓存管理',
              subtitle: '查看占用并清理公共数据或临时文件',
              accent: dark
                  ? (const Color(0xFF214D3B), const Color(0xFFADE3CA))
                  : (const Color(0xFFDCF2E7), const Color(0xFF288264)),
              onTap: () => _openSettings(const CacheManagementPage()),
            ),
          ]),
          SizedBox(height: sectionGap),
          const Text('关于', style: _sectionStyle),
          const SizedBox(height: 6),
          cards([
            _ProfileTile(
              icon: const Icon(Icons.verified_user_outlined),
              title: '隐私政策',
              accent: dark
                  ? (const Color(0xFF47365F), const Color(0xFFE2CCFF))
                  : (const Color(0xFFE9E1FA), const Color(0xFF744BB4)),
              onTap: () => openPrivacyPolicy(context),
            ),
            _ProfileTile(
              icon: const Icon(Icons.system_update_alt_rounded),
              title: '检查更新',
              subtitle: installedVersion.when(
                data: (version) => '当前版本 v$version',
                loading: () => '正在读取当前版本…',
                error: (_, _) => '无法读取当前版本',
              ),
              accent: (colors.primaryContainer, colors.onPrimaryContainer),
              loadingLabel: _checkingForUpdate ? '正在检查更新' : null,
              trailingLabel: availableUpdate == null
                  ? null
                  : 'v${availableUpdate.latestVersion} 可用',
              onTap: _checkForUpdate,
            ),
            _ProfileTile(
              icon: const Icon(Icons.info_outline),
              title: '关于 NEUQ One',
              subtitle: '免费开源 · 非官方',
              trailingLabel: developmentBuild ? 'DEV' : null,
              accent: dark
                  ? (const Color(0xFF25495A), const Color(0xFFAEE5FA))
                  : (const Color(0xFFDDF0F8), const Color(0xFF267795)),
              onTap: () => showAboutAppSheet(context),
            ),
            _ProfileTile(
              icon: const Icon(Icons.bug_report_outlined),
              title: '诊断信息',
              accent: (colors.primaryContainer, colors.onPrimaryContainer),
              onTap: () => _openSettings(const DiagnosticsPage()),
            ),
            _ProfileTile(
              icon: Image.asset(
                'assets/ui/github.png',
                width: 23,
                height: 22,
                color: dark ? const Color(0xFFD7E2F0) : const Color(0xFF344158),
                excludeFromSemantics: true,
              ),
              title: 'GitHub',
              subtitle: _repositoryUrl.isEmpty ? '发布地址待配置' : '源代码与问题反馈',
              accent: dark
                  ? (const Color(0xFF343F51), const Color(0xFFD7E2F0))
                  : (const Color(0xFFE4E8EF), const Color(0xFF344158)),
              trailing: Icons.open_in_new,
              onTap: _repositoryUrl.isEmpty
                  ? null
                  : () => openOfficialPage(context, _repositoryUrl),
            ),
          ]),
        ],
      ),
    );
    final insets = MediaQuery.paddingOf(context);
    return Scaffold(
      body: CampusContentWidth(
        maxWidth: 1280,
        child: CampusPanes(
          leading: true,
          sideWidth: (width) => (width * .35).clamp(255.0, 440.0),
          gap: 0,
          side: split
              ? Padding(
                  padding: EdgeInsets.fromLTRB(
                    16,
                    insets.top + 16,
                    0,
                    insets.bottom + 16,
                  ),
                  child: LayoutBuilder(
                    builder: (context, constraints) => SingleChildScrollView(
                      key: const PageStorageKey('profile-account-scroll'),
                      primary: false,
                      child: ConstrainedBox(
                        constraints: BoxConstraints(
                          minHeight: constraints.maxHeight,
                        ),
                        child: Center(child: header),
                      ),
                    ),
                  ),
                )
              : null,
          main: ListView(
            key: const PageStorageKey('profile-scroll'),
            padding: split ? EdgeInsets.only(top: insets.top) : EdgeInsets.zero,
            children: [
              if (!split) header,
              if (_busy) const LinearProgressIndicator(minHeight: 2),
              preferences,
            ],
          ),
        ),
      ),
    );
  }
}

class _ProfileHeader extends StatelessWidget {
  const _ProfileHeader({
    super.key,
    required this.connection,
    this.standalone = false,
  });

  final Widget connection;
  final bool standalone;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final glass = theme.extension<GlassPalette>();
    final titleInk = glass != null ? colors.onSurface : Colors.white;
    final subtitleInk = glass != null
        ? colors.onSurfaceVariant
        : const Color(0xFFDCE7FF);
    final overlayStyle = glass != null
        ? (glass.isDark
              ? SystemUiOverlayStyle.light
              : SystemUiOverlayStyle.dark)
        : SystemUiOverlayStyle.light;

    final headerContent = Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Padding(
          padding: EdgeInsets.fromLTRB(
            16,
            standalone ? 20 : MediaQuery.paddingOf(context).top + 20,
            16,
            16,
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                'YOUR CAMPUS. YOUR WAY.',
                style: TextStyle(
                  fontSize: 10,
                  color: subtitleInk,
                  fontWeight: FontWeight.w700,
                  letterSpacing: .5,
                ),
              ),
              const SizedBox(height: 15),
              FittedBox(
                fit: BoxFit.scaleDown,
                alignment: Alignment.centerLeft,
                child: Text.rich(
                  TextSpan(
                    text: 'NEUQ',
                    children: [
                      TextSpan(
                        text: ' One',
                        style: TextStyle(
                          fontSize: 34,
                          fontWeight: FontWeight.w600,
                          color: glass != null ? colors.primary : Colors.white,
                        ),
                      ),
                    ],
                  ),
                  style: TextStyle(
                    fontSize: 48,
                    color: titleInk,
                    height: 1.1,
                    fontWeight: FontWeight.w800,
                  ),
                ),
              ),
              const SizedBox(height: 11),
              Text(
                '个人中心 · 账号与设置',
                style: TextStyle(fontSize: 13, color: subtitleInk),
              ),
            ],
          ),
        ),
        Padding(
          padding: EdgeInsets.fromLTRB(16, 0, 16, standalone ? 16 : 0),
          child: connection,
        ),
      ],
    );

    if (glass != null) {
      final airyHero = AnnotatedRegion<SystemUiOverlayStyle>(
        value: overlayStyle,
        child: Stack(
          children: [
            Positioned(
              right: standalone ? 4 : 0,
              top: standalone ? 4 : 0,
              child: IgnorePointer(
                child: Opacity(
                  opacity: glass.isDark ? .14 : .12,
                  child: Image.asset(
                    'assets/ui/profile-stripes.png',
                    width: 168,
                    height: 212,
                    color: colors.primary,
                    excludeFromSemantics: true,
                  ),
                ),
              ),
            ),
            headerContent,
          ],
        ),
      );
      if (standalone) {
        return LiquidGlassSurface(radius: 22, level: 1, child: airyHero);
      }
      return airyHero;
    }

    final brand = CampusPalette.of(context).brand;
    return Stack(
      children: [
        Positioned.fill(
          bottom: standalone ? 0 : 55,
          child: AnnotatedRegion<SystemUiOverlayStyle>(
            value: overlayStyle,
            child: ClipRRect(
              borderRadius: standalone
                  ? BorderRadius.circular(20)
                  : BorderRadius.zero,
              child: DecoratedBox(
                decoration: BoxDecoration(
                  gradient: LinearGradient(
                    begin: Alignment.topLeft,
                    end: Alignment.bottomRight,
                    colors: [
                      Color.lerp(brand, const Color(0xFF4273F5), .18)!,
                      brand,
                      Color.lerp(brand, const Color(0xFF1538A6), .18)!,
                    ],
                  ),
                ),
                child: Stack(
                  children: [
                    Positioned(
                      right: standalone ? 4 : 0,
                      top: standalone ? 4 : 0,
                      child: Image.asset(
                        'assets/ui/profile-stripes.png',
                        width: 168,
                        height: 212,
                        excludeFromSemantics: true,
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
        headerContent,
      ],
    );
  }
}

class _AccountCard extends StatelessWidget {
  const _AccountCard({
    required this.status,
    required this.onLogout,
    this.onReconnect,
    this.loginAction,
    this.admissionYear,
  });

  final SchoolConnection status;
  final VoidCallback? onLogout;
  final Widget? onReconnect;
  final Widget? loginAction;
  final int? admissionYear;

  @override
  Widget build(BuildContext context) {
    final glass = Theme.of(context).extension<GlassPalette>();
    final colors = Theme.of(context).colorScheme;
    final ink = glass == null ? const Color(0xFF293812) : colors.onSurface;
    final badgeBg = glass == null
        ? const Color(0xFFBEDF50)
        : colors.primary.withValues(alpha: glass.isDark ? .24 : .13);
    final badgeFg = glass == null ? const Color(0xFF354814) : colors.primary;
    final content = Column(
      children: [
        ListTile(
          minTileHeight: 83,
          contentPadding: const EdgeInsets.symmetric(horizontal: 12),
          horizontalTitleGap: 13,
          textColor: ink,
          leading: CampusIconBadge(
            background: badgeBg,
            foreground: badgeFg,
            size: 47,
            child: const Icon(Icons.verified_user_outlined),
          ),
          title: Text(switch (status) {
            SchoolConnection.unavailable => '认证待接入',
            SchoolConnection.disconnected => '未登录',
            _ => '学校身份已验证',
          }, style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w800)),
          subtitle: Padding(
            padding: const EdgeInsets.only(top: 3),
            child: Text(
              switch (status) {
                SchoolConnection.unavailable => '统一身份认证',
                SchoolConnection.disconnected => '游客模式 · 课表与学业需登录后查看',
                SchoolConnection.connected => '教务会话正常',
                SchoolConnection.restoring => '正在自动恢复教务连接',
                SchoolConnection.expired => '教务会话待恢复，正在使用本地数据',
                SchoolConnection.offline => '教务连接失败，正在使用本地数据',
                SchoolConnection.unknown => '教务状态尚未确认',
              },
              style: TextStyle(
                color: glass == null
                    ? const Color(0xFF466020)
                    : colors.onSurfaceVariant,
                fontSize: 12,
              ),
            ),
          ),
          trailing: onLogout == null
              ? null
              : Tooltip(
                  message: '退出统一身份认证',
                  child: TextButton(
                    onPressed: onLogout,
                    style: TextButton.styleFrom(
                      foregroundColor: ink,
                      padding: const EdgeInsets.symmetric(horizontal: 2),
                    ),
                    child: const Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Text('退出'),
                        SizedBox(width: 3),
                        Icon(Icons.logout_rounded, size: 17),
                      ],
                    ),
                  ),
                ),
        ),
        if (admissionYear case final year?)
          Padding(
            padding: const EdgeInsets.fromLTRB(12, 0, 12, 10),
            child: Text('入学年级 · $year 级', style: TextStyle(color: ink)),
          ),
        if (onReconnect case final action?)
          Padding(
            padding: const EdgeInsets.only(bottom: 8),
            child: CampusWindow.of(context).hasPanes && glass == null
                ? OutlinedButtonTheme(
                    data: OutlinedButtonThemeData(
                      style: OutlinedButton.styleFrom(
                        foregroundColor: ink,
                        side: const BorderSide(color: Color(0xFF526D25)),
                      ),
                    ),
                    child: action,
                  )
                : action,
          ),
        if (loginAction case final action?)
          Padding(padding: const EdgeInsets.only(bottom: 8), child: action),
      ],
    );

    if (glass != null) {
      return LiquidGlassSurface(radius: 20, level: 1, child: content);
    }

    return Card(
      color: CampusPalette.of(context).highlight,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(19)),
      clipBehavior: Clip.antiAlias,
      child: content,
    );
  }
}

class _ProfileTile extends StatelessWidget {
  const _ProfileTile({
    required this.icon,
    required this.title,
    required this.accent,
    this.subtitle,
    this.onTap,
    this.trailing = Icons.chevron_right,
    this.loadingLabel,
    this.trailingLabel,
  });

  final Widget icon;
  final String title;
  final (Color, Color) accent;
  final String? subtitle;
  final VoidCallback? onTap;
  final IconData trailing;
  final String? loadingLabel;
  final String? trailingLabel;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final glass = theme.extension<GlassPalette>();
    final badge = CampusIconBadge(
      size: 43,
      background: glass != null
          ? accent.$2.withValues(alpha: glass.isDark ? .20 : .12)
          : accent.$1,
      foreground: accent.$2,
      child: icon,
    );
    final titleText = Text(
      title,
      style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w700),
    );
    final subtitleText = subtitle == null
        ? null
        : Text(
            subtitle!,
            style: TextStyle(fontSize: 11, color: colors.onSurfaceVariant),
          );
    final action = loadingLabel == null ? onTap : null;
    final affordance = loadingLabel == null
        ? trailingLabel == null
              ? Icon(trailing, size: 17, color: colors.onSurfaceVariant)
              : ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: 112),
                  child: Text(
                    trailingLabel!,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: theme.textTheme.labelMedium?.copyWith(
                      color: colors.primary,
                    ),
                  ),
                )
        : SizedBox.square(
            dimension: 17,
            child: CircularProgressIndicator(
              strokeWidth: 2,
              semanticsLabel: loadingLabel,
            ),
          );
    return CampusTapScale(
      enabled: action != null,
      child: Card(
        clipBehavior: Clip.antiAlias,
        child: CampusWindow.of(context).hasRail
            ? InkWell(
                onTap: action,
                child: ConstrainedBox(
                  constraints: const BoxConstraints(minHeight: 118),
                  child: Padding(
                    padding: const EdgeInsets.all(12),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          children: [
                            badge,
                            const SizedBox(width: 8),
                            Expanded(
                              child: Align(
                                alignment: AlignmentDirectional.centerEnd,
                                child: affordance,
                              ),
                            ),
                          ],
                        ),
                        const SizedBox(height: 9),
                        titleText,
                        if (subtitleText != null) ...[
                          const SizedBox(height: 3),
                          subtitleText,
                        ],
                      ],
                    ),
                  ),
                ),
              )
            : ListTile(
                minTileHeight: 67,
                contentPadding: const EdgeInsets.symmetric(horizontal: 12),
                horizontalTitleGap: 12,
                leading: badge,
                title: titleText,
                subtitle: subtitleText,
                trailing: affordance,
                onTap: action,
              ),
      ),
    );
  }
}
