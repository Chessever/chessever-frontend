import 'dart:async';
import 'dart:math' as math;

import 'package:chessever2/theme/app_colors.dart';
import 'package:chessever2/theme/app_theme.dart';
import 'package:chessever2/utils/app_typography.dart';
import 'package:chessever2/utils/own_route.dart';
import 'package:chessever2/utils/responsive_helper.dart';
import 'package:flutter/material.dart';

/// The app's own messenger, under every page.
final appMessengerKey = GlobalKey<ScaffoldMessengerState>();

/// Semantic weight of a snack. Only the ink changes — the capsule itself is
/// always the same object for the theme (ink-black in dark, paper in light),
/// so two stacked toasts never fight each other for attention the way a red
/// bar next to a grey bar used to.
enum AppSnackTone { neutral, danger, success }

/// The one and only way to raise a transient message in this app.
///
/// Deliberate properties, in order of how often they were gotten wrong before
/// this existed:
///
/// * **It always auto-dismisses.** Flutter >=3.38 flips `SnackBar.persist` to
///   true whenever an action is present, which pinned "Removed from …" banners
///   over unrelated screens forever. Every snack built here passes
///   `persist: false`.
/// * **One at a time.** Showing a snack retires the current one instead of
///   queueing behind it, so a stale message can never outlive its screen.
/// * **One capsule per theme, never per message.** Dark: the app's ink, a
///   layer floating over the product. Light: a paper capsule with an ink edge
///   and a short ink shadow — a black slab on mint paper was far too loud.
/// * **Never behind a sheet.** Asked for from inside an open sheet or dialog,
///   it is drawn over it. A [SnackBar] belongs to the page underneath, so
///   "No internet connection" was said where nobody could read it. There is no
///   [SnackBar] to control then, and the answer is null.
ScaffoldFeatureController<SnackBar, SnackBarClosedReason>? showAppSnack(
  BuildContext context,
  String message, {
  AppSnackTone tone = AppSnackTone.neutral,
  String? actionLabel,
  FutureOr<void> Function()? onAction,
  Duration? duration,
}) {
  final messenger = ScaffoldMessenger.maybeOf(context);
  if (messenger == null) return null;
  if (_isInOpenPopup(context)) {
    messenger.hideCurrentSnackBar();
    _SnackOverPopup.show(
      context,
      message,
      tone: tone,
      actionLabel: actionLabel,
      onAction: onAction,
      life:
          duration ??
          _defaultDuration(tone: tone, hasAction: actionLabel != null),
    );
    return null;
  }
  return showAppSnackOn(
    messenger,
    message,
    tone: tone,
    actionLabel: actionLabel,
    onAction: onAction,
    duration: duration,
  );
}

/// Whether [context] is in a sheet or dialog that is open and has no
/// [Scaffold] of its own to show a [SnackBar] on.
bool _isInOpenPopup(BuildContext context) {
  if (!isPageOnTop(context) || Scaffold.maybeOf(context) != null) return false;
  var route = ModalRoute.of(context);
  while (route != null) {
    if (!route.opaque) return true;
    // A paged sheet: its pages are routes of a navigator inside the sheet.
    final navigator = route.navigator;
    route = navigator == null ? null : ModalRoute.of(navigator.context);
  }
  return false;
}

