import 'package:material_ui/material_ui.dart';

import 'app_motion.dart';

const campusBlue = Color(0xFF2459E0);
const campusLime = Color(0xFFD6F36C);

/// Colors shared by campus surfaces whose contrast differs from ColorScheme.
@immutable
class CampusPalette extends ThemeExtension<CampusPalette> {
  const CampusPalette({
    required this.brand,
    required this.highlight,
    required this.navigationSelection,
    required this.availability,
  });

  static const light = CampusPalette(
    brand: campusBlue,
    highlight: campusLime,
    navigationSelection: Color(0xFFE0E8FF),
    availability: campusBlue,
  );
  static const dark = CampusPalette(
    brand: campusBlue,
    highlight: campusLime,
    navigationSelection: Color(0xFF23375E),
    availability: Color(0xFF527EF0),
  );

  final Color brand;
  final Color highlight;
  final Color navigationSelection;
  final Color availability;

  static CampusPalette of(BuildContext context) {
    final theme = Theme.of(context);
    return theme.extension<CampusPalette>() ??
        (theme.brightness == Brightness.dark ? dark : light);
  }

  @override
  CampusPalette copyWith({
    Color? brand,
    Color? highlight,
    Color? navigationSelection,
    Color? availability,
  }) => CampusPalette(
    brand: brand ?? this.brand,
    highlight: highlight ?? this.highlight,
    navigationSelection: navigationSelection ?? this.navigationSelection,
    availability: availability ?? this.availability,
  );

  @override
  CampusPalette lerp(covariant CampusPalette? other, double t) {
    if (other == null) return this;
    return CampusPalette(
      brand: Color.lerp(brand, other.brand, t)!,
      highlight: Color.lerp(highlight, other.highlight, t)!,
      navigationSelection: Color.lerp(
        navigationSelection,
        other.navigationSelection,
        t,
      )!,
      availability: Color.lerp(availability, other.availability, t)!,
    );
  }
}

/// Semantic colors for the login surface only.
///
/// Keeping them in the theme prevents the minimalist black-and-white login
/// design from leaking into the rest of the app or being re-hardcoded inside
/// individual login widgets.
@immutable
class LoginPalette extends ThemeExtension<LoginPalette> {
  const LoginPalette({
    required this.background,
    required this.brand,
    required this.title,
    required this.subtitle,
    required this.label,
    required this.fieldFill,
    required this.fieldBorder,
    required this.focusBorder,
    required this.fieldText,
    required this.hint,
    required this.buttonBackground,
    required this.buttonForeground,
    required this.secondaryAction,
    required this.divider,
    required this.footer,
    required this.icon,
    required this.link,
  });

  static const light = LoginPalette(
    background: Color(0xFFFFFFFF),
    brand: Color(0xFF2454D6),
    title: Color(0xFF151515),
    subtitle: Color(0xFF6B7280),
    label: Color(0xFF3F3F46),
    fieldFill: Color(0xFFFAFAFA),
    fieldBorder: Color(0xFFE3E3E3),
    focusBorder: Color(0xFF151515),
    fieldText: Color(0xFF151515),
    hint: Color(0xFF9CA3AF),
    buttonBackground: Color(0xFF151515),
    buttonForeground: Color(0xFFFFFFFF),
    secondaryAction: Color(0xFF707070),
    divider: Color(0xFFD4D4D8),
    footer: Color(0xFF6B7280),
    icon: Color(0xFF71717A),
    link: Color(0xFF151515),
  );

  static const dark = LoginPalette(
    background: Color(0xFF0E0E10),
    brand: Color(0xFF8FA9FF),
    title: Color(0xFFF4F4F5),
    subtitle: Color(0xFFA1A1AA),
    label: Color(0xFFD4D4D8),
    fieldFill: Color(0xFF18181B),
    fieldBorder: Color(0xFF2E2E33),
    focusBorder: Color(0xFFFAFAFA),
    fieldText: Color(0xFFFAFAFA),
    hint: Color(0xFF71717A),
    buttonBackground: Color(0xFFFFFFFF),
    buttonForeground: Color(0xFF151515),
    secondaryAction: Color(0xFFA1A1AA),
    divider: Color(0xFF3F3F46),
    footer: Color(0xFF8A8F98),
    icon: Color(0xFF8A8F98),
    link: Color(0xFFE4E4E7),
  );

  final Color background;
  final Color brand;
  final Color title;
  final Color subtitle;
  final Color label;
  final Color fieldFill;
  final Color fieldBorder;
  final Color focusBorder;
  final Color fieldText;
  final Color hint;
  final Color buttonBackground;
  final Color buttonForeground;
  final Color secondaryAction;
  final Color divider;
  final Color footer;
  final Color icon;
  final Color link;

  static LoginPalette of(BuildContext context) {
    final theme = Theme.of(context);
    return theme.extension<LoginPalette>() ??
        (theme.brightness == Brightness.dark ? dark : light);
  }

