import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:material_ui/material_ui.dart';

import '../../../core/theme/app_motion.dart';
import '../../../core/theme/liquid_glass.dart';
import '../../timetable/domain/timetable.dart';

typedef SemesterGpaPoint = ({Semester semester, double? gpa});

class SemesterGpaChart extends StatelessWidget {
  const SemesterGpaChart({super.key, required this.points});

  final List<SemesterGpaPoint> points;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final glass = theme.extension<GlassPalette>();
    final values = [
      for (final point in points)
        if (point.gpa case final gpa? when gpa.isFinite) gpa,
    ];
    final body = Padding(
      padding: const EdgeInsets.fromLTRB(14, 12, 14, 13),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          const Text(
            '各学期 GPA 趋势',
            style: TextStyle(fontSize: 14, fontWeight: FontWeight.w800),
          ),
          const SizedBox(height: 10),
          if (values.isEmpty)
            Text('暂无学期 GPA', style: TextStyle(color: colors.onSurfaceVariant))
          else
            _plot(context, values),
        ],
      ),
    );
    if (glass != null) {
      return LiquidGlassSurface(radius: 20, level: 1, child: body);
    }
    return Card(child: body);
  }

  Widget _plot(BuildContext context, List<double> values) {
    final colors = Theme.of(context).colorScheme;
    final lowest = values.reduce(math.min);
    final highest = values.reduce(math.max);
    final lower = math.max(0.0, ((lowest - .15) * 2).floorToDouble() / 2);
    final paddedUpper = ((highest + .15) * 2).ceilToDouble() / 2;
    final upper = math.max(
      lower + .5,
      highest <= 5 ? math.min(5.0, paddedUpper) : paddedUpper,
    );
    final textScaler = MediaQuery.textScalerOf(context);
    final tickHeight = textScaler.scale(10) * 1.2;
    final plotHeight = 94 + tickHeight;
    final axisStyle = TextStyle(
      color: colors.onSurfaceVariant,
      fontSize: 10,
      height: 1.2,
    );
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        SizedBox(
          height: plotHeight,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.end,
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              for (final tick in [upper, (upper + lower) / 2, lower])
                Text(tick.toStringAsFixed(2), style: axisStyle),
            ],
          ),
        ),
        const SizedBox(width: 8),
        Expanded(
          child: LayoutBuilder(
            builder: (context, constraints) => SingleChildScrollView(
              scrollDirection: Axis.horizontal,
              child: SizedBox(
                width: math.max(
                  constraints.maxWidth,
                  points.length * math.max(68.0, textScaler.scale(46)),
                ),
                child: Column(
                  children: [
                    SizedBox(
                      width: double.infinity,
                      height: plotHeight,
                      child: Padding(
                        padding: EdgeInsets.symmetric(vertical: tickHeight / 2),
                        child: TweenAnimationBuilder<double>(
                          tween: Tween(begin: 0, end: 1),
                          duration: CampusMotion.duration(
                            context,
                            CampusMotion.dataDuration,
                          ),
                          curve: CampusMotion.easeOutCurve,
                          builder: (context, progress, _) => CustomPaint(
                            painter: _TrendPainter(
                              points,
                              lower,
                              upper,
                              colors,
                              progress: progress,
                              glass: Theme.of(context)
                                  .extension<GlassPalette>(),
                            ),
                          ),
                        ),
                      ),
                    ),
                    const SizedBox(height: 6),
                    Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        for (final point in points)
                          Expanded(child: _TermLabel(point: point)),
                      ],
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

class _TermLabel extends StatelessWidget {
  const _TermLabel({required this.point});

  static final _schoolTerm = RegExp(r'^(\d{4})-\d{2}(\d{2}) (春|秋)季学期$');

  final SemesterGpaPoint point;

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    final gpa = point.gpa;
    final value = gpa != null && gpa.isFinite ? gpa : null;
    final name = point.semester.name;
    final compactName = name.replaceFirstMapped(
      _schoolTerm,
      (match) => '${match[1]}–${match[2]} ${match[3]}',
    );
    final description =
        '$name · ${value == null ? '暂无 GPA' : 'GPA ${value.toStringAsFixed(4)}'}';
    return Tooltip(
      message: description,
      triggerMode: TooltipTriggerMode.tap,
      excludeFromSemantics: true,
      child: Semantics(
        label: description,
        excludeSemantics: true,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 3),
          child: Column(
            children: [
              Text(
                value?.toStringAsFixed(2) ?? '—',
                style: TextStyle(
                  color: value == null
                      ? colors.onSurfaceVariant
                      : colors.primary,
                  fontSize: 12,
                  fontWeight: FontWeight.w700,
                ),
              ),
              Text(
                compactName,
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
                textAlign: TextAlign.center,
                style: TextStyle(color: colors.onSurfaceVariant, fontSize: 10),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _TrendPainter extends CustomPainter {
  const _TrendPainter(
    this.points,
    this.lower,
    this.upper,
    this.colors, {
    required this.progress,
    this.glass,
  });

  final List<SemesterGpaPoint> points;
  final double lower;
  final double upper;
  final ColorScheme colors;
  final double progress;
  final GlassPalette? glass;

  @override
  void paint(Canvas canvas, Size size) {
    final grid = Paint()
      ..color = colors.outlineVariant.withValues(
        alpha: glass != null ? .55 : 1,
      );
    for (final y in [0.0, size.height / 2, size.height]) {
      canvas.drawLine(Offset(0, y), Offset(size.width, y), grid);
    }

    final segments = <List<Offset>>[];
    var current = <Offset>[];
    final spacing = size.width / points.length;
    for (final (index, point) in points.indexed) {
      final value = point.gpa;
      if (value == null || !value.isFinite) {
        if (current.isNotEmpty) {
          segments.add(current);
          current = <Offset>[];
        }
        continue;
      }
      final x = (index + .5) * spacing;
      final y = size.height * (upper - value) / (upper - lower);
      current.add(Offset(x, y));
    }
    if (current.isNotEmpty) segments.add(current);

    final clipRight = size.width * progress.clamp(0.0, 1.0);
    canvas.save();
    canvas.clipRect(Rect.fromLTWH(0, -10, clipRight + 8, size.height + 20));

    final areaPaint = Paint()
      ..shader = ui.Gradient.linear(Offset.zero, Offset(0, size.height), [
        colors.primary.withValues(alpha: glass != null ? .22 : .16),
        colors.primary.withValues(alpha: 0),
      ]);
    final linePaint = Paint()
      ..color = colors.primary
      ..style = PaintingStyle.stroke
      ..strokeWidth = 2.4
      ..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.round;

    for (final segment in segments) {
      if (segment.length >= 2) {
        final linePath = Path()..moveTo(segment.first.dx, segment.first.dy);
        for (var i = 1; i < segment.length; i++) {
          linePath.lineTo(segment[i].dx, segment[i].dy);
        }
        final areaPath = Path.from(linePath)
          ..lineTo(segment.last.dx, size.height)
          ..lineTo(segment.first.dx, size.height)
          ..close();
        canvas.drawPath(areaPath, areaPaint);
        canvas.drawPath(linePath, linePaint);
      }
    }

    final fill = Paint()..color = colors.primary;
    final halo = Paint()..color = colors.primary.withValues(alpha: .20);
    final ring = Paint()
      ..color = glass != null ? glass!.opaqueSheet : colors.surface;
    for (final segment in segments) {
      for (final dot in segment) {
        canvas.drawCircle(dot, 7.5, halo);
        canvas.drawCircle(dot, 5, ring);
        canvas.drawCircle(dot, 3.5, fill);
      }
    }
    canvas.restore();
  }

  @override
  bool shouldRepaint(_TrendPainter oldDelegate) =>
      points != oldDelegate.points ||
      lower != oldDelegate.lower ||
      upper != oldDelegate.upper ||
      colors != oldDelegate.colors ||
      progress != oldDelegate.progress ||
      glass != oldDelegate.glass;
}
