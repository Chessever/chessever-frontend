import 'package:chessever2/repository/sqlite/app_database.dart';
import 'package:chessever2/screens/chessboard/utils/legible_ink.dart';
import 'package:chessever2/theme/app_colors.dart';
import 'package:chessever2/utils/app_typography.dart';
import 'package:chessever2/utils/responsive_helper.dart';
import 'package:flutter/foundation.dart' show ValueListenable;
import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter_animate/flutter_animate.dart';
import 'package:motor/motor.dart';

/// Behavior after swipe action is triggered.
enum SwipeActionBehavior {
  /// Card dismisses with slide-out animation (for delete/remove actions)
  dismiss,

  /// Card bounces back with success flash (for add/save actions)
  bounceBack,
}

/// Swipe-to-action card with smooth spring physics and configurable animations.
///
/// Supports two behaviors:
/// - [SwipeActionBehavior.dismiss]: Card slides out and disappears (for delete)
/// - [SwipeActionBehavior.bounceBack]: Card bounces back with success flash (for add)
class SwipeActionCard extends StatefulWidget {
  const SwipeActionCard({
    super.key,
    required this.dismissKey,
    required this.child,
    required this.onAction,
    required this.icon,
    required this.backgroundColor,
    this.label,
    this.enabled = true,
    this.dismissDirection = DismissDirection.endToStart,
    this.dismissThreshold = 0.28,
    this.borderRadius = 12,
    this.behavior = SwipeActionBehavior.bounceBack,
    this.showSwipeHint = false,
    this.swipeHintKey,
    this.demoExtent,
    this.demoRelease,
    this.onSwipeLeft,
    this.actionDirectionOnly = false,
  });

  final Key dismissKey;
  final Widget child;
  final Future<void> Function() onAction;
  final Future<void> Function()? onSwipeLeft;

  final IconData icon;
  final Color backgroundColor;
  final String? label;

  final bool enabled;
  final DismissDirection dismissDirection;
  final double dismissThreshold;
  final double borderRadius;
  final SwipeActionBehavior behavior;

  /// If true, shows a one-time swipe hint animation on first render.
  /// Use [swipeHintKey] to track if the hint was already shown.
  final bool showSwipeHint;

  /// Unique key for storing hint shown state in SharedPreferences.
  /// Required when [showSwipeHint] is true.
  final String? swipeHintKey;

  /// A drag with no finger, for the Learn page's live demos (their stage
  /// takes no pointer): the card follows this horizontal offset as it
  /// follows a finger, clamped to [dismissDirection]. Null in the app.
  final ValueListenable<double>? demoExtent;

  /// Lets go of the [demoExtent] drag when it turns true: past
  /// [dismissThreshold] the real action runs (the dismiss or the success
  /// flash, then [onAction]), short of it the card springs back. Turning
  /// false brings a dismissed card back at rest, so a demo can loop.
  final ValueListenable<bool>? demoRelease;

  /// Take only drags toward [dismissDirection], leaving the other way to
  /// what is around the card: a card on a swipeable page lets the page turn
  /// back. Off, the card takes every horizontal drag, as it always has.
  /// Ignored with [onSwipeLeft], which acts both ways.
  final bool actionDirectionOnly;

  @override
  State<SwipeActionCard> createState() => _SwipeActionCardState();
}

