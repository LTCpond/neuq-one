import 'dart:async';
import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/physics.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/scheduler.dart';
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import 'app_motion.dart';
import 'app_theme.dart';

final _themes = <(Brightness, bool, GlassBackgroundColors), ThemeData>{};

ThemeData liquidGlassTheme(
  Brightness brightness, {
  bool opaque = false,
  GlassBackgroundColors customColors = GlassBackgroundColors.defaults,
}) {
  final effectiveColors = opaque
      ? GlassBackgroundColors.defaults
      : customColors;
  final key = (brightness, opaque, effectiveColors);
  final cached = _themes[key];
  if (cached != null) return cached;
  if (_themes.length >= 16) {
    _themes.remove(_themes.keys.first);
  }
  final built = _buildGlassTheme(brightness, opaque, effectiveColors);
  _themes[key] = built;
  return built;
}

/// Loads and caches the GPU optical refraction shader (`shaders/liquid_glass.frag`)
/// on Impeller backends, falling back gracefully on Skia or headless tests.
abstract final class LiquidGlassShader {
  static final ValueNotifier<ui.FragmentProgram?> program = ValueNotifier(null);
  static Future<ui.FragmentProgram?>? _inFlight;

  /// Preloads the liquid-glass shader, sharing a single in-flight Future across
  /// concurrent callers so startup or first-mount never races.
  static Future<ui.FragmentProgram?> precache() {
    final loaded = program.value;
    if (loaded != null) return Future<ui.FragmentProgram?>.value(loaded);
    if (!ui.ImageFilter.isShaderFilterSupported) {
      return Future<ui.FragmentProgram?>.value(null);
    }
    return _inFlight ??=
        ui.FragmentProgram.fromAsset('shaders/liquid_glass.frag').then(
          (compiled) {
            program.value = compiled;
            return compiled;
          },
          onError: (_) {
            _inFlight = null;
            return null;
          },
        );
  }

  static void ensureLoaded() {
    unawaited(precache());
  }
}

/// Optical depth hierarchy inspired by Lens:
/// - `panel`: crystal-clear scrolling cards (`blur: 0` so fast scrolling never
///   causes Impeller backdrop saveLayer darkening flashes over the soft aurora).
/// - `floatingBar`: cutout floating iOS navigation dock & rail with live GPU
///   edge refraction, chromatic dispersion and high saturation over scrolling
///   content.
/// - `modal`: popups, course/grade detail sheets and dialogs with deeper blur
///   and comfortable contrast.
enum GlassLayer {
  /// Primary in-page cards and panels: colorless water-clear center, dual
  /// directional meniscus speculars, zero bottom tint and zero scroll flash.
  panel(
    level: 1,
    blur: 0,
    saturation: 1.0,
    refract: 0,
    chroma: 0,
    zoom: 0,
    shadowBlur: 18,
    shadowOffsetY: 8,
  ),

  /// Cutout iOS floating navigation capsule and rail: low-blur crystal-clear
  /// single-pass Snell refraction, subtle magnification and prismatic edge
  /// dispersion over scrolling content.
  floatingBar(
    level: 3,
    blur: 1.6,
    saturation: 1.40,
    refract: 18.0,
    chroma: 3.4,
    zoom: 0.025,
    shadowBlur: 24,
    shadowOffsetY: 10,
  ),

  /// Modal dialogs, course/grade detail popups, dropdown menus and bottom
  /// sheets: translucent silky frosted glass with deeper blur so background
  /// tones softly shine through while text stays crisp and easy to read.
  modal(
    level: 4,
    blur: 24.0,
    saturation: 1.30,
    refract: 0,
    chroma: 0,
    zoom: 0,
    shadowBlur: 32,
    shadowOffsetY: 14,
  );

  const GlassLayer({
    required this.level,
    required this.blur,
    required this.saturation,
    required this.refract,
    required this.chroma,
    required this.zoom,
    required this.shadowBlur,
    required this.shadowOffsetY,
  });

  final int level;
  final double blur;
  final double saturation;
  final double refract;
  final double chroma;
  final double zoom;
  final double shadowBlur;
  final double shadowOffsetY;
}

/// Builds a single-pass GPU liquid glass refraction + chromatic dispersion +
/// optical micro-blur filter on Impeller (avoiding `ImageFilter.compose` blur
/// coverage expansion so refraction aligns cleanly with the widget's exact
/// clipped bezel), falling back to blur + saturate on non-Impeller backends.
ui.ImageFilter glassBackdropFilter({
  required double blur,
  double saturation = 1.35,
  double radiusPx = 24,
  double refractPx = 18,
  double chromaPx = 3.2,
  double blurPx = 0,
  double zoom = 0.0,
  Rect? rectPx,
  bool isDark = false,
  bool lensMode = false,
  double press = 0.0,
  double dpr = 1.0,
}) {
  final loaded = LiquidGlassShader.program.value;
  if (loaded != null &&
      ui.ImageFilter.isShaderFilterSupported &&
      refractPx > 0) {
    final shader = loaded.fragmentShader()
      ..setFloat(0, 1)
      ..setFloat(1, 1)
      ..setFloat(2, radiusPx)
      ..setFloat(3, refractPx)
      ..setFloat(4, chromaPx)
      ..setFloat(5, blurPx)
      ..setFloat(6, zoom)
      ..setFloat(7, saturation)
      ..setFloat(8, isDark ? 1.0 : 0.0)
      ..setFloat(9, rectPx?.left ?? 0)
      ..setFloat(10, rectPx?.top ?? 0)
      ..setFloat(11, rectPx?.width ?? 0)
      ..setFloat(12, rectPx?.height ?? 0)
      ..setFloat(13, lensMode ? 1.0 : 0.0)
      ..setFloat(14, press.clamp(0.0, 1.0))
      ..setFloat(15, dpr.clamp(1.0, 6.0));
    return ui.ImageFilter.shader(shader, filterQuality: FilterQuality.medium);
  }

  final fallbackBlur = blur > 0.01
      ? ui.ImageFilter.blur(
          sigmaX: blur,
          sigmaY: blur,
          tileMode: TileMode.clamp,
        )
      : ui.ImageFilter.blur(
          sigmaX: 0.01,
          sigmaY: 0.01,
          tileMode: TileMode.clamp,
        );
  if ((saturation - 1.0).abs() < 0.01) return fallbackBlur;
  return ui.ImageFilter.compose(
    outer: fallbackBlur,
    inner: ColorFilter.matrix(_saturationMatrix(saturation)),
  );
}

List<double> _saturationMatrix(double s) {
  final inv = 1.0 - s;
  final r = 0.2126 * inv;
  final g = 0.7152 * inv;
  final b = 0.0722 * inv;
  return <double>[
    r + s, g, b, 0, 0, //
    r, g + s, b, 0, 0, //
    r, g, b + s, 0, 0, //
    0, 0, 0, 1, 0, //
  ];
}

/// Transparent cross-fade + subtle depth transition for Liquid Glass routes so
/// navigating between screens never flashes an opaque white/dark backdrop.
class _LiquidGlassPageTransitionsBuilder extends PageTransitionsBuilder {
  const _LiquidGlassPageTransitionsBuilder();

  @override
  Widget buildTransitions<T>(
    PageRoute<T> route,
    BuildContext context,
    Animation<double> animation,
    Animation<double> secondaryAnimation,
    Widget child,
  ) {
    if (CampusMotion.disabled(context)) return child;
    final enter = CurvedAnimation(
      parent: animation,
      curve: Curves.easeOutCubic,
      reverseCurve: Curves.easeInCubic,
    );
    final exit = CurvedAnimation(
      parent: secondaryAnimation,
      curve: const Interval(0.0, 0.55, curve: Curves.easeOutCubic),
      reverseCurve: const Interval(0.45, 1.0, curve: Curves.easeInCubic),
    );
    return AnimatedBuilder(
      animation: Listenable.merge([enter, exit]),
      child: child,
      builder: (context, content) {
        final opacity = (enter.value * (1.0 - exit.value)).clamp(0.0, 1.0);
        final dx = (1.0 - enter.value) * 24.0 - exit.value * 16.0;
        final scale = 0.985 + 0.015 * enter.value - 0.01 * exit.value;
        return Opacity(
          opacity: opacity,
          child: Transform.translate(
            offset: Offset(dx, 0),
            child: Transform.scale(scale: scale, child: content),
          ),
        );
      },
    );
  }
}

enum _GlassButtonVariant { primary, secondary, ghost }

