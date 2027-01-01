import 'package:chessever2/theme/app_colors.dart';
import 'package:chessever2/theme/app_theme.dart';
import 'package:chessever2/utils/responsive_helper.dart';
import 'package:chessever2/widgets/popup_glass.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:motor/motor.dart';

/// Shows a centred popup over a tinted scrim, on a Motor spring.
///
/// The page under it is only dimmed: the scrim fades in, and the popup
/// scales up on its spring. Nothing blurs the whole screen (re-blurring a
/// live page on every frame of the open is what made popups stutter); the
/// frost is the popup panel's own ([PopupGlass]), over the panel's area
/// only. The popup is on screen at full strength from its first frame.
Future<T?> showAlertModal<T>({
  required BuildContext context,
  required Widget child,
  double horizontalPadding = 24,
  double verticalPadding = 0,
  Color? backgroundColor,
  bool barrierDismissible = true,
  Duration dismissibleAfter = Duration.zero,
  Color? barrierColor,
}) {
  final resolvedBarrier = barrierColor ?? context.colors.scrim;
  return showGeneralDialog<T>(
    context: context,
    barrierDismissible: barrierDismissible,
    barrierLabel: 'Dismiss',
    barrierColor: Colors.transparent,
    transitionDuration: Duration.zero, // Motor handles animation
    pageBuilder: (context, animation, secondaryAnimation) {
      return _SmoothAlertWrapper<T>(
        horizontalPadding: horizontalPadding,
        verticalPadding: verticalPadding,
        backgroundColor: backgroundColor,
        barrierDismissible: barrierDismissible,
        dismissibleAfter: dismissibleAfter,
        barrierColor: resolvedBarrier,
        child: child,
      );
    },
  );
}

class _SmoothAlertWrapper<T> extends StatefulWidget {
  const _SmoothAlertWrapper({
    required this.child,
    required this.horizontalPadding,
    required this.verticalPadding,
    this.backgroundColor,
    required this.barrierDismissible,
    required this.dismissibleAfter,
    required this.barrierColor,
  });

  final Widget child;
  final double horizontalPadding;
  final double verticalPadding;
  final Color? backgroundColor;
  final bool barrierDismissible;

  /// A tap around the popup closes it only once it has stood this long.
  final Duration dismissibleAfter;
  final Color barrierColor;

  @override
  State<_SmoothAlertWrapper<T>> createState() => _SmoothAlertWrapperState<T>();
}

class _SmoothAlertWrapperState<T> extends State<_SmoothAlertWrapper<T>> {
  double _animationProgress = 0.0;
  final Stopwatch _open = Stopwatch()..start();

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) {
        setState(() {
          _animationProgress = 1.0;
        });
      }
    });
  }

  @override
  Widget build(BuildContext context) {
    // Built once; the spring only moves the scale and the scrim around it.
    final popup = GestureDetector(
      onTap: () {}, // Absorb tap
      child: widget.child,
    );
    return SingleMotionBuilder(
      motion: const CupertinoMotion.bouncy(),
      value: _animationProgress,
      child: popup,
      builder: (context, value, popup) {
        return SmoothAlertFrame(
          progress: MediaQuery.disableAnimationsOf(context) ? 1.0 : value,
          barrierColor: widget.barrierColor,
          horizontalPadding: widget.horizontalPadding,
          verticalPadding: widget.verticalPadding,
          onBarrierTap: widget.barrierDismissible
              ? () {
                  if (_open.elapsed >= widget.dismissibleAfter) {
                    Navigator.pop(context);
                  }
                }
              : null,
          child: popup!,
        );
      },
    );
  }
}

/// One frame of [showAlertModal]'s popup at [progress] of its spring (0
/// closed, 1 open; a little over 1 in the overshoot): the scrim at
/// `progress` of its strength, and [child] centred, at most 560 wide,
/// scaled from 0.85 up to 1.
///
/// [showAlertModal] drives it from its Motor spring; the Learn page's live
/// demos drive it from their own loop, so the dialog they show opens exactly
/// as the app's does without a route.
class SmoothAlertFrame extends StatelessWidget {
  const SmoothAlertFrame({
    super.key,
    required this.progress,
    required this.child,
    this.barrierColor,
    this.horizontalPadding = 24,
    this.verticalPadding = 0,
    this.onBarrierTap,
  });

  /// The spring's value: 0 closed, 1 open.
  final double progress;

  /// The popup. Never faded, only scaled.
  final Widget child;

