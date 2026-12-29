import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../../core/theme/app_motion.dart';
import '../../../core/theme/app_theme.dart';
import '../../../core/theme/liquid_glass.dart';
import '../../../core/theme/theme_presets.dart';
import '../../../core/widgets/custom_color_picker.dart';
import '../../../core/widgets/screen.dart';
import '../data/theme_preferences.dart';

String themeModeLabel(ThemeMode mode) => switch (mode) {
  ThemeMode.system => '跟随系统',
  ThemeMode.light => '浅色',
  ThemeMode.dark => '深色',
};

class ThemeSettingsPage extends ConsumerStatefulWidget {
  const ThemeSettingsPage({super.key});

  @override
  ConsumerState<ThemeSettingsPage> createState() => _ThemeSettingsPageState();
}

class _ThemeSettingsPageState extends ConsumerState<ThemeSettingsPage> {
  bool _saving = false;

  Future<void> _save(
    Future<void> Function(ThemePreferencesController controller) update,
  ) async {
    if (_saving) return;
    setState(() => _saving = true);
    try {
      await update(ref.read(themePreferencesProvider.notifier));
    } on Object {
      if (mounted) showMessage(context, '未能保存主题设置，请重试');
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  Future<void> _pickGlassColor(
    int slot,
    GlassBackgroundColors current,
    Brightness brightness,
  ) async {
    if (_saving) return;
    final resolved = GlassPalette.resolve(brightness, customColors: current);
    final initial = current.at(slot) ?? resolved.fluidColorAt(slot);
    final picked = await showCustomColorPicker(
      context,
      initial: initial,
      title: '${GlassBackgroundColors.slotLabels[slot]}背景颜色',
    );
    if (picked == null || !mounted) return;
    await _save((controller) => controller.setGlassColor(slot, picked));
  }

  @override
  Widget build(BuildContext context) {
    final preferences = ref.watch(themePreferencesProvider);
    final brightness = Theme.of(context).brightness;
    final dark = brightness == Brightness.dark;
    return Scaffold(
      appBar: AppBar(title: const Text('主题')),
      body: SafeArea(
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 640),
            child: ListView(
              padding: const EdgeInsets.fromLTRB(16, 8, 16, 24),
              children: [
                DataPanel(
                  value: preferences,
                  retry: () => ref.invalidate(themePreferencesProvider),
                  builder: (value) => Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      const SectionTitle('主题样式'),
                      Row(
                        children: [
                          for (final (index, preset) in appThemePresets.indexed)
                            Expanded(
                              child: Padding(
                                padding: EdgeInsets.only(
                                  left: index == 0 ? 0 : 10,
                                ),
                                child: _ThemePresetCard(
                                  key: ValueKey('theme-preset-${preset.id}'),
                                  preset: preset,
                                  dark: dark,
                                  glassColors: value.glassColors,
                                  selected: preset.id == value.preset.id,
                                  onTap: _saving
                                      ? null
                                      : () => _save(
                                          (controller) => controller
                                              .selectPreset(preset.id),
                                        ),
                                ),
                              ),
                            ),
                        ],
                      ),
                      const SizedBox(height: 16),
                      const SectionTitle('显示模式'),
                      Card(
                        clipBehavior: Clip.antiAlias,
                        child: Column(
                          children: [
                            for (final (index, mode)
                                in ThemeMode.values.indexed) ...[
                              if (index > 0) const Divider(height: 1),
                              _ThemeOption(
                                key: ValueKey('theme-mode-${mode.name}'),
                                label: themeModeLabel(mode),
                                icon: switch (mode) {
                                  ThemeMode.system =>
                                    Icons.brightness_auto_outlined,
                                  ThemeMode.light => Icons.light_mode_outlined,
                                  ThemeMode.dark => Icons.dark_mode_outlined,
                                },
                                selected: mode == value.mode,
                                onTap: _saving
                                    ? null
                                    : () => _save(
                                        (controller) =>
                                            controller.setMode(mode),
                                      ),
                              ),
                            ],
                          ],
                        ),
                      ),
                      if (value.preset == liquidGlassPreset) ...[
                        const SizedBox(height: 16),
                        SectionTitle(
                          '背景配色',
                          action: value.glassColors.isDefault
                              ? null
                              : TextButton(
                                  key: const ValueKey('glass-colors-reset'),
                                  onPressed: _saving
                                      ? null
                                      : () => _save(
                                          (controller) =>
                                              controller.resetGlassColors(),
                                        ),
                                  child: const Text('恢复默认'),
                                ),
                        ),
                        _GlassBackgroundColorCard(
                          brightness: brightness,
                          customColors: value.glassColors,
                          enabled: !_saving,
                          onPick: (slot) => _pickGlassColor(
                            slot,
                            value.glassColors,
                            brightness,
                          ),
                        ),
                      ],
                    ],
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _ThemePresetCard extends StatelessWidget {
  const _ThemePresetCard({
    super.key,
    required this.preset,
    required this.dark,
    required this.glassColors,
    required this.selected,
    this.onTap,
  });

  final AppThemePreset preset;
  final bool dark;
  final GlassBackgroundColors glassColors;
  final bool selected;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final glass = theme.extension<GlassPalette>();
    final isLiquid = preset == liquidGlassPreset;
    final subtitle = isLiquid ? '通透磨砂 · 极光玻璃' : '经典蓝白 · 清爽利落';
    final duration = CampusMotion.duration(context, CampusMotion.fastDuration);

    return CampusTapScale(
      enabled: !selected && onTap != null,
      child: Semantics(
        button: true,
        selected: selected,
        child: AnimatedContainer(
          duration: duration,
          curve: CampusMotion.easeOutCurve,
          decoration: BoxDecoration(
            color: glass != null ? glass.fill(1) : colors.surface,
            borderRadius: BorderRadius.circular(18),
            border: Border.all(
              color: selected
                  ? colors.primary
                  : (glass != null
                        ? glass.rim.withValues(alpha: glass.isDark ? .42 : .88)
                        : colors.outlineVariant),
              width: selected ? 2 : 1,
            ),
          ),
          clipBehavior: Clip.antiAlias,
          child: InkWell(
            onTap: selected ? null : onTap,
            child: Padding(
              padding: const EdgeInsets.all(10),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  _PresetPreview(
                    isLiquid: isLiquid,
                    dark: dark,
                    glassColors: glassColors,
                  ),
                  const SizedBox(height: 10),
                  Row(
                    children: [
                      Expanded(
                        child: Text(
                          preset.label,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(
                            fontSize: 14.5,
                            fontWeight: FontWeight.w800,
                          ),
                        ),
                      ),
                      AnimatedScale(
                        scale: selected ? 1 : 0,
                        duration: duration,
                        curve: CampusMotion.springCurve,
                        child: Icon(
                          Icons.check_circle_rounded,
                          size: 18,
                          color: colors.primary,
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 2),
                  Text(
                    subtitle,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontSize: 11,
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

class _PresetPreview extends StatelessWidget {
  const _PresetPreview({
    required this.isLiquid,
    required this.dark,
    required this.glassColors,
  });

  final bool isLiquid;
  final bool dark;
  final GlassBackgroundColors glassColors;

  @override
  Widget build(BuildContext context) {
    final glass = GlassPalette.resolve(
      dark ? Brightness.dark : Brightness.light,
      customColors: glassColors,
    );
    final bg = isLiquid
        ? null
        : (dark ? const Color(0xFF111720) : const Color(0xFFF4F6FA));
    final card = isLiquid
        ? glass.fill(2)
        : (dark ? const Color(0xFF202A38) : Colors.white);
    final accent = isLiquid
        ? (dark ? const Color(0xFF8AB4FF) : const Color(0xFF1F5AE5))
        : campusBlue;

    return Container(
      height: 76,
      clipBehavior: Clip.antiAlias,
      decoration: BoxDecoration(
        color: bg,
        borderRadius: BorderRadius.circular(12),
        gradient: isLiquid
            ? LinearGradient(
                begin: Alignment.topLeft,
                end: Alignment.bottomRight,
                colors: glass.fluidColors,
              )
            : null,
      ),
      padding: const EdgeInsets.all(8),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Expanded(
                flex: 5,
                child: Container(
                  height: 36,
                  decoration: BoxDecoration(
                    color: isLiquid ? glass.tintedFill(accent) : accent,
                    borderRadius: BorderRadius.circular(8),
                    border: isLiquid
                        ? Border.all(
                            color: Colors.white.withValues(
                              alpha: dark ? .32 : .85,
                            ),
                            width: .8,
                          )
                        : null,
                  ),
                ),
              ),
              const SizedBox(width: 6),
              Expanded(
                flex: 4,
                child: Container(
                  height: 36,
                  decoration: BoxDecoration(
                    color: card,
                    borderRadius: BorderRadius.circular(8),
                    border: isLiquid
                        ? Border.all(
                            color: Colors.white.withValues(
                              alpha: dark ? .32 : .85,
                            ),
                            width: .8,
                          )
                        : null,
                  ),
                ),
              ),
            ],
          ),
          const Spacer(),
          Container(
            height: 16,
            decoration: BoxDecoration(
              color: card,
              borderRadius: BorderRadius.circular(isLiquid ? 10 : 6),
              border: isLiquid
                  ? Border.all(
                      color: Colors.white.withValues(alpha: dark ? .35 : .9),
                      width: .8,
                    )
                  : null,
            ),
            padding: const EdgeInsets.symmetric(horizontal: 6),
            child: Align(
              alignment: Alignment.centerLeft,
              child: Container(
                width: 24,
                height: 6,
                decoration: BoxDecoration(
                  color: accent.withValues(alpha: isLiquid ? .45 : .85),
                  borderRadius: BorderRadius.circular(4),
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _ThemeOption extends StatelessWidget {
  const _ThemeOption({
    super.key,
    required this.label,
    required this.icon,
    required this.selected,
    this.onTap,
  });

  final String label;
  final IconData icon;
  final bool selected;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) => ListTile(
    leading: Icon(icon, size: 20),
    title: Text(label),
    selected: selected,
    trailing: selected ? const Icon(Icons.check_rounded) : null,
    onTap: selected ? null : onTap,
  );
}

class _GlassBackgroundColorCard extends StatelessWidget {
  const _GlassBackgroundColorCard({
    required this.brightness,
    required this.customColors,
    required this.enabled,
    required this.onPick,
  });

  final Brightness brightness;
  final GlassBackgroundColors customColors;
  final bool enabled;
  final ValueChanged<int> onPick;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final palette = GlassPalette.resolve(
      brightness,
      customColors: customColors,
    );

    Widget buildRow(int start) => Row(
      children: [
        for (var i = start; i < start + 3; i++)
          Expanded(
            child: _GlassColorSwatch(
              key: ValueKey('glass-color-slot-$i'),
              label: GlassBackgroundColors.slotLabels[i],
              color: palette.fluidColorAt(i),
              customized: customColors.at(i) != null,
              onTap: enabled ? () => onPick(i) : null,
            ),
          ),
      ],
    );

    return Card(
      clipBehavior: Clip.antiAlias,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(12, 14, 12, 14),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 4),
              child: Text(
                '点击色块自定义六色流体背景，深浅模式将自动适配文字可读性',
                style: theme.textTheme.bodySmall?.copyWith(
                  color: colors.onSurfaceVariant,
                ),
              ),
            ),
            const SizedBox(height: 12),
            buildRow(0),
            const SizedBox(height: 8),
            buildRow(3),
          ],
        ),
      ),
    );
  }
}

class _GlassColorSwatch extends StatelessWidget {
  const _GlassColorSwatch({
    super.key,
    required this.label,
    required this.color,
    required this.customized,
    this.onTap,
  });

  final String label;
  final Color color;
  final bool customized;
  final VoidCallback? onTap;

  static String _hex(Color value) =>
      '#${(value.toARGB32() & 0xFFFFFF).toRadixString(16).padLeft(6, '0').toUpperCase()}';

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final dark = theme.brightness == Brightness.dark;
    return Semantics(
      button: true,
      label: '$label背景颜色 ${_hex(color)}${customized ? '，已自定义' : ''}',
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(14),
        child: Padding(
          padding: const EdgeInsets.symmetric(vertical: 8, horizontal: 4),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Container(
                width: 40,
                height: 40,
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  color: color,
                  border: Border.all(
                    color: customized
                        ? colors.primary
                        : Colors.white.withValues(alpha: dark ? .35 : .85),
                    width: customized ? 2.2 : 1.5,
                  ),
                  boxShadow: [
                    BoxShadow(
                      color: Colors.black.withValues(alpha: dark ? .28 : .10),
                      blurRadius: 6,
                      offset: const Offset(0, 2),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 6),
              Text(
                label,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: theme.textTheme.labelMedium?.copyWith(
                  fontWeight: customized ? FontWeight.w700 : FontWeight.w600,
                ),
              ),
              const SizedBox(height: 2),
              Text(
                _hex(color),
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: theme.textTheme.labelSmall?.copyWith(
                  color: colors.onSurfaceVariant,
                  fontSize: 10.5,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