ThemeData _buildGlassTheme(
  Brightness brightness,
  bool opaque,
  GlassBackgroundColors customColors,
) {
  final base = appTheme(brightness);
  final dark = brightness == Brightness.dark;
  final glass = GlassPalette.resolve(
    brightness,
    customColors: customColors,
    opaque: opaque,
  );

  final primary = dark ? const Color(0xFF8AB4FF) : const Color(0xFF1F5AE5);
  final onPrimary = dark ? const Color(0xFF071B42) : Colors.white;
  final primaryContainer = dark
      ? const Color(0xFF1F3B6D)
      : const Color(0xFFDCE7FF);
  final onPrimaryContainer = dark
      ? const Color(0xFFDBE7FF)
      : const Color(0xFF173B94);
  final secondary = dark ? const Color(0xFF7ADAD2) : const Color(0xFF0F7D7A);
  final secondaryContainer = dark
      ? const Color(0xFF163D42)
      : const Color(0xFFD2F2EE);
  final tertiary = dark ? const Color(0xFFC2B2FF) : const Color(0xFF6049C8);
  final tertiaryContainer = dark
      ? const Color(0xFF32275C)
      : const Color(0xFFEAE4FF);
  final ink = dark ? const Color(0xFFEEF4FF) : const Color(0xFF0F1B33);
  final muted = dark ? const Color(0xFF9DB0CE) : const Color(0xFF4A5D7A);
  final line = dark
      ? const Color(0xFF354D6E).withValues(alpha: opaque ? 1 : .42)
      : const Color(0xFF52697D).withValues(alpha: opaque ? .35 : .14);

  final colors =
      ColorScheme.fromSeed(
        seedColor: const Color(0xFF2459E0),
        brightness: brightness,
      ).copyWith(
        primary: primary,
        onPrimary: onPrimary,
        primaryContainer: primaryContainer,
        onPrimaryContainer: onPrimaryContainer,
        secondary: secondary,
        secondaryContainer: secondaryContainer,
        onSecondaryContainer: dark
            ? const Color(0xFFCFF7F3)
            : const Color(0xFF0D4D4B),
        tertiary: tertiary,
        tertiaryContainer: tertiaryContainer,
        onTertiaryContainer: dark
            ? const Color(0xFFECE6FF)
            : const Color(0xFF3A2788),
        surface: opaque ? glass.face : glass.opaqueSheet,
        onSurface: ink,
        onSurfaceVariant: muted,
        outline: dark ? const Color(0xFF5D7699) : const Color(0xFF7B8FA9),
        outlineVariant: line,
        surfaceContainerLowest: glass.base,
        surfaceContainerLow: glass.fill(1),
        surfaceContainer: glass.fill(2),
        surfaceContainerHigh: glass.fill(3),
        surfaceContainerHighest: dark
            ? const Color(0xFF21344F)
            : const Color(0xFFE3ECFA),
      );

  final login = (dark ? LoginPalette.dark : LoginPalette.light).copyWith(
    background: Colors.transparent,
    brand: primary,
    title: ink,
    subtitle: muted,
    label: ink.withValues(alpha: .86),
    fieldFill: glass.fill(2),
    fieldBorder: line,
    focusBorder: primary,
    fieldText: ink,
    hint: muted,
    buttonBackground: primary,
    buttonForeground: onPrimary,
    secondaryAction: muted,
    divider: line,
    footer: muted,
    icon: muted,
    link: primary,
  );

  ButtonStyle lensButtonStyle(_GlassButtonVariant variant) {
    final isPrimary = variant == _GlassButtonVariant.primary;
    final isGhost = variant == _GlassButtonVariant.ghost;
    const radius = 999.0;
    return ButtonStyle(
      animationDuration: GlassPalette.pressDuration,
      elevation: const WidgetStatePropertyAll(0),
      shadowColor: const WidgetStatePropertyAll(Colors.transparent),
      overlayColor: WidgetStateProperty.resolveWith((states) {
        if (states.contains(WidgetState.pressed)) {
          return (isPrimary ? Colors.black : colors.primary).withValues(
            alpha: dark ? .14 : .07,
          );
        }
        if (states.contains(WidgetState.hovered)) {
          return (isPrimary ? Colors.white : colors.primary).withValues(
            alpha: dark ? .07 : .05,
          );
        }
        return Colors.transparent;
      }),
      shape: const WidgetStatePropertyAll(StadiumBorder()),
      foregroundColor: WidgetStateProperty.resolveWith((states) {
        if (states.contains(WidgetState.disabled)) {
          return colors.onSurfaceVariant.withValues(alpha: .48);
        }
        return isPrimary ? colors.onPrimary : colors.onSurface;
      }),
      backgroundColor: const WidgetStatePropertyAll(Colors.transparent),
      side: const WidgetStatePropertyAll(BorderSide.none),
      backgroundBuilder: (context, states, child) {
        final disabled = states.contains(WidgetState.disabled);
        final pressed = !disabled && states.contains(WidgetState.pressed);
        final hovered = !disabled && states.contains(WidgetState.hovered);
        final focused = !disabled && states.contains(WidgetState.focused);
        final duration = CampusMotion.duration(
          context,
          GlassPalette.pressDuration,
        );

        final Gradient? fillGradient;
        final Color? solidFill;
        if (disabled) {
          fillGradient = null;
          solidFill = isGhost
              ? Colors.transparent
              : glass.fill(1).withValues(alpha: .42);
        } else if (isPrimary) {
          final topHighlight = Colors.white.withValues(
            alpha: pressed ? .05 : (hovered ? .26 : .18),
          );
          final baseBlue = hovered
              ? Color.lerp(colors.primary, Colors.white, dark ? .10 : .08)!
              : pressed
              ? Color.lerp(colors.primary, Colors.black, .12)!
              : colors.primary;
          fillGradient = LinearGradient(
            begin: Alignment.topCenter,
            end: Alignment.bottomCenter,
            colors: [
              Color.alphaBlend(topHighlight, baseBlue),
              baseBlue,
              Color.lerp(baseBlue, Colors.black, pressed ? .12 : .06)!,
            ],
            stops: const [0.0, 0.45, 1.0],
          );
          solidFill = null;
        } else if (isGhost) {
          fillGradient = null;
          solidFill = pressed
              ? glass.recessedTrack
              : hovered
              ? Colors.white.withValues(alpha: dark ? .10 : .28)
              : Colors.transparent;
        } else {
          final body = pressed
              ? glass.recessedTrack
              : hovered
              ? Colors.white.withValues(alpha: dark ? .16 : .38)
              : glass.fill(2);
          fillGradient = LinearGradient(
            begin: Alignment.topCenter,
            end: Alignment.bottomCenter,
            colors: [
              Color.alphaBlend(
                Colors.white.withValues(
                  alpha: dark ? (hovered ? .12 : .07) : (hovered ? .32 : .18),
                ),
                body,
              ),
              body,
            ],
          );
          solidFill = null;
        }

        // Lens avoids uniform bright white borders — use soft directional shadow
        // and whisper-subtle hairline border only where needed for legibility.
        final borderColor = disabled
            ? Colors.transparent
            : isPrimary
            ? Colors.white.withValues(alpha: dark ? .20 : .32)
            : isGhost
            ? Colors.transparent
            : Colors.white.withValues(
                alpha: dark ? (hovered ? .24 : .12) : (hovered ? .60 : .38),
              );

        final shadows = <BoxShadow>[
          if (!disabled && !glass.opaque && isPrimary)
            BoxShadow(
              color: colors.primary.withValues(
                alpha: pressed ? .14 : (hovered ? .34 : .22),
              ),
              blurRadius: pressed ? 6 : (hovered ? 18 : 12),
              offset: Offset(0, pressed ? 2 : (hovered ? 6 : 4)),
              spreadRadius: pressed ? -3 : -2,
            ),
          if (!disabled && !glass.opaque && !isPrimary && !isGhost)
            BoxShadow(
              color: glass.shadow.withValues(
                alpha: pressed
                    ? .08
                    : (hovered ? (dark ? .44 : .22) : (dark ? .30 : .14)),
              ),
              blurRadius: pressed ? 4 : (hovered ? 16 : 12),
              offset: Offset(0, pressed ? 1 : (hovered ? 6 : 4)),
              spreadRadius: -4,
              blurStyle: BlurStyle.outer,
            ),
          if (focused)
            BoxShadow(
              color: colors.primary.withValues(alpha: dark ? .78 : .65),
              blurRadius: 0,
              spreadRadius: 2.5,
            ),
        ];

        final offsetY = duration == Duration.zero
            ? 0.0
            : (pressed ? 0.5 : (hovered ? -1.0 : 0.0));
        final scale = duration == Duration.zero ? 1.0 : (pressed ? 0.97 : 1.0);

        return AnimatedContainer(
          duration: duration,
          curve: CampusMotion.easeOutCurve,
          transform: Matrix4.translationValues(0, offsetY, 0),
          child: AnimatedScale(
            duration: duration,
            curve: CampusMotion.easeOutCurve,
            scale: scale,
            child: AnimatedContainer(
              duration: duration,
              curve: CampusMotion.easeOutCurve,
              decoration: BoxDecoration(
                color: solidFill,
                gradient: fillGradient,
                borderRadius: BorderRadius.circular(radius),
                border: borderColor == Colors.transparent
                    ? null
                    : Border.all(color: borderColor, width: .85),
                boxShadow: shadows,
              ),
              foregroundDecoration: pressed
                  ? BoxDecoration(
                      borderRadius: BorderRadius.circular(radius),
                      gradient: LinearGradient(
                        begin: Alignment.topCenter,
                        end: Alignment.bottomCenter,
                        colors: [
                          Colors.black.withValues(alpha: dark ? .18 : .08),
                          Colors.transparent,
                        ],
                        stops: const [0.0, 0.38],
                      ),
                    )
                  : null,
              child: child,
            ),
          ),
        );
      },
      foregroundBuilder: (context, states, child) => child ?? const SizedBox(),
    );
  }

  final popupBg = opaque
      ? glass.fill(4)
      : glass.face.withValues(alpha: dark ? .82 : .84);
  final pickerBg = Color.alphaBlend(glass.fill(4), glass.base);
  const liquidTransitions = PageTransitionsTheme(
    builders: {
      TargetPlatform.android: _LiquidGlassPageTransitionsBuilder(),
      TargetPlatform.iOS: _LiquidGlassPageTransitionsBuilder(),
      TargetPlatform.macOS: _LiquidGlassPageTransitionsBuilder(),
      TargetPlatform.windows: _LiquidGlassPageTransitionsBuilder(),
      TargetPlatform.linux: _LiquidGlassPageTransitionsBuilder(),
    },
  );

  return base.copyWith(
    colorScheme: colors,
    canvasColor: popupBg,
    scaffoldBackgroundColor: Colors.transparent,
    pageTransitionsTheme: liquidTransitions,
    filledButtonTheme: FilledButtonThemeData(
      style: lensButtonStyle(_GlassButtonVariant.primary),
    ),
    elevatedButtonTheme: ElevatedButtonThemeData(
      style: lensButtonStyle(_GlassButtonVariant.primary),
    ),
    outlinedButtonTheme: OutlinedButtonThemeData(
      style: lensButtonStyle(_GlassButtonVariant.secondary),
    ),
    textButtonTheme: TextButtonThemeData(
      style: lensButtonStyle(_GlassButtonVariant.ghost),
    ),
    iconButtonTheme: IconButtonThemeData(
      style: lensButtonStyle(_GlassButtonVariant.ghost),
    ),
    dialogTheme: DialogThemeData(
      backgroundColor: popupBg,
      surfaceTintColor: Colors.transparent,
      shape: glass.shape(24),
    ),
    datePickerTheme: DatePickerThemeData(
      backgroundColor: pickerBg,
      surfaceTintColor: Colors.transparent,
      shadowColor: glass.shadow,
      shape: glass.shape(24),
      dividerColor: line,
      rangePickerBackgroundColor: pickerBg,
      rangePickerSurfaceTintColor: Colors.transparent,
    ),
    timePickerTheme: TimePickerThemeData(
      backgroundColor: pickerBg,
      shape: glass.shape(24),
    ),
    popupMenuTheme: PopupMenuThemeData(
      color: popupBg,
      surfaceTintColor: Colors.transparent,
      elevation: 12,
      shadowColor: glass.shadow,
      shape: glass.shape(18),
    ),
    chipTheme: base.chipTheme.copyWith(
      backgroundColor: glass.fill(2),
      selectedColor: primary.withValues(alpha: dark ? .26 : .14),
      side: BorderSide(color: line),
      shape: const StadiumBorder(),
    ),
    floatingActionButtonTheme: FloatingActionButtonThemeData(
      backgroundColor: Color.alphaBlend(
        primary.withValues(alpha: dark ? .24 : .14),
        glass.fill(3),
      ),
      foregroundColor: dark ? colors.onSurface : primary,
      shape: glass.shape(20),
      elevation: 4,
      highlightElevation: 2,
    ),
    extensions: [
      glass,
      login,
      CampusPalette(
        brand: primary,
        highlight: tertiaryContainer,
        navigationSelection: primary.withValues(alpha: dark ? .20 : .12),
        availability: primary,
      ),
    ],
    navigationBarTheme: base.navigationBarTheme.copyWith(
      backgroundColor: Colors.transparent,
      height: 62,
      labelPadding: const EdgeInsets.only(top: 1),
      labelTextStyle: WidgetStateProperty.resolveWith(
        (states) => base.navigationBarTheme.labelTextStyle!
            .resolve(states)
            ?.copyWith(
              fontSize: 10.5,
              fontWeight: states.contains(WidgetState.selected)
                  ? FontWeight.w700
                  : FontWeight.w500,
              color: states.contains(WidgetState.selected)
                  ? colors.onSurface
                  : colors.onSurfaceVariant.withValues(alpha: .82),
            ),
      ),
    ),
    cardTheme: base.cardTheme.copyWith(
      color: glass.fill(1),
      surfaceTintColor: Colors.transparent,
      elevation: 0,
      shape: glass.shape(20),
    ),
    dividerTheme: DividerThemeData(color: line, thickness: .75, space: 1),
    inputDecorationTheme: base.inputDecorationTheme.copyWith(
      fillColor: glass.fill(1),
      enabledBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(14),
        borderSide: BorderSide(color: line),
      ),
      focusedBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(14),
        borderSide: BorderSide(color: colors.primary, width: 1.6),
      ),
    ),
    bottomSheetTheme: base.bottomSheetTheme.copyWith(
      backgroundColor: popupBg,
      surfaceTintColor: Colors.transparent,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(28)),
      ),
    ),
  );
}

/// Liquid glass optical meniscus rim:
/// - Whisper-thin neutral contact edge for clean silhouette definition.
/// - Continuous, monotonic top-to-bottom glass rim with a gentle overhead
///   sheen and no middle dip, so wide pills, tall timetable course tiles and
///   cards all stay evenly lit along every edge.
class _GlassEdge extends RoundedRectangleBorder {
  _GlassEdge(this.glass, [BorderRadiusGeometry? borderRadius])
    : super(borderRadius: borderRadius ?? BorderRadius.circular(20));

  final GlassPalette glass;

  @override
  void paint(Canvas canvas, Rect rect, {TextDirection? textDirection}) {
    if (rect.shortestSide < 2) return;
    final resolved = borderRadius.resolve(textDirection);
    final outer = resolved.toRRect(rect);

    if (glass.opaque) {
      canvas.drawRRect(
        outer.deflate(.5),
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = 1
          ..color = glass.rim.withValues(alpha: glass.isDark ? .35 : .65),
      );
      return;
    }

    // 1. Hairline neutral contact contour so ultra-clear crystal edges remain
    //    crisp over bright backgrounds without forming a heavy outline.
    canvas.drawRRect(
      outer.deflate(.35),
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = .55
        ..color = (glass.isDark ? Colors.white : Colors.black).withValues(
          alpha: glass.isDark ? .09 : .055,
        ),
    );

    // 2. Continuous monotonic top-lit rim: stays consistently visible across
    //    all four edges without dipping in the middle or peaking at both ends,
    //    working cleanly for both wide pills and tall timetable course blocks.
    final meniscus = outer.deflate(.65);
    final specular = LinearGradient(
      begin: Alignment.topCenter,
      end: Alignment.bottomCenter,
      colors: glass.isDark
          ? [
              Colors.white.withValues(alpha: .26),
              Colors.white.withValues(alpha: .19),
              Colors.white.withValues(alpha: .16),
            ]
          : [
              Colors.white.withValues(alpha: .62),
              Colors.white.withValues(alpha: .48),
              Colors.white.withValues(alpha: .42),
            ],
      stops: const [0.0, 0.5, 1.0],
    );
    canvas.drawRRect(
      meniscus,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.0
        ..shader = specular.createShader(rect),
    );
  }
}

/// Optional per-slot user color overrides for the 6 Liquid Glass fluid pools:
/// 0: top-left (blue), 1: top-right (mint), 2: center (violet),
/// 3: bottom-left (peach), 4: bottom-right (rose), 5: bottom (lake).
@immutable
class GlassBackgroundColors {
  const GlassBackgroundColors({
    this.blue,
    this.mint,
    this.violet,
    this.peach,
    this.rose,
    this.lake,
  });

  static const defaults = GlassBackgroundColors();
  static const slotCount = 6;
  static const slotLabels = <String>['左上', '右上', '中央', '左下', '右下', '底部'];

  final Color? blue;
  final Color? mint;
  final Color? violet;
  final Color? peach;
  final Color? rose;
  final Color? lake;

  bool get isDefault =>
      blue == null &&
      mint == null &&
      violet == null &&
      peach == null &&
      rose == null &&
      lake == null;

  Color? at(int index) => switch (index) {
    0 => blue,
    1 => mint,
    2 => violet,
    3 => peach,
    4 => rose,
    5 => lake,
    _ => throw RangeError.index(index, this, 'index', null, slotCount),
  };

