import 'package:material_ui/material_ui.dart';

/// Shared motion timings and curves used across both the default NEUQ theme and
/// the Liquid Glass theme.
abstract final class CampusMotion {
  static const pressDuration = Duration(milliseconds: 140);
  static const fastDuration = Duration(milliseconds: 200);
  static const mediumDuration = Duration(milliseconds: 280);
  static const dataDuration = Duration(milliseconds: 480);

  static const springCurve = Cubic(.22, .9, .3, 1.03);
  static const easeOutCurve = Curves.easeOutCubic;
  static const easeInOutCurve = Curves.easeInOutCubic;

  static bool disabled(BuildContext context) =>
      MediaQuery.disableAnimationsOf(context) ||
      MediaQuery.reduceMotionOf(context);

  static Duration duration(BuildContext context, Duration normal) =>
      disabled(context) ? Duration.zero : normal;
}

/// Subtle tactile scale feedback when pressing interactive cards or tiles.
class CampusTapScale extends StatefulWidget {
  const CampusTapScale({
    super.key,
    required this.child,
    this.scale = .98,
    this.enabled = true,
  });

  final Widget child;
  final double scale;
  final bool enabled;

  @override
  State<CampusTapScale> createState() => _CampusTapScaleState();
}

class _CampusTapScaleState extends State<CampusTapScale> {
  bool _pressed = false;

  void _setPressed(bool value) {
    final next = value && widget.enabled;
    if (_pressed != next) setState(() => _pressed = next);
  }

  @override
  Widget build(BuildContext context) {
    final duration = CampusMotion.duration(context, CampusMotion.pressDuration);
    return Listener(
      behavior: HitTestBehavior.translucent,
      onPointerDown: (_) => _setPressed(true),
      onPointerUp: (_) => _setPressed(false),
      onPointerCancel: (_) => _setPressed(false),
      child: AnimatedScale(
        scale: _pressed && duration != Duration.zero ? widget.scale : 1,
        duration: duration,
        curve: CampusMotion.easeOutCurve,
        child: widget.child,
      ),
    );
  }
}
