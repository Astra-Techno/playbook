import 'package:flutter/material.dart';

/// One type family for both apps: Noto Sans, with Noto Sans Tamil for Tamil text.
/// Both ship inside kocourt_shared (assets/fonts, SIL Open Font License), so
/// nothing downloads at launch and labels are measured in the real font.
///
/// Every screen picks one of three roles, so a later font change happens here only.
///  - display: names and headings (bold)
///  - body: reading and controls
///  - score: times, prices, counters and stats (fixed-width figures)
class AppFonts {
  AppFonts._();

  static const package = 'kocourt_shared';
  static const family = 'NotoSans';
  static const tamilFamily = 'NotoSansTamil';

  /// Kept for callers that scaled the old condensed numbers; Noto needs no scaling.
  static const double scoreScale = 1.0;

  /// The smallest text size used anywhere.
  static const double minSize = 12;

  static TextStyle _base({TextStyle? textStyle, Color? color, double? fontSize, FontWeight? fontWeight, double? height, double? letterSpacing, FontStyle? fontStyle, List<FontFeature>? fontFeatures}) =>
      (textStyle ?? const TextStyle()).merge(TextStyle(
        fontFamily: family,
        package: package,
        fontFamilyFallback: const [tamilFamily],
        color: color,
        fontSize: fontSize,
        fontWeight: fontWeight,
        height: height,
        letterSpacing: letterSpacing,
        fontStyle: fontStyle,
        fontFeatures: fontFeatures,
      ));

  static TextStyle display({TextStyle? textStyle, Color? color, double? fontSize, FontWeight? fontWeight, double? height, double? letterSpacing, FontStyle? fontStyle}) => _base(
        textStyle: textStyle,
        color: color,
        fontSize: fontSize,
        fontWeight: cap(fontWeight ?? FontWeight.w700),
        height: height,
        letterSpacing: letterSpacing ?? -0.2,
        fontStyle: fontStyle,
      );

  static TextStyle body({TextStyle? textStyle, Color? color, double? fontSize, FontWeight? fontWeight, double? height, double? letterSpacing, FontStyle? fontStyle}) => _base(
        textStyle: textStyle,
        color: color,
        fontSize: fontSize,
        fontWeight: fontWeight == null ? null : cap(fontWeight),
        height: height,
        letterSpacing: letterSpacing,
        fontStyle: fontStyle,
      );

  static TextStyle score({TextStyle? textStyle, Color? color, double? fontSize, FontWeight? fontWeight, double? height, double? letterSpacing, FontStyle? fontStyle}) => _base(
        textStyle: textStyle,
        color: color,
        fontSize: fontSize,
        fontWeight: cap(fontWeight ?? FontWeight.w700),
        height: height,
        letterSpacing: letterSpacing,
        fontStyle: fontStyle,
        fontFeatures: const [FontFeature.tabularFigures()],
      );

  /// Noto Sans and Noto Sans Tamil in every text style of [base].
  static TextTheme bodyTheme([TextTheme? base]) =>
      (base ?? ThemeData.light().textTheme).apply(fontFamily: family, fontFamilyFallback: const [tamilFamily], package: package);

  /// Bundled weights are 400, 600 and 700; heavier asks render as bold.
  static FontWeight cap(FontWeight w) => w.value > 700 ? FontWeight.w700 : w;
}