  GlassBackgroundColors withSlot(int index, Color? color) {
    final normalized = color?.withValues(alpha: 1.0);
    return switch (index) {
      0 => GlassBackgroundColors(
        blue: normalized,
        mint: mint,
        violet: violet,
        peach: peach,
        rose: rose,
        lake: lake,
      ),
      1 => GlassBackgroundColors(
        blue: blue,
        mint: normalized,
        violet: violet,
        peach: peach,
        rose: rose,
        lake: lake,
      ),
      2 => GlassBackgroundColors(
        blue: blue,
        mint: mint,
        violet: normalized,
        peach: peach,
        rose: rose,
        lake: lake,
      ),
      3 => GlassBackgroundColors(
        blue: blue,
        mint: mint,
        violet: violet,
        peach: normalized,
        rose: rose,
        lake: lake,
      ),
      4 => GlassBackgroundColors(
        blue: blue,
        mint: mint,
        violet: violet,
        peach: peach,
        rose: normalized,
        lake: lake,
      ),
      5 => GlassBackgroundColors(
        blue: blue,
        mint: mint,
        violet: violet,
        peach: peach,
        rose: rose,
        lake: normalized,
      ),
      _ => throw RangeError.index(index, this, 'index', null, slotCount),
    };
  }

  String encode() {
    if (isDefault) return '';
    return [
      for (var i = 0; i < slotCount; i++)
        switch (at(i)) {
          final color? =>
            (color.toARGB32() & 0xFFFFFF)
                .toRadixString(16)
                .padLeft(6, '0')
                .toUpperCase(),
          null => '-',
        },
    ].join(',');
  }

  static GlassBackgroundColors decode(String? raw) {
    if (raw == null || raw.trim().isEmpty) return defaults;
    final parts = raw.split(',');
    Color? parseSlot(int index) {
      if (index >= parts.length) return null;
      final token = parts[index].trim().replaceAll('#', '');
      if (!RegExp(r'^[0-9a-fA-F]{6}$').hasMatch(token)) return null;
      return Color(0xFF000000 | int.parse(token, radix: 16));
    }

    return GlassBackgroundColors(
      blue: parseSlot(0),
      mint: parseSlot(1),
      violet: parseSlot(2),
      peach: parseSlot(3),
      rose: parseSlot(4),
      lake: parseSlot(5),
    );
  }

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is GlassBackgroundColors &&
          other.blue == blue &&
          other.mint == mint &&
          other.violet == violet &&
          other.peach == peach &&
          other.rose == rose &&
          other.lake == lake;

  @override
  int get hashCode => Object.hash(blue, mint, violet, peach, rose, lake);
}

/// Adapts a user-selected color to the Liquid Glass fluid mesh for [brightness],
/// keeping hue recognizable while enforcing comfortable WCAG contrast (>= 4.5:1)
/// against Liquid Glass foreground text in both light and dark modes.
Color adaptGlassFluidColor(Color raw, Brightness brightness) {
  final opaque = raw.withValues(alpha: 1.0);
  final hsl = HSLColor.fromColor(opaque);
  if (brightness == Brightness.light) {
    final saturation = hsl.saturation.clamp(0.0, 0.88);
    final lightness = hsl.lightness < 0.72
        ? 0.72 + (hsl.lightness / 0.72) * 0.08
        : hsl.lightness.clamp(0.72, 0.92);
    var adapted = HSLColor.fromAHSL(1.0, hsl.hue, saturation, lightness);
    // Relative luminance >= 0.30 guarantees contrast >= 5.7:1 vs light ink (#0F1B33).
    const minLuminance = 0.30;
    if (adapted.toColor().computeLuminance() < minLuminance) {
      var low = adapted.lightness;
      var high = 0.96;
      for (var i = 0; i < 12; i++) {
        final mid = (low + high) * 0.5;
        if (adapted.withLightness(mid).toColor().computeLuminance() <
            minLuminance) {
          low = mid;
        } else {
          high = mid;
        }
      }
      adapted = adapted.withLightness(high);
    }
    return adapted.toColor();
  }

  final saturation = hsl.saturation < 0.08
      ? hsl.saturation
      : hsl.saturation.clamp(0.35, 0.82);
  final lightness = 0.20 + hsl.lightness * 0.14;
  var adapted = HSLColor.fromAHSL(1.0, hsl.hue, saturation, lightness);
  // Relative luminance <= 0.11 guarantees contrast >= 5.9:1 vs dark ink (#EEF4FF).
  const maxLuminance = 0.11;
  if (adapted.toColor().computeLuminance() > maxLuminance) {
    var low = 0.08;
    var high = adapted.lightness;
    for (var i = 0; i < 12; i++) {
      final mid = (low + high) * 0.5;
      if (adapted.withLightness(mid).toColor().computeLuminance() >
          maxLuminance) {
        high = mid;
      } else {
        low = mid;
      }
    }
    adapted = adapted.withLightness(low);
  }
  return adapted.toColor();
}

class GlassPalette extends ThemeExtension<GlassPalette> {
  const GlassPalette(
    this.base,
    this.blue,
    this.violet,
    this.mint,
    this.face,
    this.rim, {
    this.peach = const Color(0xFFFFCDB4),
    this.rose = const Color(0xFFF5BBE0),
    this.lake = const Color(0xFF94B9FF),
    this.shadow = const Color(0x28213552),
    this.isDark = false,
    this.opaque = false,
  });

  static const pressDuration = CampusMotion.pressDuration;
  static const selectionDuration = CampusMotion.mediumDuration;
  static const ambientPeriod = Duration(seconds: 42);
  static const slowRasterFrame = Duration(milliseconds: 24);
  static const slowFrameLimit = 8;
  static const toolbarBlur = 1.8;
  static const surfaceBlur = 0.0;

  final bool opaque;
  final bool isDark;
  final Color base, blue, violet, mint, peach, rose, lake, face, rim, shadow;

  /// 6-color Coastal Mesh (海岸六色流体) light palette:
  /// sky blue, sea mint, soft lavender, warm peach, cherry rose & lake blue.
  static const light = GlassPalette(
    Color(0xFFEEF4FC),
    Color(0xFF7AC4FF),
    Color(0xFFC6ACFF),
    Color(0xFF7EE8DA),
    Colors.white,
    Color(0xB8FFFFFF),
    peach: Color(0xFFFFCDB4),
    rose: Color(0xFFF5BBE0),
    lake: Color(0xFF94B9FF),
    shadow: Color(0x261B2D4A),
    isDark: false,
  );

  /// 6-color Coastal Mesh (海岸六色流体) dark palette:
  /// cobalt, jade teal, violet, amber rose, midnight indigo & deep ocean teal.
  static const dark = GlassPalette(
    Color(0xFF050B18),
    Color(0xFF114A9E),
    Color(0xFF482280),
    Color(0xFF0B6370),
    Color(0xFF141E30),
    Color(0x66FFFFFF),
    peach: Color(0xFF6B2645),
    rose: Color(0xFF29226E),
    lake: Color(0xFF0F5269),
    shadow: Color(0x66020612),
    isDark: true,
  );

  static GlassPalette resolve(
    Brightness brightness, {
    GlassBackgroundColors customColors = GlassBackgroundColors.defaults,
    bool opaque = false,
  }) {
    final defaults = brightness == Brightness.dark ? dark : light;
    if (opaque) return defaults.asOpaque();
    if (customColors.isDefault) return defaults;
    Color pick(Color? custom, Color fallback) =>
        custom == null ? fallback : adaptGlassFluidColor(custom, brightness);
    return defaults.copyWith(
      blue: pick(customColors.blue, defaults.blue),
      mint: pick(customColors.mint, defaults.mint),
      violet: pick(customColors.violet, defaults.violet),
      peach: pick(customColors.peach, defaults.peach),
      rose: pick(customColors.rose, defaults.rose),
      lake: pick(customColors.lake, defaults.lake),
    );
  }

  List<Color> get fluidColors => [blue, mint, violet, peach, rose, lake];

  Color fluidColorAt(int index) => switch (index) {
    0 => blue,
    1 => mint,
    2 => violet,
    3 => peach,
    4 => rose,
    5 => lake,
    _ => throw RangeError.index(
      index,
      this,
      'index',
      null,
      GlassBackgroundColors.slotCount,
    ),
  };

  GlassPalette asOpaque() => GlassPalette(
    base,
    base,
    base,
    base,
    isDark ? const Color(0xFF162235) : Colors.white,
    isDark ? const Color(0xFF3A4E6E) : const Color(0xFFC5D5EE),
    peach: base,
    rose: base,
    lake: base,
    shadow: shadow,
    isDark: isDark,
    opaque: true,
  );

  Color get opaqueSheet => isDark ? const Color(0xFF142134) : Colors.white;

  /// Ultra-clear colorless recessed well for slidable segmented tracks.
  Color get recessedTrack {
    if (opaque) {
      return isDark ? const Color(0xFF1A283C) : const Color(0xFFE4ECF7);
    }
    return isDark
        ? Colors.white.withValues(alpha: .06)
        : Colors.black.withValues(alpha: .045);
  }

  ShapeBorder shape(double radius) =>
      _GlassEdge(this, BorderRadius.circular(radius));

  Color fill(int level) {
    if (opaque) {
      return switch (level) {
        0 => Colors.transparent,
        1 => face,
        2 => isDark ? const Color(0xFF1B2A40) : const Color(0xFFF6F9FF),
        3 => isDark ? const Color(0xFF1F314A) : const Color(0xFFF0F5FE),
        _ => isDark ? const Color(0xFF182538) : Colors.white,
      };
    }
    // Pure colorless liquid-crystal transparency for panels & floating bars,
    // plus translucent silky frosted glass for modals and menus (level 4).
    // 1: panel (8%/6%), 2: controls (12%/10%), 3: floating dock (6%/5%), 4: modal (58%/62%).
    final alphas = isDark
        ? const [0.0, .06, .10, .05, .62]
        : const [0.0, .08, .12, .06, .58];
    return face.withValues(alpha: alphas[level.clamp(0, 4)]);
  }

  /// Whisper-light translucent glass fill tinted with an accent color while
  /// keeping the surface genuinely transmissive.
  Color tintedFill(Color tint, {int level = 1, double strength = .07}) {
    final baseFill = fill(level);
    return Color.alphaBlend(
      tint.withValues(alpha: isDark ? strength * 1.15 : strength * .85),
      baseFill,
    );
  }

  /// Pure colorless liquid crystal sheen: crisp neutral top specular veil
  /// fading rapidly into a water-clear interior with ZERO bottom tinting.
  /// For modals (level >= 4), keeps high uniform frosted opacity for effortless
  /// text legibility over busy backgrounds.
  LinearGradient sheenGradient({
    int level = 1,
    Color? tint,
    double tintStrength = .07,
  }) {
    final body = fill(level);
    if (opaque) {
      return LinearGradient(
        begin: Alignment.topLeft,
        end: Alignment.bottomRight,
        colors: [body, body],
      );
    }
    if (level >= 4) {
      final topSheen = Colors.white.withValues(alpha: isDark ? .06 : .14);
      return LinearGradient(
        begin: Alignment.topCenter,
        end: Alignment.bottomCenter,
        colors: [Color.alphaBlend(topSheen, body), body],
        stops: const [0.0, 0.25],
      );
    }
    final topSpecular = Colors.white.withValues(alpha: isDark ? .09 : .24);
    final clearCenter = body.withValues(alpha: (body.a * .45).clamp(0.0, 1.0));
    final clearBottom = body.withValues(alpha: (body.a * .55).clamp(0.0, 1.0));
    return LinearGradient(
      begin: Alignment.topCenter,
      end: Alignment.bottomCenter,
      colors: [Color.alphaBlend(topSpecular, body), clearCenter, clearBottom],
      stops: const [0.0, 0.28, 1.0],
    );
  }

  @override
  GlassPalette copyWith({
    Color? base,
    Color? blue,
    Color? violet,
    Color? mint,
    Color? peach,
    Color? rose,
    Color? lake,
    Color? face,
    Color? rim,
    Color? shadow,
    bool? isDark,
    bool? opaque,
  }) => GlassPalette(
    base ?? this.base,
    blue ?? this.blue,
    violet ?? this.violet,
    mint ?? this.mint,
    face ?? this.face,
    rim ?? this.rim,
    peach: peach ?? this.peach,
    rose: rose ?? this.rose,
    lake: lake ?? this.lake,
    shadow: shadow ?? this.shadow,
    isDark: isDark ?? this.isDark,
    opaque: opaque ?? this.opaque,
  );

  @override
  GlassPalette lerp(GlassPalette? other, double t) {
    if (other == null) return this;
    Color blend(Color a, Color b) => Color.lerp(a, b, t)!;
    return GlassPalette(
      blend(base, other.base),
      blend(blue, other.blue),
      blend(violet, other.violet),
      blend(mint, other.mint),
      blend(face, other.face),
      blend(rim, other.rim),
      peach: blend(peach, other.peach),
      rose: blend(rose, other.rose),
      lake: blend(lake, other.lake),
      shadow: blend(shadow, other.shadow),
      isDark: t < .5 ? isDark : other.isDark,
      opaque: t < .5 ? opaque : other.opaque,
    );
  }

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is GlassPalette &&
          other.base == base &&
          other.blue == blue &&
          other.violet == violet &&
          other.mint == mint &&
          other.peach == peach &&
          other.rose == rose &&
          other.lake == lake &&
          other.face == face &&
          other.rim == rim &&
          other.shadow == shadow &&
          other.isDark == isDark &&
          other.opaque == opaque;

  @override
  int get hashCode => Object.hash(
    base,
    blue,
    violet,
    mint,
    peach,
    rose,
    lake,
    face,
    rim,
    shadow,
    isDark,
    opaque,
  );
}

