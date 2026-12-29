import 'dart:math' as math;

import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../theme/liquid_glass.dart';

/// Opens the custom HSV + HEX color picker dialog.
Future<Color?> showCustomColorPicker(
  BuildContext context, {
  required Color initial,
  String title = '选择颜色',
}) => showDialog<Color>(
  context: context,
  barrierColor: glassModalBarrierColor(context),
  builder: (context) {
    final bottomInset = MediaQuery.viewInsetsOf(context).bottom;
    final glass = Theme.of(context).extension<GlassPalette>();
    final content = ConstrainedBox(
      constraints: const BoxConstraints(maxWidth: 400),
      child: _ColorPickerDialog(initial: initial, title: title),
    );
    if (glass != null) {
      return Dialog(
        insetPadding: EdgeInsets.fromLTRB(24, 24, 24, 24 + bottomInset),
        backgroundColor: Colors.transparent,
        surfaceTintColor: Colors.transparent,
        elevation: 0,
        child: LiquidGlassSurface(
          layer: GlassLayer.modal,
          radius: 24,
          child: Material(type: MaterialType.transparency, child: content),
        ),
      );
    }
    return Dialog(
      insetPadding: EdgeInsets.fromLTRB(24, 24, 24, 24 + bottomInset),
      backgroundColor: Theme.of(context).colorScheme.surface,
      surfaceTintColor: Colors.transparent,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(24)),
      child: content,
    );
  },
);

class _ColorPickerDialog extends StatefulWidget {
  const _ColorPickerDialog({required this.initial, required this.title});

  final Color initial;
  final String title;

  @override
  State<_ColorPickerDialog> createState() => _ColorPickerDialogState();
}

class _ColorPickerDialogState extends State<_ColorPickerDialog> {
  late HSVColor _hsv;
  late final TextEditingController _hex;
  String? _error;

  @override
  void initState() {
    super.initState();
    _hsv = HSVColor.fromColor(widget.initial);
    _hex = TextEditingController(text: _hex6(widget.initial));
  }

  @override
  void dispose() {
    _hex.dispose();
    super.dispose();
  }

  static String _hex6(Color color) => (color.toARGB32() & 0xFFFFFF)
      .toRadixString(16)
      .padLeft(6, '0')
      .toUpperCase();

  static int? _parseHex(String text) {
    final value = text.trim().replaceAll('#', '');
    if (!RegExp(r'^[0-9a-fA-F]{6}$').hasMatch(value)) return null;
    return 0xFF000000 | int.parse(value, radix: 16);
  }

  void _writeHex() {
    final text = _hex6(_hsv.toColor());
    _hex.text = text;
    _hex.selection = TextSelection.collapsed(offset: text.length);
  }

  void _setHsv(HSVColor value) {
    setState(() {
      _hsv = value;
      _error = null;
      _writeHex();
    });
  }

