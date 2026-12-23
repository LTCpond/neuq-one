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
  });

  final AppThemePreset preset;
  final ThemeMode mode;
  ThemeData buildTheme(Brightness brightness, {bool highContrast = false}) =>
      preset == liquidGlassPreset && highContrast
      ? liquidGlassTheme(brightness, opaque: true)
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

  SharedPreferencesAsync get _prefs => ref.read(preferencesProvider);

  @override
  Future<ThemePreferences> build() async {
    final prefs = ref.watch(preferencesProvider);
    final mode = await prefs.getString(_modeKey);
    final preset = await prefs.getString(_presetKey);
    return ThemePreferences(
      preset: findThemePreset(preset) ?? defaultThemePreset,
      mode: ThemeMode.values.firstWhere(
        (item) => item.name == mode,
        orElse: () => ThemeMode.system,
      ),
    );
  }

  Future<void> setMode(ThemeMode mode) async {
    await future;
    await _prefs.setString(_modeKey, mode.name);
    if (!ref.mounted) return;
    state = AsyncData(
      ThemePreferences(preset: state.requireValue.preset, mode: mode),
    );
  }

  Future<void> selectPreset(String id) async {
    final preset = findThemePreset(id);
    if (preset == null) throw ArgumentError.value(id, 'id');
    await future;
    await _prefs.setString(_presetKey, id);
    if (!ref.mounted) return;
    state = AsyncData(
      ThemePreferences(preset: preset, mode: state.requireValue.mode),
    );
  }
}