/// Reusable crystal-clear Liquid Glass container aligned with Lens optics:
/// - Ultra-clear center with directional top specular highlight (no white ring).
/// - GPU edge refraction + chromatic dispersion (`shaders/liquid_glass.frag`)
///   on floating bars and modals (`blur > 0`), and `blur: 0` on scrolling
///   panels so cards never flash dark during scrolling.
class LiquidGlassSurface extends StatelessWidget {
  const LiquidGlassSurface({
    super.key,
    required this.child,
    this.layer = GlassLayer.panel,
    this.radius = 20,
    this.borderRadius,
    this.level,
    this.blur,
    this.saturation,
    this.refract,
    this.chroma,
    this.zoom,
    this.tint,
    this.tintStrength = .07,
    this.elevated = true,
    this.padding,
    this.onTap,
  });

  final Widget child;
  final GlassLayer layer;
  final double radius;
  final BorderRadius? borderRadius;
  final int? level;
  final double? blur;
  final double? saturation;
  final double? refract;
  final double? chroma;
  final double? zoom;
  final Color? tint;
  final double tintStrength;
  final bool elevated;
  final EdgeInsetsGeometry? padding;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final glass = Theme.of(context).extension<GlassPalette>();
    if (glass == null) return child;

    final effectiveRadius = borderRadius ?? BorderRadius.circular(radius);
    final effectiveLevel = level ?? layer.level;
    final effectiveBlur = blur ?? layer.blur;
    final effectiveSaturation = saturation ?? layer.saturation;
    final effectiveRefract = refract ?? layer.refract;
    final effectiveChroma = chroma ?? layer.chroma;
    final effectiveZoom = zoom ?? layer.zoom;
    final useBackdrop =
        (effectiveBlur > 0 || effectiveRefract > 0) &&
        !glass.opaque &&
        !MediaQuery.highContrastOf(context);
    if (useBackdrop) LiquidGlassShader.ensureLoaded();
    final dpr = MediaQuery.devicePixelRatioOf(context);
    final cornerRadius = (borderRadius?.topLeft.x ?? radius)
        .clamp(4.0, 48.0)
        .toDouble();
    final padded = padding == null
        ? child
        : Padding(padding: padding!, child: child);

    Widget body = DecoratedBox(
      decoration: BoxDecoration(
        borderRadius: effectiveRadius,
        gradient: glass.sheenGradient(level: effectiveLevel),
      ),
      child: padded,
    );

    if (onTap != null) {
      body = Material(
        type: MaterialType.transparency,
        child: InkWell(
          borderRadius: effectiveRadius,
          onTap: onTap,
          child: body,
        ),
      );
    }

    if (useBackdrop) {
      body = ValueListenableBuilder<ui.FragmentProgram?>(
        valueListenable: LiquidGlassShader.program,
        child: body,
        builder: (context, program, childWidget) => _LiquidGlassBackdrop(
          blur: effectiveBlur,
          saturation: effectiveSaturation,
          radius: cornerRadius,
          refract: effectiveRefract,
          chroma: effectiveChroma,
          zoom: effectiveZoom,
          dpr: dpr,
          isDark: glass.isDark,
          program: program,
          child: childWidget!,
        ),
      );
    }

    final clipped = ClipRRect(
      borderRadius: effectiveRadius,
      child: CustomPaint(
        foregroundPainter: _GlassRimPainter(glass, effectiveRadius),
        child: body,
      ),
    );

    if (!elevated || glass.opaque) return clipped;

    // Draw drop shadow strictly OUTSIDE the transparent glass silhouette so
    // large transparent cards never show a gray shadow box in their center.
    return CustomPaint(
      painter: _GlassOuterShadowPainter(
        borderRadius: effectiveRadius,
        color: glass.shadow,
        blurRadius: glass.isDark ? layer.shadowBlur * 1.15 : layer.shadowBlur,
        offsetY: layer.shadowOffsetY,
        spreadRadius: -6,
      ),
      child: clipped,
    );
  }
}

/// Custom backdrop filter host that tracks screen metrics changes (rotations,
/// foldables, keyboard resize) and ancestor transform changes (route slides,
/// scrolling inside a RepaintBoundary) so `shaders/liquid_glass.frag` always
/// anchors refraction strictly to THIS widget's live physical bounds.
class _LiquidGlassBackdrop extends StatefulWidget {
  const _LiquidGlassBackdrop({
    required this.blur,
    required this.saturation,
    required this.radius,
    required this.refract,
    required this.chroma,
    required this.zoom,
    required this.dpr,
    required this.isDark,
    this.lensMode = false,
    this.press = 0,
    this.program,
    this.trackingPhase = 0,
    required this.child,
  });

  final double blur;
  final double saturation;
  final double radius;
  final double refract;
  final double chroma;
  final double zoom;
  final double dpr;
  final bool isDark;
  final bool lensMode;
  final double press;
  final ui.FragmentProgram? program;
  final double trackingPhase;
  final Widget child;

  @override
  State<_LiquidGlassBackdrop> createState() => _LiquidGlassBackdropState();
}

class _LiquidGlassBackdropState extends State<_LiquidGlassBackdrop>
    with WidgetsBindingObserver {
  Timer? _metricsSettleTimer;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
  }

  void _markDirty() {
    if (!mounted) return;
    context.findRenderObject()?.markNeedsPaint();
    SchedulerBinding.instance.ensureVisualUpdate();
  }

  @override
  void didChangeMetrics() {
    _markDirty();
    WidgetsBinding.instance.addPostFrameCallback((_) => _markDirty());
    _metricsSettleTimer?.cancel();
    _metricsSettleTimer = Timer(const Duration(milliseconds: 160), _markDirty);
  }

  @override
  void dispose() {
    _metricsSettleTimer?.cancel();
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => _LiquidGlassBackdropRenderWidget(
    blur: widget.blur,
    saturation: widget.saturation,
    radius: widget.radius,
    refract: widget.refract,
    chroma: widget.chroma,
    zoom: widget.zoom,
    dpr: widget.dpr,
    isDark: widget.isDark,
    lensMode: widget.lensMode,
    press: widget.press,
    program: widget.program,
    trackingPhase: widget.trackingPhase,
    child: widget.child,
  );
}

class _LiquidGlassBackdropRenderWidget extends SingleChildRenderObjectWidget {
  const _LiquidGlassBackdropRenderWidget({
    required this.blur,
    required this.saturation,
    required this.radius,
    required this.refract,
    required this.chroma,
    required this.zoom,
    required this.dpr,
    required this.isDark,
    required this.lensMode,
    required this.press,
    this.program,
    this.trackingPhase = 0,
    required super.child,
  });

  final double blur;
  final double saturation;
  final double radius;
  final double refract;
  final double chroma;
  final double zoom;
  final double dpr;
  final bool isDark;
  final bool lensMode;
  final double press;
  final ui.FragmentProgram? program;
  final double trackingPhase;

  @override
  _RenderLiquidGlassBackdrop createRenderObject(BuildContext context) =>
      _RenderLiquidGlassBackdrop(
        blur,
        saturation,
        radius,
        refract,
        chroma,
        zoom,
        dpr,
        isDark,
        lensMode,
        press,
        program,
        trackingPhase,
      );

  @override
  void updateRenderObject(
    BuildContext context,
    _RenderLiquidGlassBackdrop renderObject,
  ) {
    renderObject
      ..blur = blur
      ..saturation = saturation
      ..radius = radius
      ..refract = refract
      ..chroma = chroma
      ..zoom = zoom
      ..dpr = dpr
      ..isDark = isDark
      ..lensMode = lensMode
      ..press = press
      ..program = program
      ..trackingPhase = trackingPhase;
  }
}

class _RenderLiquidGlassBackdrop extends RenderProxyBox {
  _RenderLiquidGlassBackdrop(
    this._blur,
    this._saturation,
    this._radius,
    this._refract,
    this._chroma,
    this._zoom,
    this._dpr,
    this._isDark,
    this._lensMode,
    this._press,
    this._program,
    this._trackingPhase,
  );

  double _blur;
  set blur(double value) {
    if (_blur == value) return;
    _blur = value;
    markNeedsPaint();
  }

  double _saturation;
  set saturation(double value) {
    if (_saturation == value) return;
    _saturation = value;
    markNeedsPaint();
  }

  double _radius;
  set radius(double value) {
    if (_radius == value) return;
    _radius = value;
    markNeedsPaint();
  }

  double _refract;
  set refract(double value) {
    if (_refract == value) return;
    _refract = value;
    markNeedsPaint();
  }

  double _chroma;
  set chroma(double value) {
    if (_chroma == value) return;
    _chroma = value;
    markNeedsPaint();
  }

  double _zoom;
  set zoom(double value) {
    if (_zoom == value) return;
    _zoom = value;
    markNeedsPaint();
  }

  double _dpr;
  set dpr(double value) {
    if (_dpr == value) return;
    _dpr = value;
    markNeedsPaint();
  }

  bool _isDark;
  set isDark(bool value) {
    if (_isDark == value) return;
    _isDark = value;
    markNeedsPaint();
  }

  bool _lensMode;
  set lensMode(bool value) {
    if (_lensMode == value) return;
    _lensMode = value;
    markNeedsPaint();
  }

  double _press;
  set press(double value) {
    if (_press == value) return;
    _press = value;
    markNeedsPaint();
  }

  ui.FragmentProgram? _program;
  set program(ui.FragmentProgram? value) {
    if (_program == value) return;
    _program = value;
    markNeedsPaint();
  }

  double _trackingPhase;
  set trackingPhase(double value) {
    if (_trackingPhase == value) return;
    _trackingPhase = value;
    markNeedsPaint();
  }

  final LayerHandle<_GlassTransformTrackingLayer> _trackerHandle =
      LayerHandle<_GlassTransformTrackingLayer>();
  final LayerHandle<BackdropFilterLayer> _filterHandle =
      LayerHandle<BackdropFilterLayer>();
  bool _repaintScheduled = false;

  @override
  bool get alwaysNeedsCompositing => child != null;

  Size get _rootScreenSize => switch (owner?.rootNode) {
    final RenderView rv => rv.size,
    final RenderBox rb => rb.size,
    _ => Size.zero,
  };

  /// When nested inside a parent BackdropFilter (e.g. the sliding lens inside
  /// the floating bottom navigation dock), Impeller executes this shader in the
  /// parent SaveLayer's local subpass coordinates rather than root screen coords.
  RenderObject? _findBackdropAncestor() {
    RenderObject? node = parent;
    while (node != null) {
      if (node is _RenderLiquidGlassBackdrop || node is RenderBackdropFilter) {
        return node;
      }
      node = node.parent;
    }
    return null;
  }

  void _scheduleTransformRepaint() {
    if (_repaintScheduled || !attached) return;
    _repaintScheduled = true;
    SchedulerBinding.instance.addPostFrameCallback((_) {
      _repaintScheduled = false;
      if (attached) markNeedsPaint();
    });
    SchedulerBinding.instance.ensureVisualUpdate();
  }

  @override
  void dispose() {
    _trackerHandle.layer = null;
    _filterHandle.layer = null;
    super.dispose();
  }

  @override
  void paint(PaintingContext context, Offset offset) {
    if (child == null) {
      _trackerHandle.layer = null;
      _filterHandle.layer = null;
      return;
    }
    assert(needsCompositing);
    Rect? rectPx;
    if (_refract > 0) {
      final ancestor = _findBackdropAncestor();
      final transform = getTransformTo(ancestor);
      final localRect = MatrixUtils.transformRect(
        transform,
        Offset.zero & size,
      );
      rectPx = Rect.fromLTRB(
        localRect.left * _dpr,
        localRect.top * _dpr,
        localRect.right * _dpr,
        localRect.bottom * _dpr,
      );

      final tracker = (_trackerHandle.layer ??= _GlassTransformTrackingLayer())
        ..renderObject = this
        ..lastTransform = transform
        ..lastScreenSize = _rootScreenSize
        ..onTransformChanged = _scheduleTransformRepaint;
      context.pushLayer(tracker, (_, _) {}, offset);
    } else {
      _trackerHandle.layer = null;
    }

    final filterLayer = (_filterHandle.layer ??= BackdropFilterLayer())
      ..filter = glassBackdropFilter(
        blur: _blur,
        saturation: _saturation,
        radiusPx: _radius * _dpr,
        refractPx: _refract * _dpr,
        chromaPx: _chroma * _dpr,
        blurPx: _blur * _dpr,
        zoom: _zoom,
        rectPx: rectPx,
        isDark: _isDark,
        lensMode: _lensMode,
        press: _press,
        dpr: _dpr,
      )
      ..blendMode = BlendMode.srcOver;
    context.pushLayer(filterLayer, super.paint, offset);
  }
}

/// Tracks ancestor transform and root screen size changes across composited
/// frames (e.g. route slide transitions or RepaintBoundary scrolling) so the
/// refraction shader's `u_rect` never lags behind the visual widget bounds.
class _GlassTransformTrackingLayer extends OffsetLayer {
  _RenderLiquidGlassBackdrop? renderObject;
  VoidCallback? onTransformChanged;
  Matrix4? lastTransform;
  Size? lastScreenSize;

  @override
  bool get alwaysNeedsAddToScene => true;

