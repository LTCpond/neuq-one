import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../../core/storage/preferences.dart';
import '../../../core/theme/theme_presets.dart';
import '../../../core/theme/liquid_glass.dart';

class ThemePreferences {
  const ThemePreferences({
    this.preset = defaultThemePreset,
    this.mode = ThemeMode.system,
    this.glassColors = GlassBackgroundColors.defaults,
  });

  final AppThemePreset preset;
  final ThemeMode mode;
  final GlassBackgroundColors glassColors;

  ThemeData buildTheme(Brightness brightness, {bool highContrast = false}) =>
      preset == liquidGlassPreset
      ? liquidGlassTheme(
          brightness,
          opaque: highContrast,
          customColors: glassColors,
        )
      : preset.build(brightness);
}

final themePreferencesProvider =
    AsyncNotifierProvider<ThemePreferencesController, ThemePreferences>(
      ThemePreferencesController.new,
      retry: (_, _) => null,
    );

class ThemePreferencesController extends AsyncNotifier<ThemePreferences> {
  // Keep the old key and values so installed users need no data migration.
  static const _modeKey = 'theme';
  static const _presetKey = 'themePresetId';
  static const _glassColorsKey = 'liquidGlassColors';

  SharedPreferencesAsync get _prefs => ref.read(preferencesProvider);

  @override
  Future<ThemePreferences> build() async {
    final prefs = ref.watch(preferencesProvider);
    final mode = await prefs.getString(_modeKey);
    final preset = await prefs.getString(_presetKey);
    final glassColors = await prefs.getString(_glassColorsKey);
    return ThemePreferences(
      preset: findThemePreset(preset) ?? defaultThemePreset,
      mode: ThemeMode.values.firstWhere(
        (item) => item.name == mode,
        orElse: () => ThemeMode.system,
      ),
      glassColors: GlassBackgroundColors.decode(glassColors),
    );
  }

  Future<void> setMode(ThemeMode mode) async {
    await future;
    await _prefs.setString(_modeKey, mode.name);
    if (!ref.mounted) return;
    final current = state.requireValue;
    state = AsyncData(
      ThemePreferences(
        preset: current.preset,
        mode: mode,
        glassColors: current.glassColors,
      ),
    );
  }

  Future<void> selectPreset(String id) async {
    final preset = findThemePreset(id);
    if (preset == null) throw ArgumentError.value(id, 'id');
    await future;
    await _prefs.setString(_presetKey, id);
    if (!ref.mounted) return;
    final current = state.requireValue;
    state = AsyncData(
      ThemePreferences(
        preset: preset,
        mode: current.mode,
        glassColors: current.glassColors,
      ),
    );
  }

  Future<void> setGlassColor(int slot, Color? color) async {
    await future;
    final current = state.requireValue;
    final nextColors = current.glassColors.withSlot(slot, color);
    await _prefs.setString(_glassColorsKey, nextColors.encode());
    if (!ref.mounted) return;
    state = AsyncData(
      ThemePreferences(
        preset: current.preset,
        mode: current.mode,
        glassColors: nextColors,
      ),
    );
  }

  Future<void> resetGlassColors() async {
    await future;
    final current = state.requireValue;
    if (current.glassColors.isDefault) return;
    await _prefs.setString(_glassColorsKey, '');
    if (!ref.mounted) return;
    state = AsyncData(
      ThemePreferences(
        preset: current.preset,
        mode: current.mode,
        glassColors: GlassBackgroundColors.defaults,
      ),
    );
  }
}
