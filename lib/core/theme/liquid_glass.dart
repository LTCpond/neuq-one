import 'dart:async';
import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/rendering.dart';
import 'package:material_ui/material_ui.dart';

import 'app_motion.dart';
import 'app_theme.dart';

final _themes = <(Brightness, bool), ThemeData>{};

ThemeData liquidGlassTheme(Brightness brightness, {bool opaque = false}) =>
    _themes.putIfAbsent((
      brightness,
      opaque,
    ), () => _buildGlassTheme(brightness, opaque));

/// Loads and caches the GPU optical refraction shader (`shaders/liquid_glass.frag`)
/// on Impeller backends, falling back gracefully on Skia or headless tests.
abstract final class LiquidGlassShader {
  static final ValueNotifier<ui.FragmentProgram?> program = ValueNotifier(null);
  static bool _loading = false;

  static void ensureLoaded() {
    if (_loading ||
        program.value != null ||
        !ui.ImageFilter.isShaderFilterSupported) {
      return;
    }
    _loading = true;
    unawaited(
      ui.FragmentProgram.fromAsset('shaders/liquid_glass.frag').then(
        (loaded) {
          program.value = loaded;
        },
        onError: (_) {
          // Non-Impeller or test environments fall back to blur + saturate.
        },
      ),
    );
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

  /// Modal dialogs, course/grade detail popups and bottom sheets: high-legibility
  /// silky frosted glass with deeper blur and higher opacity so busy backgrounds
  /// never interfere with reading text.
  modal(
    level: 4,
    blur: 20.0,
    saturation: 1.25,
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
      ..setFloat(12, rectPx?.height ?? 0);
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

ThemeData _buildGlassTheme(Brightness brightness, bool opaque) {
  final base = appTheme(brightness);
  final dark = brightness == Brightness.dark;
  final ambient = dark ? GlassPalette.dark : GlassPalette.light;
  final glass = opaque ? ambient.asOpaque() : ambient;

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

  final popupBg = Color.alphaBlend(glass.fill(4), glass.base);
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
      backgroundColor: popupBg,
      surfaceTintColor: Colors.transparent,
      shadowColor: glass.shadow,
      shape: glass.shape(24),
      dividerColor: line,
      rangePickerBackgroundColor: popupBg,
      rangePickerSurfaceTintColor: Colors.transparent,
    ),
    timePickerTheme: TimePickerThemeData(
      backgroundColor: popupBg,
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
/// - NO uniform 360-degree chalky white ring and NO dark/colored bottom shade.
/// - Whisper-thin neutral contact edge for clean silhouette definition.
/// - Crisp top-left incident specular meniscus + opposite bottom-right
///   refracted caustic exit gleam (pure neutral white, fading cleanly to zero
///   along the flanks).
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
    //    crisp over bright backgrounds without forming a white ring.
    canvas.drawRRect(
      outer.deflate(.35),
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = .55
        ..color = (glass.isDark ? Colors.white : Colors.black).withValues(
          alpha: glass.isDark ? .09 : .055,
        ),
    );

    // 2. Primary directional top-left specular meniscus + opposite bottom-right
    //    internal caustic exit gleam (pure neutral white, transparent flanks).
    final meniscus = outer.deflate(.65);
    final specular = LinearGradient(
      begin: Alignment.topLeft,
      end: Alignment.bottomRight,
      colors: glass.isDark
          ? [
              Colors.white.withValues(alpha: .46),
              Colors.white.withValues(alpha: .12),
              Colors.white.withValues(alpha: 0.0),
              Colors.white.withValues(alpha: 0.0),
              Colors.white.withValues(alpha: .22),
            ]
          : [
              Colors.white.withValues(alpha: .88),
              Colors.white.withValues(alpha: .22),
              Colors.white.withValues(alpha: 0.0),
              Colors.white.withValues(alpha: 0.0),
              Colors.white.withValues(alpha: .54),
            ],
      stops: const [0.0, 0.24, 0.46, 0.72, 1.0],
    );
    canvas.drawRRect(
      meniscus,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.1
        ..shader = specular.createShader(rect),
    );
  }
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
    // plus crisp high-legibility frosted glass for modals (level 4).
    // 1: panel (8%/6%), 2: controls (12%/10%), 3: floating dock (6%/5%), 4: modal (80%/84%).
    final alphas = isDark
        ? const [0.0, .06, .10, .05, .84]
        : const [0.0, .08, .12, .06, .80];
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
      final topSheen = Colors.white.withValues(alpha: isDark ? .07 : .18);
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

/// Custom backdrop filter render box that computes this widget's exact global
/// physical screen rect (`u_rect`) every paint pass so `shaders/liquid_glass.frag`
/// always anchors refraction and magnification strictly to THIS widget's bounds
/// instead of the full screen backdrop bounds.
class _LiquidGlassBackdrop extends SingleChildRenderObjectWidget {
  const _LiquidGlassBackdrop({
    required this.blur,
    required this.saturation,
    required this.radius,
    required this.refract,
    required this.chroma,
    required this.zoom,
    required this.dpr,
    required this.isDark,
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

  @override
  BackdropFilterLayer? get layer => super.layer as BackdropFilterLayer?;

  @override
  bool get alwaysNeedsCompositing => child != null;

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

  @override
  void paint(PaintingContext context, Offset offset) {
    if (child == null) {
      layer = null;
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
    }
    layer ??= BackdropFilterLayer();
    layer!.filter = glassBackdropFilter(
      blur: _blur,
      saturation: _saturation,
      radiusPx: _radius * _dpr,
      refractPx: _refract * _dpr,
      chromaPx: _chroma * _dpr,
      blurPx: _blur * _dpr,
      zoom: _zoom,
      rectPx: rectPx,
      isDark: _isDark,
    );
    layer!.blendMode = BlendMode.srcOver;
    context.pushLayer(layer!, super.paint, offset);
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
  return glass.isDark ? const Color(0x88020610) : const Color(0x420D182E);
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
      elevation: 0,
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

/// iOS-style cutout floating crystal capsule dock under Liquid Glass;
/// transparent passthrough under the default NEUQ theme.
class GlassToolbarSurface extends StatelessWidget {
  const GlassToolbarSurface({super.key, required this.child});
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final glass = Theme.of(context).extension<GlassPalette>();
    if (glass == null) return child;
    final bottomInset = MediaQuery.paddingOf(context).bottom;
    return Padding(
      padding: EdgeInsets.fromLTRB(18, 0, 18, math.max(bottomInset, 12.0)),
      child: MediaQuery.removePadding(
        context: context,
        removeBottom: true,
        child: LiquidGlassSurface(
          key: const ValueKey('liquid-glass-floating-dock'),
          layer: GlassLayer.floatingBar,
          radius: 32,
          elevated: true,
          child: child,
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
        ),
        child: decorated,
      ),
    );
  }
}

/// Shared Lens / iOS 26 transparent slidable glass track & convex crystal lens
/// used by the floating navigation bar, academic section switcher, plan filter
/// bar, classroom building switcher and view toggles.
///
/// Supports both tap switching and horizontal finger drag scrubbing.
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
  late final AnimationController _glide = AnimationController(
    vsync: this,
    duration: GlassPalette.selectionDuration,
    value: 1,
  );
  late final AnimationController _lensBloom = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 150),
    reverseDuration: const Duration(milliseconds: 220),
    value: 0,
  );

  double _fromSlot = 0;
  double _toSlot = 0;
  double? _dragSlot;

  @override
  void initState() {
    super.initState();
    final initial = widget.index.clamp(0, math.max(0, widget.count - 1));
    _fromSlot = initial.toDouble();
    _toSlot = initial.toDouble();
    _glide.addStatusListener((status) {
      if (status == AnimationStatus.completed && _dragSlot == null) {
        _lensBloom.reverse();
      }
    });
  }

  @override
  void didUpdateWidget(covariant LiquidGlassSlidingControl oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.index != oldWidget.index &&
        _dragSlot == null &&
        widget.index >= 0) {
      final current = _currentSlot;
      _fromSlot = current;
      _toSlot = widget.index.toDouble();
      if (CampusMotion.disabled(context)) {
        _glide.value = 1;
        _lensBloom.value = 0;
      } else {
        _lensBloom.forward();
        _glide.forward(from: 0);
      }
    }
  }

  double get _currentSlot {
    if (_dragSlot != null) return _dragSlot!;
    final t = CampusMotion.springCurve.transform(_glide.value);
    return ui.lerpDouble(_fromSlot, _toSlot, t)!;
  }

  void _updateDrag(Offset localPosition, double width) {
    if (widget.count <= 1 || width <= 0) return;
    final slotWidth = width / widget.count;
    final slot = ((localPosition.dx / slotWidth) - 0.5).clamp(
      0.0,
      (widget.count - 1).toDouble(),
    );
    setState(() => _dragSlot = slot);
    if (!CampusMotion.disabled(context)) {
      _lensBloom.forward();
    }
  }

  void _endDrag() {
    final slot = _dragSlot;
    if (slot == null) return;
    final target = slot.round().clamp(0, widget.count - 1);
    setState(() {
      _dragSlot = null;
      _fromSlot = slot;
      _toSlot = target.toDouble();
    });
    if (target != widget.index) {
      widget.onSelected?.call(target);
    }
    if (CampusMotion.disabled(context)) {
      _glide.value = 1;
      _lensBloom.value = 0;
    } else {
      _glide.forward(from: 0);
    }
  }

  @override
  void dispose() {
    _glide.dispose();
    _lensBloom.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final glass = Theme.of(context).extension<GlassPalette>()!;
    final content = LayoutBuilder(
      builder: (context, constraints) => GestureDetector(
        behavior: HitTestBehavior.translucent,
        onHorizontalDragStart: widget.onSelected == null
            ? null
            : (details) =>
                  _updateDrag(details.localPosition, constraints.maxWidth),
        onHorizontalDragUpdate: widget.onSelected == null
            ? null
            : (details) =>
                  _updateDrag(details.localPosition, constraints.maxWidth),
        onHorizontalDragEnd: widget.onSelected == null
            ? null
            : (_) => _endDrag(),
        onHorizontalDragCancel: widget.onSelected == null ? null : _endDrag,
        child: Padding(
          padding: widget.padding,
          child: Stack(
            children: [
              // Subtle shadow lift behind icons/text so the active droplet has
              // crisp elevation without dimming foreground typography.
              if (widget.index >= 0 && widget.count > 0 && !glass.opaque)
                Positioned.fill(
                  child: IgnorePointer(
                    child: AnimatedBuilder(
                      animation: Listenable.merge([_glide, _lensBloom]),
                      builder: (context, _) {
                        final slot = _currentSlot;
                        final bloom = Curves.easeOutCubic.transform(
                          _lensBloom.value,
                        );
                        final alignX = widget.count <= 1
                            ? 0.0
                            : (2 * slot / (widget.count - 1)) - 1;
                        return Align(
                          alignment: AlignmentDirectional(alignX, 0),
                          child: FractionallySizedBox(
                            widthFactor: 1 / widget.count,
                            heightFactor: 1,
                            child: Transform.scale(
                              scaleX: 1.0 + 0.09 * bloom,
                              scaleY: 1.0 + 0.05 * bloom,
                              child: CustomPaint(
                                painter: _GlassOuterShadowPainter(
                                  borderRadius: BorderRadius.circular(
                                    widget.lensRadius,
                                  ),
                                  color: glass.shadow.withValues(
                                    alpha: ui.lerpDouble(
                                      glass.isDark ? .34 : .13,
                                      glass.isDark ? .48 : .22,
                                      bloom,
                                    )!,
                                  ),
                                  blurRadius: ui.lerpDouble(10, 18, bloom)!,
                                  offsetY: ui.lerpDouble(3, 6, bloom)!,
                                  spreadRadius: -3,
                                ),
                                child: DecoratedBox(
                                  decoration: BoxDecoration(
                                    borderRadius: BorderRadius.circular(
                                      widget.lensRadius,
                                    ),
                                    color: Colors.white.withValues(
                                      alpha: glass.isDark
                                          ? ui.lerpDouble(.06, .09, bloom)!
                                          : ui.lerpDouble(.18, .22, bloom)!,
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
              Material(type: MaterialType.transparency, child: widget.child),
              // Water-clear optical liquid droplet layered ABOVE icons/text
              // (with IgnorePointer) so gliding/scrubbing refracts and
              // magnifies the labels and icons underneath like iOS 26.
              if (widget.index >= 0 && widget.count > 0)
                Positioned.fill(
                  child: IgnorePointer(
                    child: AnimatedBuilder(
                      animation: Listenable.merge([_glide, _lensBloom]),
                      builder: (context, _) {
                        final slot = _currentSlot;
                        final bloom = Curves.easeOutCubic.transform(
                          _lensBloom.value,
                        );
                        final alignX = widget.count <= 1
                            ? 0.0
                            : (2 * slot / (widget.count - 1)) - 1;
                        final scaleX = 1.0 + 0.09 * bloom;
                        final scaleY = 1.0 + 0.05 * bloom;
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
/// - Water-clear center (zero milky white slab, zero blue/colored bottom).
/// - Crisp top-left specular meniscus + opposite bottom-right caustic gleam.
/// - Activates live single-pass GPU magnification, edge refraction & prismatic
///   dispersion while gliding or scrubbing so icons/text visibly bend like a
///   water droplet moving across the bar.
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
        ? ui.lerpDouble(.10, .16, bloom)!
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
        bloom > 0.02 &&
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
          saturation: 1.0 + 0.35 * bloom,
          radius: clampedRadius,
          refract: 10.0 * bloom,
          chroma: 2.4 * bloom,
          zoom: 0.06 * bloom,
          dpr: dpr,
          isDark: glass.isDark,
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
