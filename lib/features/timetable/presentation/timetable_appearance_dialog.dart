import 'package:material_ui/material_ui.dart';

import '../domain/timetable_appearance.dart';

Future<TimetableAppearance?> showTimetableAppearanceDialog(
  BuildContext context,
  TimetableAppearance appearance,
) {
  var height = appearance.periodHeight;
  var radius = appearance.cornerRadius;
  var fontSize = appearance.fontSize;
  var centerVertically = appearance.centerVertically;
  var centerHorizontally = appearance.centerHorizontally;
  var showGridLines = appearance.showGridLines;

  return showDialog<TimetableAppearance>(
    context: context,
    barrierColor: const Color(0x55111B2F),
    builder: (context) => Theme(
      data: Theme.of(context).copyWith(
        textButtonTheme: const TextButtonThemeData(),
        filledButtonTheme: const FilledButtonThemeData(),
      ),
      child: StatefulBuilder(
        builder: (context, update) => AlertDialog(
          title: const Text('课表外观'),
          scrollable: true,
          constraints: const BoxConstraints.tightFor(width: 360),
          insetPadding: const EdgeInsets.all(24),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(20),
          ),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              _AppearanceSlider(
                title: '单节课格子高度',
                value: height,
                suggested: 64,
                min: TimetableAppearance.minPeriodHeight,
                max: TimetableAppearance.maxPeriodHeight,
                onChanged: (value) => update(() => height = value),
              ),
              _AppearanceSlider(
                title: '格子圆角',
                value: radius,
                suggested: 8,
                min: TimetableAppearance.minCornerRadius,
                max: TimetableAppearance.maxCornerRadius,
                onChanged: (value) => update(() => radius = value),
              ),
              _AppearanceSlider(
                title: '格子文字大小',
                value: fontSize,
                suggested: 12,
                min: TimetableAppearance.minFontSize,
                max: TimetableAppearance.maxFontSize,
                onChanged: (value) => update(() => fontSize = value),
              ),
              SwitchListTile(
                contentPadding: EdgeInsets.zero,
                title: const Text('文字垂直居中'),
                value: centerVertically,
                onChanged: (value) => update(() => centerVertically = value),
              ),
              SwitchListTile(
                contentPadding: EdgeInsets.zero,
                title: const Text('文字水平居中'),
                value: centerHorizontally,
                onChanged: (value) => update(() => centerHorizontally = value),
              ),
              SwitchListTile(
                contentPadding: EdgeInsets.zero,
                title: const Text('显示网格辅助线'),
                value: showGridLines,
                onChanged: (value) => update(() => showGridLines = value),
              ),
            ],
          ),
          actions: [
            TextButton(
              onPressed: () => update(() {
                const defaults = TimetableAppearance.defaults;
                height = defaults.periodHeight;
                radius = defaults.cornerRadius;
                fontSize = defaults.fontSize;
                centerVertically = defaults.centerVertically;
                centerHorizontally = defaults.centerHorizontally;
                showGridLines = defaults.showGridLines;
              }),
              child: const Text('恢复默认'),
            ),
            TextButton(
              onPressed: () => Navigator.of(context).pop(),
              child: const Text('取消'),
            ),
            FilledButton(
              onPressed: () => Navigator.of(context).pop(
                TimetableAppearance(
                  periodHeight: height,
                  cornerRadius: radius,
                  fontSize: fontSize,
                  centerVertically: centerVertically,
                  centerHorizontally: centerHorizontally,
                  showGridLines: showGridLines,
                ),
              ),
              child: const Text('保存'),
            ),
          ],
        ),
      ),
    ),
  );
}

class _AppearanceSlider extends StatelessWidget {
  const _AppearanceSlider({
    required this.title,
    required this.value,
    required this.suggested,
    required this.min,
    required this.max,
    required this.onChanged,
  });

  final String title;
  final int? value;
  final int suggested;
  final int min;
  final int max;
  final ValueChanged<int> onChanged;

  @override
  Widget build(BuildContext context) {
    final currentValue = value;
    final label = currentValue == null ? '自动' : '$currentValue px';
    final theme = Theme.of(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            Expanded(child: Text(title)),
            const SizedBox(width: 8),
            Text(label, style: theme.textTheme.labelMedium),
          ],
        ),
        Text('$min–$max px', style: theme.textTheme.bodySmall),
        Semantics(
          label: title,
          child: Slider(
            value: (currentValue ?? suggested).toDouble(),
            min: min.toDouble(),
            max: max.toDouble(),
            divisions: max - min,
            label: label,
            semanticFormatterCallback: (value) => '${value.round()} 像素',
            onChanged: (value) => onChanged(value.round()),
          ),
        ),
      ],
    );
  }
}