class _SwipeActionCardState extends State<SwipeActionCard>
    with SingleTickerProviderStateMixin {
  double _dragExtent = 0;
  bool _isDismissing = false;
  bool _isVisible = true;
  bool _showSuccessFlash = false;
  bool _isShowingHint = false;

  bool get _shouldShowActionBackground =>
      _dragExtent.abs() > 0.5 ||
      _isShowingHint ||
      _showSuccessFlash ||
      _isDismissing;

  @override
  void initState() {
    super.initState();
    widget.demoExtent?.addListener(_demoDrag);
    widget.demoRelease?.addListener(_demoReleased);
    if (widget.showSwipeHint && widget.swipeHintKey != null) {
      _maybeShowSwipeHint();
    }
  }

  @override
  void didUpdateWidget(SwipeActionCard oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.demoExtent != widget.demoExtent) {
      oldWidget.demoExtent?.removeListener(_demoDrag);
      widget.demoExtent?.addListener(_demoDrag);
    }
    if (oldWidget.demoRelease != widget.demoRelease) {
      oldWidget.demoRelease?.removeListener(_demoReleased);
      widget.demoRelease?.addListener(_demoReleased);
    }
  }

  @override
  void dispose() {
    widget.demoExtent?.removeListener(_demoDrag);
    widget.demoRelease?.removeListener(_demoReleased);
    super.dispose();
  }

  bool _demoLetGo = false;

  void _demoDrag() {
    final extent = widget.demoExtent?.value ?? 0;
    // A drag only moves the card while the finger is down.
    if (_demoLetGo || !mounted) return;
    _handleDragUpdate(
      DragUpdateDetails(
        globalPosition: Offset.zero,
        delta: Offset(extent - _dragExtent, 0),
      ),
    );
  }

  void _demoReleased() {
    if (!mounted) return;
    final release = widget.demoRelease?.value ?? false;
    if (release == _demoLetGo) return;
    _demoLetGo = release;
    if (release) {
      _handleDragEnd(DragEndDetails());
      return;
    }
    // The next loop: the card back at rest, whatever the last one did.
    setState(() {
      _dragExtent = 0;
      _isDismissing = false;
      _isVisible = true;
      _showSuccessFlash = false;
    });
  }

  Future<void> _maybeShowSwipeHint() async {
    final db = AppDatabase.instance;
    final key = 'swipe_hint_shown_${widget.swipeHintKey}';
    final alreadyShown = await db.getBool(key) ?? false;

    if (alreadyShown || !mounted) return;

    // Mark as shown immediately to prevent showing on other cards
    await db.setBool(key, true);

    // Small delay before starting the hint animation
    await Future.delayed(const Duration(milliseconds: 600));
    if (!mounted) return;

    // Animate the hint
    setState(() => _isShowingHint = true);

    final screenWidth = MediaQuery.of(context).size.width;
    final hintDistance = screenWidth * 0.25; // Slide 25% to reveal action

    // Slide out
    setState(() {
      _dragExtent = widget.dismissDirection == DismissDirection.endToStart
          ? -hintDistance
          : hintDistance;
    });

    await Future.delayed(const Duration(milliseconds: 600));
    if (!mounted) return;

    // Slide back
    setState(() {
      _dragExtent = 0;
      _isShowingHint = false;
    });
  }

  void _handleDragUpdate(DragUpdateDetails details) {
    if (_isDismissing || !widget.enabled || _isShowingHint) return;

    setState(() {
      if (widget.onSwipeLeft != null) {
        _dragExtent += details.delta.dx;
      } else if (widget.dismissDirection == DismissDirection.endToStart) {
        _dragExtent = (_dragExtent + details.delta.dx).clamp(
          -double.infinity,
          0,
        );
      } else {
        _dragExtent = (_dragExtent + details.delta.dx).clamp(
          0,
          double.infinity,
        );
      }
    });
  }

  void _handleDragEnd(DragEndDetails details) {
    if (_isDismissing || !widget.enabled || _isShowingHint) return;

    final screenWidth = MediaQuery.of(context).size.width;
    final threshold = screenWidth * widget.dismissThreshold;

    if (_dragExtent.abs() > threshold) {
      final delete = widget.onSwipeLeft;
      if (_dragExtent < 0 && delete != null) {
        setState(() => _dragExtent = 0);
        delete();
      } else {
        _triggerAction();
      }
    } else {
      // Spring back
      setState(() => _dragExtent = 0);
    }
  }

  Future<void> _triggerAction() async {
    if (widget.behavior == SwipeActionBehavior.dismiss) {
      await _dismissCard();
    } else {
      await _bounceBackWithSuccess();
    }
  }

  Future<void> _dismissCard() async {
    setState(() => _isDismissing = true);

    // Wait for slide-out animation
    await Future.delayed(const Duration(milliseconds: 250));

    // A demo that loops may have brought the card back meanwhile.
    if (!mounted || !_isDismissing) return;
    setState(() => _isVisible = false);

    // Call the action after the exit animation completes
    await widget.onAction();
  }

  Future<void> _bounceBackWithSuccess() async {
    // First bounce back
    setState(() {
      _dragExtent = 0;
      _showSuccessFlash = true;
    });

    // Call the action
    await widget.onAction();

    // Hide success flash after a delay
    await Future.delayed(const Duration(milliseconds: 400));
    if (mounted) {
      setState(() => _showSuccessFlash = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    // Paper: the ink or white, whichever reads on this action's fill (ink
    // is 3:1 on the danger red, white is 3.6:1 on the add green). Dark keeps
    // the page ink, which is white.
    final deleting = widget.onSwipeLeft != null && _dragExtent < 0;
    final fill = deleting ? context.colors.danger : widget.backgroundColor;
    final label = deleting ? 'Delete' : widget.label;
    final icon = deleting ? Icons.delete_outline_rounded : widget.icon;
    final actionInk = labelOnFill(
      context,
      fill,
      dark: context.colors.textPrimary,
    );
    if (!_isVisible) {
      // Return an animating-out placeholder that collapses
      return SizedBox(height: 0, child: widget.child)
          .animate()
          .fadeOut(duration: 200.ms)
          .slideX(begin: 0, end: -0.3, duration: 200.ms, curve: Curves.easeIn);
    }

    final isRtl =
        deleting || widget.dismissDirection == DismissDirection.endToStart;

    final towardEnd = widget.dismissDirection == DismissDirection.startToEnd;
    return RawGestureDetector(
      gestures: <Type, GestureRecognizerFactory>{
        _OneWayHorizontalDragRecognizer:
            GestureRecognizerFactoryWithHandlers<
              _OneWayHorizontalDragRecognizer
            >(() => _OneWayHorizontalDragRecognizer(debugOwner: this), (
              recognizer,
            ) {
              recognizer
                ..sign =
                    widget.actionDirectionOnly && widget.onSwipeLeft == null
                    ? (towardEnd ? 1 : -1)
                    : 0
                ..onUpdate = _handleDragUpdate
                ..onEnd = _handleDragEnd
                ..onCancel = () => setState(() => _dragExtent = 0);
            }),
      },
      child: Stack(
        children: [
          // Background action indicator
          if (_shouldShowActionBackground)
            Positioned.fill(
              child: ClipRRect(
                borderRadius: BorderRadius.circular(widget.borderRadius.br),
                child: Container(
                  color: fill,
                  padding: EdgeInsets.symmetric(horizontal: 20.w),
                  child: Align(
                    alignment: isRtl
                        ? Alignment.centerRight
                        : Alignment.centerLeft,
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        if (isRtl && label != null) ...[
                          Text(
                            label,
                            style: AppTypography.textSmMedium.copyWith(
                              color: actionInk,
                            ),
                          ),
                          SizedBox(width: 10.w),
                        ],
                        Icon(icon, color: actionInk, size: 22.sp),
                        if (!isRtl && label != null) ...[
                          SizedBox(width: 10.w),
                          Text(
                            label,
                            style: AppTypography.textSmMedium.copyWith(
                              color: actionInk,
                            ),
                          ),
                        ],
                      ],
                    ),
                  ),
                ),
              ),
            ),

          // Success flash overlay
          if (_showSuccessFlash)
            Positioned.fill(
              child:
                  ClipRRect(
                        borderRadius: BorderRadius.circular(
                          widget.borderRadius.br,
                        ),
                        child: Container(color: widget.backgroundColor),
                      )
                      .animate()
                      .fadeIn(duration: 100.ms)
                      .then()
                      .fadeOut(duration: 300.ms, delay: 100.ms),
            ),

          // Foreground card with spring animation
          SingleMotionBuilder(
            motion: _isDismissing
                ? CupertinoMotion.snappy()
                : CupertinoMotion.bouncy(),
            value: _isDismissing
                ? (isRtl
                      ? -MediaQuery.of(context).size.width
                      : MediaQuery.of(context).size.width)
                : _dragExtent,
            builder: (context, offsetX, child) {
              return Transform.translate(
                offset: Offset(offsetX, 0),
                child: child,
              );
            },
            child: _isDismissing
                ? widget.child.animate().fadeOut(
                    duration: 250.ms,
                    curve: Curves.easeOut,
                  )
                : widget.child,
          ),
        ],
      ),
    );
  }
}

/// A horizontal drag that, with a [sign], is claimed only once it has
/// moved past the slop that way (-1 left, 1 right); the other way it never
/// wins, so an enclosing page view takes it. A [sign] of 0 claims both ways,
/// exactly as [HorizontalDragGestureRecognizer].
class _OneWayHorizontalDragRecognizer extends HorizontalDragGestureRecognizer {
  _OneWayHorizontalDragRecognizer({super.debugOwner});

  int sign = 0;

  @override
  bool hasSufficientGlobalDistanceToAccept(
    PointerDeviceKind pointerDeviceKind,
    double? deviceTouchSlop,
  ) {
    if (sign == 0) {
      return super.hasSufficientGlobalDistanceToAccept(
        pointerDeviceKind,
        deviceTouchSlop,
      );
    }
    return globalDistanceMoved * sign >
        computeHitSlop(pointerDeviceKind, gestureSettings);
  }
}
