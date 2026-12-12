import 'package:chessever2/screens/chessboard/widgets/notation_move_chip.dart'
    show kUnseenMoveBlinks;
import 'package:chessever2/theme/app_colors.dart';
import 'package:chessever2/utils/haptic_feedback_service.dart';
import 'package:chessever2/utils/responsive_helper.dart';
import 'package:chessever2/utils/text_scale.dart';
import 'package:chessever2/widgets/svg_widget.dart';
import 'package:flutter/material.dart';

class ChessSvgBottomNavbar extends StatelessWidget {
  final String svgPath;
  final double width;
  final VoidCallback? onPressed;
  final VoidCallback? onLongPress;
  final bool isActive;
  final String? depthText;

  const ChessSvgBottomNavbar({
    super.key,
    required this.svgPath,
    required this.width,
    required this.onPressed,
    this.onLongPress,
    this.isActive = false,
    this.depthText,
  });

  @override
  Widget build(BuildContext context) {
    // Determine icon color - white when active/enabled, transparent white when inactive
    final Color iconColor;
    if (onPressed == null) {
      iconColor = context.colors.textPrimaryMuted;
    } else if (isActive) {
      iconColor = context
          .colors
          .textPrimary; // Use white when active, like arrow buttons
    } else {
      iconColor = context
          .colors
          .textPrimaryMuted; // Use transparent white when inactive
    }

    final isTablet = ResponsiveHelper.isTablet;

    final depthStyle = TextStyle(
      color: iconColor,
      fontSize: isTablet ? 11.0 : 10.f,
      fontWeight: FontWeight.w600,
      height: 1.0,
      leadingDistribution: TextLeadingDistribution.even,
      // A black drop under ink letters smudges on paper; dark keeps it.
      shadows: context.isLightTheme
          ? null
          : [
              Shadow(
                color: Colors.black.withValues(alpha: 0.35),
                offset: Offset(0, 1.sp),
                blurRadius: 2.sp,
              ),
            ],
    );

    final bool showDepth = depthText != null && depthText!.isNotEmpty;
    final isTabletLandscape = isTablet && ResponsiveHelper.isLandscape;

    // Tablet: the icon stays centred like every other button in the bar, and
    // the depth hangs just under it, painted past the row into the bar's
    // padding. Centring icon and depth as one column lifted this icon above
    // its neighbours (iPhone Duo, 40.3.2).
    // Phone: the original positioned layout below.
    if (isTablet && showDepth) {
      final iconHeight = 24.h;
      return GestureDetector(
        onTap: onPressed != null
            ? () {
                HapticFeedbackService.buttonPress();
                onPressed!();
              }
            : null,
        onLongPress: onLongPress,
        // Absorb horizontal drags on tablet landscape to prevent PageView interference
        onHorizontalDragStart: isTabletLandscape ? (_) {} : null,
        onHorizontalDragUpdate: isTabletLandscape ? (_) {} : null,
        onHorizontalDragEnd: isTabletLandscape ? (_) {} : null,
        behavior: HitTestBehavior.opaque,
        child: SizedBox(
          width: width,
          height: double.infinity,
          child: Stack(
            clipBehavior: Clip.none,
            alignment: Alignment.center,
            children: [
              Center(
                child: SvgWidget(
                  svgPath,
                  height: iconHeight,
                  width: 24.w,
                  colorFilter: ColorFilter.mode(iconColor, BlendMode.srcIn),
                ),
              ),
              // Its top sits at the icon box's bottom edge (the glyph has
              // room under it), whatever the row's height.
              Center(
                child: Transform.translate(
                  offset: Offset(0, iconHeight / 2),
                  child: FractionalTranslation(
                    translation: const Offset(0, 0.5),
                    child: CappedTextScale(
                      child: Text(depthText!, style: depthStyle),
                    ),
                  ),
                ),
              ),
            ],
          ),
        ),
      );
    }

    return GestureDetector(
      onTap: onPressed != null
          ? () {
              HapticFeedbackService.buttonPress();
              onPressed!();
            }
          : null,
      onLongPress: onLongPress,
      // Absorb horizontal drags on tablet landscape to prevent PageView interference
      onHorizontalDragStart: isTabletLandscape ? (_) {} : null,
      onHorizontalDragUpdate: isTabletLandscape ? (_) {} : null,
      onHorizontalDragEnd: isTabletLandscape ? (_) {} : null,
      behavior: HitTestBehavior.opaque,
      child: SizedBox(
        width: width,
        height: double.infinity,
        child: Stack(
          clipBehavior: Clip.none,
          alignment: Alignment.center,
          children: [
            // Center the icon vertically and horizontally
            Center(
              child: SvgWidget(
                svgPath,
                height: 24.h,
                width: 24.w,
                colorFilter: ColorFilter.mode(iconColor, BlendMode.srcIn),
              ),
            ),
            // Position depth text BELOW the button area with proper gap
            if (showDepth)
              Positioned(
                bottom: 4.h, // keep within bar bounds
                left: 0,
                right: 0,
                child: Center(
                  // Pinned under the icon in a fixed bar: grows only a little.
                  child: CappedTextScale(
                    child: Text(depthText!, style: depthStyle),
                  ),
                ),
              ),
          ],
        ),
      ),
    );
  }
}