/// [showAppSnack] for callers that captured the messenger before an `await`
/// (the safe pattern when the originating widget can unmount mid-flight).
///
/// Lands on the page, so behind a sheet that is still open: say what concerns
/// an open sheet with [showAppSnack] and its context.
///
/// A page with a messenger of its own (Events) can be gone by then, and its
/// messenger with it: the message is said on the page that is open now.
ScaffoldFeatureController<SnackBar, SnackBarClosedReason>? showAppSnackOn(
  ScaffoldMessengerState messenger,
  String message, {
  AppSnackTone tone = AppSnackTone.neutral,
  String? actionLabel,
  FutureOr<void> Function()? onAction,
  Duration? duration,
}) {
  if (!messenger.mounted) {
    final app = appMessengerKey.currentState;
    if (app == null) return null;
    messenger = app;
  }
  final life =
      duration ?? _defaultDuration(tone: tone, hasAction: actionLabel != null);
  // Replace rather than queue: a message that has to wait its turn is stale by
  // the time it lands.
  messenger.hideCurrentSnackBar();
  _SnackOverPopup.close();

  final width = _capsuleWidth(messenger.context);

  return messenger.showSnackBar(
    SnackBar(
      duration: life,
      // Non-negotiable — see the class doc.
      persist: false,
      behavior: SnackBarBehavior.floating,
      backgroundColor: Colors.transparent,
      elevation: 0,
      padding: EdgeInsets.zero,
      // The capsule casts its own shadow; hard-edge clipping would shear it
      // off at the snack bounds and leave a visible seam under the object.
      clipBehavior: Clip.none,
      margin: width == null
          ? EdgeInsets.fromLTRB(12.sp, 0, 12.sp, 12.sp)
          : null,
      width: width,
      dismissDirection: DismissDirection.down,
      content: AppSnackCapsule(
        message: message,
        tone: tone,
        actionLabel: actionLabel,
        onAction: onAction,
        life: life,
      ),
    ),
  );
}

Duration _defaultDuration({
  required AppSnackTone tone,
  required bool hasAction,
}) {
  if (hasAction) return const Duration(seconds: 5);
  return tone == AppSnackTone.danger
      ? const Duration(seconds: 4)
      : const Duration(seconds: 3);
}

/// Phones get edge margins; anything wider gets a centred capsule so the text
/// never stretches into an unreadable single line across a tablet.
double? _capsuleWidth(BuildContext context) {
  final screenWidth = MediaQuery.sizeOf(context).width;
  if (screenWidth < 560) return null;
  return math.min(520, screenWidth - 96);
}

/// The snack of an open sheet or dialog, drawn over it. It enters, waits and
/// leaves as the [SnackBar] does, and outlives the sheet if that closes first.
class _SnackOverPopup extends StatefulWidget {
  const _SnackOverPopup({required this.capsule, required this.onDone});

  final AppSnackCapsule capsule;
  final VoidCallback onDone;

  /// The one on screen: a new snack replaces it.
  static OverlayEntry? _shown;

  /// Forgets the entry first: it may be removed only once. One that was shown
  /// this very frame is not mounted yet and has to go all the same.
  static void close() {
    final entry = _shown;
    _shown = null;
    entry
      ?..remove()
      ..dispose();
  }

  static void show(
    BuildContext context,
    String message, {
    required AppSnackTone tone,
    required String? actionLabel,
    required FutureOr<void> Function()? onAction,
    required Duration life,
  }) {
    close();
    late final OverlayEntry entry;
    entry = OverlayEntry(
      builder: (_) => _SnackOverPopup(
        capsule: AppSnackCapsule(
          message: message,
          tone: tone,
          actionLabel: actionLabel,
          onAction: onAction,
          life: life,
        ),
        onDone: () {
          if (identical(_shown, entry)) close();
        },
      ),
    );
    Overlay.of(context, rootOverlay: true).insert(entry);
    _shown = entry;
  }

  @override
  State<_SnackOverPopup> createState() => _SnackOverPopupState();
}

