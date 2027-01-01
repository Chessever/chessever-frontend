import 'package:chessever2/screens/chessboard/view_model/chess_board_state_new.dart';
import 'package:chessever2/screens/chessboard/widgets/like_flight.dart';
import 'package:chessever2/theme/app_colors.dart';
import 'package:chessever2/utils/responsive_helper.dart';
import 'package:chessever2/utils/switcher_layers.dart';
import 'package:flutter/material.dart';
import 'package:flutter_animate/flutter_animate.dart';

/// The board app bar's save slot: the save state ([status]: bookmark, spinner,
/// check) with the small red heart badge when the game is [liked], drawn
/// as the like flight leaves it ([phase]: hidden while the heart flies,
/// there at once when it lands, with a one-shot pulse of the slot).
///
/// [heartBadgeKey] sits on the badge's unscaled box: the flying heart docks
/// onto that rect. The board wraps this in its IconButton; a demo can show
/// it alone and point a flight at [heartBadgeKey].
class BoardSaveActionIcon extends StatelessWidget {
  const BoardSaveActionIcon({
    super.key,
    required this.status,
    required this.liked,
    required this.phase,
    this.heartBadgeKey,
  });

  final AutoSaveStatus status;
  final bool liked;
  final LikeFlightPhase phase;
  final Key? heartBadgeKey;

  @override
  Widget build(BuildContext context) {
    // Inner save-state icon: idle bookmark / saving spinner / saved check.
    // Each variant carries a stable ValueKey so AnimatedSwitcher knows
    // they're distinct children and crossfades+scales between them
    // instead of hard-swapping. Removes the flicker that used to make
    // save → saved → idle feel like three separate icons.
    final Widget innerIcon;
    switch (status) {
      case AutoSaveStatus.saving:
        innerIcon = SizedBox(
          key: const ValueKey('save-spinner'),
          width: 20.sp,
          height: 20.sp,
          child: CircularProgressIndicator(
            strokeWidth: 2,
            valueColor: AlwaysStoppedAnimation(
              context.colors.textPrimary.withValues(alpha: 0.7),
            ),
          ),
        );
        break;
      case AutoSaveStatus.saved:
        innerIcon = Icon(
          Icons.bookmark_added_rounded,
          key: const ValueKey('save-check'),
          color: context.colors.accentText,
          size: 20.sp,
        );
        break;
      case AutoSaveStatus.idle:
        innerIcon = Icon(
          Icons.bookmark_add_outlined,
          key: const ValueKey('save-disk'),
          color: context.colors.textPrimary,
          size: 22.sp,
        );
        break;
    }

    final animatedInner = AnimatedSwitcher(
      layoutBuilder: switcherStack,
      duration: const Duration(milliseconds: 260),
      switchInCurve: Curves.easeOutBack,
      switchOutCurve: Curves.easeInCubic,
      transitionBuilder: (child, animation) {
        return FadeTransition(
          opacity: animation,
          child: ScaleTransition(
            scale: Tween<double>(begin: 0.7, end: 1.0).animate(animation),
            child: child,
          ),
        );
      },
      child: innerIcon,
    );

    // Heart badge fades + scales in/out smoothly when isLiked toggles.
    // The outer scale uses Curves.easeOutBack so the badge sticks the
    // landing with a tiny overshoot — same physics feel the flying
    // heart had, no hard pop at the end of the flight.
    //
    // While a like flight is in progress (bursting/flying) the badge is
    // kept hidden so the big flying heart is the ONLY heart on screen —
    // no "two hearts" overlap. The flying heart docks onto this badge's
    // exact rect, then on `landed` the badge appears INSTANTLY
    // (Duration.zero) so the docked-heart → badge handoff is seamless
    // (same glyph, same size, same spot). The optimistic `isLiked` flips
    // true early, so gating on phase is what keeps the badge hidden until
    // the flying heart actually arrives.
    final inFlight =
        phase == LikeFlightPhase.bursting || phase == LikeFlightPhase.flying;
    final justLanded = phase == LikeFlightPhase.landed;
    final showBadge = liked && !inFlight;
    final heartBadge = AnimatedScale(
      scale: showBadge ? 1.0 : 0.0,
      duration: justLanded ? Duration.zero : const Duration(milliseconds: 320),
      curve: Curves.easeOutBack,
      child: AnimatedOpacity(
        opacity: showBadge ? 1.0 : 0.0,
        duration: justLanded
            ? Duration.zero
            : const Duration(milliseconds: 200),
        curve: Curves.easeOutCubic,
        child: Icon(
          Icons.favorite_rounded,
          size: 11.sp,
          color: context.colors.danger,
        ),
      ),
    );

    final stack = Stack(
      clipBehavior: Clip.none,
      children: [
        animatedInner,
        Positioned(
          right: -4.sp,
          bottom: -4.sp,
          // Key sits ABOVE the AnimatedScale on purpose: the badge is
          // scaled to 0 while hidden during flight, and a key INSIDE the
          // scale would have `localToGlobal` collapse to the transform
          // origin (scale-0 maps every child point to center), giving the
          // flight a wrong dock target. Measuring the un-transformed box
          // here yields the badge's true rect even while it's invisible.
          child: KeyedSubtree(key: heartBadgeKey, child: heartBadge),
        ),
      ],
    );

    // When the heart just landed, give the whole slot a one-shot pulse
    // so the badge's arrival reads as a continuation of the flight
    // instead of a sudden appearance. The const ValueKey keeps the
    // Animate state alive across rebuilds inside the same `landed`
    // window so the pulse runs once, not on every rebuild.
    final landed = phase == LikeFlightPhase.landed;
    return landed
        ? stack
              .animate(key: const ValueKey('save-button-landed-pulse'))
              .scaleXY(
                begin: 1.28,
                end: 1.0,
                duration: 360.ms,
                curve: Curves.easeOutBack,
              )
        : stack;
  }
}
