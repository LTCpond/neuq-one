import 'dart:ui' as ui;

import 'package:flutter/rendering.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:neuq_one/core/network/campus_access/campus_resource.dart';
import 'package:neuq_one/core/storage/settings.dart';
import 'package:neuq_one/core/theme/app_theme.dart';
import 'package:neuq_one/core/theme/theme_presets.dart';
import 'package:neuq_one/core/theme/liquid_glass.dart';
import 'package:neuq_one/core/widgets/editor.dart';
import 'package:neuq_one/features/grades/domain/plan_completion.dart';
import 'package:neuq_one/features/grades/presentation/plan_completion/plan_progress_card.dart';
import 'package:neuq_one/features/theme/presentation/theme_settings_page.dart';
import 'package:neuq_one/features/services/data/classroom_view_preferences.dart';
import 'package:neuq_one/features/services/domain/classrooms.dart';
import 'package:neuq_one/features/theme/data/theme_preferences.dart';
import 'package:neuq_one/features/timetable/data/timetable_appearance_preferences.dart';
import 'package:neuq_one/features/timetable/domain/timetable_appearance.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  for (final brightness in Brightness.values) {
    testWidgets('Classic settings pixels are unchanged in $brightness', (
      tester,
    ) async {
      final preferences = _ExistingPreferences();
      final boundary = GlobalKey();
      Future<List<int>> capture(bool wrapped) async {
        await tester.pumpWidget(
          ProviderScope(
            overrides: [preferencesProvider.overrideWithValue(preferences)],
            child: RepaintBoundary(
              key: boundary,
              child: MaterialApp(
                theme: appTheme(brightness),
                builder: wrapped ? glassEnvironment : null,
                home: const ThemeSettingsPage(),
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();
        final surface =
            boundary.currentContext!.findRenderObject()!
                as RenderRepaintBoundary;
        final pixels = await tester.runAsync(() async {
          final image = await surface.toImage(pixelRatio: 1);
          try {
            final data = await image.toByteData(
              format: ui.ImageByteFormat.rawRgba,
            );
            return data!.buffer.asUint8List();
          } finally {
            image.dispose();
          }
        });
        return pixels!;
      }

      final original = await capture(false);
      final current = await capture(true);
      expect(current, orderedEquals(original));
    });
  }
  for (final size in [const Size(390, 844), const Size(1024, 768)]) {
    testWidgets('Live glass preference at $size', (tester) async {
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = size;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      final prefs = _ExistingPreferences();
      await tester.pumpWidget(
        ProviderScope(
          overrides: [preferencesProvider.overrideWithValue(prefs)],
          child: Consumer(
            builder: (context, ref, _) {
              final value =
                  ref.watch(themePreferencesProvider).value ??
                  const ThemePreferences();
              return MaterialApp(
                theme: value.preset.build(Brightness.light),
                darkTheme: value.preset.build(Brightness.dark),
                themeMode: value.mode,
                builder: (context, child) => MediaQuery(
                  data: MediaQuery.of(context)
                      .copyWith(disableAnimations: true),
                  child: Builder(
                    builder: (context) => glassEnvironment(context, child),
                  ),
                ),
                home: const ThemeSettingsPage(),
              );
            },
          ),
        ),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('theme-preset-liquid-glass')));
      await tester.pumpAndSettle();
      for (final mode in [ThemeMode.dark, ThemeMode.light]) {
        await tester.tap(find.byKey(ValueKey('theme-mode-${mode.name}')));
        await tester.pumpAndSettle();
        final theme = Theme.of(tester.element(find.byType(ThemeSettingsPage)));
        expect(theme.brightness.name, mode.name);
        final palette = theme.extension<GlassPalette>()!;
        final ink = theme.colorScheme.onSurface.computeLuminance();
        for (final bg in [
          palette.base,
          palette.blue,
          palette.violet,
          palette.mint,
          palette.peach,
          palette.rose,
          palette.lake,
        ]) {
          final luminance = bg.computeLuminance();
          final contrast = ink > luminance
              ? (ink + .05) / (luminance + .05)
              : (luminance + .05) / (ink + .05);
          expect(contrast, greaterThanOrEqualTo(4.5));
        }
      }
      expect(prefs.values['themePresetId'], liquidGlassPreset.id);
    });
  }
  for (final brightness in Brightness.values) {
    testWidgets(
      'Liquid Glass academic progress card uses translucent glass in $brightness',
      (tester) async {
        const report = PlanCompletion(
          credits: PlanProgress(required: 160, completed: 112),
          compulsoryCredits: PlanProgress(required: 110, completed: 88),
          compulsoryCourses: PlanProgress(required: 40, completed: 32),
          internalGpa: 3.85,
          groups: [],
          extraCourses: [],
        );
        await tester.pumpWidget(
          MaterialApp(
            theme: liquidGlassTheme(brightness),
            builder: (context, child) => MediaQuery(
              data: MediaQuery.of(context).copyWith(disableAnimations: true),
              child: Builder(
                builder: (context) => glassEnvironment(context, child),
              ),
            ),
            home: const Scaffold(
              body: Padding(
                padding: EdgeInsets.all(16),
                child: PlanProgressCard(report: report),
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();
        expect(find.byType(LiquidGlassSurface), findsOneWidget);
        expect(find.text('112'), findsOneWidget);
      },
    );

    testWidgets(
      'Liquid Glass modal sheets, dialogs and floating dock use distinct depth layers in $brightness',
      (tester) async {
        expect(GlassLayer.panel.blur, 0);
        expect(GlassLayer.panel.blur, lessThan(GlassLayer.floatingBar.blur));
        expect(GlassLayer.floatingBar.blur, lessThan(GlassLayer.modal.blur));
        expect(GlassLayer.panel.level, lessThan(GlassLayer.floatingBar.level));
        expect(GlassLayer.floatingBar.level, lessThan(GlassLayer.modal.level));

        double? bodyBottomInset;
        await tester.pumpWidget(
          MaterialApp(
            theme: liquidGlassTheme(brightness),
            builder: (context, child) => MediaQuery(
              data: MediaQuery.of(context).copyWith(disableAnimations: true),
              child: Builder(
                builder: (context) => glassEnvironment(context, child),
              ),
            ),
            home: Scaffold(
              extendBody: true,
              body: Builder(
                builder: (context) {
                  bodyBottomInset = MediaQuery.paddingOf(context).bottom;
                  return Center(
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        FilledButton(
                          onPressed: () => showDialog<void>(
                            context: context,
                            barrierColor: glassModalBarrierColor(context),
                            builder: (_) => LiquidGlassDialog(
                              title: const Text('成绩详情'),
                              content: const Text('95 分'),
                              actions: [
                                TextButton(
                                  onPressed: () => Navigator.pop(context),
                                  child: const Text('关闭'),
                                ),
                              ],
                            ),
                          ),
                          child: const Text('打开弹窗'),
                        ),
                        const SizedBox(height: 8),
                        OutlinedButton(
                          onPressed: () => showModalBottomSheet<void>(
                            context: context,
                            backgroundColor: glassModalSheetBackground(context),
                            barrierColor: glassModalBarrierColor(context),
                            builder: (_) => const LiquidGlassSheet(
                              showDragHandle: true,
                              child: Padding(
                                padding: EdgeInsets.all(20),
                                child: Text('课程详情'),
                              ),
                            ),
                          ),
                          child: const Text('打开面板'),
                        ),
                      ],
                    ),
                  );
                },
              ),
              bottomNavigationBar: GlassToolbarSurface(
                child: GlassNavigationIndicator(
                  index: 0,
                  count: 2,
                  child: NavigationBar(
                    selectedIndex: 0,
                    onDestinationSelected: (_) {},
                    destinations: const [
                      NavigationDestination(
                        icon: Icon(Icons.calendar_today),
                        label: '课表',
                      ),
                      NavigationDestination(
                        icon: Icon(Icons.school),
                        label: '学业',
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();

        expect(bodyBottomInset, isNotNull);
        expect(bodyBottomInset!, greaterThanOrEqualTo(70));

        final dockSurface = tester.widget<LiquidGlassSurface>(
          find.byKey(const ValueKey('liquid-glass-floating-dock')),
        );
        expect(dockSurface.layer, GlassLayer.floatingBar);
        expect(
          find.byKey(const ValueKey('liquid-glass-nav-lens')),
          findsOneWidget,
        );

        await tester.tap(find.text('打开弹窗'));
        await tester.pumpAndSettle();
        expect(find.byType(Dialog), findsOneWidget);
        expect(find.text('成绩详情'), findsOneWidget);
        final modalSurfaces = tester
            .widgetList<LiquidGlassSurface>(find.byType(LiquidGlassSurface))
            .where((surface) => surface.layer == GlassLayer.modal);
        expect(modalSurfaces, isNotEmpty);
        // Verify the glass dialog hugs its content instead of stretching full height.
        final dialogRect = tester.getRect(
          find.descendant(
            of: find.byType(Dialog),
            matching: find.byType(LiquidGlassSurface),
          ),
        );
        expect(dialogRect.height, lessThan(260));
        await tester.tap(find.text('关闭'));
        await tester.pumpAndSettle();

        await tester.tap(find.text('打开面板'));
        await tester.pumpAndSettle();
        expect(find.text('课程详情'), findsOneWidget);
        expect(
          tester
              .widgetList<LiquidGlassSurface>(find.byType(LiquidGlassSurface))
              .any((surface) => surface.layer == GlassLayer.modal),
          isTrue,
        );
      },
    );

    testWidgets(
      'Liquid Glass dialogs and popup menus stay translucent frosted glass in $brightness',
      (tester) async {
        final theme = liquidGlassTheme(brightness);
        final glass = theme.extension<GlassPalette>()!;
        expect(glass.fill(4).a, lessThan(.70));
        expect(theme.popupMenuTheme.color!.a, lessThan(.90));
        expect(theme.dialogTheme.backgroundColor!.a, lessThan(.90));
        expect(theme.canvasColor.a, lessThan(.90));

        String? picked;
        await tester.pumpWidget(
          MaterialApp(
            theme: theme,
            builder: (context, child) => MediaQuery(
              data: MediaQuery.of(context).copyWith(disableAnimations: true),
              child: Builder(
                builder: (context) => glassEnvironment(context, child),
              ),
            ),
            home: Scaffold(
              body: Center(
                child: LiquidGlassPopupMenuButton<String>(
                  tooltip: '选择学期',
                  initialValue: 'term-1',
                  position: PopupMenuPosition.under,
                  onSelected: (value) => picked = value,
                  itemBuilder: (_) => const [
                    CheckedPopupMenuItem<String>(
                      value: 'term-1',
                      checked: true,
                      child: Text('2025-2026 秋季'),
                    ),
                    CheckedPopupMenuItem<String>(
                      value: 'term-2',
                      checked: false,
                      child: Text('2025-2026 春季'),
                    ),
                  ],
                  child: const Padding(
                    padding: EdgeInsets.all(12),
                    child: Text('当前学期'),
                  ),
                ),
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();

        await tester.tap(find.byTooltip('选择学期'));
        await tester.pumpAndSettle();

        final springItem = find.widgetWithText(
          CheckedPopupMenuItem<String>,
          '2025-2026 春季',
        );
        expect(springItem, findsOneWidget);
        expect(
          tester
              .widgetList<LiquidGlassSurface>(find.byType(LiquidGlassSurface))
              .any((surface) => surface.layer == GlassLayer.modal),
          isTrue,
        );

        await tester.tap(springItem);
        await tester.pumpAndSettle();
        expect(picked, 'term-2');
      },
    );

    testWidgets(
      'Liquid Glass floating dock supports spring tap flight and horizontal drag scrubbing in $brightness',
      (tester) async {
        var selectedIndex = 0;
        await tester.pumpWidget(
          MaterialApp(
            theme: liquidGlassTheme(brightness),
            home: StatefulBuilder(
              builder: (context, setState) => Scaffold(
                extendBody: true,
                body: const SizedBox.expand(),
                bottomNavigationBar: GlassToolbarSurface(
                  child: GlassNavigationIndicator(
                    index: selectedIndex,
                    count: 3,
                    onSelected: (next) => setState(() => selectedIndex = next),
                    child: NavigationBar(
                      selectedIndex: selectedIndex,
                      onDestinationSelected: (next) =>
                          setState(() => selectedIndex = next),
                      destinations: const [
                        NavigationDestination(
                          icon: Icon(Icons.calendar_today),
                          label: '课表',
                        ),
                        NavigationDestination(
                          icon: Icon(Icons.school),
                          label: '学业',
                        ),
                        NavigationDestination(
                          icon: Icon(Icons.person),
                          label: '我的',
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();

        final lensFinder = find.byKey(const ValueKey('liquid-glass-nav-lens'));
        expect(
          tester.getCenter(lensFinder).dx,
          closeTo(tester.getCenter(find.text('课表')).dx, 2),
        );

        // Simulate realistic human taps (pointer down held across frames before
        // pointer up) repeatedly to ensure the floating dock never unmounts the
        // NavigationBar mid-gesture.
        Future<void> realisticTap(String label) async {
          final gesture = await tester.startGesture(
            tester.getCenter(find.text(label)),
          );
          await tester.pump(const Duration(milliseconds: 60));
          await gesture.up();
          await tester.pumpAndSettle();
        }

        await realisticTap('我的');
        expect(selectedIndex, 2);
        expect(
          tester.getCenter(lensFinder).dx,
          closeTo(tester.getCenter(find.text('我的')).dx, 2),
        );

        await realisticTap('学业');
        expect(selectedIndex, 1);
        expect(
          tester.getCenter(lensFinder).dx,
          closeTo(tester.getCenter(find.text('学业')).dx, 2),
        );

        await realisticTap('课表');
        expect(selectedIndex, 0);
        expect(
          tester.getCenter(lensFinder).dx,
          closeTo(tester.getCenter(find.text('课表')).dx, 2),
        );

        final from = tester.getCenter(find.text('课表'));
        final to = tester.getCenter(find.text('我的'));
        await tester.dragFrom(from, Offset(to.dx - from.dx, 0));
        await tester.pumpAndSettle();
        expect(selectedIndex, 2);
        expect(
          tester.getCenter(lensFinder).dx,
          closeTo(tester.getCenter(find.text('我的')).dx, 2),
        );
      },
    );

    testWidgets(
      'Liquid Glass date and time pickers use opaque high-contrast backgrounds in $brightness',
      (tester) async {
        final theme = liquidGlassTheme(brightness);
        await tester.pumpWidget(
          MaterialApp(
            theme: theme,
            builder: (context, child) => MediaQuery(
              data: MediaQuery.of(context).copyWith(disableAnimations: true),
              child: Builder(
                builder: (context) => glassEnvironment(context, child),
              ),
            ),
            home: Scaffold(
              body: Builder(
                builder: (context) => Column(
                  children: [
                    TextButton(
                      onPressed: () => showDatePicker(
                        context: context,
                        initialDate: DateTime(2026, 12, 28),
                        firstDate: DateTime(2000),
                        lastDate: DateTime(2100),
                      ),
                      child: const Text('选日期'),
                    ),
                    TextButton(
                      onPressed: () => pickCampusTime(context, 9 * 60),
                      child: const Text('选时间'),
                    ),
                  ],
                ),
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();

        double contrastOf(Color bg, Color fg) {
          final a = bg.computeLuminance();
          final b = fg.computeLuminance();
          return a >= b ? (a + .05) / (b + .05) : (b + .05) / (a + .05);
        }

        await tester.tap(find.text('选日期'));
        await tester.pumpAndSettle();
        final dateDialog = tester.widget<Dialog>(find.byType(Dialog));
        expect(dateDialog.backgroundColor, isNotNull);
        expect(dateDialog.backgroundColor!.a, 1.0);
        expect(
          contrastOf(dateDialog.backgroundColor!, theme.colorScheme.onSurface),
          greaterThanOrEqualTo(4.5),
        );
        Navigator.of(tester.element(find.byType(Dialog))).pop();
        await tester.pumpAndSettle();

        await tester.tap(find.text('选时间'));
        await tester.pumpAndSettle();
        final timeDialog = tester.widget<Dialog>(find.byType(Dialog));
        expect(timeDialog.backgroundColor, isNotNull);
        expect(timeDialog.backgroundColor!.a, 1.0);
        expect(
          contrastOf(timeDialog.backgroundColor!, theme.colorScheme.onSurface),
          greaterThanOrEqualTo(4.5),
        );
        Navigator.of(tester.element(find.byType(Dialog))).pop();
        await tester.pumpAndSettle();
      },
    );
  }
  test('NEUQ 默认主题保留原有的全局色和登录色', () {
    final light = defaultThemePreset.build(Brightness.light);
    final dark = defaultThemePreset.build(Brightness.dark);
    expect(light.scaffoldBackgroundColor, const Color(0xFFF4F6FA));
    expect(dark.scaffoldBackgroundColor, const Color(0xFF111720));
    expect(light.extension<LoginPalette>(), LoginPalette.light);
    expect(dark.extension<LoginPalette>(), LoginPalette.dark);
    expect(light.extension<CampusPalette>()?.brand, campusBlue);
    expect(
      dark.extension<CampusPalette>()?.availability,
      const Color(0xFF527EF0),
    );
  });

  test(
    'settings updates preserve preferences from older installations',
    () async {
      final preferences = _ExistingPreferences();
      final original = Map.of(preferences.values);
      final container = ProviderContainer(
        overrides: [preferencesProvider.overrideWithValue(preferences)],
      );
      addTearDown(container.dispose);

      final settings = await container.read(settingsProvider.future);
      final appearance = await container.read(themePreferencesProvider.future);
      expect(appearance.mode, ThemeMode.dark);
      expect(appearance.preset, defaultThemePreset);
      expect(settings.reminderMinutes, 10);
      expect(settings.admissionYear, 2024);

      await container
          .read(themePreferencesProvider.notifier)
          .setMode(ThemeMode.light);
      expect(preferences.values, {...original, 'theme': 'light'});
    },
  );

  test('主题样式与显示模式独立持久化，未知主题回退到默认', () async {
    final preferences = _ExistingPreferences()
      ..values['theme'] = 'invalid'
      ..values['themePresetId'] = 'removed-preset'
      ..values['glassReduceTransparency'] = 'true';
    final overrides = [preferencesProvider.overrideWithValue(preferences)];
    final first = ProviderContainer.test(overrides: overrides);
    final initial = await first.read(themePreferencesProvider.future);
    expect(initial.mode, ThemeMode.system);
    expect(initial.preset, defaultThemePreset);

    final controller = first.read(themePreferencesProvider.notifier);
    await expectLater(
      controller.selectPreset('removed-preset'),
      throwsArgumentError,
    );
    await controller.selectPreset(liquidGlassPreset.id);
    await controller.setMode(ThemeMode.light);
    expect(preferences.values['themePresetId'], liquidGlassPreset.id);
    expect(preferences.values['theme'], 'light');

    final reopened = ProviderContainer.test(overrides: overrides);
    final restored = await reopened.read(themePreferencesProvider.future);
    expect(restored.mode, ThemeMode.light);
    expect(restored.preset, liquidGlassPreset);
    expect(
      restored.buildTheme(Brightness.light).extension<GlassPalette>()!.opaque,
      isFalse,
    );
  });

  test('液态玻璃六色自定义支持持久化、编解码容错和恢复默认', () async {
    expect(GlassBackgroundColors.decode(null), GlassBackgroundColors.defaults);
    expect(GlassBackgroundColors.decode(''), GlassBackgroundColors.defaults);
    expect(
      GlassBackgroundColors.decode('invalid,12345,#ZZZZZZ'),
      GlassBackgroundColors.defaults,
    );

    final preferences = _ExistingPreferences();
    final overrides = [preferencesProvider.overrideWithValue(preferences)];
    final first = ProviderContainer.test(overrides: overrides);
    final controller = first.read(themePreferencesProvider.notifier);
    await controller.selectPreset(liquidGlassPreset.id);
    await controller.setGlassColor(0, const Color(0xFFFF4081));
    await controller.setGlassColor(5, const Color(0xFF00BCD4));
    await controller.setMode(ThemeMode.light);

    final reopened = ProviderContainer.test(overrides: overrides);
    final restored = await reopened.read(themePreferencesProvider.future);
    expect(restored.preset, liquidGlassPreset);
    expect(restored.mode, ThemeMode.light);
    expect(restored.glassColors.at(0), const Color(0xFFFF4081));
    expect(restored.glassColors.at(1), isNull);
    expect(restored.glassColors.at(5), const Color(0xFF00BCD4));

    await reopened.read(themePreferencesProvider.notifier).resetGlassColors();
    final afterReset = await ProviderContainer.test(overrides: overrides)
        .read(themePreferencesProvider.future);
    expect(afterReset.glassColors, GlassBackgroundColors.defaults);
  });

  test('液态玻璃自定义任意极端颜色在深浅模式下均满足可读性对比度', () {
    const samples = [
      Color(0xFF000000),
      Color(0xFFFFFFFF),
      Color(0xFFFF0000),
      Color(0xFF00FF00),
      Color(0xFF0000FF),
      Color(0xFFFFFF00),
      Color(0xFFFF00FF),
      Color(0xFF00FFFF),
      Color(0xFF808080),
      Color(0xFF123456),
    ];

    double contrastOf(Color a, Color b) {
      final la = a.computeLuminance();
      final lb = b.computeLuminance();
      return la >= lb ? (la + .05) / (lb + .05) : (lb + .05) / (la + .05);
    }

    for (final sample in samples) {
      final custom = GlassBackgroundColors(
        blue: sample,
        mint: sample,
        violet: sample,
        peach: sample,
        rose: sample,
        lake: sample,
      );
      final lightTheme = liquidGlassTheme(
        Brightness.light,
        customColors: custom,
      );
      final darkTheme = liquidGlassTheme(Brightness.dark, customColors: custom);
      final lightPalette = lightTheme.extension<GlassPalette>()!;
      final darkPalette = darkTheme.extension<GlassPalette>()!;

      for (var i = 0; i < GlassBackgroundColors.slotCount; i++) {
        expect(
          contrastOf(
            lightPalette.fluidColorAt(i),
            lightTheme.colorScheme.onSurface,
          ),
          greaterThanOrEqualTo(4.5),
          reason: 'Light mode contrast for $sample slot $i',
        );
        expect(
          contrastOf(
            darkPalette.fluidColorAt(i),
            darkTheme.colorScheme.onSurface,
          ),
          greaterThanOrEqualTo(4.5),
          reason: 'Dark mode contrast for $sample slot $i',
        );
        expect(
          lightPalette.fluidColorAt(i).computeLuminance(),
          greaterThan(darkPalette.fluidColorAt(i).computeLuminance()),
        );
      }

      final opaqueLight = liquidGlassTheme(
        Brightness.light,
        opaque: true,
        customColors: custom,
      ).extension<GlassPalette>()!;
      expect(opaqueLight.blue, opaqueLight.base);
    }
  });

  testWidgets('主题设置页可自由编辑液态玻璃六色并恢复默认', (tester) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(360, 844);
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    final prefs = _ExistingPreferences();
    await tester.pumpWidget(
      ProviderScope(
        overrides: [preferencesProvider.overrideWithValue(prefs)],
        child: Consumer(
          builder: (context, ref, _) {
            final value =
                ref.watch(themePreferencesProvider).value ??
                const ThemePreferences();
            return MaterialApp(
              theme: value.buildTheme(Brightness.light),
              darkTheme: value.buildTheme(Brightness.dark),
              themeMode: value.mode,
              builder: (context, child) => MediaQuery(
                data: MediaQuery.of(context).copyWith(
                  disableAnimations: true,
                  textScaler: const TextScaler.linear(1.2),
                ),
                child: Builder(
                  builder: (context) => glassEnvironment(context, child),
                ),
              ),
              home: const ThemeSettingsPage(),
            );
          },
        ),
      ),
    );
    await tester.pumpAndSettle();

    // 默认主题下不展示液态玻璃背景配色区
    expect(find.byKey(const ValueKey('glass-color-slot-0')), findsNothing);

    // 切换到液态玻璃并切到浅色模式
    await tester.tap(find.byKey(const ValueKey('theme-preset-liquid-glass')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('theme-mode-light')));
    await tester.pumpAndSettle();

    await tester.scrollUntilVisible(
      find.byKey(const ValueKey('glass-color-slot-5')),
      200,
    );
    for (var i = 0; i < GlassBackgroundColors.slotCount; i++) {
      expect(find.byKey(ValueKey('glass-color-slot-$i')), findsOneWidget);
    }
    expect(find.byKey(const ValueKey('glass-colors-reset')), findsNothing);

    // 点击左上色块，输入极端纯黑 000000 并保存
    await tester.tap(find.byKey(const ValueKey('glass-color-slot-0')));
    await tester.pumpAndSettle();
    expect(find.text('左上背景颜色'), findsOneWidget);
    await tester.enterText(find.byType(TextField), '000000');
    await tester.pumpAndSettle();
    await tester.tap(find.text('保存'));
    await tester.pumpAndSettle();

    final lightTheme = Theme.of(tester.element(find.byType(ThemeSettingsPage)));
    final lightPalette = lightTheme.extension<GlassPalette>()!;
    expect(lightPalette.blue, isNot(GlassPalette.light.blue));
    expect(
      (lightPalette.blue.computeLuminance() + .05) /
          (lightTheme.colorScheme.onSurface.computeLuminance() + .05),
      greaterThanOrEqualTo(4.5),
    );
    expect(find.byKey(const ValueKey('glass-colors-reset')), findsOneWidget);

    // 点击恢复默认后还原默认配色
    await tester.scrollUntilVisible(
      find.byKey(const ValueKey('glass-colors-reset')),
      -200,
    );
    await tester.tap(find.byKey(const ValueKey('glass-colors-reset')));
    await tester.pumpAndSettle();
    final resetPalette = Theme.of(
      tester.element(find.byType(ThemeSettingsPage)),
    ).extension<GlassPalette>()!;
    expect(resetPalette.blue, GlassPalette.light.blue);
    expect(find.byKey(const ValueKey('glass-colors-reset')), findsNothing);
  });

  test('考试显示和冲突提醒默认开启，可独立保存到设备', () async {
    final preferences = _ExistingPreferences();
    final overrides = [preferencesProvider.overrideWithValue(preferences)];
    final first = ProviderContainer.test(overrides: overrides);
    final defaults = await first.read(settingsProvider.future);
    expect(defaults.showExamsInTimetable, isTrue);
    expect(defaults.examConflictReminders, isTrue);
    await first.read(settingsProvider.notifier).setShowExamsInTimetable(false);
    expect(
      (await first.read(settingsProvider.future)).examConflictReminders,
      isTrue,
    );
    await first.read(settingsProvider.notifier).setExamConflictReminders(false);
    await first.read(settingsProvider.notifier).setReminder(15);
    final reopened = ProviderContainer.test(overrides: overrides);
    final restored = await reopened.read(settingsProvider.future);
    expect(restored.showExamsInTimetable, isFalse);
    expect(restored.examConflictReminders, isFalse);
    expect(restored.reminderMinutes, 15);
  });

  test('课表外观限制数值范围并在重新加载后保留设置', () async {
    final preferences = _ExistingPreferences();
    final overrides = [preferencesProvider.overrideWithValue(preferences)];
    final first = ProviderContainer.test(overrides: overrides);
    expect(
      await first.read(timetableAppearanceProvider.future),
      TimetableAppearance.defaults,
    );
    await first
        .read(timetableAppearanceProvider.notifier)
        .save(
          TimetableAppearance(
            periodHeight: -2,
            cornerRadius: 99,
            fontSize: 100,
            centerVertically: true,
            centerHorizontally: true,
            showGridLines: false,
          ),
        );

    final reopened = ProviderContainer.test(overrides: overrides);
    final appearance = await reopened.read(timetableAppearanceProvider.future);
    expect(appearance.periodHeight, TimetableAppearance.minPeriodHeight);
    expect(appearance.cornerRadius, TimetableAppearance.maxCornerRadius);
    expect(appearance.fontSize, TimetableAppearance.maxFontSize);
    expect(appearance.centerVertically, isTrue);
    expect(appearance.centerHorizontally, isTrue);
    expect(appearance.showGridLines, isFalse);
  });

  test('classroom view preferences survive a new provider scope', () async {
    final preferences = _ExistingPreferences();
    final overrides = [preferencesProvider.overrideWithValue(preferences)];
    final first = ProviderContainer(overrides: overrides);
    addTearDown(first.dispose);
    final initial = first.read(classroomViewProvider);
    expect(initial, (
      building: CampusBuilding.engineering,
      date: null,
      table: false,
    ));

    final date = DateTime.utc(2026, 11, 27);
    final controller = first.read(classroomViewProvider.notifier);
    controller.selectBuilding(CampusBuilding.science);
    controller.selectDate(date);
    controller.selectTable(true);
    await Future<void>.delayed(Duration.zero);

    final second = ProviderContainer(overrides: overrides);
    addTearDown(second.dispose);
    second.read(classroomViewProvider);
    await Future<void>.delayed(Duration.zero);
    expect(second.read(classroomViewProvider), (
      building: CampusBuilding.science,
      date: date,
      table: true,
    ));
  });

  test(
    'campus access preferences persist alongside existing settings',
    () async {
      final preferences = _ExistingPreferences();
      final original = Map.of(preferences.values);
      final overrides = [preferencesProvider.overrideWithValue(preferences)];
      final first = ProviderContainer.test(overrides: overrides);
      final initial = await first.read(campusAccessSettingsProvider.future);
      expect(initial.preference, CampusAccessPreference.automatic);
      expect(initial.idleMinutes, 5);
      final controller = first.read(campusAccessSettingsProvider.notifier);
      await controller.setPreference(CampusAccessPreference.preferVpn);
      await controller.setIdleMinutes(15);
      expect(preferences.values, {
        ...original,
        'campusAccessPreference': 'preferVpn',
        'webVpnIdleMinutes': 15,
      });
      final second = ProviderContainer.test(overrides: overrides);
      final saved = await second.read(campusAccessSettingsProvider.future);
      expect(saved.preference, CampusAccessPreference.preferVpn);
      expect(saved.idleMinutes, 15);
      preferences.values['webVpnIdleMinutes'] = -1;
      second.invalidate(campusAccessSettingsProvider);
      expect(
        (await second.read(campusAccessSettingsProvider.future)).idleMinutes,
        5,
      );
    },
  );
}

class _ExistingPreferences implements SharedPreferencesAsync {
  final values = <String, Object>{
    'theme': 'dark',
    'reminderMinutes': 10,
    'admissionYear': 2024,
    'dashboardServiceShortcuts': ['campus-card'],
    'quickLinks': ['mail'],
  };

  @override
  Future<bool?> getBool(String key) async => values[key] as bool?;

  @override
  Future<void> setBool(String key, bool value) async {
    values[key] = value;
  }

  @override
  Future<int?> getInt(String key) async => values[key] as int?;

  @override
  Future<String?> getString(String key) async => values[key] as String?;

  @override
  Future<List<String>?> getStringList(String key) async =>
      values[key] as List<String>?;

  @override
  Future<void> setString(String key, String value) async {
    values[key] = value;
  }

  @override
  Future<void> setInt(String key, int value) async {
    values[key] = value;
  }

  @override
  Future<void> setStringList(String key, List<String> value) async {
    values[key] = value;
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}