  @override
  LoginPalette copyWith({
    Color? background,
    Color? brand,
    Color? title,
    Color? subtitle,
    Color? label,
    Color? fieldFill,
    Color? fieldBorder,
    Color? focusBorder,
    Color? fieldText,
    Color? hint,
    Color? buttonBackground,
    Color? buttonForeground,
    Color? secondaryAction,
    Color? divider,
    Color? footer,
    Color? icon,
    Color? link,
  }) => LoginPalette(
    background: background ?? this.background,
    brand: brand ?? this.brand,
    title: title ?? this.title,
    subtitle: subtitle ?? this.subtitle,
    label: label ?? this.label,
    fieldFill: fieldFill ?? this.fieldFill,
    fieldBorder: fieldBorder ?? this.fieldBorder,
    focusBorder: focusBorder ?? this.focusBorder,
    fieldText: fieldText ?? this.fieldText,
    hint: hint ?? this.hint,
    buttonBackground: buttonBackground ?? this.buttonBackground,
    buttonForeground: buttonForeground ?? this.buttonForeground,
    secondaryAction: secondaryAction ?? this.secondaryAction,
    divider: divider ?? this.divider,
    footer: footer ?? this.footer,
    icon: icon ?? this.icon,
    link: link ?? this.link,
  );

  @override
  LoginPalette lerp(covariant LoginPalette? other, double t) {
    if (other == null) return this;
    return LoginPalette(
      background: Color.lerp(background, other.background, t)!,
      brand: Color.lerp(brand, other.brand, t)!,
      title: Color.lerp(title, other.title, t)!,
      subtitle: Color.lerp(subtitle, other.subtitle, t)!,
      label: Color.lerp(label, other.label, t)!,
      fieldFill: Color.lerp(fieldFill, other.fieldFill, t)!,
      fieldBorder: Color.lerp(fieldBorder, other.fieldBorder, t)!,
      focusBorder: Color.lerp(focusBorder, other.focusBorder, t)!,
      fieldText: Color.lerp(fieldText, other.fieldText, t)!,
      hint: Color.lerp(hint, other.hint, t)!,
      buttonBackground: Color.lerp(
        buttonBackground,
        other.buttonBackground,
        t,
      )!,
      buttonForeground: Color.lerp(
        buttonForeground,
        other.buttonForeground,
        t,
      )!,
      secondaryAction: Color.lerp(secondaryAction, other.secondaryAction, t)!,
      divider: Color.lerp(divider, other.divider, t)!,
      footer: Color.lerp(footer, other.footer, t)!,
      icon: Color.lerp(icon, other.icon, t)!,
      link: Color.lerp(link, other.link, t)!,
    );
  }
}

