import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';

import '../../../../core/theme/app_motion.dart';
import '../../../../core/theme/app_theme.dart';
import '../../../../core/theme/liquid_glass.dart';
import '../../domain/plan_completion.dart';
import 'plan_completion_model.dart';
import 'plan_status.dart';

/// The cobalt academic dashboard. Every number comes from the cached school
/// report; missing values are rendered as placeholders instead of being
/// replaced with invented zeros.
class PlanProgressCard extends StatelessWidget {
  const PlanProgressCard({super.key, required this.report});

  final PlanCompletion report;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final glass = theme.extension<GlassPalette>();
    final credits = report.credits;
    final completed = credits.completed;
    final required = credits.required;
    final ratio = required > 0 ? completed / required : null;
    final ringProgress = ratio == null ? 0.0 : ratio.clamp(0.0, 1.0).toDouble();
    final percentLabel = ratio == null ? null : formatPlanPercent(ratio);
    final metrics = <(String, String)>[
      (
        '必修学分',
        '${formatPlanCredits(report.compulsoryCredits.completed)}/'
            '${formatPlanCredits(report.compulsoryCredits.required)}',
      ),
      (
        '必修门数',
        '${formatPlanCredits(report.compulsoryCourses.completed)}/'
            '${formatPlanCredits(report.compulsoryCourses.required)}',
      ),
      (
        '校内专用绩点',
        report.internalGpa == null ? '—' : formatPlanGpa(report.internalGpa!),
      ),
    ];

    final content = LayoutBuilder(
      builder: (context, constraints) {
        final ringSize = (constraints.maxWidth * 0.31)
            .clamp(82.0, 108.0)
            .toDouble();
        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              crossAxisAlignment: CrossAxisAlignment.center,
              children: [
                Expanded(
                  child: _OverviewSummary(
                    completed: completed,
                    required: required,
                    glass: glass != null,
                  ),
                ),
                const SizedBox(width: 12),
                _CreditRing(
                  progress: ringProgress,
                  percentLabel: percentLabel,
                  size: ringSize,
                  glass: glass != null,
                ),
              ],
            ),
            const SizedBox(height: 15),
            Divider(
              height: 1,
              thickness: 1,
              color: glass != null
                  ? colors.outlineVariant.withValues(alpha: .7)
                  : Colors.white.withValues(alpha: .18),
            ),
            const SizedBox(height: 12),
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                for (var index = 0; index < metrics.length; index++)
                  Expanded(
                    child: Padding(
                      padding: EdgeInsets.only(left: index == 0 ? 0 : 12),
                      child: _OverviewMetric(
                        label: metrics[index].$1,
                        value: metrics[index].$2,
                        glass: glass != null,
                      ),
                    ),
                  ),
              ],
            ),
          ],
        );
      },
    );

    if (glass != null) {
      return LiquidGlassSurface(
        key: const ValueKey('plan-overview'),
        radius: 20,
        level: 1,
        padding: const EdgeInsets.all(16),
        child: content,
      );
    }

    final brand = CampusPalette.of(context).brand;
    return Container(
      key: const ValueKey('plan-overview'),
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        gradient: LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [
            Color.lerp(brand, const Color(0xFF4273F5), .2)!,
            brand,
            Color.lerp(brand, const Color(0xFF1538A6), .2)!,
          ],
        ),
        borderRadius: BorderRadius.circular(18),
      ),
      child: content,
    );
  }
}

class _OverviewSummary extends StatelessWidget {
  const _OverviewSummary({
    required this.completed,
    required this.required,
    required this.glass,
  });

  final double completed;
  final double required;
  final bool glass;

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    final hasPlan = required > 0;
    final primaryInk = glass ? colors.onSurface : Colors.white;
    final secondaryInk = glass
        ? colors.onSurfaceVariant
        : const Color(0xFFDCE7FF);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            if (glass) ...[
              Container(
                width: 6,
                height: 6,
                decoration: BoxDecoration(
                  color: colors.primary,
                  shape: BoxShape.circle,
                ),
              ),
              const SizedBox(width: 6),
            ],
            Text(
              '学业修读进度',
              style: TextStyle(
                color: secondaryInk,
                fontSize: 12.5,
                fontWeight: FontWeight.w600,
                height: 1.2,
              ),
            ),
          ],
        ),
        const SizedBox(height: 8),
        FittedBox(
          alignment: Alignment.centerLeft,
          fit: BoxFit.scaleDown,
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.baseline,
            textBaseline: TextBaseline.alphabetic,
            children: [
              Text(
                formatPlanCredits(completed),
                style: TextStyle(
                  color: primaryInk,
                  fontSize: 34,
                  fontWeight: FontWeight.w800,
                  height: 1,
                  fontFeatures: planTabularFigures,
                ),
              ),
              const SizedBox(width: 6),
              Text(
                hasPlan ? '/ ${formatPlanCredits(required)} 学分' : '学分',
                style: TextStyle(
                  color: secondaryInk,
                  fontSize: 13.5,
                  fontWeight: FontWeight.w500,
                  height: 1.2,
                ),
              ),
            ],
          ),
        ),
        const SizedBox(height: 9),
        Text.rich(
          _gapMessage(required, completed, highlight: primaryInk),
          style: TextStyle(
            color: secondaryInk,
            fontSize: 12,
            fontWeight: FontWeight.w400,
            height: 1.35,
          ),
        ),
      ],
    );
  }
}

