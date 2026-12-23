import 'package:material_ui/material_ui.dart';

import '../../../core/theme/liquid_glass.dart';
import '../domain/timetable.dart';

Future<List<int>?> showWeekPicker(
  BuildContext context, {
  required int weeks,
  required List<int> selected,
}) {
  final isGlass = Theme.of(context).extension<GlassPalette>() != null;
  return showModalBottomSheet<List<int>>(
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
      child: _WeekPickerSheet(weeks: weeks, selected: selected),
    ),
  );
}

class _WeekPickerSheet extends StatefulWidget {
  const _WeekPickerSheet({required this.weeks, required this.selected});

  final int weeks;
  final List<int> selected;

  @override
  State<_WeekPickerSheet> createState() => _WeekPickerSheetState();
}

class _WeekPickerSheetState extends State<_WeekPickerSheet> {
  late final Set<int> _selected = {
    for (final week in widget.selected)
      if (week >= 1 && week <= widget.weeks) week,
  };

  void _replace(Iterable<int> weeks) {
    setState(() {
      _selected
        ..clear()
        ..addAll(weeks.where((week) => week >= 1 && week <= widget.weeks));
    });
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final maxHeight = MediaQuery.sizeOf(context).height * .88;
    final columns = MediaQuery.sizeOf(context).width < 360 ? 6 : 8;
    final label = _selected.isEmpty
        ? '请至少选择一周'
        : formatWeeks(_selected.toList(), semesterWeeks: widget.weeks);
    return SafeArea(
      top: false,
      child: ConstrainedBox(
        constraints: BoxConstraints(maxHeight: maxHeight),
        child: Padding(
          padding: const EdgeInsets.fromLTRB(18, 0, 18, 12),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text('选择教学周', style: theme.textTheme.titleLarge),
              const SizedBox(height: 4),
              Text(
                '本学期共 ${widget.weeks} 个教学周，可自由多选。',
                style: theme.textTheme.bodySmall?.copyWith(
                  color: colors.onSurfaceVariant,
                ),
              ),
              const SizedBox(height: 12),
              Flexible(
                child: SingleChildScrollView(
                  child: GridView.builder(
                    shrinkWrap: true,
                    physics: const NeverScrollableScrollPhysics(),
                    itemCount: widget.weeks,
                    gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
                      crossAxisCount: columns,
                      mainAxisSpacing: 7,
                      crossAxisSpacing: 7,
                      childAspectRatio: 1.25,
                    ),
                    itemBuilder: (context, index) {
                      final week = index + 1;
                      final selected = _selected.contains(week);
                      return Semantics(
                        button: true,
                        selected: selected,
                        label: '第$week周${selected ? '，已选' : ''}',
                        child: Material(
                          color: selected
                              ? colors.primary
                              : colors.surfaceContainerLow,
                          shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(10),
                            side: BorderSide(
                              color: selected
                                  ? colors.primary
                                  : colors.outlineVariant,
                            ),
                          ),
                          clipBehavior: Clip.antiAlias,
                          child: InkWell(
                            onTap: () => setState(() {
                              if (selected) {
                                _selected.remove(week);
                              } else {
                                _selected.add(week);
                              }
                            }),
                            child: Center(
                              child: Text(
                                '$week',
                                style: TextStyle(
                                  fontWeight: FontWeight.w700,
                                  color: selected
                                      ? colors.onPrimary
                                      : colors.onSurface,
                                ),
                              ),
                            ),
                          ),
                        ),
                      );
                    },
                  ),
                ),
              ),
              const SizedBox(height: 6),
              Wrap(
                spacing: 4,
                alignment: WrapAlignment.spaceBetween,
                children: [
                  TextButton(
                    onPressed: () => _replace([
                      for (var week = 1; week <= widget.weeks; week++) week,
                    ]),
                    child: const Text('全选'),
                  ),
                  TextButton(
                    onPressed: () => _replace([
                      for (var week = 1; week <= widget.weeks; week++)
                        if (week.isOdd) week,
                    ]),
                    child: const Text('单周'),
                  ),
                  TextButton(
                    onPressed: () => _replace([
                      for (var week = 1; week <= widget.weeks; week++)
                        if (week.isEven) week,
                    ]),
                    child: const Text('双周'),
                  ),
                  TextButton(
                    onPressed: _selected.isEmpty ? null : () => _replace([]),
                    child: const Text('清空'),
                  ),
                ],
              ),
              const Divider(height: 17),
              Row(
                children: [
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          '已选 ${_selected.length} 周',
                          style: theme.textTheme.labelMedium?.copyWith(
                            color: colors.onSurfaceVariant,
                          ),
                        ),
                        const SizedBox(height: 2),
                        Text(
                          label,
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(fontWeight: FontWeight.w700),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(width: 12),
                  FilledButton(
                    onPressed: _selected.isEmpty
                        ? null
                        : () => Navigator.pop(
                            context,
                            _selected.toList()..sort(),
                          ),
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
