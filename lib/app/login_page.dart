import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../core/auth/guest_mode.dart';
import '../core/auth/school_auth.dart';
import '../core/network/official_browser.dart';
import '../core/theme/app_theme.dart';
import '../features/profile/presentation/about_app_sheet.dart';
import '../features/profile/presentation/privacy_policy_page.dart';
import 'login_motion.dart';
import 'school_login_form.dart';

class LoginPage extends ConsumerStatefulWidget {
  const LoginPage({super.key});

  @override
  ConsumerState<LoginPage> createState() => _LoginPageState();
}

class _LoginPageState extends ConsumerState<LoginPage>
    with SingleTickerProviderStateMixin {
  late final _entrance = AnimationController(
    vsync: this,
    duration: loginEntranceDuration,
    animationBehavior: AnimationBehavior.preserve,
  );
  bool _entranceStarted = false;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (loginMotionDisabled(context)) {
      if (!_entrance.isCompleted) _entrance.value = 1;
    } else if (!_entranceStarted) {
      _entrance.forward();
    }
    _entranceStarted = true;
  }

  @override
  void dispose() {
    _entrance.dispose();
    super.dispose();
  }

  Future<void> _enterGuest() async {
    await ref.read(guestModeProvider.notifier).enter();
  }

  @override
  Widget build(BuildContext context) {
    final session = ref.watch(schoolSessionProvider);
    final repository = ref.watch(schoolAuthRepositoryProvider);
    final theme = Theme.of(context);
    final palette = LoginPalette.of(context);
    final dark = theme.brightness == Brightness.dark;
    final keyboardVisible = MediaQuery.viewInsetsOf(context).bottom > 0;

    return AnnotatedRegion<SystemUiOverlayStyle>(
      value: SystemUiOverlayStyle(
        statusBarColor: Colors.transparent,
        statusBarBrightness: theme.brightness,
        statusBarIconBrightness: dark ? Brightness.light : Brightness.dark,
        systemNavigationBarColor: palette.background,
        systemNavigationBarDividerColor: palette.background,
        systemNavigationBarIconBrightness: dark
            ? Brightness.light
            : Brightness.dark,
      ),
      child: Scaffold(
        backgroundColor: palette.background,
        body: SafeArea(
          child: LayoutBuilder(
            builder: (context, constraints) {
              final horizontal = 28.0;
              final compact = constraints.maxHeight < 700;
              final vertical = keyboardVisible ? 16.0 : (compact ? 20.0 : 28.0);
              return Padding(
                padding: EdgeInsets.fromLTRB(
                  horizontal,
                  vertical,
                  horizontal,
                  vertical,
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Expanded(
                      child: LayoutBuilder(
                        builder: (context, area) => SingleChildScrollView(
                          keyboardDismissBehavior:
                              ScrollViewKeyboardDismissBehavior.onDrag,
                          child: ConstrainedBox(
                            constraints: BoxConstraints(
                              minHeight: area.maxHeight,
                            ),
                            child: Center(
                              child: ConstrainedBox(
                                constraints: const BoxConstraints(
                                  maxWidth: 480,
                                ),
                                child: Column(
                                  mainAxisSize: MainAxisSize.min,
                                  crossAxisAlignment:
                                      CrossAxisAlignment.stretch,
                                  children: [
                                    LoginReveal(
                                      progress: loginPhase(_entrance, 0, 300),
                                      child: _Header(
                                        palette: palette,
                                        restoreFailed: session.hasError,
                                      ),
                                    ),
                                    SizedBox(height: compact ? 20 : 34),
                                    LoginReveal(
                                      progress: loginPhase(_entrance, 100, 500),
                                      child: _buildForm(
                                        session: session,
                                        repository: repository,
                                        palette: palette,
                                        compact: compact,
                                      ),
                                    ),
                                    SizedBox(height: compact ? 4 : 10),
                                    LoginReveal(
                                      progress: loginPhase(_entrance, 160, 560),
                                      child: TextButton(
                                        onPressed: session.isLoading
                                            ? null
                                            : _enterGuest,
                                        style: TextButton.styleFrom(
                                          foregroundColor:
                                              palette.secondaryAction,
                                          minimumSize: const Size(48, 48),
                                          padding: const EdgeInsets.symmetric(
                                            horizontal: 8,
                                            vertical: 12,
                                          ),
                                          textStyle: const TextStyle(
                                            fontSize: 15,
                                            fontWeight: FontWeight.w600,
                                          ),
                                        ),
                                        child: const Text('暂不登录，直接使用'),
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                            ),
                          ),
                        ),
                      ),
                    ),
                    if (!keyboardVisible) ...[
                      SizedBox(height: compact ? 12 : 24),
                      Center(
                        child: ConstrainedBox(
                          constraints: const BoxConstraints(maxWidth: 480),
                          child: LoginReveal(
                            progress: loginPhase(_entrance, 200, 600),
                            child: _Footer(palette: palette, compact: compact),
                          ),
                        ),
                      ),
                    ],
                  ],
                ),
              );
            },
          ),
        ),
      ),
    );
  }

  Widget _buildForm({
    required AsyncValue<SchoolSession?> session,
    required SchoolAuthRepository repository,
    required LoginPalette palette,
    required bool compact,
  }) {
    if (!repository.available) {
      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(
            '此平台暂不支持应用内登录',
            style: TextStyle(
              fontSize: 17,
              fontWeight: FontWeight.w700,
              color: palette.title,
            ),
          ),
          const SizedBox(height: 8),
          Text(
            '可在系统浏览器使用学校门户，或先以游客身份浏览校园服务。',
            style: TextStyle(
              fontSize: 14,
              height: 1.5,
              color: palette.subtitle,
            ),
          ),
          const SizedBox(height: 18),
          SizedBox(
            height: 48,
            child: OutlinedButton(
              onPressed: () =>
                  openOfficialPage(context, 'https://eone.neuq.edu.cn/'),
              style: OutlinedButton.styleFrom(
                foregroundColor: palette.title,
                side: BorderSide(color: palette.fieldBorder),
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(10),
                ),
              ),
              child: const Text('打开学校门户'),
            ),
          ),
        ],
      );
    }
    return SchoolLoginForm(
      standalone: true,
      compact: compact,
      canRememberPassword: repository.canRememberPassword,
      canSubmit: !session.isLoading,
      onSubmit: (credentials, rememberPassword) async {
        await ref
            .read(schoolSessionProvider.notifier)
            .signIn(credentials, rememberPassword: rememberPassword);
        if (mounted) await ref.read(guestModeProvider.notifier).exit();
      },
    );
  }
}