ThemeData appTheme(Brightness brightness) {
  final dark = brightness == Brightness.dark;
  final background = dark ? const Color(0xFF111720) : const Color(0xFFF4F6FA);
  final surface = dark ? const Color(0xFF202A38) : Colors.white;
  final ink = dark ? const Color(0xFFE9EFFA) : const Color(0xFF18243B);
  final muted = dark ? const Color(0xFFA7B4C7) : const Color(0xFF65748B);
  final line = dark ? const Color(0xFF344154) : const Color(0xFFE5E9F1);
  final pale = dark ? const Color(0xFF293F68) : const Color(0xFFE0E8FF);
  final blue = dark ? const Color(0xFF9AB5FF) : campusBlue;
  final colors =
      ColorScheme.fromSeed(
        seedColor: campusBlue,
        brightness: brightness,
      ).copyWith(
        primary: blue,
        primaryContainer: pale,
        onPrimaryContainer: dark
            ? const Color(0xFFD5E2FF)
            : const Color(0xFF244595),
        surface: surface,
        onSurface: ink,
        onSurfaceVariant: muted,
        outlineVariant: line,
        surfaceContainerLow: background,
        surfaceContainer: surface,
        surfaceContainerHigh: dark
            ? const Color(0xFF283444)
            : const Color(0xFFE3E8F1),
      );
  final base = ThemeData(
    colorScheme: colors,
    useMaterial3: true,
    fontFamily: 'Roboto',
    fontFamilyFallback: const [
      'Noto Sans SC',
      'Noto Sans CJK SC',
      'Microsoft YaHei',
    ],
    extensions: [
      dark ? LoginPalette.dark : LoginPalette.light,
      dark ? CampusPalette.dark : CampusPalette.light,
    ],
  );
  ButtonStyle pressScaleStyle([ButtonStyle? existing]) {
    final baseStyle = existing ?? const ButtonStyle();
    return baseStyle.copyWith(
      animationDuration: CampusMotion.pressDuration,
      foregroundBuilder: (context, states, child) => AnimatedScale(
        duration: CampusMotion.duration(context, CampusMotion.pressDuration),
        curve: CampusMotion.easeOutCurve,
        scale: states.contains(WidgetState.pressed) ? .97 : 1,
        child: child,
      ),
    );
  }

  return base.copyWith(
    scaffoldBackgroundColor: background,
    pageTransitionsTheme: PageTransitionsTheme(
      builders: {
        TargetPlatform.android: FadeForwardsPageTransitionsBuilder(
          backgroundColor: background,
        ),
        TargetPlatform.iOS: FadeForwardsPageTransitionsBuilder(
          backgroundColor: background,
        ),
        TargetPlatform.macOS: FadeForwardsPageTransitionsBuilder(
          backgroundColor: background,
        ),
        TargetPlatform.windows: FadeForwardsPageTransitionsBuilder(
          backgroundColor: background,
        ),
        TargetPlatform.linux: FadeForwardsPageTransitionsBuilder(
          backgroundColor: background,
        ),
      },
    ),
    appBarTheme: const AppBarTheme(
      backgroundColor: Colors.transparent,
      surfaceTintColor: Colors.transparent,
      shadowColor: Colors.transparent,
      elevation: 0,
      scrolledUnderElevation: 0,
      centerTitle: false,
    ),
    filledButtonTheme: FilledButtonThemeData(
      style: pressScaleStyle(
        ButtonStyle(
          shape: WidgetStatePropertyAll(
            RoundedRectangleBorder(borderRadius: BorderRadius.circular(13)),
          ),
        ),
      ),
    ),
    elevatedButtonTheme: ElevatedButtonThemeData(
      style: pressScaleStyle(
        ButtonStyle(
          shape: WidgetStatePropertyAll(
            RoundedRectangleBorder(borderRadius: BorderRadius.circular(13)),
          ),
        ),
      ),
    ),
    outlinedButtonTheme: OutlinedButtonThemeData(
      style: pressScaleStyle(
        ButtonStyle(
          shape: WidgetStatePropertyAll(
            RoundedRectangleBorder(borderRadius: BorderRadius.circular(13)),
          ),
        ),
      ),
    ),
    textButtonTheme: TextButtonThemeData(style: pressScaleStyle()),
    iconButtonTheme: IconButtonThemeData(style: pressScaleStyle()),
    navigationBarTheme: NavigationBarThemeData(
      backgroundColor: surface,
      surfaceTintColor: Colors.transparent,
      indicatorColor: Colors.transparent,
      height: 60,
      labelPadding: const EdgeInsets.only(top: 2),
      labelTextStyle: WidgetStateProperty.resolveWith((states) {
        final selected = states.contains(WidgetState.selected);
        return TextStyle(
          fontSize: 11,
          height: 1.1,
          fontWeight: selected ? FontWeight.w700 : FontWeight.w500,
          color: selected ? blue : muted,
        );
      }),
    ),
    dialogTheme: DialogThemeData(
      backgroundColor: surface,
      surfaceTintColor: Colors.transparent,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(20),
        side: BorderSide(color: line.withValues(alpha: dark ? .75 : .8)),
      ),
    ),
    popupMenuTheme: PopupMenuThemeData(
      color: surface,
      surfaceTintColor: Colors.transparent,
      elevation: 6,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(14),
        side: BorderSide(color: line.withValues(alpha: dark ? .75 : .85)),
      ),
    ),
    snackBarTheme: SnackBarThemeData(
      behavior: SnackBarBehavior.floating,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
    ),
    bottomSheetTheme: BottomSheetThemeData(
      backgroundColor: surface,
      surfaceTintColor: Colors.transparent,
      constraints: const BoxConstraints(maxWidth: 640),
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(22)),
      ),
    ),
    cardTheme: CardThemeData(
      color: colors.surface,
      surfaceTintColor: Colors.transparent,
      elevation: 0,
      margin: EdgeInsets.zero,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(16),
        side: BorderSide(
          color: line.withValues(alpha: dark ? .55 : .7),
          width: .75,
        ),
      ),
    ),
    inputDecorationTheme: InputDecorationThemeData(
      filled: true,
      fillColor: colors.surfaceContainerLow,
      border: OutlineInputBorder(borderRadius: BorderRadius.circular(14)),
    ),
    textTheme: base.textTheme.copyWith(
      headlineMedium: base.textTheme.headlineMedium?.copyWith(
        fontSize: 30,
        height: 1.17,
        fontWeight: FontWeight.w800,
      ),
      headlineSmall: base.textTheme.headlineSmall?.copyWith(
        fontWeight: FontWeight.w800,
      ),
      titleLarge: base.textTheme.titleLarge?.copyWith(
        fontWeight: FontWeight.w800,
      ),
      titleMedium: base.textTheme.titleMedium?.copyWith(
        fontWeight: FontWeight.w700,
      ),
    ),
  );
}
