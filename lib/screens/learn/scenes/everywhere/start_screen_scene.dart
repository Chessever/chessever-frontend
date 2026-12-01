import 'package:chessever2/screens/group_event/group_event_screen.dart';
import 'package:chessever2/screens/home/start_screen.dart';
import 'package:chessever2/screens/home/widget/bottom_nav_bar.dart';
import 'package:chessever2/screens/home/widget/home_nav_dock.dart';
import 'package:chessever2/screens/learn/scenes/everywhere/everywhere_kit.dart';
import 'package:chessever2/screens/learn/stage/learn_stage.dart';
import 'package:chessever2/screens/tour_detail/games_tour/models/games_tour_model.dart';
import 'package:chessever2/utils/responsive_helper.dart';
import 'package:chessever2/widgets/alert_dialog/alert_modal.dart';
import 'package:chessever2/widgets/app_snack.dart';
import 'package:chessever2/widgets/popup_glass.dart';
import 'package:flutter/gestures.dart' show kLongPressTimeout;
import 'package:flutter/material.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:motor/motor.dart';

/// Hold a tab to start the app there: Home with the real dock, a hold on
/// Events (its mark down under the finger for as long as it is held), the
/// app's own question ([SmoothConfirmCard] in [SmoothAlertFrame], opening
/// on the alert's bouncy spring), Apply pressed, then the app's snack.
///
/// The words are the app's, for Events on its Current page:
/// [startScreenName] of [eventsStartPage]. Only the entitled path shows: a
/// reader without Premium sees the paywall first.
class LearnStartScreenScene extends LearnLiveScene {
  LearnStartScreenScene();

  final EverywhereKeyRings _rings = EverywhereKeyRings();

  /// "Events → Current", as the app names the start screen it saves.
  static final String target = startScreenName(
    BottomNavBarItem.tournaments,
    eventsStartPage(GroupEventCategory.current),
  );

  static String get question => 'Make $target your start screen?';
  static String get message =>
      'The app will open on $target next time you launch it.';
  static String get done => '$target is now your start screen';

  // The beats, in loop phase.
  static const double hold = 0.1;

  /// A long press fires 500 ms into the hold.
  static final double asks =
      hold + kLongPressTimeout.inMilliseconds / kLearnLoop.inMilliseconds;
  static const double letGo = 0.32;
  static const double apply = 0.5;
  static const double applyUp = apply + 0.05;
  static const double snackOut = 0.86;
  static const double snackGone = 0.91;

  static const CupertinoMotion _open = CupertinoMotion.bouncy();
  static final Curve _openCurve = _open.toCurve;
  static final double _openLength =
      _open.duration.inMilliseconds / kLearnLoop.inMilliseconds;

  /// The question's spring: up from the long press, gone the moment Apply
  /// is let go (the dialog route closes with no exit motion).
  static double dialog(double t) {
    if (t < asks || t >= applyUp) return 0;
    final k = ((t - asks) / _openLength).clamp(0.0, 1.0);
    // The spring's overshoot, from just above zero: the card is drawn
    // from its first frame.
    return k >= 1 ? 1 : _openCurve.transform(k).clamp(0.02, 2.0);
  }

  /// The snack: in on its entrance (250 ms), out as the loop turns over.
  static double snack(double t) =>
      learnSpan(t, applyUp + 0.01, applyUp + 0.08, curve: Curves.easeOut) *
      (1 - learnSpan(t, snackOut, snackGone));

  @override
  double canvasHeight(double width) => width * 1.05;

  @override
  Alignment get focus =>
      // A cover keeps the held tab and the question's title both in frame.
      const Alignment(0, 0.6);

  @override
  double get stillAt => 0.7;

  @override
  bool get ownMotion => true;

  @override
  List<Override> get overrides => learnDockOverrides();

  @override
  Widget build(BuildContext context, LearnSceneDriver driver) =>
      _StartScreenStage(driver: driver, rings: _rings);

  @override
  LearnHand hand(double t, LearnFinder find) {
    final size = find.canvas;
    if (size.isEmpty) return LearnHand.none;
    final held = LearnHands.hold(
      t,
      learnDockMark(size, 1),
      press: hold,
      answer: asks,
      leave: letGo,
    );
    final keys = _rings.of(find);
    final applyAt = keys == null ? null : find.rect(keys['apply'])?.center;
    final tap = applyAt == null
        ? null
        : LearnHands.tap(t, applyAt, press: apply, leave: apply + 0.1);
    return LearnHand([?held, ?tap]);
  }
}

