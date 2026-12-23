import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../core/auth/guest_mode.dart';
import '../core/auth/school_auth.dart';
import '../core/database/school_data.dart';
import '../core/diagnostics/diagnostics.dart';
import '../core/network/campus_access/campus_access_providers.dart';
import '../core/network/campus_access/webvpn_session_manager.dart';
import '../features/desktop_widgets/data/desktop_widget_bridge.dart';
import '../features/exams/data/exam_conflict_reminders.dart';
import '../features/profile/data/course_reminders.dart';
import '../features/profile/data/app_updates.dart';
import '../features/theme/data/theme_preferences.dart';
import '../features/timetable/data/schedule_providers.dart';
import '../core/theme/liquid_glass.dart';
import '../core/theme/theme_presets.dart';
import 'router.dart';

class NeuqOneApp extends ConsumerStatefulWidget {
  const NeuqOneApp({super.key});

  @override
  ConsumerState<NeuqOneApp> createState() => _NeuqOneAppState();
}

class _NeuqOneAppState extends ConsumerState<NeuqOneApp> {
  bool _booted = false;
  bool _updateStarted = false;
  static const _schoolResumeInterval = Duration(minutes: 5);
  DateTime? _backgroundedAt;
  late final AppLifecycleListener _lifecycle;
  late final WebVpnSessionManager _webVpn;
  late final CourseReminderService _notifications;
  int _widgetRequest = 0;

  @override
  void initState() {
    super.initState();
    if (supportsDesktopWidgets) {
      desktopWidgetChannel.setMethodCallHandler(_onWidgetMessage);
    }
    _notifications = ref.read(reminderServiceProvider);
    _notifications.onExamConflictTap = () => _openExamNotification().ignore();
    ref.listenManual(
      schoolSessionProvider.select((state) => state.asData?.value?.subject),
      (_, subject) {
        if (subject != null) {
          WidgetsBinding.instance.addPostFrameCallback((_) {
            if (mounted) _openExamNotification().ignore();
          });
        }
      },
      fireImmediately: true,
    );
    ref.listenManual(
      schoolSessionProvider.select((state) => state.asData?.value?.subject),
      (_, subject) {
        if (subject == null) return;
        // A verified school account always wins over a stale guest choice.
        if (ref.read(guestModeProvider).value == true) {
          unawaited(ref.read(guestModeProvider.notifier).exit());
        }
      },
      fireImmediately: true,
    );
    _webVpn = ref.read(webVpnSessionManagerProvider);
    final state = WidgetsBinding.instance.lifecycleState;
    _setCampusForeground(state == null || state == AppLifecycleState.resumed);
    _lifecycle = AppLifecycleListener(
      onHide: _recordBackgroundTime,
      onPause: _recordBackgroundTime,
      onResume: () {
        _setCampusForeground(true);
        ref.invalidate(scheduleClockProvider);
        ref.invalidate(examConflictWakeProvider);
        _openExamNotification().ignore();
        final session = ref.read(schoolSessionProvider).asData?.value;
        final backgroundedAt = _backgroundedAt;
        _backgroundedAt = null;
        if (session != null) _resumeSchool(session, backgroundedAt).ignore();
        final reminders = ref.read(reminderSyncProvider).asData?.value;
        if (session != null || reminders?.condition != ReminderCondition.off) {
          ref.invalidate(reminderSyncProvider);
        }
        _startUpdateCheck();
      },
    );
  }

  Future<void> _openExamNotification() async {
    if (!_booted) return;
    final subject = ref.read(schoolSessionProvider).asData?.value?.subject;
    if (subject == null) return;
    try {
      final payload = await _notifications.takeExamConflictTap();
      if (!mounted ||
          payload == null ||
          ref.read(schoolSessionProvider).asData?.value?.subject != subject ||
          ref.read(schoolNetworkBoundaryProvider).signingOut) {
        return;
      }
      final location = examConflictNotificationLocation(
        payload,
        subject,
        ++_widgetRequest,
      );
      if (location != null) ref.read(routerProvider).go(location.toString());
    } on Object {
      // Existing in-app routes remain available when the plugin is unavailable.
    }
  }

  Future<void> _onWidgetMessage(MethodCall call) async {
    if (!_booted || call.method != 'navigationAvailable' || !mounted) return;
    final subject = ref.read(schoolSessionProvider).asData?.value?.subject;
    if (subject == null) return;
    try {
      final target = await desktopWidgetChannel
          .invokeMapMethod<Object?, Object?>('takeNavigation');
      if (!mounted ||
          target == null ||
          ref.read(schoolSessionProvider).asData?.value?.subject != subject ||
          ref.read(schoolNetworkBoundaryProvider).signingOut) {
        return;
      }
      final location = desktopWidgetLocation(target, ++_widgetRequest);
      if (location != null) ref.read(routerProvider).go(location.toString());
    } on PlatformException {
      // The regular app route remains available if the widget state expired.
    }
  }

  void _recordBackgroundTime() {
    _setCampusForeground(false);
    _backgroundedAt ??= ref.read(schoolSessionClockProvider)();
  }

  void _setCampusForeground(bool foreground) {
    _webVpn.setForeground(foreground);
    ref.read(campusAccessClientProvider).setForeground(foreground);
  }

  bool get _isForeground =>
      mounted &&
      WidgetsBinding.instance.lifecycleState == AppLifecycleState.resumed;