  @override
  void addToScene(ui.SceneBuilder builder) {
    super.addToScene(builder);
    final ro = renderObject;
    if (ro == null || !ro.attached) return;
    final current = ro.getTransformTo(ro._findBackdropAncestor());
    final screen = ro._rootScreenSize;
    if (!MatrixUtils.matrixEquals(current, lastTransform) ||
        screen != lastScreenSize) {
      lastTransform = current;
      lastScreenSize = screen;
      onTransformChanged?.call();
    }
  }
}

/// Paints a soft offset drop shadow clipped STRICTLY OUTSIDE the rounded rect
/// (`ui.ClipOp.difference`) so transparent glass interiors never darken or turn
/// gray in the middle.
class _GlassOuterShadowPainter extends CustomPainter {
  const _GlassOuterShadowPainter({
    required this.borderRadius,
    required this.color,
    required this.blurRadius,
    required this.offsetY,
    this.spreadRadius = -4,
  });

  final BorderRadius borderRadius;
  final Color color;
  final double blurRadius;
  final double offsetY;
  final double spreadRadius;

  @override
  void paint(Canvas canvas, Size size) {
    if (size.isEmpty || color.a <= 0 || blurRadius <= 0) return;
    final rect = Offset.zero & size;
    final outer = borderRadius.toRRect(rect);
    final shadowRRect = outer.shift(Offset(0, offsetY)).inflate(spreadRadius);
    final clipBounds = rect.inflate(blurRadius * 3 + offsetY.abs() + 16);
    final outsideOnly = Path()
      ..fillType = PathFillType.evenOdd
      ..addRect(clipBounds)
      ..addRRect(outer);
    canvas.save();
    canvas.clipPath(outsideOnly);
    canvas.drawRRect(
      shadowRRect,
      Paint()
        ..color = color
        ..maskFilter = MaskFilter.blur(
          BlurStyle.normal,
          Shadow.convertRadiusToSigma(blurRadius),
        ),
    );
    canvas.restore();
  }

  @override
  bool shouldRepaint(_GlassOuterShadowPainter oldDelegate) =>
      oldDelegate.borderRadius != borderRadius ||
      oldDelegate.color != color ||
      oldDelegate.blurRadius != blurRadius ||
      oldDelegate.offsetY != offsetY ||
      oldDelegate.spreadRadius != spreadRadius;
}

class _GlassRimPainter extends CustomPainter {
  const _GlassRimPainter(this.glass, this.borderRadius);

  final GlassPalette glass;
  final BorderRadius borderRadius;

  @override
  void paint(Canvas canvas, Size size) {
    _GlassEdge(glass, borderRadius).paint(canvas, Offset.zero & size);
  }

  @override
  bool shouldRepaint(_GlassRimPainter oldDelegate) =>
      oldDelegate.glass != glass || oldDelegate.borderRadius != borderRadius;
}

/// Modal bottom sheet background helper: transparent in Liquid Glass so
/// [LiquidGlassSheet] renders high-legibility frosted glass over the page,
/// and solid `surface` in the default NEUQ theme.
Color glassModalSheetBackground(BuildContext context) {
  final theme = Theme.of(context);
  return theme.extension<GlassPalette>() != null
      ? Colors.transparent
      : theme.colorScheme.surface;
}

Color glassModalBarrierColor(BuildContext context) {
  final glass = Theme.of(context).extension<GlassPalette>();
  if (glass == null) return const Color(0x55111B2F);
  return glass.isDark ? const Color(0x64020610) : const Color(0x300D182E);
}

/// Wraps modal bottom sheet content in a `GlassLayer.modal` frosted glass
/// surface when Liquid Glass is active; passes through untouched in default.
class LiquidGlassSheet extends StatelessWidget {
  const LiquidGlassSheet({
    super.key,
    required this.child,
    this.topRadius = 28,
    this.showDragHandle = false,
  });

  final Widget child;
  final double topRadius;
  final bool showDragHandle;

  @override
  Widget build(BuildContext context) {
    final glass = Theme.of(context).extension<GlassPalette>();
    final colors = Theme.of(context).colorScheme;
    final content = showDragHandle
        ? Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Padding(
                padding: const EdgeInsets.only(top: 10, bottom: 4),
                child: Center(
                  child: Container(
                    width: 42,
                    height: 4,
                    decoration: BoxDecoration(
                      color: colors.onSurfaceVariant.withValues(alpha: .42),
                      borderRadius: BorderRadius.circular(2),
                    ),
                  ),
                ),
              ),
              Flexible(child: child),
            ],
          )
        : child;
    if (glass == null) return content;
    return LiquidGlassSurface(
      layer: GlassLayer.modal,
      borderRadius: BorderRadius.vertical(top: Radius.circular(topRadius)),
      child: Material(type: MaterialType.transparency, child: content),
    );
  }
}

/// Compact modal dialog that renders a standard [AlertDialog] in the default
/// NEUQ theme and a properly-sized `GlassLayer.modal` Liquid Glass dialog card
/// (hugging intrinsic content height and handling keyboard insets natively)
/// when Liquid Glass is active.
class LiquidGlassDialog extends StatelessWidget {
  const LiquidGlassDialog({
    super.key,
    this.title,
    this.content,
    this.actions,
    this.scrollable = false,
    this.radius = 26,
  });

  final Widget? title;
  final Widget? content;
  final List<Widget>? actions;
  final bool scrollable;
  final double radius;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final glass = theme.extension<GlassPalette>();
    if (glass == null) {
      return AlertDialog(
        scrollable: scrollable,
        title: title,
        content: content,
        actions: actions,
      );
    }

    final colors = theme.colorScheme;
    final titleWidget = title == null
        ? null
        : DefaultTextStyle.merge(
            style: (theme.textTheme.titleLarge ?? const TextStyle()).copyWith(
              color: colors.onSurface,
              fontSize: 19,
              fontWeight: FontWeight.w800,
              height: 1.25,
            ),
            child: title!,
          );
    final contentWidget = content == null
        ? null
        : DefaultTextStyle.merge(
            style: (theme.textTheme.bodyMedium ?? const TextStyle()).copyWith(
              color: colors.onSurface.withValues(alpha: .9),
              height: 1.5,
            ),
            child: content!,
          );