class _StartScreenStage extends StatefulWidget {
  const _StartScreenStage({required this.driver, required this.rings});

  final LearnSceneDriver driver;
  final EverywhereKeyRings rings;

  @override
  State<_StartScreenStage> createState() => _StartScreenStageState();
}

class _StartScreenStageState extends State<_StartScreenStage> {
  final EverywhereKeys _keys = EverywhereKeys();
  final GlobalKey _dock = GlobalKey(debugLabel: 'learn start dock');
  late final List<GamesTourModel> _games = learnTodayGames();
  late final LearnFollow _dialog = LearnFollow(
    widget.driver.t,
    LearnStartScreenScene.dialog,
  );
  late final LearnFollow _snack = LearnFollow(
    widget.driver.t,
    LearnStartScreenScene.snack,
  );
  final ValueNotifier<String?> _pressed = ValueNotifier(null);
  late final LearnDockPress _press = LearnDockPress(
    dock: _dock,
    title: 'Events',
  );

  @override
  void initState() {
    super.initState();
    widget.rings.add(_keys);
    widget.driver.t.addListener(_beat);
    WidgetsBinding.instance.addPostFrameCallback((_) => _beat());
  }

  @override
  void dispose() {
    widget.driver.t.removeListener(_beat);
    widget.rings.remove(_keys);
    _dialog.dispose();
    _snack.dispose();
    _pressed.dispose();
    super.dispose();
  }

  void _beat() {
    if (!mounted) return;
    final t = widget.driver.t.value;
    final still = widget.driver.still;
    _press.set(
      !still &&
          t >= LearnStartScreenScene.hold &&
          t < LearnStartScreenScene.letGo,
    );
    _pressed.value =
        !still &&
            t >= LearnStartScreenScene.apply &&
            t < LearnStartScreenScene.applyUp
        ? SmoothConfirmCard.confirmButton
        : null;
  }

  @override
  Widget build(BuildContext context) {
    final metrics = HomeNavMetrics.of(context, count: learnDockItems.length);
    final wide = MediaQuery.sizeOf(context).width >= 560;
    return Stack(
      key: _keys.root,
      fit: StackFit.expand,
      children: [
        LearnHomeShell(
          dockKey: _dock,
          body: RepaintBoundary(child: LearnTodayPage(games: _games)),
        ),
        // The question, as the app's alert shows it over everything; its
        // card's glass is a solid plate here (no live blur on a stage).
        ValueListenableBuilder<double>(
          valueListenable: _dialog,
          child: PopupGlassNoFrost(
            child: SmoothConfirmCard(
              title: LearnStartScreenScene.question,
              message: LearnStartScreenScene.message,
              confirmText: 'Apply',
              onConfirm: () {},
              onCancel: () {},
              pressed: _pressed,
              confirmKey: _keys['apply'],
            ),
          ),
          builder: (context, progress, card) => progress <= 0
              ? const SizedBox.shrink()
              : SmoothAlertFrame(progress: progress, child: card!),
        ),
        // The app's snack, where a floating snack stands over the dock:
        // made once a loop (a fresh drain), only faded each frame.
        ValueListenableBuilder<int>(
          valueListenable: widget.driver.cycle,
          builder: (context, cycle, _) {
            final capsule = AppSnackCapsule(
              key: ValueKey(cycle),
              message: LearnStartScreenScene.done,
              life: Duration(
                milliseconds:
                    ((LearnStartScreenScene.snackGone -
                                LearnStartScreenScene.applyUp) *
                            kLearnLoop.inMilliseconds)
                        .round(),
              ),
            );
            final width = MediaQuery.sizeOf(context).width;
            return Positioned(
              left: wide ? 0 : 12.sp,
              right: wide ? 0 : 12.sp,
              bottom: metrics.extent + 12.sp,
              child: ValueListenableBuilder<double>(
                valueListenable: _snack,
                child: wide
                    ? Center(
                        child: SizedBox(
                          width: (width - 96).clamp(0.0, 520.0),
                          child: capsule,
                        ),
                      )
                    : capsule,
                builder: (context, shown, snack) => shown <= 0
                    ? const SizedBox.shrink()
                    : Opacity(opacity: shown.clamp(0.0, 1.0), child: snack),
              ),
            );
          },
        ),
      ],
    );
  }
}