  /// The scrim tint, at [PopupGlassStyle.scrim] strength when open. Null is
  /// the theme's scrim.
  final Color? barrierColor;

  /// Room left and right of the popup, in `.w` units.
  final double horizontalPadding;

  /// Room above and below the popup, in `.h` units.
  final double verticalPadding;

  /// A tap on the scrim. Null leaves the scrim inert.
  final VoidCallback? onBarrierTap;

  @override
  Widget build(BuildContext context) {
    final scrimStrength = PopupGlassStyle.of(context).scrim;
    final color = barrierColor ?? context.colors.scrim;
    final scale = 0.85 + (0.15 * progress);
    final opacity = progress.clamp(0.0, 1.0);

    return Material(
      color: Colors.transparent,
      child: GestureDetector(
        onTap: onBarrierTap,
        child: Stack(
          children: [
            // The scrim: a plain tint that fades in. No backdrop blur.
            Positioned.fill(
              child: ColoredBox(
                color: color.withValues(alpha: opacity * scrimStrength),
              ),
            ),
            // Dialog content. Centered in the space above the keyboard so
            // a dialog with a text field never slides its actions under it.
            // Never faded: live controls stay visible even if motion is
            // paused, and glass under an opacity would lose its frost.
            Padding(
              padding: EdgeInsets.only(
                bottom: MediaQuery.viewInsetsOf(context).bottom,
              ),
              child: Center(
                child: Padding(
                  padding: EdgeInsets.symmetric(
                    horizontal: horizontalPadding.w,
                    vertical: verticalPadding.h,
                  ),
                  child: Transform.scale(
                    scale: scale,
                    child: ConstrainedBox(
                      constraints: const BoxConstraints(maxWidth: 560),
                      child: child,
                    ),
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// Shows a confirmation dialog with smooth animations.
/// Returns true if confirmed, false if cancelled, null if dismissed.
Future<bool?> showSmoothConfirmDialog({
  required BuildContext context,
  required String title,
  String? message,
  String confirmText = 'Confirm',
  String cancelText = 'Cancel',
  Color? confirmColor,
  bool isDangerous = false,
}) {
  return showAlertModal<bool>(
    context: context,
    // The popup's own context: the card that asked can leave its list while
    // the question is up, and buttons that closed through it did nothing.
    child: Builder(
      builder: (popup) => SmoothConfirmCard(
        title: title,
        message: message,
        confirmText: confirmText,
        cancelText: cancelText,
        confirmColor: confirmColor,
        isDangerous: isDangerous,
        onConfirm: () => Navigator.pop(popup, true),
        onCancel: () => Navigator.pop(popup, false),
      ),
    ),
  );
}

/// The card [showSmoothConfirmDialog] shows: the title, the optional
/// message or [content], and Cancel beside the confirm button, on
/// [PopupGlass]. Without a [cancelText] the confirm button stands alone.
///
/// [pressed] holds a button down with no finger, for the Learn page's live
/// demos: [SmoothConfirmCard.confirmButton] or [SmoothConfirmCard.cancelButton]
/// presses that button on the same spring a touch does, null lets it go.
/// [confirmKey] and [cancelKey] sit on the buttons so a demo can find them.
class SmoothConfirmCard extends StatelessWidget {
  const SmoothConfirmCard({
    super.key,
    required this.title,
    this.message,
    this.content,
    this.confirmText = 'Confirm',
    this.cancelText = 'Cancel',
    this.confirmColor,
    this.isDangerous = false,
    required this.onConfirm,
    required this.onCancel,
    this.pressed,
    this.confirmKey,
    this.cancelKey,
  });

  /// The [pressed] value that holds the confirm button down.
  static const confirmButton = 'confirm';

  /// The [pressed] value that holds the cancel button down.
  static const cancelButton = 'cancel';

  final String title;
  final String? message;
  final Widget? content;
  final String confirmText;
  final String? cancelText;
  final Color? confirmColor;
  final bool isDangerous;
  final VoidCallback onConfirm;
  final VoidCallback onCancel;
  final ValueListenable<String?>? pressed;
  final Key? confirmKey;
  final Key? cancelKey;

  @override
  Widget build(BuildContext context) {
    final message = this.message;
    final cancelText = this.cancelText;
    return PopupGlass(
      width: double.infinity,
      padding: EdgeInsets.all(24.sp),
      borderRadius: BorderRadius.circular(16.br),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Text(
            title,
            style: TextStyle(
              color: context.colors.textPrimary,
              fontSize: 18.sp,
              fontWeight: FontWeight.w600,
            ),
            textAlign: TextAlign.center,
          ),
          if (message != null) SizedBox(height: 12.h),
          if (message != null)
            Text(
              message,
              style: TextStyle(
                color: context.colors.textPrimary.withValues(alpha: 0.7),
                fontSize: 14.sp,
              ),
              textAlign: TextAlign.center,
            ),
          if (content case final content?) ...[
            SizedBox(height: 12.h),
            content,
            SizedBox(height: 20.h),
          ] else
            SizedBox(height: 24.h),
          Row(
            children: [
              if (cancelText != null) ...[
                Expanded(
                  child: _DialogButton(
                    key: cancelKey,
                    text: cancelText,
                    onTap: onCancel,
                    isOutlined: true,
                    pressed: pressed,
                    pressedId: cancelButton,
                  ),
                ),
                SizedBox(width: 12.w),
              ],
              Expanded(
                child: _DialogButton(
                  key: confirmKey,
                  text: confirmText,
                  onTap: onConfirm,
                  color:
                      confirmColor ?? (isDangerous ? kRedColor : kPrimaryColor),
                  pressed: pressed,
                  pressedId: confirmButton,
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

class _DialogButton extends StatefulWidget {
  const _DialogButton({
    super.key,
    required this.text,
    required this.onTap,
    this.color,
    this.isOutlined = false,
    this.pressed,
    this.pressedId,
  });

  final String text;
  final VoidCallback onTap;
  final Color? color;
  final bool isOutlined;

  /// A press with no finger: the button is down while this reads
  /// [pressedId].
  final ValueListenable<String?>? pressed;
  final String? pressedId;

  @override
  State<_DialogButton> createState() => _DialogButtonState();
}

class _DialogButtonState extends State<_DialogButton> {
  double _scale = 1.0;

  @override
  void initState() {
    super.initState();
    widget.pressed?.addListener(_drive);
    if (widget.pressed != null) _scale = _drivenScale;
  }

  @override
  void didUpdateWidget(_DialogButton oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.pressed != widget.pressed) {
      oldWidget.pressed?.removeListener(_drive);
      widget.pressed?.addListener(_drive);
      if (widget.pressed != null) _scale = _drivenScale;
    }
  }

  @override
  void dispose() {
    widget.pressed?.removeListener(_drive);
    super.dispose();
  }

  double get _drivenScale =>
      widget.pressed?.value == widget.pressedId ? 0.95 : 1.0;

  void _drive() {
    final next = _drivenScale;
    if (next != _scale && mounted) setState(() => _scale = next);
  }

  /// The label ink. Dark keeps its white label. On paper a filled button
  /// takes whichever of ink or white reads better on its fill: ink on the
  /// brand cyan, white on the danger red (ink there reads ~3.2:1).
  Color _labelColor(BuildContext context) {
    final colors = context.colors;
    if (widget.isOutlined || !context.isLightTheme) return colors.textPrimary;
    final fill = widget.color ?? kPrimaryColor;
    const white = Color(0xFFFFFFFF);
    return wcagContrast(white, fill) > wcagContrast(colors.textPrimary, fill)
        ? white
        : colors.textPrimary;
  }

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      onTapDown: (_) => setState(() => _scale = 0.95),
      onTapUp: (_) => setState(() => _scale = 1.0),
      onTapCancel: () => setState(() => _scale = 1.0),
      onTap: widget.onTap,
      child: SingleMotionBuilder(
        motion: const CupertinoMotion.snappy(),
        value: _scale,
        builder: (context, scale, child) {
          return Transform.scale(scale: scale, child: child);
        },
        child: Container(
          padding: EdgeInsets.symmetric(vertical: 14.h),
          decoration: BoxDecoration(
            color: widget.isOutlined
                ? Colors.transparent
                : (widget.color ?? kPrimaryColor),
            borderRadius: BorderRadius.circular(12.br),
            border: widget.isOutlined
                ? Border.all(
                    color: context.colors.textPrimary.withValues(alpha: 0.3),
                    width: 1,
                  )
                : null,
          ),
          child: Center(
            child: Text(
              widget.text,
              style: TextStyle(
                color: _labelColor(context),
                fontSize: 15.sp,
                fontWeight: FontWeight.w600,
              ),
            ),
          ),
        ),
      ),
    );
  }
}
