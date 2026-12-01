import 'package:material_ui/material_ui.dart';

import '../../../core/theme/app_theme.dart';
import '../domain/classroom_filters.dart';
import '../domain/classrooms.dart';

/// 打开高级筛选面板。返回 `null` 表示直接关闭，不应改变当前筛选结果。
Future<ClassroomFilter?> showClassroomFilterSheet(
  BuildContext context, {
  required List<int> floors,
  required ClassroomFilter initial,
}) => showModalBottomSheet<ClassroomFilter>(
  context: context,
  isScrollControlled: true,
  useSafeArea: true,
  backgroundColor: Theme.of(context).colorScheme.surface,
  builder: (_) => ClassroomFilterSheet(floors: floors, initial: initial),
);

class ClassroomFilterSheet extends StatefulWidget {
  const ClassroomFilterSheet({
    super.key,
    required this.floors,
    required this.initial,
  });

  /// 当前楼栋可选的楼层，空列表表示不显示楼层区域。
  final List<int> floors;

  /// 上次应用的条件。面板内的修改在点击「应用筛选」前不生效。
  final ClassroomFilter initial;

  @override
  State<ClassroomFilterSheet> createState() => _ClassroomFilterSheetState();
}

class _ClassroomFilterSheetState extends State<ClassroomFilterSheet> {
  late ClassroomFilter _draft = widget.initial.retainFloors(widget.floors);

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    return ConstrainedBox(
      constraints: BoxConstraints(
        maxHeight: MediaQuery.sizeOf(context).height * .86,
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          const _SheetHeader(),
          Divider(height: 1, color: colors.outlineVariant),
          Flexible(
            child: SingleChildScrollView(
              padding: const EdgeInsets.fromLTRB(16, 14, 16, 16),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  if (widget.floors.isNotEmpty) ...[
                    const _SectionLabel('楼层'),
                    Wrap(
                      spacing: 8,
                      runSpacing: 8,
                      children: [
                        _ChoiceTag(
                          key: const ValueKey('classroom-filter-floor-any'),
                          label: '不限',
                          selected: _draft.floors.isEmpty,
                          onTap: () =>
                              setState(() => _draft = _draft.clearFloors()),
                        ),
                        for (final floor in widget.floors)
                          _ChoiceTag(
                            key: ValueKey('classroom-filter-floor-$floor'),
                            label: '$floor层',
                            brand: true,
                            selected: _draft.floors.contains(floor),
                            onTap: () => setState(
                              () => _draft = _draft.toggleFloor(floor),
                            ),
                          ),
                      ],
                    ),
                    const SizedBox(height: 20),
                  ],
                  const _SectionLabel('节次'),
                  for (final period in classroomPeriods.keys)
                    Padding(
                      padding: const EdgeInsets.only(bottom: 9),
                      child: Row(
                        children: [
                          SizedBox(
                            width: 66,
                            child: Text(
                              classroomPeriodLabel(period),
                              style: const TextStyle(
                                fontSize: 13,
                                fontWeight: FontWeight.w700,
                              ),
                            ),
                          ),
                          const SizedBox(width: 8),
                          Expanded(
                            child: _TriStateSelector(
                              key: ValueKey('classroom-filter-period-$period'),
                              value: _draft.filterOf(period),
                              onChanged: (filter) => setState(
                                () =>
                                    _draft = _draft.withPeriod(period, filter),
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                  const SizedBox(height: 6),
                  Text(
                    '楼层之间为「或」，选中的多个节次需同时满足；未设置条件的节次不参与筛选。',
                    style: TextStyle(
                      fontSize: 11,
                      height: 1.45,
                      color: colors.onSurfaceVariant,
                    ),
                  ),
                ],
              ),
            ),
          ),
          Divider(height: 1, color: colors.outlineVariant),
          SafeArea(
            top: false,
            minimum: const EdgeInsets.fromLTRB(16, 10, 16, 12),
            child: Row(
              children: [
                Expanded(
                  child: OutlinedButton(
                    key: const ValueKey('classroom-filter-reset'),
                    onPressed: () => setState(() => _draft = ClassroomFilter()),
                    child: const Text('重置'),
                  ),
                ),
                const SizedBox(width: 10),
                Expanded(
                  flex: 2,
                  child: FilledButton(
                    key: const ValueKey('classroom-filter-apply'),
                    onPressed: () =>
                        Navigator.of(context)
                            .pop(_draft.retainFloors(widget.floors)),
                    child: const Text('应用筛选'),
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _SheetHeader extends StatelessWidget {
  const _SheetHeader();

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.fromLTRB(16, 10, 16, 12),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Center(
          child: Container(
            width: 32,
            height: 4,
            decoration: BoxDecoration(
              color: Theme.of(context).colorScheme.outlineVariant,
              borderRadius: BorderRadius.circular(2),
            ),
          ),
        ),
        const SizedBox(height: 12),
        const Text(
          '高级筛选',
          style: TextStyle(fontSize: 18, fontWeight: FontWeight.w800),
        ),
      ],
    ),
  );
}

class _SectionLabel extends StatelessWidget {
  const _SectionLabel(this.label);

  final String label;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.only(bottom: 9),
    child: Text(
      label,
      style: TextStyle(
        fontSize: 12,
        fontWeight: FontWeight.w700,
        color: Theme.of(context).colorScheme.onSurfaceVariant,
      ),
    ),
  );
}

class _ChoiceTag extends StatelessWidget {
  const _ChoiceTag({
    super.key,
    required this.label,
    required this.selected,
    required this.onTap,
    this.brand = false,
  });

  final String label;
  final bool selected;
  final bool brand;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    final background = !selected
        ? Colors.transparent
        : brand
        ? campusBlue
        : colors.surfaceContainerHigh;
    final foreground = !selected
        ? colors.onSurfaceVariant
        : brand
        ? Colors.white
        : colors.onSurface;
    return Semantics(
      button: true,
      selected: selected,
      child: Material(
        color: background,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(8),
          side: selected
              ? BorderSide.none
              : BorderSide(color: colors.outlineVariant),
        ),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: onTap,
          child: ConstrainedBox(
            constraints: const BoxConstraints(minHeight: 34, minWidth: 48),
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 11, vertical: 6),
              child: Text(
                label,
                textAlign: TextAlign.center,
                style: TextStyle(
                  fontSize: 13,
                  fontWeight: FontWeight.w600,
                  color: foreground,
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _TriStateSelector extends StatelessWidget {
  const _TriStateSelector({
    super.key,
    required this.value,
    required this.onChanged,
  });

  final ClassroomPeriodFilter value;
  final ValueChanged<ClassroomPeriodFilter> onChanged;

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    return Material(
      color: colors.surfaceContainerHigh,
      borderRadius: BorderRadius.circular(9),
      clipBehavior: Clip.antiAlias,
      child: Padding(
        padding: const EdgeInsets.all(2),
        child: Row(
          children: [
            for (final option in ClassroomPeriodFilter.values)
              Expanded(
                child: _TriStateSegment(
                  label: option.label,
                  selected: option == value,
                  brand: option != ClassroomPeriodFilter.any,
                  onTap: () => onChanged(option),
                ),
              ),
          ],
        ),
      ),
    );
  }
}

class _TriStateSegment extends StatelessWidget {
  const _TriStateSegment({
    required this.label,
    required this.selected,
    required this.brand,
    required this.onTap,
  });

  final String label;
  final bool selected;
  final bool brand;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    final background = !selected
        ? Colors.transparent
        : brand
        ? campusBlue
        : colors.surface;
    final foreground = !selected
        ? colors.onSurfaceVariant
        : brand
        ? Colors.white
        : colors.onSurface;
    return Semantics(
      button: true,
      selected: selected,
      child: Material(
        color: background,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(7),
          side: selected && !brand
              ? BorderSide(color: colors.outlineVariant)
              : BorderSide.none,
        ),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: onTap,
          child: ConstrainedBox(
            constraints: const BoxConstraints(minHeight: 32),
            child: Center(
              child: Text(
                label,
                style: TextStyle(
                  fontSize: 12.5,
                  fontWeight: FontWeight.w700,
                  color: foreground,
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
