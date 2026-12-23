import 'package:material_ui/material_ui.dart';

import '../../../../core/theme/app_motion.dart';
import '../../../../core/theme/liquid_glass.dart';
import 'plan_completion_model.dart';

/// Segmented filter with a shared track and a sliding selection thumb.
/// In Liquid Glass it uses the Lens-style recessed translucent track with a
/// colorless slidable crystal lens (supporting both tap and horizontal drag).
class PlanFilterBar extends StatelessWidget {
  const PlanFilterBar({
    super.key,
    required this.selected,
    required this.onChanged,
  });

  final PlanCourseFilter selected;
  final ValueChanged<PlanCourseFilter> onChanged;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final glass = theme.extension<GlassPalette>();
    final baseStyle = DefaultTextStyle.of(context).style;
    final values = PlanCourseFilter.values;
    final selectedIndex = values.indexOf(selected);
    final duration = CampusMotion.duration(
      context,
      CampusMotion.mediumDuration,
    );

    Widget labels({required bool isGlass}) => Row(
      children: [
        for (final filter in values)
          Expanded(
            child: Semantics(
              button: true,
              selected: filter == selected,
              child: InkWell(
                key: ValueKey('plan-filter-${filter.name}'),
                borderRadius: BorderRadius.circular(isGlass ? 999 : 10),
                onTap: filter == selected ? null : () => onChanged(filter),
                child: Center(
                  child: FittedBox(
                    fit: BoxFit.scaleDown,
                    child: AnimatedDefaultTextStyle(
                      duration: duration,
                      curve: CampusMotion.easeOutCurve,
                      style: baseStyle.copyWith(
                        color: filter == selected
                            ? (isGlass ? colors.onSurface : colors.onPrimary)
                            : (isGlass
                                  ? colors.onSurface.withValues(alpha: .66)
                                  : colors.onSurfaceVariant),
                        fontSize: 12.5,
                        fontWeight: filter == selected
                            ? FontWeight.w700
                            : FontWeight.w500,
                        height: 1.2,
                      ),
                      child: Text(filter.label),
                    ),
                  ),
                ),
              ),
            ),
          ),
      ],
    );

    if (glass != null) {
      return SizedBox(
        height: 40,
        child: LiquidGlassSlidingControl(
          index: selectedIndex,
          count: values.length,
          onSelected: (index) => onChanged(values[index]),
          trackRadius: 999,
          lensRadius: 999,
          padding: const EdgeInsets.all(3),
          child: labels(isGlass: true),
        ),
      );
    }

    return SizedBox(
      height: 40,
      child: LayoutBuilder(
        builder: (context, constraints) {
          final segmentWidth = (constraints.maxWidth - 6) / values.length;
          return Container(
            clipBehavior: Clip.antiAlias,
            decoration: BoxDecoration(
              color: colors.surfaceContainerHigh,
              borderRadius: BorderRadius.circular(13),
            ),
            child: Stack(
              children: [
                AnimatedPositioned(
                  duration: duration,
                  curve: CampusMotion.springCurve,
                  left: 3 + selectedIndex * segmentWidth,
                  top: 3,
                  bottom: 3,
                  width: segmentWidth,
                  child: IgnorePointer(
                    child: Container(
                      decoration: BoxDecoration(
                        color: colors.primary,
                        borderRadius: BorderRadius.circular(10),
                      ),
                    ),
                  ),
                ),
                Positioned.fill(
                  child: Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 3),
                    child: labels(isGlass: false),
                  ),
                ),
              ],
            ),
          );
        },
      ),
    );
  }
}