    return Dialog(
      backgroundColor: Colors.transparent,
      surfaceTintColor: Colors.transparent,
      shadowColor: Colors.transparent,
      elevation: 0,
      shape: const RoundedRectangleBorder(),
      insetPadding: const EdgeInsets.symmetric(horizontal: 24, vertical: 24),
      child: ConstrainedBox(
        constraints: const BoxConstraints(minWidth: 280, maxWidth: 440),
        child: LiquidGlassSurface(
          layer: GlassLayer.modal,
          radius: radius,
          child: Material(
            type: MaterialType.transparency,
            child: Padding(
              padding: const EdgeInsets.fromLTRB(22, 20, 22, 16),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  if (titleWidget != null) ...[
                    titleWidget,
                    const SizedBox(height: 14),
                  ],
                  if (contentWidget != null)
                    Flexible(
                      child: SingleChildScrollView(child: contentWidget),
                    ),
                  if (actions != null && actions!.isNotEmpty) ...[
                    const SizedBox(height: 18),
                    OverflowBar(
                      alignment: MainAxisAlignment.end,
                      spacing: 8,
                      overflowSpacing: 8,
                      children: actions!,
                    ),
                  ],
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// Drop-in replacement for [PopupMenuButton] that renders the standard Material
/// popup menu in the default NEUQ theme and a real blurred `GlassLayer.modal`
/// frosted glass menu in Liquid Glass (preserving [PopupMenuItem] and
/// [CheckedPopupMenuItem] semantics and interactions).
class LiquidGlassPopupMenuButton<T> extends StatelessWidget {
  const LiquidGlassPopupMenuButton({
    super.key,
    required this.itemBuilder,
    this.initialValue,
    this.onSelected,
    this.tooltip,
    this.enabled = true,
    this.position,
    this.borderRadius,
    this.padding = const EdgeInsets.all(8.0),
    this.iconSize,
    this.icon,
    this.child,
  });

  final PopupMenuItemBuilder<T> itemBuilder;
  final T? initialValue;
  final PopupMenuItemSelected<T>? onSelected;
  final String? tooltip;
  final bool enabled;
  final PopupMenuPosition? position;
  final BorderRadius? borderRadius;
  final EdgeInsetsGeometry padding;
  final double? iconSize;
  final Widget? icon;
  final Widget? child;

  Future<void> _openGlassMenu(BuildContext context) async {
    final items = itemBuilder(context);
    if (items.isEmpty) return;

    final button = context.findRenderObject()! as RenderBox;
    final navigator = Navigator.of(context);
    final overlay = navigator.overlay!.context.findRenderObject()! as RenderBox;
    final menuPosition = position ?? PopupMenuPosition.over;
    final offset = menuPosition == PopupMenuPosition.under
        ? Offset(0, button.size.height + 4)
        : Offset.zero;
    final anchor = RelativeRect.fromRect(
      Rect.fromPoints(
        button.localToGlobal(offset, ancestor: overlay),
        button.localToGlobal(
          button.size.bottomRight(Offset.zero) + offset,
          ancestor: overlay,
        ),
      ),
      Offset.zero & overlay.size,
    );

    final selected = await navigator.push<T>(
      _LiquidGlassPopupMenuRoute<T>(
        position: anchor,
        items: items,
        barrierLabel: MaterialLocalizations.of(context)
            .modalBarrierDismissLabel,
        capturedThemes: InheritedTheme.capture(
          from: context,
          to: navigator.context,
        ),
      ),
    );
    if (!context.mounted) return;
    if (selected != null) {
      onSelected?.call(selected);
    }
  }

  @override
  Widget build(BuildContext context) {
    final glass = Theme.of(context).extension<GlassPalette>();
    if (glass == null) {
      return PopupMenuButton<T>(
        itemBuilder: itemBuilder,
        initialValue: initialValue,
        onSelected: onSelected,
        tooltip: tooltip,
        enabled: enabled,
        position: position,
        borderRadius: borderRadius,
        padding: padding,
        iconSize: iconSize,
        icon: icon,
        child: child,
      );
    }

    final tip = tooltip ?? MaterialLocalizations.of(context).showMenuTooltip;
    if (child != null) {
      return Tooltip(
        message: tip,
        child: InkWell(
          onTap: enabled ? () => _openGlassMenu(context) : null,
          canRequestFocus: enabled,
          borderRadius: borderRadius,
          child: child,
        ),
      );
    }

    return IconButton(
      icon: icon ?? Icon(Icons.adaptive.more),
      padding: padding,
      iconSize: iconSize,
      tooltip: tip,
      onPressed: enabled ? () => _openGlassMenu(context) : null,
    );
  }
}

class _LiquidGlassPopupMenuRoute<T> extends PopupRoute<T> {
  _LiquidGlassPopupMenuRoute({
    required this.position,
    required this.items,
    required this.barrierLabel,
    required this.capturedThemes,
  });

  final RelativeRect position;
  final List<PopupMenuEntry<T>> items;
  @override
  final String barrierLabel;
  final CapturedThemes capturedThemes;

  @override
  Duration get transitionDuration => const Duration(milliseconds: 200);

  @override
  Duration get reverseTransitionDuration => const Duration(milliseconds: 140);

  @override
  bool get barrierDismissible => true;

  @override
  Color? get barrierColor => null;

  @override
  Widget buildPage(
    BuildContext context,
    Animation<double> animation,
    Animation<double> secondaryAnimation,
  ) {
    final mediaQuery = MediaQuery.of(context);
    final alignRight = position.left > position.right;
    final align = alignRight ? Alignment.topRight : Alignment.topLeft;
    final disableMotion = CampusMotion.disabled(context);
    final curved = CurvedAnimation(
      parent: animation,
      curve: Curves.easeOutCubic,
      reverseCurve: Curves.easeInCubic,
    );

    Widget menu = Semantics(
      role: ui.SemanticsRole.menu,
      scopesRoute: true,
      namesRoute: true,
      explicitChildNodes: true,
      label: MaterialLocalizations.of(context).popupMenuLabel,
      child: ConstrainedBox(
        constraints: const BoxConstraints(minWidth: 112, maxWidth: 280),
        child: LiquidGlassSurface(
          layer: GlassLayer.modal,
          radius: 18,
          child: Material(
            type: MaterialType.transparency,
            child: IntrinsicWidth(
              stepWidth: 56.0,
              child: SingleChildScrollView(
                padding: const EdgeInsets.symmetric(vertical: 8),
                child: ListBody(children: items),
              ),
            ),
          ),
        ),
      ),
    );

    if (!disableMotion) {
      menu = FadeTransition(
        opacity: curved,
        child: ScaleTransition(
          scale: Tween<double>(begin: 0.94, end: 1.0).animate(curved),
          alignment: align,
          child: menu,
        ),
      );
    }

    return capturedThemes.wrap(
      MediaQuery.removePadding(
        context: context,
        removeTop: true,
        removeBottom: true,
        removeLeft: true,
        removeRight: true,
        child: CustomSingleChildLayout(
          delegate: _GlassPopupMenuLayoutDelegate(
            position: position,
            padding: mediaQuery.padding,
          ),
          child: menu,
        ),
      ),
    );
  }
}

class _GlassPopupMenuLayoutDelegate extends SingleChildLayoutDelegate {
  _GlassPopupMenuLayoutDelegate({
    required this.position,
    required this.padding,
  });

  final RelativeRect position;
  final EdgeInsets padding;

  static const double _margin = 8.0;

  @override
  BoxConstraints getConstraintsForChild(BoxConstraints constraints) {
    final maxWidth = math.max(
      0.0,
      constraints.maxWidth - padding.horizontal - _margin * 2,
    );
    final maxHeight = math.max(
      0.0,
      constraints.maxHeight - padding.vertical - _margin * 2,
    );
    return BoxConstraints.loose(Size(maxWidth, maxHeight));
  }

  @override
  Offset getPositionForChild(Size size, Size childSize) {
    final minX = padding.left + _margin;
    final maxX = math.max(
      minX,
      size.width - padding.right - _margin - childSize.width,
    );
    final preferredX = position.left > position.right
        ? size.width - position.right - childSize.width
        : position.left;
    final x = preferredX.clamp(minX, maxX);

    final minY = padding.top + _margin;
    final maxY = math.max(
      minY,
      size.height - padding.bottom - _margin - childSize.height,
    );
    final y = position.top.clamp(minY, maxY);
    return Offset(x, y);
  }

  @override
  bool shouldRelayout(_GlassPopupMenuLayoutDelegate oldDelegate) =>
      position != oldDelegate.position || padding != oldDelegate.padding;
}

Widget glassEnvironment(BuildContext context, Widget? child) {
  final palette = Theme.of(context).extension<GlassPalette>();
  if (palette != null && !palette.opaque) {
    LiquidGlassShader.ensureLoaded();
  }
  final content = child ?? const SizedBox.shrink();

  return Stack(
    fit: StackFit.expand,
    children: [
      ExcludeSemantics(
        child: palette == null
            ? const SizedBox.shrink()
            : palette.opaque
            ? ColoredBox(color: palette.base)
            : _Ambient(palette),
      ),
      content,
    ],
  );
}

class _Ambient extends StatefulWidget {
  const _Ambient(this.palette);
  final GlassPalette palette;
  @override
  State<_Ambient> createState() => _AmbientState();
}

class _AmbientState extends State<_Ambient>
    with SingleTickerProviderStateMixin, WidgetsBindingObserver {
  late final AnimationController motion;
  bool enabled = false;
  bool staticFallback = false;
  int missed = 0;

  @override
  void initState() {
    super.initState();
    motion = AnimationController(
      vsync: this,
      duration: GlassPalette.ambientPeriod,
    );
    WidgetsBinding.instance.addObserver(this);
    WidgetsBinding.instance.addTimingsCallback(_sample);
  }

  void _sample(List<ui.FrameTiming> frames) {
    if (!motion.isAnimating || staticFallback) return;
    for (final frame in frames) {
      if (frame.rasterDuration > GlassPalette.slowRasterFrame) {
        missed++;
      } else if (missed > 0) {
        missed--;
      }
      if (missed >= GlassPalette.slowFrameLimit) {
        staticFallback = true;
        motion.stop();
        break;
      }
    }
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    enabled =
        !widget.palette.opaque &&
        TickerMode.valuesOf(context).enabled &&
        !CampusMotion.disabled(context) &&
        !MediaQuery.highContrastOf(context);
    _sync(WidgetsBinding.instance.lifecycleState);
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) => _sync(state);

  void _sync(AppLifecycleState? state) {
    if (enabled &&
        !staticFallback &&
        (state == null || state == AppLifecycleState.resumed)) {
      if (!motion.isAnimating) motion.repeat();
    } else {
      motion.stop();
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeTimingsCallback(_sample);
    WidgetsBinding.instance.removeObserver(this);
    motion.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => RepaintBoundary(
    child: CustomPaint(painter: _Glow(widget.palette, motion)),
  );
}

class _Glow extends CustomPainter {
  _Glow(this.palette, this.motion) : super(repaint: motion);
  final Animation<double> motion;
  final GlassPalette palette;

  @override
  void paint(Canvas canvas, Size size) {
    final bounds = Offset.zero & size;
    final phase = motion.value * 2 * math.pi;

    // 6-color Coastal Mesh fluid gradient: warm and cool pastel/jewel pools
    // gently drifting across a serene canvas behind crystal-clear glass cards.
    canvas.drawRect(bounds, Paint()..color = palette.base);

    final nodes = [
      (
        x: 0.12,
        y: 0.14,
        radius: 0.62,
        color: palette.blue,
        alpha: palette.isDark ? 0.68 : 0.56,
      ),
      (
        x: 0.88,
        y: 0.12,
        radius: 0.58,
        color: palette.mint,
        alpha: palette.isDark ? 0.64 : 0.52,
      ),
      (
        x: 0.52,
        y: 0.42,
        radius: 0.55,
        color: palette.violet,
        alpha: palette.isDark ? 0.60 : 0.46,
      ),
      (
        x: 0.14,
        y: 0.68,
        radius: 0.56,
        color: palette.peach,
        alpha: palette.isDark ? 0.52 : 0.50,
      ),
      (
        x: 0.86,
        y: 0.76,
        radius: 0.62,
        color: palette.rose,
        alpha: palette.isDark ? 0.62 : 0.48,
      ),
      (
        x: 0.46,
        y: 0.94,
        radius: 0.58,
        color: palette.lake,
        alpha: palette.isDark ? 0.60 : 0.52,
      ),
    ];

    final maxDim = size.longestSide;
    for (var i = 0; i < nodes.length; i++) {
      final node = nodes[i];
      final dx = math.sin(phase + i * 1.4) * 0.055;
      final dy = math.cos(phase + i * 1.9) * 0.055;
      final center = Offset(
        (node.x + dx) * size.width,
        (node.y + dy) * size.height,
      );
      final r = node.radius * maxDim;
      canvas.drawRect(
        bounds,
        Paint()
          ..shader = ui.Gradient.radial(
            center,
            r,
            [
              node.color.withValues(alpha: node.alpha),
              node.color.withValues(alpha: node.alpha * 0.36),
              node.color.withValues(alpha: 0),
            ],
            const [0.0, 0.55, 1.0],
          ),
      );
    }
  }

  @override
  bool shouldRepaint(_Glow old) => old.palette != palette;
}

/// Coordinates elastic follow offset and interactive radial spotlight between
/// [GlassToolbarSurface] and the nested [LiquidGlassSlidingControl].
class _GlassDockMotionController extends ChangeNotifier {
  double panelOffset = 0.0;
  double pressProgress = 0.0;
  double spotlightFraction = 0.5;

  void update({
    required double panelOffset,
    required double pressProgress,
    required double spotlightFraction,
  }) {
    if ((this.panelOffset - panelOffset).abs() < 0.01 &&
        (this.pressProgress - pressProgress).abs() < 0.002 &&
        (this.spotlightFraction - spotlightFraction).abs() < 0.002) {
      return;
    }
    this.panelOffset = panelOffset;
    this.pressProgress = pressProgress;
    this.spotlightFraction = spotlightFraction;
    notifyListeners();
  }

  void resetSilently() {
    panelOffset = 0.0;
    pressProgress = 0.0;
    spotlightFraction = 0.5;
  }
}

class _GlassDockMotionScope extends InheritedWidget {
  const _GlassDockMotionScope({required this.controller, required super.child});

  final _GlassDockMotionController controller;

  static _GlassDockMotionController? maybeOf(BuildContext context) => context
      .dependOnInheritedWidgetOfExactType<_GlassDockMotionScope>()
      ?.controller;

  @override
  bool updateShouldNotify(_GlassDockMotionScope oldWidget) =>
      oldWidget.controller != controller;
}

/// Additive radial spotlight that tracks the sliding liquid droplet across a
/// glass dock or segmented track.
class _GlassSpotlightPainter extends CustomPainter {
  const _GlassSpotlightPainter({
    required this.centerFraction,
    required this.progress,
    required this.isDark,
  });

  final double centerFraction;
  final double progress;
  final bool isDark;

  @override
  void paint(Canvas canvas, Size size) {
    if (progress <= 0.005 || size.isEmpty) return;
    final rect = Offset.zero & size;
    final center = Offset(
      (size.width * centerFraction).clamp(0.0, size.width),
      size.height * 0.5,
    );
    final baseAlpha = (isDark ? 0.045 : 0.06) * progress;
    canvas.drawRect(
      rect,
      Paint()
        ..blendMode = BlendMode.plus
        ..color = Colors.white.withValues(alpha: baseAlpha),
    );
    final peak = (isDark ? 0.14 : 0.18) * progress;
    canvas.drawRect(
      rect,
      Paint()
        ..blendMode = BlendMode.plus
        ..shader = ui.Gradient.radial(
          center,
          size.shortestSide * 1.55,
          [
            Colors.white.withValues(alpha: peak),
            Colors.white.withValues(alpha: peak * 0.5),
            Colors.white.withValues(alpha: 0.0),
          ],
          const [0.0, 0.45, 1.0],
        ),
    );
  }

  @override
  bool shouldRepaint(_GlassSpotlightPainter oldDelegate) =>
      oldDelegate.centerFraction != centerFraction ||
      oldDelegate.progress != progress ||
      oldDelegate.isDark != isDark;
}

/// Live continuous state of an enclosing [LiquidGlassSlidingControl] so tab
/// icons and segment labels can smoothly illuminate and swell as the water
/// droplet glides over them (without duplicating widgets or breaking semantics).
class _SlotMotionNotifier extends ChangeNotifier {
  double slot = 0.0;
  double press = 0.0;

  void update(double nextSlot, double nextPress) {
    if (slot == nextSlot && press == nextPress) return;
    slot = nextSlot;
    press = nextPress;
    notifyListeners();
  }
}

class _LiquidGlassSlotInherited extends InheritedNotifier<_SlotMotionNotifier> {
  const _LiquidGlassSlotInherited({
    required super.notifier,
    required super.child,
  });
}

/// Provides live continuous droplet overlap state from an enclosing
/// [LiquidGlassSlidingControl] so tab icons and segment labels can smoothly
/// illuminate and swell as the water droplet glides over them.
abstract final class LiquidGlassSlotScope {
  /// Returns how closely the sliding droplet overlaps [itemIndex] (`0.0..1.0`)
  /// and the droplet's active press/glide bloom (`0.0..1.0`), or `null` when
  /// not inside a [LiquidGlassSlidingControl].
  static ({double proximity, double press})? stateOf(
    BuildContext context,
    int itemIndex,
  ) {
    final notifier = context
        .dependOnInheritedWidgetOfExactType<_LiquidGlassSlotInherited>()
        ?.notifier;
    if (notifier == null) return null;
    final proximity = (1.0 - (notifier.slot - itemIndex).abs()).clamp(0.0, 1.0);
    return (proximity: proximity, press: notifier.press.clamp(0.0, 1.0));
  }
}

/// Computes the high-contrast liquid-glass active accent color for icons and
/// segment labels illuminated by the sliding crystal droplet.
Color liquidGlassActiveAccent(BuildContext context) {
  final theme = Theme.of(context);
  final colors = theme.colorScheme;
  final dark = theme.brightness == Brightness.dark;
  return Color.lerp(colors.onSurface, colors.primary, dark ? .88 : .74)!;
}

/// iOS-style cutout floating crystal capsule dock under Liquid Glass;
/// transparent passthrough under the default NEUQ theme.
class GlassToolbarSurface extends StatefulWidget {
  const GlassToolbarSurface({super.key, required this.child});
  final Widget child;

  @override
  State<GlassToolbarSurface> createState() => _GlassToolbarSurfaceState();
}

class _GlassToolbarSurfaceState extends State<GlassToolbarSurface> {
  final _dockMotion = _GlassDockMotionController();

  @override
  void dispose() {
    _dockMotion.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final glass = Theme.of(context).extension<GlassPalette>();
    if (glass == null) return widget.child;
    final bottomInset = MediaQuery.paddingOf(context).bottom;
    final disableMotion = CampusMotion.disabled(context);

    return _GlassDockMotionScope(
      controller: _dockMotion,
      child: Padding(
        padding: EdgeInsets.fromLTRB(18, 0, 18, math.max(bottomInset, 12.0)),
        child: MediaQuery.removePadding(
          context: context,
          removeBottom: true,
          child: LayoutBuilder(
            builder: (context, constraints) {
              final width = constraints.maxWidth;
              return AnimatedBuilder(
                animation: _dockMotion,
                child: widget.child,
                builder: (context, child) {
                  final press = disableMotion ? 0.0 : _dockMotion.pressProgress;
                  final offsetX = disableMotion ? 0.0 : _dockMotion.panelOffset;
                  final barScale = (!disableMotion && width > 0 && press > 0)
                      ? 1.0 + (10.0 / width) * press
                      : 1.0;

                  // Keep the widget tree topology invariant across idle and
                  // active frames so child NavigationBar/GestureRecognizers
                  // are never unmounted mid-tap.
                  return Transform.translate(
                    offset: Offset(offsetX, 0),
                    child: Transform.scale(
                      scale: barScale,
                      child: LiquidGlassSurface(
                        key: const ValueKey('liquid-glass-floating-dock'),
                        layer: GlassLayer.floatingBar,
                        radius: 32,
                        elevated: true,
                        child: Stack(
                          children: [
                            Positioned.fill(
                              child: IgnorePointer(
                                child: CustomPaint(
                                  painter: (!glass.opaque && press > 0.005)
                                      ? _GlassSpotlightPainter(
                                          centerFraction:
                                              _dockMotion.spotlightFraction,
                                          progress: press,
                                          isDark: glass.isDark,
                                        )
                                      : null,
                                ),
                              ),
                            ),
                            child!,
                          ],
                        ),
                      ),
                    ),
                  );
                },
              );
            },
          ),
        ),
      ),
    );
  }
}

/// Frosted navigation rail surface under Liquid Glass; clean passthrough under
/// the default NEUQ theme.
class GlassRailSurface extends StatelessWidget {
  const GlassRailSurface({super.key, required this.child});
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final glass = Theme.of(context).extension<GlassPalette>();
    if (glass == null) return child;
    final useBlur = !glass.opaque && !MediaQuery.highContrastOf(context);
    final dpr = MediaQuery.devicePixelRatioOf(context);
    final decorated = DecoratedBox(
      decoration: BoxDecoration(
        gradient: glass.sheenGradient(level: GlassLayer.floatingBar.level),
        border: BorderDirectional(
          end: BorderSide(
            color: glass.rim.withValues(alpha: glass.isDark ? .24 : .45),
          ),
        ),
      ),
      child: child,
    );
    if (!useBlur) return decorated;
    return ClipRect(
      child: BackdropFilter(
        filter: glassBackdropFilter(
          blur: GlassLayer.floatingBar.blur,
          blurPx: GlassLayer.floatingBar.blur * dpr,
          saturation: GlassLayer.floatingBar.saturation,
          refractPx: 0,
          dpr: dpr,
        ),
        child: decorated,
      ),
    );
  }
}

/// Lightweight unbounded spring animation helper backed by Flutter's
/// [SpringSimulation], settling deterministically within tight tolerances.
class _SpringValue extends ChangeNotifier {
  _SpringValue({
    required TickerProvider vsync,
    required this.spring,
    required double initialValue,
  }) : _target = initialValue,
       _controller = AnimationController.unbounded(
         vsync: vsync,
         value: initialValue,
       ) {
    _controller.addListener(notifyListeners);
    _controller.addStatusListener(_onStatus);
  }

  static const _tolerance = Tolerance(distance: 1e-3, velocity: 1e-3);

  final SpringDescription spring;
  final AnimationController _controller;
  double _target;

  double get value => _controller.value;

  void _onStatus(AnimationStatus status) {
    if (status == AnimationStatus.completed && _controller.value != _target) {
      _controller.value = _target;
    }
  }

  void snapTo(double target) {
    _target = target;
    _controller.stop();
    if (_controller.value != target) {
      _controller.value = target;
    }
  }

  void animateTo(double target, {double? velocity}) {
    _target = target;
    final current = _controller.value;
    final currentVel = velocity ?? _controller.velocity;
    if ((current - target).abs() < _tolerance.distance &&
        currentVel.abs() < _tolerance.velocity) {
      snapTo(target);
      return;
    }
    _controller.animateWith(
      SpringSimulation(
        spring,
        current,
        target,
        currentVel,
        tolerance: _tolerance,
      ),
    );
  }

  @override
  void dispose() {
    _controller.removeStatusListener(_onStatus);
    _controller.removeListener(notifyListeners);
    _controller.dispose();
    super.dispose();
  }
}

/// Shared transparent slidable glass track & convex crystal lens used by the
/// floating navigation bar, academic section switcher, plan filter bar,
/// classroom building switcher and view toggles.
///
/// Features multi-spring velocity jelly deformation, delayed arrival release,
/// rubber-band edge overdrag, haptic slot ticks, interactive spotlight, and
/// live proximity notification via [LiquidGlassSlotScope].
class LiquidGlassSlidingControl extends StatefulWidget {
  const LiquidGlassSlidingControl({
    super.key,
    required this.index,
    required this.count,
    required this.child,
    this.onSelected,
    this.trackRadius = 999,
    this.lensRadius = 999,
    this.padding = const EdgeInsets.all(4),
    this.drawTrack = true,
    this.useLensShader = true,
    this.lensKey,
  });

  final int index;
  final int count;
  final Widget child;
  final ValueChanged<int>? onSelected;
  final double trackRadius;
  final double lensRadius;
  final EdgeInsetsGeometry padding;
  final bool drawTrack;
  final bool useLensShader;
  final Key? lensKey;

  @override
  State<LiquidGlassSlidingControl> createState() =>
      _LiquidGlassSlidingControlState();
}

class _LiquidGlassSlidingControlState extends State<LiquidGlassSlidingControl>
    with TickerProviderStateMixin {
  static final _slotSpring = SpringDescription.withDampingRatio(
    mass: 1.0,
    stiffness: 850.0,
    ratio: 0.92,
  );
  static final _velocitySpring = SpringDescription.withDampingRatio(
    mass: 1.0,
    stiffness: 280.0,
    ratio: 0.55,
  );
  static final _pressSpring = SpringDescription.withDampingRatio(
    mass: 1.0,
    stiffness: 900.0,
    ratio: 0.95,
  );
  static final _scaleXSpring = SpringDescription.withDampingRatio(
    mass: 1.0,
    stiffness: 260.0,
    ratio: 0.62,
  );
  static final _scaleYSpring = SpringDescription.withDampingRatio(
    mass: 1.0,
    stiffness: 260.0,
    ratio: 0.70,
  );
  static final _panelDragSpring = SpringDescription.withDampingRatio(
    mass: 1.0,
    stiffness: 300.0,
    ratio: 1.0,
  );

  late final _SpringValue _slotCtrl;
  late final _SpringValue _velocityCtrl;
  late final _SpringValue _pressCtrl;
  late final _SpringValue _scaleXCtrl;
  late final _SpringValue _scaleYCtrl;
  late final _SpringValue _panelDragCtrl;
  late final Listenable _physics;
  final _slotNotifier = _SlotMotionNotifier();

  _GlassDockMotionController? _dockMotion;
  double _targetSlot = 0.0;
  double _rawPanelDragPx = 0.0;
  double _lastWidth = 0.0;
  bool _isDragging = false;
  bool _isPointerHeld = false;
  bool _waitingArrivalToRelease = false;
  int _lastHapticSlot = 0;
  DateTime? _lastDragSampleTime;
  double _lastDragSampleSlot = 0.0;

  double get _pressedScaleX => widget.drawTrack ? 1.12 : 1.18;
  double get _pressedScaleY => widget.drawTrack ? 1.07 : 1.12;

  @override
  void initState() {
    super.initState();
    final initial = widget.index
        .clamp(0, math.max(0, widget.count - 1))
        .toDouble();
    _targetSlot = initial;
    _lastHapticSlot = initial.round();
    _slotNotifier.slot = initial;

    _slotCtrl = _SpringValue(
      vsync: this,
      spring: _slotSpring,
      initialValue: initial,
    );
    _velocityCtrl = _SpringValue(
      vsync: this,
      spring: _velocitySpring,
      initialValue: 0.0,
    );
    _pressCtrl = _SpringValue(
      vsync: this,
      spring: _pressSpring,
      initialValue: 0.0,
    );
    _scaleXCtrl = _SpringValue(
      vsync: this,
      spring: _scaleXSpring,
      initialValue: 1.0,
    );
    _scaleYCtrl = _SpringValue(
      vsync: this,
      spring: _scaleYSpring,
      initialValue: 1.0,
    );
    _panelDragCtrl = _SpringValue(
      vsync: this,
      spring: _panelDragSpring,
      initialValue: 0.0,
    );

    _physics = Listenable.merge([
      _slotCtrl,
      _velocityCtrl,
      _pressCtrl,
      _scaleXCtrl,
      _scaleYCtrl,
      _panelDragCtrl,
    ]);
    _physics.addListener(_onPhysicsTick);
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _dockMotion = _GlassDockMotionScope.maybeOf(context);
  }

  @override
  void didUpdateWidget(covariant LiquidGlassSlidingControl oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.index != oldWidget.index && !_isDragging && widget.index >= 0) {
      final target = widget.index
          .clamp(0, math.max(0, widget.count - 1))
          .toDouble();
      _targetSlot = target;
      _lastHapticSlot = widget.index;
      if (CampusMotion.disabled(context)) {
        _snapAll(target);
      } else {
        final delta = target - _slotCtrl.value;
        if (delta.abs() > 0.05) {
          _engagePress();
          _velocityCtrl.animateTo(delta.clamp(-2.8, 2.8) * 1.6);
        }
        _slotCtrl.animateTo(target);
        _rawPanelDragPx = 0.0;
        _panelDragCtrl.animateTo(0.0);
        _scheduleReleaseOnArrival();
      }
    }
  }

  void _snapAll(double slot) {
    _waitingArrivalToRelease = false;
    _slotCtrl.snapTo(slot);
    _velocityCtrl.snapTo(0.0);
    _pressCtrl.snapTo(0.0);
    _scaleXCtrl.snapTo(1.0);
    _scaleYCtrl.snapTo(1.0);
    _panelDragCtrl.snapTo(0.0);
    _rawPanelDragPx = 0.0;
    _syncExternalState();
  }

  void _engagePress() {
    _waitingArrivalToRelease = false;
    _pressCtrl.animateTo(1.0);
    _scaleXCtrl.animateTo(_pressedScaleX);
    _scaleYCtrl.animateTo(_pressedScaleY);
  }

  void _releasePress() {
    _waitingArrivalToRelease = false;
    _pressCtrl.animateTo(0.0);
    _scaleXCtrl.animateTo(1.0);
    _scaleYCtrl.animateTo(1.0);
    _velocityCtrl.animateTo(0.0);
  }

  void _scheduleReleaseOnArrival() {
    final span = math.max(1.0, (widget.count - 1).toDouble());
    if ((_slotCtrl.value - _targetSlot).abs() <= span * 0.04) {
      _releasePress();
    } else {
      _waitingArrivalToRelease = true;
    }
  }

  void _onPhysicsTick() {
    if (_waitingArrivalToRelease && !_isPointerHeld && !_isDragging) {
      final span = math.max(1.0, (widget.count - 1).toDouble());
      if ((_slotCtrl.value - _targetSlot).abs() <= span * 0.04) {
        _releasePress();
      }
    }
    _syncExternalState();
  }

  void _syncExternalState() {
    final slot = _slotCtrl.value;
    final press = _pressCtrl.value.clamp(0.0, 1.0);
    _slotNotifier.update(slot, press);

    final dock = _dockMotion;
    if (dock != null && widget.count > 0) {
      final width = _lastWidth;
      final dragFraction = width > 0
          ? (_panelDragCtrl.value / width).clamp(-1.0, 1.0)
          : 0.0;
      final panelOffset =
          4.0 *
          dragFraction.sign *
          Curves.easeOut.transform(dragFraction.abs());
      final spotlightFraction = ((slot + 0.5) / widget.count).clamp(0.0, 1.0);
      dock.update(
        panelOffset: panelOffset,
        pressProgress: press,
        spotlightFraction: spotlightFraction,
      );
    }
  }

  double _localXToSlot(double localX, double width) {
    if (widget.count <= 1 || width <= 0) return 0.0;
    final slotWidth = width / widget.count;
    final raw = (localX / slotWidth) - 0.5;
    final maxSlot = (widget.count - 1).toDouble();
    // Gentle rubber-band resistance beyond first/last slot.
    if (raw < 0.0) {
      return -math.min(0.24, (-raw) * 0.32);
    }
    if (raw > maxSlot) {
      return maxSlot + math.min(0.24, (raw - maxSlot) * 0.32);
    }
    return raw;
  }

  void _handlePointerDown() {
    if (!mounted) return;
    _isPointerHeld = true;
    if (!CampusMotion.disabled(context)) {
      _engagePress();
    }
  }

  void _handlePointerEnd() {
    if (!mounted) return;
    _isPointerHeld = false;
    if (!_isDragging && !_waitingArrivalToRelease) {
      if (CampusMotion.disabled(context)) {
        _snapAll(_targetSlot);
      } else {
        _releasePress();
      }
    }
  }

  void _startDrag(Offset localPosition, double width) {
    if (!mounted || widget.count <= 1 || width <= 0) return;
    _isDragging = true;
    _lastDragSampleTime = DateTime.now();
    final slot = _localXToSlot(localPosition.dx, width);
    _lastDragSampleSlot = slot;
    _targetSlot = slot;
    if (CampusMotion.disabled(context)) {
      _slotCtrl.snapTo(slot.clamp(0.0, (widget.count - 1).toDouble()));
      _syncExternalState();
    } else {
      _engagePress();
      _slotCtrl.animateTo(slot);
    }
    _triggerSlotHaptic(slot);
  }

  void _updateDrag(DragUpdateDetails details, double width) {
    if (!mounted || widget.count <= 1 || width <= 0) return;
    _isDragging = true;
    final nextSlot = _localXToSlot(details.localPosition.dx, width);
    final now = DateTime.now();
    final disabled = CampusMotion.disabled(context);
    if (!disabled && _lastDragSampleTime != null) {
      final dt = now.difference(_lastDragSampleTime!).inMicroseconds / 1e6;
      if (dt > 0.002) {
        final instVel =
            ((nextSlot - _lastDragSampleSlot) / dt) /
            math.max(1.0, (widget.count - 1).toDouble());
        _velocityCtrl.animateTo(instVel.clamp(-7.5, 7.5));
      }
    }
    _lastDragSampleTime = now;
    _lastDragSampleSlot = nextSlot;
    _targetSlot = nextSlot;

    if (disabled) {
      _slotCtrl.snapTo(nextSlot.clamp(0.0, (widget.count - 1).toDouble()));
      _syncExternalState();
    } else {
      _slotCtrl.animateTo(nextSlot);
      _rawPanelDragPx += details.delta.dx;
      _panelDragCtrl.snapTo(_rawPanelDragPx);
    }
    _triggerSlotHaptic(nextSlot);
  }

  void _endDrag({double flingVelocityPxPerSec = 0.0, double width = 0.0}) {
    if (!mounted || !_isDragging) return;
    _isDragging = false;
    _isPointerHeld = false;

    var target = _targetSlot.round().clamp(0, widget.count - 1);
    if (width > 0) {
      final normFling = flingVelocityPxPerSec / width;
      if (normFling > 0.65 && target < widget.count - 1) {
        target += 1;
      } else if (normFling < -0.65 && target > 0) {
        target -= 1;
      }
    }

    _targetSlot = target.toDouble();
    _triggerSlotHaptic(_targetSlot);

    if (CampusMotion.disabled(context)) {
      _snapAll(_targetSlot);
    } else {
      _slotCtrl.animateTo(_targetSlot);
      _velocityCtrl.animateTo(0.0);
      _rawPanelDragPx = 0.0;
      _panelDragCtrl.animateTo(0.0);
      _scheduleReleaseOnArrival();
    }

    if (target != widget.index) {
      widget.onSelected?.call(target);
    }
  }

  void _triggerSlotHaptic(double slot) {
    final maxSlot = math.max(0, widget.count - 1);
    final nearest = slot.round().clamp(0, maxSlot);
    if (nearest != _lastHapticSlot) {
      _lastHapticSlot = nearest;
      HapticFeedback.selectionClick();
    }
  }

  @override
  void dispose() {
    _physics.removeListener(_onPhysicsTick);
    _dockMotion?.resetSilently();
    _slotCtrl.dispose();
    _velocityCtrl.dispose();
    _pressCtrl.dispose();
    _scaleXCtrl.dispose();
    _scaleYCtrl.dispose();
    _panelDragCtrl.dispose();
    _slotNotifier.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final glass = Theme.of(context).extension<GlassPalette>()!;
    final content = LayoutBuilder(
      builder: (context, constraints) {
        _lastWidth = constraints.maxWidth;
        return Listener(
          behavior: HitTestBehavior.translucent,
          onPointerDown: widget.onSelected == null
              ? null
              : (_) => _handlePointerDown(),
          onPointerUp: widget.onSelected == null
              ? null
              : (_) => _handlePointerEnd(),
          onPointerCancel: widget.onSelected == null
              ? null
              : (_) => _handlePointerEnd(),
          child: GestureDetector(
            behavior: HitTestBehavior.translucent,
            onHorizontalDragStart: widget.onSelected == null
                ? null
                : (details) =>
                      _startDrag(details.localPosition, constraints.maxWidth),
            onHorizontalDragUpdate: widget.onSelected == null
                ? null
                : (details) => _updateDrag(details, constraints.maxWidth),
            onHorizontalDragEnd: widget.onSelected == null
                ? null
                : (details) => _endDrag(
                    flingVelocityPxPerSec: details.velocity.pixelsPerSecond.dx,
                    width: constraints.maxWidth,
                  ),
            onHorizontalDragCancel: widget.onSelected == null
                ? null
                : () => _endDrag(width: constraints.maxWidth),
            child: Padding(
              padding: widget.padding,
              child: Stack(
                clipBehavior: Clip.none,
                children: [
                  // Subtle interactive radial spotlight inside segmented tracks.
                  if (widget.drawTrack &&
                      widget.index >= 0 &&
                      widget.count > 0 &&
                      !glass.opaque)
                    Positioned.fill(
                      child: IgnorePointer(
                        child: ClipRRect(
                          borderRadius: BorderRadius.circular(
                            widget.trackRadius,
                          ),
                          child: AnimatedBuilder(
                            animation: _physics,
                            builder: (context, _) {
                              final bloom = _pressCtrl.value.clamp(0.0, 1.0);
                              if (bloom <= 0.005) {
                                return const SizedBox.shrink();
                              }
                              final frac =
                                  ((_slotCtrl.value + 0.5) / widget.count)
                                      .clamp(0.0, 1.0);
                              return CustomPaint(
                                painter: _GlassSpotlightPainter(
                                  centerFraction: frac,
                                  progress: bloom,
                                  isDark: glass.isDark,
                                ),
                              );
                            },
                          ),
                        ),
                      ),
                    ),
                  // Subtle shadow lift behind icons/text so the active droplet
                  // has crisp elevation without dimming foreground typography.
                  if (widget.index >= 0 && widget.count > 0 && !glass.opaque)
                    Positioned.fill(
                      child: IgnorePointer(
                        child: AnimatedBuilder(
                          animation: _physics,
                          builder: (context, _) {
                            final slot = _slotCtrl.value;
                            final bloom = _pressCtrl.value.clamp(0.0, 1.0);
                            final vel = _velocityCtrl.value;
                            final speedTerm = (vel.abs() * 0.12).clamp(
                              0.0,
                              0.18,
                            );
                            final scaleX = _scaleXCtrl.value * (1 + speedTerm);
                            final scaleY =
                                _scaleYCtrl.value * (1 - speedTerm * 0.32);
                            final alignX = widget.count <= 1
                                ? 0.0
                                : (2 * slot / (widget.count - 1)) - 1;
                            return Align(
                              alignment: AlignmentDirectional(alignX, 0),
                              child: FractionallySizedBox(
                                widthFactor: 1 / widget.count,
                                heightFactor: 1,
                                child: Transform.scale(
                                  scaleX: scaleX,
                                  scaleY: scaleY,
                                  child: CustomPaint(
                                    painter: _GlassOuterShadowPainter(
                                      borderRadius: BorderRadius.circular(
                                        widget.lensRadius,
                                      ),
                                      color: glass.shadow.withValues(
                                        alpha: ui.lerpDouble(
                                          glass.isDark ? .34 : .13,
                                          glass.isDark ? .52 : .24,
                                          bloom,
                                        )!,
                                      ),
                                      blurRadius: ui.lerpDouble(10, 20, bloom)!,
                                      offsetY: ui.lerpDouble(3, 6.5, bloom)!,
                                      spreadRadius: -3,
                                    ),
                                    child: DecoratedBox(
                                      decoration: BoxDecoration(
                                        borderRadius: BorderRadius.circular(
                                          widget.lensRadius,
                                        ),
                                        color: Colors.white.withValues(
                                          alpha: glass.isDark
                                              ? ui.lerpDouble(.07, .04, bloom)!
                                              : ui.lerpDouble(.20, .10, bloom)!,
                                        ),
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
                  _LiquidGlassSlotInherited(
                    notifier: _slotNotifier,
                    child: Material(
                      type: MaterialType.transparency,
                      child: widget.child,
                    ),
                  ),
                  // Water-clear optical liquid droplet layered ABOVE icons/text
                  // (with IgnorePointer) so gliding/scrubbing refracts,
                  // magnifies and disperses the labels/icons underneath.
                  if (widget.index >= 0 && widget.count > 0)
                    Positioned.fill(
                      child: IgnorePointer(
                        child: AnimatedBuilder(
                          animation: _physics,
                          builder: (context, _) {
                            final slot = _slotCtrl.value;
                            final bloom = _pressCtrl.value.clamp(0.0, 1.0);
                            final vel = _velocityCtrl.value;
                            final speedTerm = (vel.abs() * 0.12).clamp(
                              0.0,
                              0.18,
                            );
                            final scaleX = _scaleXCtrl.value * (1 + speedTerm);
                            final scaleY =
                                _scaleYCtrl.value * (1 - speedTerm * 0.32);
                            final alignX = widget.count <= 1
                                ? 0.0
                                : (2 * slot / (widget.count - 1)) - 1;
                            return Align(
                              alignment: AlignmentDirectional(alignX, 0),
                              child: FractionallySizedBox(
                                widthFactor: 1 / widget.count,
                                heightFactor: 1,
                                child: Transform.scale(
                                  scaleX: scaleX,
                                  scaleY: scaleY,
                                  child: _ConvexCrystalLens(
                                    key: widget.lensKey,
                                    glass: glass,
                                    bloom: bloom,
                                    slot: slot,
                                    radius: widget.lensRadius,
                                    useShader: widget.useLensShader,
                                  ),
                                ),
                              ),
                            );
                          },
                        ),
                      ),
                    ),
                ],
              ),
            ),
          ),
        );
      },
    );

    if (!widget.drawTrack) return content;

    // Colorless carved crystal trough with whisper meniscus rim.
    final trackBorderRadius = BorderRadius.circular(widget.trackRadius);
    return DecoratedBox(
      decoration: BoxDecoration(
        color: glass.recessedTrack,
        borderRadius: trackBorderRadius,
      ),
      child: CustomPaint(
        foregroundPainter: _GlassRimPainter(glass, trackBorderRadius),
        child: content,
      ),
    );
  }
}

/// Pure colorless liquid-glass convex sliding droplet:
/// - Zero-copy bypass at rest (`bloom <= 0.01`) so idle frames cost zero
///   backdrop copies.
/// - Activates live 3D Snell refraction, center magnification & 7-band corner-
///   modulated spectral dispersion while pressed, gliding, or scrubbing.
class _ConvexCrystalLens extends StatelessWidget {
  const _ConvexCrystalLens({
    super.key,
    required this.glass,
    required this.bloom,
    required this.slot,
    required this.radius,
    required this.useShader,
  });

  final GlassPalette glass;
  final double bloom;
  final double slot;
  final double radius;
  final bool useShader;

  @override
  Widget build(BuildContext context) {
    final borderRadius = BorderRadius.circular(radius);
    final topGlint = glass.isDark
        ? ui.lerpDouble(.10, .18, bloom)!
        : ui.lerpDouble(.26, .34, bloom)!;

    // Water-clear overlay lens: pure transparent center so text/icons stay
    // razor sharp at rest, with crisp top-left / bottom-right specular rim.
    Widget droplet = DecoratedBox(
      decoration: BoxDecoration(
        borderRadius: borderRadius,
        gradient: LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [
            Colors.white.withValues(alpha: topGlint),
            Colors.transparent,
            Colors.transparent,
          ],
          stops: const [0.0, 0.36, 1.0],
        ),
      ),
      child: CustomPaint(
        painter: _GlassRimPainter(glass, borderRadius),
        child: const SizedBox.expand(),
      ),
    );

    if (useShader &&
        bloom > 0.01 &&
        !glass.opaque &&
        !MediaQuery.highContrastOf(context) &&
        LiquidGlassShader.program.value != null &&
        ui.ImageFilter.isShaderFilterSupported) {
      final dpr = MediaQuery.devicePixelRatioOf(context);
      final clampedRadius = radius.clamp(8.0, 32.0);
      droplet = ClipRRect(
        borderRadius: borderRadius,
        child: _LiquidGlassBackdrop(
          blur: 0,
          saturation: 1.0 + 0.38 * bloom,
          radius: clampedRadius,
          refract: 13.0 * bloom,
          chroma: 3.2 * bloom,
          zoom: 0.075 * bloom,
          dpr: dpr,
          isDark: glass.isDark,
          lensMode: true,
          press: bloom,
          program: LiquidGlassShader.program.value,
          trackingPhase: slot,
          child: droplet,
        ),
      );
    }

    return droplet;
  }
}

/// Navigation bar sliding pill indicator:
/// - In Liquid Glass: delegates to [LiquidGlassSlidingControl] for a colorless
///   recessed crystal dock with a live slidable convex lens droplet.
/// - In the default NEUQ theme: renders a smooth sliding cobalt-tinted pill.
class GlassNavigationIndicator extends StatelessWidget {
  const GlassNavigationIndicator({
    super.key,
    required this.index,
    required this.count,
    required this.child,
    this.onSelected,
  });

  final int index;
  final int count;
  final Widget child;
  final ValueChanged<int>? onSelected;

  @override
  Widget build(BuildContext context) {
    final glass = Theme.of(context).extension<GlassPalette>();
    if (glass != null) {
      return LiquidGlassSlidingControl(
        index: index,
        count: count,
        onSelected: onSelected,
        drawTrack: false,
        lensRadius: 27,
        padding: const EdgeInsets.all(5),
        lensKey: const ValueKey('liquid-glass-nav-lens'),
        child: child,
      );
    }

    final duration = CampusMotion.duration(
      context,
      GlassPalette.selectionDuration,
    );
    return Stack(
      children: [
        Positioned.fill(
          child: IgnorePointer(
            child: SafeArea(
              top: false,
              child: Padding(
                padding: const EdgeInsets.only(top: 6),
                child: AnimatedAlign(
                  duration: duration,
                  curve: CampusMotion.springCurve,
                  alignment: AlignmentDirectional(
                    count <= 1 ? 0 : 2 * index / (count - 1) - 1,
                    -1,
                  ),
                  child: FractionallySizedBox(
                    widthFactor: 1 / count,
                    child: Center(
                      heightFactor: 1,
                      child: DecoratedBox(
                        decoration: BoxDecoration(
                          color: CampusPalette.of(context).navigationSelection,
                          borderRadius: BorderRadius.circular(12),
                        ),
                        child: const SizedBox(width: 56, height: 32),
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ),
        ),
        child,
      ],
    );
  }
}
