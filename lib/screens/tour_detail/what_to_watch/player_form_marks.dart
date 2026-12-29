import 'package:chessever2/screens/tour_detail/what_to_watch/event_player_marks.dart';
import 'package:chessever2/theme/app_colors.dart';
import 'package:chessever2/utils/responsive_helper.dart';
import 'package:flutter/material.dart';

/// The colours of the marks, as on chessever.com. On a light surface each is
/// a deeper tone of itself, or it would fade into the paper.
abstract final class WatchMarkColors {
  static Color fire({required bool onLight}) =>
      onLight ? const Color(0xFFD9560B) : const Color(0xFFFF8A2B);

  static Color shield({required bool onLight}) =>
      onLight ? const Color(0xFF2B6CD9) : const Color(0xFF6FA8FF);

  static Color crown({required bool onLight}) =>
      onLight ? const Color(0xFFA87400) : const Color(0xFFF7C23C);
}

/// The flame and the shield a player wears beside their name. A tap says what
/// they mean, with the player's own numbers, instead of opening the game.
class PlayerFormMarks extends StatelessWidget {
  const PlayerFormMarks({
    super.key,
    required this.form,
    required this.size,
    this.onLight,
    this.leading,
    this.reach = 0,
  });

  final PlayerForm form;

  /// The side of one mark.
  final double size;

  /// Whether the marks stand on a light surface; the theme says by default.
  final bool? onLight;

  /// Drawn before the marks and part of what can be tapped: the marks alone
  /// are too small for a finger.
  final Widget? leading;

  /// Empty room after the marks that takes the tap too.
  final double reach;

  static double _gap() => 3.w;

  /// The room the marks of [form] take at [size].
  static double widthOf(PlayerForm form, double size) =>
      (form.pointsAboveRating == null ? 0 : size + _gap()) +
      (form.unbeatenGames == null ? 0 : size + _gap());

  @override
  Widget build(BuildContext context) {
    final light = onLight ?? context.isLightTheme;
    Widget mark(IconData icon, double iconSize, Color color) => Padding(
      padding: EdgeInsetsDirectional.only(start: _gap()),
      child: SizedBox.square(
        dimension: size,
        child: Center(
          child: Icon(icon, size: iconSize, color: color),
        ),
      ),
    );
    return Tooltip(
      message: form.meaning,
      triggerMode: TooltipTriggerMode.tap,
      showDuration: const Duration(seconds: 4),
      margin: EdgeInsets.symmetric(horizontal: 24.w),
      padding: EdgeInsets.symmetric(horizontal: 12.w, vertical: 8.h),
      excludeFromSemantics: true,
      child: Semantics(
        button: true,
        label: form.meaning,
        child: ColoredBox(
          // The whole box takes the tap, not only the painted glyphs.
          color: Colors.transparent,
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              if (leading case final leading?) Flexible(child: leading),
              if (form.pointsAboveRating != null)
                mark(
                  Icons.local_fire_department_rounded,
                  size,
                  WatchMarkColors.fire(onLight: light),
                ),
              if (form.unbeatenGames != null)
                mark(
                  Icons.shield_rounded,
                  // The shield fills its box more than the flame does.
                  size * 0.92,
                  WatchMarkColors.shield(onLight: light),
                ),
              if (reach > 0) SizedBox(width: reach),
            ],
          ),
        ),
      ),
    );
  }
}