  Future<void> _resumeSchool(
    SchoolSession session,
    DateTime? backgroundedAt,
  ) async {
    final status = ref.read(schoolSessionStatusProvider);
    final now = ref.read(schoolSessionClockProvider)();
    if (status.subject == session.subject &&
        status.health == SchoolSessionHealth.connected &&
        (backgroundedAt == null ||
            now.difference(backgroundedAt) < _schoolResumeInterval)) {
      ref.invalidate(schoolRefreshProvider(SchoolDataSet.timetable));
      return;
    }
    if (status.subject == session.subject &&
        status.health == SchoolSessionHealth.restoring) {
      return;
    }
    try {
      final recovered = await ref
          .read(schoolSessionProvider.notifier)
          .recoverSession(
            trigger: SchoolRecoveryTrigger.foreground,
            isForeground: () => _isForeground,
          );
      if (recovered && _isForeground) ref.read(refreshSchoolDataProvider)();
    } on SchoolRequestFailure {
      // The client publishes connection status and retry eligibility.
    } catch (error) {
      diagnostics.record(
        DiagnosticModule.schoolAuth,
        DiagnosticStage.foregroundRecovery,
        error: error,
      );
    }
  }

  void _startUpdateCheck() {
    if (!mounted ||
        !_booted ||
        _updateStarted ||
        kIsWeb ||
        ref.read(androidDebugBuildProvider) ||
        (defaultTargetPlatform != TargetPlatform.android &&
            defaultTargetPlatform != TargetPlatform.iOS)) {
      return;
    }
    final lifecycle = WidgetsBinding.instance.lifecycleState;
    if (lifecycle != null && lifecycle != AppLifecycleState.resumed) return;
    _updateStarted = true;
    try {
      // The shared service records asynchronous failures.
      ref.read(appUpdateCoordinatorProvider).checkAtStartup().ignore();
    } catch (error) {
      diagnostics.record(
        DiagnosticModule.updates,
        DiagnosticStage.initialize,
        error: error,
      );
    }
  }

  @override
  void dispose() {
    if (supportsDesktopWidgets) desktopWidgetChannel.setMethodCallHandler(null);
    _notifications.onExamConflictTap = null;
    _lifecycle.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    ref.watch(desktopWidgetSyncProvider);
    if (supportsDesktopWidgets) ref.watch(desktopWidgetAppearanceProvider);
    ref.watch(examConflictReminderSyncProvider);
    if (!_booted) {
      // Wait for both the school session and the persisted guest choice before
      // revealing the shell, so a guest start never flashes the login page.
      final sessionLoading = ref.watch(
        schoolSessionProvider.select((session) => session.isLoading),
      );
      final guestLoading = ref.watch(
        guestModeProvider.select((guest) => guest.isLoading),
      );
      _booted = !(sessionLoading || guestLoading);
    }
    final appearance =
        ref.watch(themePreferencesProvider).value ?? const ThemePreferences();
    final developmentBuild = ref.watch(androidDebugBuildProvider);
    final theme = appearance.buildTheme;
    final title = developmentBuild ? 'NEUQ One Dev' : 'NEUQ One';
    if (!_booted) {
      // Wait for both the school session and the persisted guest choice before
      // creating the router, so the initial tab already reflects the access
      // mode and a guest start never flashes the login page.
      return MaterialApp(
        title: title,
        debugShowCheckedModeBanner: false,
        locale: const Locale('zh', 'CN'),
        supportedLocales: const [Locale('zh', 'CN')],
        localizationsDelegates: GlobalMaterialLocalizations.delegates,
        theme: theme(Brightness.light),
        darkTheme: theme(Brightness.dark),
        highContrastTheme: appearance.preset == liquidGlassPreset
            ? theme(Brightness.light, highContrast: true)
            : null,
        highContrastDarkTheme: appearance.preset == liquidGlassPreset
            ? theme(Brightness.dark, highContrast: true)
            : null,
        themeMode: appearance.mode,
        themeAnimationDuration: const Duration(milliseconds: 300),
        themeAnimationCurve: Curves.easeInOutCubic,
        builder: glassEnvironment,
        home: const Scaffold(
          body: Center(
            child: CircularProgressIndicator(semanticsLabel: '正在恢复登录状态'),
          ),
        ),
      );
    }
    if (!developmentBuild && !_updateStarted) {
      WidgetsBinding.instance.addPostFrameCallback((_) => _startUpdateCheck());
    }
    ref.listen(reminderSyncProvider, (_, _) {});
    return MaterialApp.router(
      title: title,
      debugShowCheckedModeBanner: false,
      locale: const Locale('zh', 'CN'),
      supportedLocales: const [Locale('zh', 'CN')],
      localizationsDelegates: GlobalMaterialLocalizations.delegates,
      theme: theme(Brightness.light),
      darkTheme: theme(Brightness.dark),
      highContrastTheme: appearance.preset == liquidGlassPreset
          ? theme(Brightness.light, highContrast: true)
          : null,
      highContrastDarkTheme: appearance.preset == liquidGlassPreset
          ? theme(Brightness.dark, highContrast: true)
          : null,
      themeMode: appearance.mode,
      themeAnimationDuration: const Duration(milliseconds: 300),
      themeAnimationCurve: Curves.easeInOutCubic,
      builder: glassEnvironment,
      routerConfig: ref.watch(routerProvider),
    );
  }
}