  void _onHexChanged(String text) {
    final parsed = _parseHex(text);
    if (parsed == null) {
      setState(() {
        _error = '请输入 6 位十六进制颜色';
      });
      return;
    }
    setState(() {
      _hsv = HSVColor.fromColor(Color(parsed));
      _error = null;
    });
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    return SingleChildScrollView(
      padding: const EdgeInsets.fromLTRB(20, 18, 20, 10),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(
            widget.title,
            textAlign: TextAlign.center,
            style: theme.textTheme.titleMedium?.copyWith(
              fontSize: 17,
              fontWeight: FontWeight.w800,
            ),
          ),
          const SizedBox(height: 16),
          LayoutBuilder(
            builder: (context, constraints) {
              final panel = math.min(
                280.0,
                math.max(160.0, constraints.maxWidth - 48),
              );
              return Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  SizedBox(
                    width: panel,
                    height: panel,
                    child: ClipRRect(
                      borderRadius: BorderRadius.circular(10),
                      child: _SaturationValueField(
                        color: _hsv,
                        onChanged: _setHsv,
                      ),
                    ),
                  ),
                  const SizedBox(width: 12),
                  SizedBox(
                    width: 28,
                    height: panel,
                    child: _HueField(
                      hue: _hsv.hue,
                      onChanged: (hue) => _setHsv(_hsv.withHue(hue)),
                    ),
                  ),
                ],
              );
            },
          ),
          const SizedBox(height: 16),
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Container(
                width: 54,
                height: 50,
                decoration: BoxDecoration(
                  color: _hsv.toColor(),
                  borderRadius: BorderRadius.circular(10),
                  border: Border.all(color: colors.outlineVariant),
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: TextField(
                  controller: _hex,
                  autocorrect: false,
                  textCapitalization: TextCapitalization.characters,
                  textInputAction: TextInputAction.done,
                  inputFormatters: [
                    FilteringTextInputFormatter.allow(RegExp(r'[0-9a-fA-F]')),
                    LengthLimitingTextInputFormatter(6),
                  ],
                  decoration: InputDecoration(
                    labelText: 'HEX 颜色',
                    prefixText: '#',
                    hintText: 'FA6278',
                    errorText: _error,
                    isDense: true,
                  ),
                  onChanged: _onHexChanged,
                ),
              ),
            ],
          ),
          const SizedBox(height: 10),
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              TextButton(
                onPressed: () => Navigator.pop(context),
                child: const Text('取消'),
              ),
              TextButton(
                onPressed: _error != null
                    ? null
                    : () => Navigator.pop(context, _hsv.toColor()),
                child: const Text('保存'),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

class _SaturationValueField extends StatelessWidget {
  const _SaturationValueField({required this.color, required this.onChanged});

  final HSVColor color;
  final ValueChanged<HSVColor> onChanged;

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, constraints) {
      final width = constraints.maxWidth;
      final height = constraints.maxHeight;
      void update(Offset position) {
        final saturation = (position.dx / width).clamp(0.0, 1.0);
        final value = 1 - (position.dy / height).clamp(0.0, 1.0);
        onChanged(
          HSVColor.fromAHSV(1, color.hue, saturation, value.toDouble()),
        );
      }

      return Semantics(
        label: '饱和度与亮度',
        child: GestureDetector(
          behavior: HitTestBehavior.opaque,
          onPanDown: (details) => update(details.localPosition),
          onPanUpdate: (details) => update(details.localPosition),
          child: Stack(
            children: [
              Positioned.fill(
                child: CustomPaint(painter: _SaturationValuePainter(color.hue)),
              ),
              Positioned(
                left: (color.saturation * width - 9).clamp(0, width - 18),
                top: ((1 - color.value) * height - 9).clamp(0, height - 18),
                child: IgnorePointer(
                  child: Container(
                    width: 18,
                    height: 18,
                    decoration: BoxDecoration(
                      color: Colors.white,
                      shape: BoxShape.circle,
                      border: Border.all(color: Colors.black26),
                      boxShadow: const [
                        BoxShadow(color: Colors.black26, blurRadius: 3),
                      ],
                    ),
                  ),
                ),
              ),
            ],
          ),
        ),
      );
    },
  );
}

class _SaturationValuePainter extends CustomPainter {
  const _SaturationValuePainter(this.hue);

  final double hue;

  @override
  void paint(Canvas canvas, Size size) {
    final rect = Offset.zero & size;
    final hueColor = HSVColor.fromAHSV(1, hue, 1, 1).toColor();
    canvas.drawRect(
      rect,
      Paint()
        ..shader = LinearGradient(
          colors: [Colors.white, hueColor],
          begin: Alignment.centerLeft,
          end: Alignment.centerRight,
        ).createShader(rect),
    );
    canvas.drawRect(
      rect,
      Paint()
        ..shader = const LinearGradient(
          colors: [Colors.transparent, Colors.black],
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
        ).createShader(rect),
    );
  }

  @override
  bool shouldRepaint(covariant _SaturationValuePainter oldDelegate) =>
      oldDelegate.hue != hue;
}

class _HueField extends StatelessWidget {
  const _HueField({required this.hue, required this.onChanged});

  final double hue;
  final ValueChanged<double> onChanged;

  static const _colors = [
    Color(0xFFFF0000),
    Color(0xFFFFFF00),
    Color(0xFF00FF00),
    Color(0xFF00FFFF),
    Color(0xFF0000FF),
    Color(0xFFFF00FF),
    Color(0xFFFF0000),
  ];

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, constraints) {
      final height = constraints.maxHeight;
      void update(Offset position) {
        onChanged((position.dy / height * 360).clamp(0.0, 360.0));
      }

      return Semantics(
        label: '色相',
        child: GestureDetector(
          behavior: HitTestBehavior.opaque,
          onPanDown: (details) => update(details.localPosition),
          onPanUpdate: (details) => update(details.localPosition),
          child: Stack(
            children: [
              Positioned.fill(
                child: DecoratedBox(
                  decoration: BoxDecoration(
                    borderRadius: BorderRadius.circular(10),
                    gradient: const LinearGradient(
                      colors: _colors,
                      begin: Alignment.topCenter,
                      end: Alignment.bottomCenter,
                    ),
                  ),
                ),
              ),
              Positioned(
                top: (hue / 360 * height - 7).clamp(0, height - 14),
                left: 2,
                right: 2,
                child: IgnorePointer(
                  child: Container(
                    height: 14,
                    decoration: BoxDecoration(
                      color: Colors.white,
                      borderRadius: BorderRadius.circular(7),
                      border: Border.all(color: Colors.black54),
                      boxShadow: const [
                        BoxShadow(color: Colors.black26, blurRadius: 3),
                      ],
                    ),
                  ),
                ),
              ),
            ],
          ),
        ),
      );
    },
  );
}
