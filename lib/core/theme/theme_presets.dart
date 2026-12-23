import 'package:material_ui/material_ui.dart';

import 'app_theme.dart';
import 'liquid_glass.dart';

typedef ThemeBuilder = ThemeData Function(Brightness brightness);

/// The ID is persisted and must remain stable when the label changes.
class AppThemePreset {
  const AppThemePreset({
    required this.id,
    required this.label,
    required this.build,
  });

  final String id;
  final String label;
  final ThemeBuilder build;
}

const defaultThemePreset = AppThemePreset(
  id: 'neuq-default',
  label: 'NEUQ 默认',
  build: appTheme,
);

const liquidGlassPreset = AppThemePreset(
  id: 'liquid-glass',
  label: '液态玻璃',
  build: liquidGlassTheme,
);

const appThemePresets = [defaultThemePreset, liquidGlassPreset];

AppThemePreset? findThemePreset(String? id) {
  for (final preset in appThemePresets) {
    if (preset.id == id) return preset;
  }
  return null;
}
