import 'package:material_ui/material_ui.dart';

import '../theme/app_motion.dart';
import '../theme/app_theme.dart';
import '../theme/liquid_glass.dart';

/// Equal-width segmented control used by campus filters such as the classroom
/// building picker, academic center sections, and employment kind switcher.
///
/// In the default theme it uses a sliding cobalt pill on a high surface track.
/// In Liquid Glass it uses a Lens-style recessed translucent capsule with a
/// colorless slidable convex crystal lens (supporting both tap and horizontal
/// drag scrubbing).
class CampusSegmentedPicker<T> extends StatelessWidget {
  const CampusSegmentedPicker({
    super.key,
    required this.values,
    required this.selected,
    required this.labelOf,
    required this.onChanged,
  }) : assert(values.length > 0, '至少需要一个选项');

  final List<T> values;
  final T selected;
  final String Function(T value) labelOf;
  final ValueChanged<T> onChanged;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final glass = theme.extension<GlassPalette>();
    final index = values.indexOf(selected);
    final duration = CampusMotion.duration(
      context,
      CampusMotion.mediumDuration,
    );

    final row = Row(
      children: [
        for (final (itemIndex, value) in values.indexed)
          Expanded(
            child: _Segment(
              index: itemIndex,
              label: labelOf(value),
              selected: value == selected,
              glass: glass,
              duration: duration,
              onTap: () => onChanged(value),
            ),
          ),
      ],
    );

    if (glass != null) {
      return LiquidGlassSlidingControl(
        index: index,
        count: values.length,
        onSelected: (nextIndex) => onChanged(values[nextIndex]),
        trackRadius: 999,
        lensRadius: 999,
        padding: const EdgeInsets.all(4),
        lensKey: const ValueKey('campus-segmented-thumb'),
        child: row,
      );
    }

    final thumb = DecoratedBox(
      key: const ValueKey('campus-segmented-thumb'),
      decoration: BoxDecoration(
        color: CampusPalette.of(context).brand,
        borderRadius: BorderRadius.circular(11),
        boxShadow: [
          BoxShadow(
            color: CampusPalette.of(context).brand.withValues(alpha: .24),
            blurRadius: 8,
            offset: const Offset(0, 2),
            spreadRadius: -2,
          ),
        ],
      ),
    );

    return Material(
      color: colors.surfaceContainerHigh,
      borderRadius: BorderRadius.circular(14),
      child: Padding(
        padding: const EdgeInsets.all(4),
        child: Stack(
          children: [
            if (index >= 0)
              Positioned.fill(
                child: IgnorePointer(
                  child: AnimatedAlign(
                    alignment: AlignmentDirectional(
                      values.length == 1
                          ? 0
                          : 2 * index / (values.length - 1) - 1,
                      0,
                    ),
                    duration: duration,
                    curve: CampusMotion.springCurve,
                    child: FractionallySizedBox(
                      widthFactor: 1 / values.length,
                      heightFactor: 1,
                      child: thumb,
                    ),
                  ),
                ),
              ),
            Material(type: MaterialType.transparency, child: row),
          ],
        ),
      ),
    );
  }
}

class _Segment extends StatelessWidget {
  const _Segment({
    required this.index,
    required this.label,
    required this.selected,
    required this.glass,
    required this.duration,
    required this.onTap,
  });

  final int index;
  final String label;
  final bool selected;
  final GlassPalette? glass;
  final Duration duration;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    final slotState = glass != null
        ? LiquidGlassSlotScope.stateOf(context, index)
        : null;
    final selectedColor = glass != null
        ? liquidGlassActiveAccent(context)
        : Colors.white;
    final unselectedColor = glass != null
        ? colors.onSurface.withValues(alpha: .66)
        : colors.onSurfaceVariant;
    final textColor = slotState != null
        ? Color.lerp(unselectedColor, selectedColor, slotState.proximity)!
        : (selected ? selectedColor : unselectedColor);
    final lensScale = (slotState != null && !CampusMotion.disabled(context))
        ? 1.0 + 0.05 * slotState.proximity * slotState.press
        : 1.0;

    return Semantics(
      button: true,
      selected: selected,
      child: InkWell(
        borderRadius: BorderRadius.circular(glass != null ? 999 : 11),
        onTap: onTap,
        child: ConstrainedBox(
          constraints: const BoxConstraints(minHeight: 38),
          child: Padding(
            padding: const EdgeInsets.symmetric(vertical: 7, horizontal: 4),
            child: Center(
              child: Transform.scale(
                scale: lensScale,
                child: AnimatedDefaultTextStyle(
                  duration: slotState != null ? Duration.zero : duration,
                  curve: CampusMotion.easeOutCurve,
                  style: TextStyle(
                    fontSize: 14,
                    fontWeight:
                        (slotState != null
                            ? slotState.proximity > 0.5
                            : selected)
                        ? FontWeight.w700
                        : FontWeight.w600,
                    color: textColor,
                  ),
                  child: Text(label, textAlign: TextAlign.center),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
