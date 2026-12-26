import 'package:chessever2/theme/app_colors.dart';
import 'package:chessever2/theme/app_theme.dart';
import 'package:flutter/material.dart';

/// The colours a share picture paints with, one set per app theme.
///
/// Share pictures are designed artifacts, not screenshots, so they never read
/// `context.colors` (a share can start inside a forced-dark island such as the
/// feed). Instead [captureCardPng] resolves the palette from the APP theme and
/// hands it down through [ShareCardScope]; every picture reads it back with
/// [ShareCardPalette.of].
///
/// [dark] is the lit teal of the store pictures. [light] is the same scene by
/// day, on the light theme's inks. Every text pair clears WCAG AA against the
/// part of the ground it sits on.
@immutable
class ShareCardPalette {
  const ShareCardPalette._({
    required this.isLight,
    required this.bg,
    required this.ground,
    required this.surface,
    required this.chip,
    required this.track,
    required this.badge,
    required this.display,
    required this.onDisplay,
    required this.textHi,
    required this.textMid,
    required this.textLo,
    required this.gold,
    required this.win,
    required this.loss,
    required this.winFill,
    required this.lossFill,
  });

  /// True for the daylight edition.
  final bool isLight;

  /// The flat colour under [ground].
  final Color bg;

  /// What a poster is painted on.
  final Gradient ground;

  /// A tile that stands in for a missing picture.
  final Color surface;

  /// A quiet chip on [ground]: draws, the loser's nought.
  final Color chip;

  /// The neutral stretch of a bar.
  final Color track;

  /// An opaque badge that sits over a photo.
  final Color badge;

  /// The second colour of a poster's display line, and ink on a fill of it.
  final Color display;
  final Color onDisplay;

  final Color textHi;
  final Color textMid;
  final Color textLo;

  /// Chess title prefix (GM, IM, ...).
  final Color gold;

  /// Results as text.
  final Color win;
  final Color loss;

  /// Results as fills that carry white figures.
  final Color winFill;
  final Color lossFill;

  static const ShareCardPalette dark = ShareCardPalette._(
    isLight: false,
    bg: Color(0xFF06131A),
    ground: RadialGradient(
      center: Alignment(0.35, -0.75),
      radius: 1.35,
      colors: [Color(0xFF0C5570), Color(0xFF083243), Color(0xFF06131A)],
      stops: [0, 0.45, 1],
    ),
    surface: Color(0xFF1B4656),
    chip: Color(0x1FFFFFFF),
    track: Color(0x59FFFFFF),
    badge: Color(0xFF1B4656),
    display: Color(0xFF7FDDF8),
    onDisplay: Color(0xFF06222D),
    textHi: Colors.white,
    textMid: Color(0xFFB4CAD2),
    textLo: Color(0xFF8FAAB4),
    gold: kLightYellowColor,
    win: Color(0xFF4FD483),
    loss: Color(0xFFFF7A74),
    winFill: Color(0xFF0F8A45),
    lossFill: Color(0xFFCB3A35),
  );

  static final ShareCardPalette light = ShareCardPalette._(
    isLight: true,
    bg: AppColors.light.surface,
    ground: const RadialGradient(
      center: Alignment(0.35, -0.75),
      radius: 1.35,
      colors: [Color(0xFFFFFFFF), Color(0xFFEAF4F6), Color(0xFFD3E6EA)],
      stops: [0, 0.45, 1],
    ),
    surface: const Color(0xFFFFFFFF),
    chip: const Color(0x1A0B3A47),
    track: const Color(0x4D0B3A47),
    badge: const Color(0xFFFFFFFF),
    display: const Color(0xFF0B7295),
    onDisplay: Colors.white,
    textHi: AppColors.light.textPrimary,
    textMid: const Color(0xFF40565C),
    textLo: const Color(0xFF50666D),
    gold: AppColors.light.titleAccent,
    win: AppColors.light.success,
    loss: AppColors.light.danger,
    winFill: const Color(0xFF0B8040),
    lossFill: const Color(0xFFC5332E),
  );

  static ShareCardPalette forBrightness(Brightness brightness) =>
      brightness == Brightness.light ? light : dark;

  /// The palette the nearest [ShareCardScope] carries, else [dark]: a card
  /// rendered without a scope (tests, detached renders) is the dark one.
  static ShareCardPalette of(BuildContext context) =>
      ShareCardScope.maybeOf(context) ?? dark;
}

/// Hands a [ShareCardPalette] to every share card below it.
class ShareCardScope extends InheritedWidget {
  const ShareCardScope({
    super.key,
    required this.palette,
    required super.child,
  });

  final ShareCardPalette palette;

  static ShareCardPalette? maybeOf(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<ShareCardScope>()?.palette;

  @override
  bool updateShouldNotify(ShareCardScope oldWidget) =>
      palette != oldWidget.palette;
}
