class TimetableAppearance {
  static const defaults = TimetableAppearance._();

  static const minPeriodHeight = 48;
  static const maxPeriodHeight = 112;
  static const minCornerRadius = 0;
  static const maxCornerRadius = 20;
  static const minFontSize = 8;
  static const maxFontSize = 22;

  factory TimetableAppearance({
    int? periodHeight,
    int? cornerRadius,
    int? fontSize,
    bool centerVertically = false,
    bool centerHorizontally = false,
    bool showGridLines = true,
  }) => TimetableAppearance._(
    periodHeight: periodHeight?.clamp(minPeriodHeight, maxPeriodHeight),
    cornerRadius: cornerRadius?.clamp(minCornerRadius, maxCornerRadius),
    fontSize: fontSize?.clamp(minFontSize, maxFontSize),
    centerVertically: centerVertically,
    centerHorizontally: centerHorizontally,
    showGridLines: showGridLines,
  );

  const TimetableAppearance._({
    this.periodHeight,
    this.cornerRadius,
    this.fontSize,
    this.centerVertically = false,
    this.centerHorizontally = false,
    this.showGridLines = true,
  });

  // Null uses the timetable's existing responsive and theme defaults.
  final int? periodHeight;
  final int? cornerRadius;
  final int? fontSize;
  final bool centerVertically;
  final bool centerHorizontally;
  final bool showGridLines;
}