class ChessSvgBottomNavbarWithLongPress extends StatelessWidget {
  final String svgPath;
  final double width;
  final VoidCallback? onPressed;
  final VoidCallback? onLongPressStart;
  final VoidCallback? onLongPressEnd;
  final bool showBadge;

  const ChessSvgBottomNavbarWithLongPress({
    super.key,
    required this.svgPath,
    required this.width,
    required this.onPressed,
    this.onLongPressStart,
    this.onLongPressEnd,
    this.showBadge = false,
  });

  @override
  Widget build(BuildContext context) {
    // On tablet landscape, absorb horizontal drags to prevent them from
    // triggering the PageView half-swipe bug when tapping buttons.
    final isTabletLandscape =
        ResponsiveHelper.isTablet && ResponsiveHelper.isLandscape;

    return GestureDetector(
      onTap: onPressed != null
          ? () {
              HapticFeedbackService.buttonPress();
              onPressed!();
            }
          : null,
      onLongPressStart: onLongPressStart != null
          ? (_) => onLongPressStart!()
          : null,
      onLongPressEnd: onLongPressEnd != null ? (_) => onLongPressEnd!() : null,
      onLongPressCancel: onLongPressEnd,
      // Absorb horizontal drags on tablet landscape to prevent PageView interference
      onHorizontalDragStart: isTabletLandscape ? (_) {} : null,
      onHorizontalDragUpdate: isTabletLandscape ? (_) {} : null,
      onHorizontalDragEnd: isTabletLandscape ? (_) {} : null,
      behavior: HitTestBehavior.opaque,
      child: SizedBox(
        width: width,
        height: double.infinity,
        child: Stack(
          clipBehavior: Clip.none,
          alignment: Alignment.center,
          children: [
            // Icon + badge grouped together so badge hugs the icon, not the full button
            Center(
              child: SizedBox(
                width: 32.w,
                height: 32.h,
                child: Stack(
                  clipBehavior: Clip.none,
                  children: [
                    Center(
                      child: SvgWidget(
                        svgPath,
                        height: 24.h,
                        width: 24.w,
                        colorFilter: ColorFilter.mode(
                          onPressed != null || onLongPressStart != null
                              ? context.colors.textPrimary
                              : context.colors.textPrimaryMuted,
                          BlendMode.srcIn,
                        ),
                      ),
                    ),
                    if (showBadge && onPressed != null)
                      Positioned(
                        top: -2.h,
                        right: -2.w,
                        child: _UnseenMovesBadge(),
                      ),
                  ],
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// Blinking red dot badge for navigation buttons
class _UnseenMovesBadge extends StatefulWidget {
  const _UnseenMovesBadge();

  @override
  State<_UnseenMovesBadge> createState() => _UnseenMovesBadgeState();
}

class _UnseenMovesBadgeState extends State<_UnseenMovesBadge>
    with SingleTickerProviderStateMixin {
  late AnimationController _controller;
  late Animation<double> _animation;

  @override
  void initState() {
    super.initState();
    _controller = AnimationController(
      duration: const Duration(milliseconds: 800),
      vsync: this,
    );
    _animation = Tween<double>(
      begin: 0.3,
      end: 1.0,
    ).animate(CurvedAnimation(parent: _controller, curve: Curves.easeInOut));
  }

  bool _blinkStarted = false;
  bool _disposed = false;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    // Reduced motion keeps the badge steady.
    if (MediaQuery.disableAnimationsOf(context)) {
      _controller.value = 1;
    } else if (!_blinkStarted) {
      // A few blinks catch the eye, then it holds steady. Blinking for as
      // long as moves were unseen (most of a live game) drew a frame every
      // vsync, and with a video on screen each of those recomposites it.
      _blinkStarted = true;
      _controller
          .repeat(reverse: true, count: kUnseenMoveBlinks)
          .whenCompleteOrCancel(() {
            if (!_disposed) _controller.animateTo(1);
          });
    }
  }

  @override
  void dispose() {
    _disposed = true;
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    // The blink is a layer opacity: no frame of it rebuilds or repaints the
    // bar around it.
    return RepaintBoundary(
      child: FadeTransition(
        opacity: _animation,
        child: Container(
          width: 8.w,
          height: 8.h,
          // Paper: the deeper danger red, and no bloom around it.
          decoration: BoxDecoration(
            color: context.isLightTheme ? context.colors.danger : Colors.red,
            shape: BoxShape.circle,
            boxShadow: context.isLightTheme
                ? null
                : [
                    BoxShadow(
                      color: Colors.red.withValues(alpha: 0.5),
                      blurRadius: 3,
                      spreadRadius: 1,
                    ),
                  ],
          ),
        ),
      ),
    );
  }
}

class ChessIconBottomNavbar extends StatelessWidget {
  final IconData iconData;
  final VoidCallback? onPressed;

  const ChessIconBottomNavbar({
    super.key,
    required this.iconData,
    required this.onPressed,
  });

  @override
  Widget build(BuildContext context) {
    return InkWell(
      onTap: onPressed != null
          ? () {
              HapticFeedbackService.buttonPress();
              onPressed!();
            }
          : null,
      child: Container(
        padding: EdgeInsets.all(8.sp),
        child: Icon(iconData, size: 24.ic),
      ),
    );
  }
}
