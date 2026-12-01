import 'dart:math' as math;

import 'package:chessever2/screens/learn/scenes/everywhere/everywhere_kit.dart';
import 'package:chessever2/screens/learn/stage/learn_stage.dart';
import 'package:chessever2/screens/tour_detail/games_tour/models/games_tour_model.dart';
import 'package:chessever2/screens/home/widget/home_nav_dock.dart';
import 'package:chessever2/utils/responsive_helper.dart';
import 'package:chessever2/widgets/ink_fab.dart';
import 'package:flutter/material.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:motor/motor.dart';

/// Tap your tab again: Home's Today far down its list, the real dock gone
/// as it goes while the reader reads on. A short pull down brings the dock
/// back (the band and the dock return on the chrome, as in the app); a tap
/// on Home, the tab already on, takes Today back to its first card on the
/// app's own scroll-to-top (360 ms, [CupertinoMotion.smooth]).
class LearnRetapScene extends LearnLiveScene {
  LearnRetapScene();

  final EverywhereKeyRings _rings = EverywhereKeyRings();

  // The beats, in loop phase.
  static const double dragStart = 0.08;
  static const double dragEnd = 0.2;
  static const double tapHome = 0.32;
  static const double scrollStart = tapHome + 0.03;

  /// Today's own scroll to the top: 360 ms of the loop.
  static final double scrollEnd = scrollStart + 360 / kLearnLoop.inMilliseconds;
  static const double fadeOut = 0.86;
  static const double reset = 0.92;

  /// How far the pull moves the list.
  static const double pull = 48;

  static const CupertinoMotion _toTop = CupertinoMotion.smooth(
    duration: Duration(milliseconds: 360),
  );
  static final Curve _toTopCurve = _toTop.toCurve;

  /// The chrome (the dock and the band): away while reading on, back on
  /// the pull, away again as the loop turns over.
  static double chrome(double t) {
    if (t >= reset || t < dragStart) return 0;
    if (t >= fadeOut) return 1 - learnSpan(t, fadeOut, reset);
    return learnSpan(
      t,
      dragStart + 0.02,
      dragEnd + 0.04,
      curve: Curves.easeOutCubic,
    );
  }

  /// The pull's travel so far.
  static double pulled(double t) => pull * learnSpan(t, dragStart, dragEnd);

  /// The page fading through the page's own ground as the loop turns over.
  static double page(double t) {
    if (t < fadeOut) return 1;
    if (t < reset) return 1 - learnSpan(t, fadeOut, reset - 0.01);
    return learnSpan(t, reset, 0.99);
  }

  @override
  double canvasHeight(double width) => width;

  @override
  Alignment get focus => Alignment.bottomCenter;

  @override
  double get stillAt => 0.6;

  @override
  bool get ownMotion => true;

  @override
  List<Override> get overrides => learnDockOverrides();

  @override
  Widget build(BuildContext context, LearnSceneDriver driver) =>
      _RetapStage(driver: driver, rings: _rings);

  @override
  LearnHand hand(double t, LearnFinder find) {
    final size = find.canvas;
    if (size.isEmpty) return LearnHand.none;
    final from = Offset(size.width * 0.56, size.height * 0.4);
    final drag = LearnHands.drag(
      t,
      from,
      from + const Offset(0, pull),
      start: dragStart,
      end: dragEnd,
      leave: dragEnd + 0.02,
    );
    final tap = LearnHands.tap(
      t,
      learnDockMark(size, 0),
      press: tapHome,
      leave: tapHome + 0.12,
    );
    return LearnHand([?drag, ?tap]);
  }
}

class _RetapStage extends StatefulWidget {
  const _RetapStage({required this.driver, required this.rings});

  final LearnSceneDriver driver;
  final EverywhereKeyRings rings;

  @override
  State<_RetapStage> createState() => _RetapStageState();
}

