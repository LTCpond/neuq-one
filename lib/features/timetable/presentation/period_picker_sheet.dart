import 'package:material_ui/material_ui.dart';

import '../../../core/theme/liquid_glass.dart';
import '../../../core/time/campus_clock.dart';
import '../../../core/time/neuq_periods.dart';
import '../domain/local_course.dart';

typedef CoursePeriodChoice = ({int weekday, int startPeriod, int endPeriod});

Future<CoursePeriodChoice?> showPeriodPicker(
  BuildContext context, {
  required int weekday,
  required int startPeriod,
  required int endPeriod,
}) {
  final isGlass = Theme.of(context).extension<GlassPalette>() != null;
  return showModalBottomSheet<CoursePeriodChoice>(
    context: context,
    isScrollControlled: true,
    useSafeArea: true,
    showDragHandle: !isGlass,
    backgroundColor: glassModalSheetBackground(context),
    barrierColor: glassModalBarrierColor(context),
    shape: const RoundedRectangleBorder(
      borderRadius: BorderRadius.vertical(top: Radius.circular(28)),
    ),
    builder: (context) => LiquidGlassSheet(
      showDragHandle: isGlass,
      child: _PeriodPickerSheet(
        weekday: weekday,
        startPeriod: startPeriod,
        endPeriod: endPeriod,
      ),
    ),
  );
}

class _PeriodPickerSheet extends StatefulWidget {
  const _PeriodPickerSheet({
    required this.weekday,
    required this.startPeriod,
    required this.endPeriod,
  });

  final int weekday;
  final int startPeriod;
  final int endPeriod;

  @override
  State<_PeriodPickerSheet> createState() => _PeriodPickerSheetState();
}

class _PeriodPickerSheetState extends State<_PeriodPickerSheet> {
  late int _weekday = widget.weekday.clamp(1, 7);
  late int _start = widget.startPeriod.clamp(1, neuqPeriods.length);
  late int _end = widget.endPeriod.clamp(_start, neuqPeriods.length);

  void _setStart(int value) {
    setState(() {
      _start = value;
      if (_end < value) _end = value;
    });
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final first = neuqPeriods[_start - 1];
    final last = neuqPeriods[_end - 1];
    return SafeArea(
      top: false,
      child: ConstrainedBox(
        constraints: BoxConstraints(
          maxHeight: MediaQuery.sizeOf(context).height * .9,
        ),
        child: SingleChildScrollView(
          padding: const EdgeInsets.fromLTRB(18, 0, 18, 14),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text('选择上课节次', style: theme.textTheme.titleLarge),
              const SizedBox(height: 4),
              Text(
                '使用东秦官方作息时间，节次时间由学校作息表自动计算。',
                style: theme.textTheme.bodySmall?.copyWith(
                  color: colors.onSurfaceVariant,
                ),
              ),
              const SizedBox(height: 14),
              const _SheetLabel('星期'),
              const SizedBox(height: 7),
              Wrap(
                spacing: 6,
                runSpacing: 6,
                children: [
                  for (var day = 1; day <= DateTime.daysPerWeek; day++)
                    ChoiceChip(
                      label: Text(weekdayLabel(day)),
                      selected: _weekday == day,
                      showCheckmark: false,
                      onSelected: (_) => setState(() => _weekday = day),
                    ),
                ],
              ),
              const SizedBox(height: 16),
              const _SheetLabel('开始节次'),
              const SizedBox(height: 7),
              _PeriodChoices(
                prefix: 'start',
                selected: _start,
                disabled: const {},
                onSelected: _setStart,
              ),
              const SizedBox(height: 16),
              const _SheetLabel('结束节次'),
              const SizedBox(height: 7),
              _PeriodChoices(
                prefix: 'end',
                selected: _end,
                disabled: {
                  for (var period = 1; period < _start; period++) period,
                },
                onSelected: (value) => setState(() => _end = value),
              ),
              const SizedBox(height: 16),
              DecoratedBox(
                decoration: BoxDecoration(
                  color: colors.surfaceContainerLow,
                  borderRadius: BorderRadius.circular(14),
                ),
                child: Padding(
                  padding: const EdgeInsets.fromLTRB(14, 12, 14, 12),
                  child: Row(
                    children: [
                      Icon(Icons.schedule_outlined, color: colors.primary),
                      const SizedBox(width: 10),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              '${weekdayLabel(_weekday)} '
                              '${periodRangeLabel(_start, _end)}',
                              style: const TextStyle(
                                fontWeight: FontWeight.w700,
                                fontSize: 15,
                              ),
                            ),
                            const SizedBox(height: 2),
                            Text(
                              '${clockLabel(first.start)}–${clockLabel(last.end)}',
                              style: TextStyle(
                                fontSize: 12,
                                color: colors.onSurfaceVariant,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
                ),
              ),
              const SizedBox(height: 16),
              Row(
                mainAxisAlignment: MainAxisAlignment.end,
                children: [
                  TextButton(
                    onPressed: () => Navigator.pop(context),
                    child: const Text('取消'),
                  ),
                  const SizedBox(width: 8),
                  FilledButton(
                    onPressed: () => Navigator.pop(context, (
                      weekday: _weekday,
                      startPeriod: _start,
                      endPeriod: _end,
                    )),
                    child: const Text('确定'),
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _SheetLabel extends StatelessWidget {
  const _SheetLabel(this.label);

  final String label;

  @override
  Widget build(BuildContext context) => Text(
    label,
    style: TextStyle(
      fontSize: 12,
      fontWeight: FontWeight.w700,
      color: Theme.of(context).colorScheme.onSurfaceVariant,
    ),
  );
}

class _PeriodChoices extends StatelessWidget {
  const _PeriodChoices({
    required this.prefix,
    required this.selected,
    required this.disabled,
    required this.onSelected,
  });

  final String prefix;
  final int selected;
  final Set<int> disabled;
  final ValueChanged<int> onSelected;

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    return Wrap(
      spacing: 6,
      runSpacing: 6,
      children: [
        for (var period = 1; period <= neuqPeriods.length; period++)
          Semantics(
            button: true,
            selected: period == selected,
            label:
                '第$period节 ${clockLabel(neuqPeriods[period - 1].start)}'
                '至${clockLabel(neuqPeriods[period - 1].end)}',
            child: Material(
              key: ValueKey('period-$prefix-$period'),
              color: period == selected
                  ? colors.primary
                  : disabled.contains(period)
                  ? colors.surfaceContainerHigh.withValues(alpha: .45)
                  : colors.surfaceContainerLow,
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(10),
                side: BorderSide(
                  color: period == selected
                      ? colors.primary
                      : colors.outlineVariant,
                ),
              ),
              clipBehavior: Clip.antiAlias,
              child: InkWell(
                onTap: disabled.contains(period)
                    ? null
                    : () => onSelected(period),
                child: SizedBox(
                  width: 48,
                  height: 48,
                  child: Column(
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      Text(
                        '$period',
                        style: TextStyle(
                          height: 1.1,
                          fontWeight: FontWeight.w800,
                          color: period == selected
                              ? colors.onPrimary
                              : disabled.contains(period)
                              ? colors.onSurfaceVariant.withValues(alpha: .5)
                              : colors.onSurface,
                        ),
                      ),
                      Text(
                        clockLabel(neuqPeriods[period - 1].start),
                        style: TextStyle(
                          fontSize: 8,
                          height: 1.35,
                          color: period == selected
                              ? colors.onPrimary.withValues(alpha: .82)
                              : colors.onSurfaceVariant.withValues(
                                  alpha: disabled.contains(period) ? .5 : .9,
                                ),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
      ],
    );
  }
}