class _Header extends StatelessWidget {
  const _Header({required this.palette, required this.restoreFailed});

  final LoginPalette palette;
  final bool restoreFailed;

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      Semantics(
        header: true,
        child: Text(
          'NEUQ One',
          style: TextStyle(
            fontSize: 36,
            height: 1.08,
            fontWeight: FontWeight.w800,
            letterSpacing: -0.9,
            color: palette.brand,
          ),
        ),
      ),
      const SizedBox(height: 14),
      Text(
        '使用学校统一身份认证账号登录',
        style: TextStyle(fontSize: 15, height: 1.5, color: palette.subtitle),
      ),
      if (restoreFailed) ...[
        const SizedBox(height: 10),
        Text(
          '暂时无法恢复上次登录，请重新登录。',
          style: TextStyle(
            fontSize: 12.5,
            height: 1.45,
            color: Theme.of(context).colorScheme.error,
          ),
        ),
      ],
    ],
  );
}

class _Footer extends StatelessWidget {
  const _Footer({required this.palette, required this.compact});

  final LoginPalette palette;
  final bool compact;

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      Text(
        '直连学校认证系统，不经过第三方服务器',
        textAlign: TextAlign.center,
        style: TextStyle(fontSize: 12, height: 1.5, color: palette.footer),
      ),
      SizedBox(height: compact ? 4 : 5),
      Text(
        '独立开发的非官方校园应用',
        textAlign: TextAlign.center,
        style: TextStyle(fontSize: 12, height: 1.5, color: palette.footer),
      ),
      SizedBox(height: compact ? 2 : 6),
      Row(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          _FooterLink(
            label: '隐私政策',
            palette: palette,
            onTap: () => openPrivacyPolicy(context),
          ),
          Text('·', style: TextStyle(fontSize: 12, color: palette.divider)),
          _FooterLink(
            label: '关于应用',
            palette: palette,
            onTap: () => showAboutAppSheet(context),
          ),
        ],
      ),
    ],
  );
}

class _FooterLink extends StatelessWidget {
  const _FooterLink({
    required this.label,
    required this.palette,
    required this.onTap,
  });

  final String label;
  final LoginPalette palette;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => TextButton(
    onPressed: onTap,
    style: TextButton.styleFrom(
      foregroundColor: palette.link,
      minimumSize: const Size(44, 44),
      padding: const EdgeInsets.symmetric(horizontal: 6),
      textStyle: const TextStyle(fontSize: 12.5, fontWeight: FontWeight.w500),
      tapTargetSize: MaterialTapTargetSize.padded,
    ),
    child: Text(label),
  );
}