class _RetapStageState extends State<_RetapStage> {
  final EverywhereKeys _keys = EverywhereKeys();
  final GlobalKey _dock = GlobalKey(debugLabel: 'learn retap dock');
  late final List<GamesTourModel> _games = learnTodayGames();
  late final LearnFollow _chrome = LearnFollow(
    widget.driver.t,
    LearnRetapScene.chrome,
  );
  late final LearnFollow _page = LearnFollow(
    widget.driver.t,
    LearnRetapScene.page,
  );
  late final LearnDockPress _press = LearnDockPress(dock: _dock, title: 'Home');
  ScrollController? _scroll;
  double _band = 0;

  /// Today's list end past its last card: its gap, its floating buttons'
  /// reach and the dock's slot.
  double _endPad = 0;

  @override
  void initState() {
    super.initState();
    widget.rings.add(_keys);
    widget.driver.t.addListener(_move);
    WidgetsBinding.instance.addPostFrameCallback((_) => _move());
  }

  @override
  void dispose() {
    widget.driver.t.removeListener(_move);
    widget.rings.remove(_keys);
    _chrome.dispose();
    _page.dispose();
    _scroll?.dispose();
    super.dispose();
  }

  /// Far down: the list deep enough that the first cards are gone, short
  /// of its end, with the band folded away.
  double _deep(ScrollPosition position) {
    // The list's whole length, and its end with the band folded away (the
    // viewport then the whole canvas).
    final content = position.maxScrollExtent + position.viewportDimension;
    final end = content - widget.driver.canvas.height;
    // Cards down to the canvas's foot, not the empty end past the last
    // one, and room for the pull.
    final lastCard = end - _endPad + 16;
    return math.max(0.0, math.min(end - LearnRetapScene.pull - 24, lastCard));
  }

  /// The list where the loop has it at [t]: deep, held by the finger as
  /// the band comes back over it (as the chrome carries a list), then
  /// Today's own scroll to the top.
  double _offsetAt(double t, double deep) {
    const s = LearnRetapScene.scrollStart;
    final e = LearnRetapScene.scrollEnd;
    if (t >= LearnRetapScene.reset || t < LearnRetapScene.dragStart) {
      return deep;
    }
    final held =
        deep - LearnRetapScene.pulled(t) + _band * LearnRetapScene.chrome(t);
    if (t < s) return held;
    if (t >= e) return 0;
    final from =
        deep - LearnRetapScene.pull + _band * LearnRetapScene.chrome(s);
    return from *
        (1 - LearnRetapScene._toTopCurve.transform((t - s) / (e - s)));
  }

  void _move() {
    if (!mounted) return;
    final t = widget.driver.t.value;
    _press.set(
      !widget.driver.still &&
          t >= LearnRetapScene.tapHome &&
          t < LearnRetapScene.tapHome + 0.05,
    );
    final scroll = _scroll;
    if (scroll == null || !scroll.hasClients) return;
    final position = scroll.position;
    if (!position.hasContentDimensions) return;
    // Never past the top; the deep end is chosen short of the list's end
    // at every height of the band.
    final target = math.max(
      position.minScrollExtent,
      _offsetAt(t, _deep(position)),
    );
    if ((position.pixels - target).abs() > 0.01) position.jumpTo(target);
  }

  @override
  Widget build(BuildContext context) {
    _band = LearnTodayPage.bandExtent(context);
    _endPad =
        16.sp +
        InkFabStack.reach(context, regularAbove: 1) +
        HomeNavMetrics.of(context, count: learnDockItems.length).extent;
    final scroll = _scroll ??= ScrollController(
      // Far down from the first frame: the deep end is set once laid out.
      initialScrollOffset: widget.driver.still ? 0 : 200,
    );
    final page = LearnTodayPage(
      games: _games,
      scroll: scroll,
      chrome: _chrome,
      firstCardKey: _keys['first'],
    );
    return SizedBox.expand(
      key: _keys.root,
      child: LearnHomeShell(
        dockKey: _dock,
        chrome: _chrome,
        body: ValueListenableBuilder<double>(
          valueListenable: _page,
          child: page,
          // Opaque, Opacity paints the page as it is, with no layer.
          builder: (context, shown, page) =>
              Opacity(opacity: shown.clamp(0.0, 1.0), child: page),
        ),
      ),
    );
  }
}