class _SnackOverPopupState extends State<_SnackOverPopup>
    with SingleTickerProviderStateMixin {
  late final AnimationController _motion = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 250),
  );
  late final CurvedAnimation _enter = CurvedAnimation(
    parent: _motion,
    curve: Curves.easeOutCubic,
  );
  late final Animation<Offset> _slide = Tween<Offset>(
    begin: const Offset(0, 0.4),
    end: Offset.zero,
  ).animate(_enter);
  Timer? _leave;

  @override
  void initState() {
    super.initState();
    _motion.forward();
    _leave = Timer(
      widget.capsule.life + const Duration(milliseconds: 250),
      () => _motion.reverse().whenComplete(widget.onDone),
    );
  }

  @override
  void dispose() {
    _leave?.cancel();
    _enter.dispose();
    _motion.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final bottomInset = math.max(
      MediaQuery.viewInsetsOf(context).bottom,
      MediaQuery.viewPaddingOf(context).bottom,
    );
    final width = _capsuleWidth(context);
    return Positioned(
      left: 12.sp,
      right: 12.sp,
      bottom: bottomInset + 12.sp,
      child: Center(
        heightFactor: 1,
        child: SizedBox(
          width: width ?? double.infinity,
          child: FadeTransition(
            opacity: _enter,
            child: SlideTransition(
              position: _slide,
              child: Dismissible(
                key: ObjectKey(widget.capsule),
                direction: DismissDirection.down,
                resizeDuration: null,
                onDismissed: (_) => widget.onDone(),
                child: Semantics(
                  container: true,
                  liveRegion: true,
                  child: Material(
                    type: MaterialType.transparency,
                    child: widget.capsule,
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

// Ink. Pure neutral black — no blue-slate, no theme surface.
const Color _capsuleInk = Color(0xFF08080A);
const Color _dangerInk = Color(0xFFFF8F84);
const Color _successInk = Color(0xFF5CD08A);

/// The snack's capsule itself: the message, the optional action label and
/// the drain line along the bottom edge. [showAppSnackOn] puts it in a
/// floating [SnackBar]; it needs no messenger to draw, so the Learn page's
/// live demos show the same capsule on their stage. The action label closes
/// the current snack of the nearest [ScaffoldMessenger] when tapped.
///
/// [life] is how long the drain line takes to empty (plus the 250ms the
/// snack's entrance takes).
class AppSnackCapsule extends StatelessWidget {
  const AppSnackCapsule({
    super.key,
    required this.message,
    this.tone = AppSnackTone.neutral,
    this.actionLabel,
    this.onAction,
    this.life = const Duration(seconds: 3),
  });

  final String message;
  final AppSnackTone tone;
  final String? actionLabel;
  final FutureOr<void> Function()? onAction;
  final Duration life;

  Color _messageColor(BuildContext context) {
    if (context.isLightTheme) {
      final colors = context.colors;
      return switch (tone) {
        AppSnackTone.neutral => colors.textPrimary,
        AppSnackTone.danger => colors.danger,
        AppSnackTone.success => colors.successStrong,
      };
    }
    return switch (tone) {
      AppSnackTone.neutral => Colors.white.withValues(alpha: 0.94),
      AppSnackTone.danger => _dangerInk,
      AppSnackTone.success => _successInk,
    };
  }

  @override
  Widget build(BuildContext context) {
    final radius = BorderRadius.circular(16.br);
    // Entrance is ~250ms before the dismiss timer starts; matching it here
    // keeps the drain rule honest about how long is actually left.
    final drainLife = life + const Duration(milliseconds: 250);
    final reduceMotion = MediaQuery.disableAnimationsOf(context);
    final isLight = context.isLightTheme;
    final messageColor = _messageColor(context);

    return Container(
      decoration: BoxDecoration(
        // Dark: the app's ink. Light: the same paper the focus menu floats
        // on, so the toast belongs to the page instead of punching a hole
        // in it.
        color: isLight ? context.colors.popup : _capsuleInk,
        borderRadius: radius,
        // Self-coloured edge: felt as a lip catching light, not read as a
        // drawn outline. On paper the lip is ink, the only thing that
        // separates a pale capsule from a pale page.
        border: Border.all(
          color: isLight
              ? context.colors.textPrimary.withValues(alpha: 0.10)
              : Colors.white.withValues(alpha: 0.08),
        ),
        boxShadow: [
          // One tight, low-offset, self-tinted shadow. Enough to lift the
          // capsule off a near-black app background; never a bloom. Paper
          // needs far less: a black 0.55/18 blur is a grey smear there, so
          // light casts a short ink shadow.
          context.isLightTheme
              ? const BoxShadow(
                  color: Color(0x2E0E1A1C),
                  blurRadius: 8,
                  offset: Offset(0, 3),
                )
              : BoxShadow(
                  color: Colors.black.withValues(alpha: 0.55),
                  blurRadius: 18,
                  offset: const Offset(0, 6),
                ),
        ],
      ),
      child: ClipRRect(
        borderRadius: radius,
        child: Stack(
          children: [
            Padding(
              // With an action the row gives up its own right/vertical inset:
              // the label's tap target (which has to clear 44dp) supplies the
              // spacing instead, so the capsule keeps one optical rhythm
              // rather than double-padding the button.
              padding: actionLabel == null
                  ? EdgeInsets.fromLTRB(16.sp, 13.sp, 16.sp, 15.sp)
                  : EdgeInsets.fromLTRB(16.sp, 6.sp, 8.sp, 8.sp),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.center,
                children: [
                  Expanded(
                    child: Text(
                      message,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: AppTypography.textSmMedium.copyWith(
                        color: messageColor,
                      ),
                    ),
                  ),
                  if (actionLabel != null) ...[
                    SizedBox(width: 12.sp),
                    _SnackActionLabel(
                      label: actionLabel!,
                      // Cyan is the app's single accent, but it collides with
                      // the red of an error, so a danger snack answers in the
                      // capsule's plain ink (white in dark, ink on paper). On
                      // paper the accent is the deep accent-text teal: brand
                      // cyan is ~2:1 there.
                      color: tone == AppSnackTone.danger
                          ? (isLight
                                ? context.colors.textPrimary
                                : Colors.white.withValues(alpha: 0.95))
                          : (isLight
                                ? context.colors.accentText
                                : kPrimaryColor),
                      onPressed: onAction,
                    ),
                  ],
                ],
              ),
            ),
            // Specular lip: a hairline of light catching the top edge, fading
            // out before either corner so it reads as a lit surface rather
            // than a second drawn border. Dark only: white light on paper is
            // invisible.
            if (!isLight)
              Positioned(
                top: 0,
                left: 14.sp,
                right: 14.sp,
                height: 1,
                child: DecoratedBox(
                  decoration: BoxDecoration(
                    gradient: LinearGradient(
                      colors: [
                        Colors.white.withValues(alpha: 0),
                        Colors.white.withValues(alpha: 0.16),
                        Colors.white.withValues(alpha: 0),
                      ],
                    ),
                  ),
                ),
              ),
            // The one authored detail: a hairline that drains along the bottom
            // edge for exactly as long as the snack has left to live, so the
            // capsule tells you it is about to leave instead of just leaving.
            if (!reduceMotion)
              Positioned(
                left: 16.sp,
                right: 16.sp,
                bottom: 6.sp,
                height: 2,
                child: RepaintBoundary(
                  child: TweenAnimationBuilder<double>(
                    tween: Tween<double>(begin: 1, end: 0),
                    duration: drainLife,
                    curve: Curves.linear,
                    child: DecoratedBox(
                      decoration: BoxDecoration(
                        color: messageColor.withValues(alpha: 0.26),
                        borderRadius: BorderRadius.circular(1),
                      ),
                    ),
                    builder: (context, value, child) {
                      return Transform.scale(
                        scaleX: value.clamp(0.0, 1.0),
                        scaleY: 1.0,
                        alignment: Alignment.centerLeft,
                        child: child,
                      );
                    },
                  ),
                ),
              ),
          ],
        ),
      ),
    );
  }
}

class _SnackActionLabel extends StatelessWidget {
  const _SnackActionLabel({
    required this.label,
    required this.color,
    required this.onPressed,
  });

  final String label;
  final Color color;
  final FutureOr<void> Function()? onPressed;

  @override
  Widget build(BuildContext context) {
    return Material(
      color: Colors.transparent,
      child: InkWell(
        borderRadius: BorderRadius.circular(8.br),
        onTap: () {
          // Same contract as SnackBarAction: acting on a snack closes it.
          ScaffoldMessenger.maybeOf(
            context,
          )?.hideCurrentSnackBar(reason: SnackBarClosedReason.action);
          _SnackOverPopup.close();
          onPressed?.call();
        },
        // 44dp minimum: the label is small, the thing you press is not. Raw
        // dp on purpose — a tap target is an accessibility floor, so it must
        // not shrink with the responsive scale on smaller devices.
        child: ConstrainedBox(
          constraints: const BoxConstraints(minHeight: 44, minWidth: 44),
          child: Padding(
            padding: EdgeInsets.symmetric(horizontal: 10.sp),
            child: Center(
              widthFactor: 1,
              child: Text(
                label,
                style: AppTypography.textSmSemiBold.copyWith(color: color),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
