import 'package:chessever2/utils/responsive_helper.dart';
import 'package:flutter/material.dart';

/// The app's type scale.
///
/// Every size is `N.f` ([ResponsiveHelper.font]) of the window the app is
/// drawn in now, and every line height
/// [ResponsiveHelper.typeLineHeight]. These were static fields, measured once at first use, so a
/// window that changed size afterwards (iPhone Duo opened after a folded
/// launch, iPad Split View, a foldable, a rotation) kept the launch window's
/// type next to widgets that measure while they build. They are getters
/// now: the scale is rebuilt whenever [ResponsiveHelper.revision] moves, and
/// is shared, unchanged, between reads until then.
class AppTypography {
  static const String _fontFamily = 'InterDisplay';

  static _TypeScale? _current;

  static _TypeScale get _scale {
    final revision = ResponsiveHelper.revision;
    final current = _current;
    if (current != null && current.revision == revision) return current;
    return _current = _TypeScale(revision);
  }

  // Display Styles
  static TextStyle get displayXlRegular => _scale.displayXlRegular;
  static TextStyle get displayXlMedium => _scale.displayXlMedium;
  static TextStyle get displayXlBold => _scale.displayXlBold;
  static TextStyle get displayLgRegular => _scale.displayLgRegular;
  static TextStyle get displayLgMedium => _scale.displayLgMedium;
  static TextStyle get displayLgBold => _scale.displayLgBold;
  static TextStyle get displayMdRegular => _scale.displayMdRegular;
  static TextStyle get displayMdMedium => _scale.displayMdMedium;
  static TextStyle get displayMdBold => _scale.displayMdBold;
  static TextStyle get displaySmRegular => _scale.displaySmRegular;
  static TextStyle get displaySmMedium => _scale.displaySmMedium;
  static TextStyle get displaySmBold => _scale.displaySmBold;
  static TextStyle get displayXsRegular => _scale.displayXsRegular;
  static TextStyle get displayXsMedium => _scale.displayXsMedium;
  static TextStyle get displayXsBold => _scale.displayXsBold;

  // Text Styles
  static TextStyle get textXlRegular => _scale.textXlRegular;
  static TextStyle get textXlMedium => _scale.textXlMedium;
  static TextStyle get textXlBold => _scale.textXlBold;
  static TextStyle get textLgRegular => _scale.textLgRegular;
  static TextStyle get textLgMedium => _scale.textLgMedium;
  static TextStyle get textLgBold => _scale.textLgBold;
  static TextStyle get textMdRegular => _scale.textMdRegular;
  static TextStyle get textMdMedium => _scale.textMdMedium;
  static TextStyle get textMdBold => _scale.textMdBold;
  static TextStyle get textSmRegular => _scale.textSmRegular;
  static TextStyle get textSmMedium => _scale.textSmMedium;
  static TextStyle get textSmSemiBold => _scale.textSmSemiBold;
  static TextStyle get textSmBold => _scale.textSmBold;
  static TextStyle get textXsRegular => _scale.textXsRegular;
  static TextStyle get textXsMedium => _scale.textXsMedium;
  static TextStyle get textXsBold => _scale.textXsBold;
  static TextStyle get textXxsRegular => _scale.textXxsRegular;
  static TextStyle get textXxsMedium => _scale.textXxsMedium;
  static TextStyle get textXxsBold => _scale.textXxsBold;
}

/// One measurement of [AppTypography], for [revision]. Each style is built
/// on first read.
class _TypeScale {
  _TypeScale(this.revision);

  final int revision;

  static TextStyle _style(FontWeight weight, double size, double lineHeight) =>
      TextStyle(
        fontFamily: AppTypography._fontFamily,
        fontWeight: weight,
        fontSize: size.f,
        height: ResponsiveHelper.typeLineHeight(lineHeight, size),
      );

  late final TextStyle displayXlRegular = _style(FontWeight.w400, 52, 60);
  late final TextStyle displayXlMedium = _style(FontWeight.w500, 52, 60);
  late final TextStyle displayXlBold = _style(FontWeight.w700, 52, 60);
  late final TextStyle displayLgRegular = _style(FontWeight.w400, 48, 52);
  late final TextStyle displayLgMedium = _style(FontWeight.w500, 48, 52);
  late final TextStyle displayLgBold = _style(FontWeight.w700, 48, 52);
  late final TextStyle displayMdRegular = _style(FontWeight.w400, 36, 44);
  late final TextStyle displayMdMedium = _style(FontWeight.w500, 36, 44);
  late final TextStyle displayMdBold = _style(FontWeight.w700, 36, 44);
  late final TextStyle displaySmRegular = _style(FontWeight.w400, 32, 40);
  late final TextStyle displaySmMedium = _style(FontWeight.w500, 32, 40);
  late final TextStyle displaySmBold = _style(FontWeight.w700, 32, 40);
  late final TextStyle displayXsRegular = _style(FontWeight.w400, 24, 32);
  late final TextStyle displayXsMedium = _style(FontWeight.w500, 24, 32);
  late final TextStyle displayXsBold = _style(FontWeight.w700, 24, 32);
  late final TextStyle textXlRegular = _style(FontWeight.w400, 20, 28);
  late final TextStyle textXlMedium = _style(FontWeight.w500, 20, 28);
  late final TextStyle textXlBold = _style(FontWeight.w700, 20, 28);
  late final TextStyle textLgRegular = _style(FontWeight.w400, 18, 26);
  late final TextStyle textLgMedium = _style(FontWeight.w500, 18, 26);
  late final TextStyle textLgBold = _style(FontWeight.w700, 18, 26);
  late final TextStyle textMdRegular = _style(FontWeight.w400, 16, 24);
  late final TextStyle textMdMedium = _style(FontWeight.w500, 16, 24);
  late final TextStyle textMdBold = _style(FontWeight.w700, 16, 24);
  late final TextStyle textSmRegular = _style(FontWeight.w400, 14, 22);
  late final TextStyle textSmMedium = _style(FontWeight.w500, 14, 22);
  late final TextStyle textSmSemiBold = _style(FontWeight.w600, 14, 22);
  late final TextStyle textSmBold = _style(FontWeight.w700, 14, 22);
  late final TextStyle textXsRegular = _style(FontWeight.w400, 12, 20);
  late final TextStyle textXsMedium = _style(FontWeight.w500, 12, 20);
  late final TextStyle textXsBold = _style(FontWeight.w700, 12, 20);
  late final TextStyle textXxsRegular = _style(FontWeight.w400, 11, 18);
  late final TextStyle textXxsMedium = _style(FontWeight.w500, 11, 18);
  late final TextStyle textXxsBold = _style(FontWeight.w700, 11, 18);
}