TextSpan _gapMessage(
  double required,
  double completed, {
  required Color highlight,
}) {
  if (required <= 0) {
    return const TextSpan(text: '计划总学分尚未提供');
  }
  final difference = required - completed;
  const epsilon = 0.000001;
  if (difference > epsilon) {
    return TextSpan(
      children: [
        const TextSpan(text: '距离计划要求还差 '),
        TextSpan(
          text: '${formatPlanCredits(difference)} 学分',
          style: TextStyle(color: highlight, fontWeight: FontWeight.w600),
        ),
      ],
    );
  }
  if (difference < -epsilon) {
    return TextSpan(
      children: [
        const TextSpan(text: '已超过计划要求 '),
        TextSpan(
          text: '${formatPlanCredits(-difference)} 学分',
          style: TextStyle(color: highlight, fontWeight: FontWeight.w600),
        ),
      ],
    );
  }
  return const TextSpan(text: '已达到计划学分要求');
}

class _OverviewMetric extends StatelessWidget {
  const _OverviewMetric({
    required this.label,
    required this.value,
    required this.glass,
  });

  final String label;
  final String value;
  final bool glass;

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          label,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: TextStyle(
            color: glass ? colors.onSurfaceVariant : const Color(0xFFDCE7FF),
            fontSize: 10.5,
            fontWeight: FontWeight.w500,
            height: 1.2,
          ),
        ),
        const SizedBox(height: 4),
        FittedBox(
          alignment: Alignment.centerLeft,
          fit: BoxFit.scaleDown,
          child: Text(
            value,
            maxLines: 1,
            style: TextStyle(
              color: glass ? colors.onSurface : Colors.white,
              fontSize: 15.5,
              fontWeight: FontWeight.w700,
              height: 1.15,
              fontFeatures: planTabularFigures,
            ),
          ),
        ),
      ],
    );
  }
}

class _CreditRing extends StatelessWidget {
  const _CreditRing({
    required this.progress,
    required this.percentLabel,
    required this.size,
    required this.glass,
  });

  final double progress;
  final String? percentLabel;
  final double size;
  final bool glass;

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    final dark = Theme.of(context).brightness == Brightness.dark;
    final strokeWidth = (size * .09).clamp(6.0, 9.5).toDouble();
    return Semantics(
      container: true,
      label: percentLabel == null ? '学分完成进度暂无数据' : '学分完成进度 $percentLabel',
      child: ExcludeSemantics(
        child: SizedBox.square(
          dimension: size,
          child: TweenAnimationBuilder<double>(
            tween: Tween(begin: 0, end: progress),
            duration: CampusMotion.duration(context, CampusMotion.dataDuration),
            curve: CampusMotion.easeOutCurve,
            builder: (context, animatedProgress, _) => Stack(
              alignment: Alignment.center,
              children: [
                Positioned.fill(
                  child: CustomPaint(
                    painter: _CreditRingPainter(
                      progress: animatedProgress,
                      strokeWidth: strokeWidth,
                      trackColor: glass
                          ? colors.primary.withValues(alpha: dark ? .20 : .13)
                          : Colors.white.withValues(alpha: .24),
                      arcColor: glass ? colors.primary : Colors.white,
                      arcSecondary: glass ? colors.secondary : null,
                    ),
                  ),
                ),
                Padding(
                  padding: EdgeInsets.all(size * .16),
                  child: FittedBox(
                    fit: BoxFit.scaleDown,
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Text(
                          percentLabel ?? '—',
                          style: TextStyle(
                            color: glass ? colors.onSurface : Colors.white,
                            fontSize: 21,
                            fontWeight: FontWeight.w800,
                            height: 1,
                            fontFeatures: planTabularFigures,
                          ),
                        ),
                        const SizedBox(height: 3),
                        Text(
                          '暂计进度',
                          style: TextStyle(
                            color: glass
                                ? colors.onSurfaceVariant
                                : const Color(0xFFDCE7FF),
                            fontSize: 9.5,
                            fontWeight: FontWeight.w500,
                            height: 1.1,
                          ),
                        ),
                      ],
                    ),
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

class _CreditRingPainter extends CustomPainter {
  const _CreditRingPainter({
    required this.progress,
    required this.strokeWidth,
    required this.trackColor,
    required this.arcColor,
    this.arcSecondary,
  });

  final double progress;
  final double strokeWidth;
  final Color trackColor;
  final Color arcColor;
  final Color? arcSecondary;

  @override
  void paint(Canvas canvas, Size size) {
    final center = size.center(Offset.zero);
    final radius = (size.shortestSide - strokeWidth) / 2;
    if (radius <= 0) return;
    canvas.drawCircle(
      center,
      radius,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = strokeWidth
        ..color = trackColor,
    );
    if (progress <= 0) return;
    final rect = Rect.fromCircle(center: center, radius: radius);
    final arc = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = strokeWidth
      ..strokeCap = StrokeCap.round
      ..color = arcColor;
    if (arcSecondary case final secondary?) {
      arc.shader = SweepGradient(
        startAngle: -math.pi / 2,
        endAngle: math.pi * 1.5,
        colors: [arcColor, secondary, arcColor],
        stops: const [0.0, 0.55, 1.0],
        transform: const GradientRotation(-math.pi / 2),
      ).createShader(rect);
    }
    if (progress >= 1) {
      canvas.drawCircle(center, radius, arc);
      return;
    }
    canvas.drawArc(rect, -math.pi / 2, math.pi * 2 * progress, false, arc);
  }

  @override
  bool shouldRepaint(covariant _CreditRingPainter oldDelegate) =>
      oldDelegate.progress != progress ||
      oldDelegate.strokeWidth != strokeWidth ||
      oldDelegate.trackColor != trackColor ||
      oldDelegate.arcColor != arcColor ||
      oldDelegate.arcSecondary != arcSecondary;
}
