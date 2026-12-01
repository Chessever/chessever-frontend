import 'package:chessever2/screens/chessboard/widgets/heart_burst.dart';
import 'package:chessever2/screens/chessboard/widgets/like_flight.dart';
import 'package:chessever2/screens/learn/scenes/board_surface/board_stage_parts.dart';
import 'package:chessever2/screens/learn/stage/learn_stage.dart';
import 'package:chessever2/theme/app_colors.dart';
import 'package:chessever2/utils/responsive_helper.dart';
import 'package:flutter/material.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';

/// Double-tap to like: the board page's top, app bar to the board. Two taps
/// land on one square; the board's real heart bursts there, flies up as the
/// board's own flying heart and docks on the save slot, where the real
/// badge appears with its pulse: the game is in My Likes.
///
/// The burst and the flight run on their own springs, as on the board; the
/// stage fires them at the second tap and marks the game liked when the
/// heart lands. Nothing is written anywhere.
class LearnBoardLikeScene extends LearnLiveScene {
  LearnBoardLikeScene();

  /// Where each stage showing this scene laid its board out.
  final LearnBoardTargetRing _ring = LearnBoardTargetRing();

  static double playerRowHeight() => 20.sp;

  static double boardSize(double width) => learnBoardRange(width).initial;

  /// The board's top-left on the canvas before it lays out: the player
  /// row's height follows the reader's text size, so the hand reads the
  /// laid-out board instead once there is one.
  static Offset boardOrigin(double width) => Offset(
    (width - learnEvalBarWidth - boardSize(width)) / 2 + learnEvalBarWidth,
    LearnBoardAppBar.height + playerRowHeight() + 1.h,
  );

  /// The square the hand double-taps: c6, in the board's own coordinates.
  static Offset tapOnBoard(double width) {
    final square = boardSize(width) / 8;
    return Offset(2.5 * square, 2.5 * square);
  }

  static const double firstTap = 0.14;
  static const double tapGap = 0.1;

  /// The second tap's landing: the burst starts here.
  static const double spawnAt = firstTap + tapGap + 0.01;

  /// A stage that comes in after this has missed the burst: it shows the
  /// liked game instead.
  static const double spawnUntil = 0.5;

  /// The heart has landed by here even when no flight ran.
  static const double likedBy = 0.64;
  static const double resetAt = 0.92;

  @override
  double canvasHeight(double width) =>
      LearnBoardAppBar.height +
      2 * (playerRowHeight() + 1.h) +
      boardSize(width) +
      10.sp;

  @override
  Alignment get focus => Alignment.topCenter;

  @override
  double get stillAt => 0.7;

  @override
  bool get ownMotion => true;

  @override
  List<Override> get overrides => learnBoardSurfaceOverrides();

  @override
  Widget build(BuildContext context, LearnSceneDriver driver) =>
      _LikeStage(driver: driver, ring: _ring);

  @override
  LearnHand hand(double t, LearnFinder find) {
    final size = find.canvas;
    if (size.isEmpty) return LearnHand.none;
    final board = _ring.boardOn(find)?.topLeft ?? boardOrigin(size.width);
    final at = board + tapOnBoard(size.width);
    final touch = LearnHands.doubleTap(
      t,
      at,
      press: firstTap,
      gap: tapGap,
      leave: 0.4,
    );
    return LearnHand([?touch]);
  }
}

@immutable
class _LikeBeat {
  const _LikeBeat(this.liked, this.phase);

  final bool liked;
  final LikeFlightPhase phase;

  static const rest = _LikeBeat(false, LikeFlightPhase.idle);
}

class _LikeStage extends StatefulWidget {
  const _LikeStage({required this.driver, required this.ring});

  final LearnSceneDriver driver;
  final LearnBoardTargetRing ring;

  @override
  State<_LikeStage> createState() => _LikeStageState();
}

class _LikeStageState extends State<_LikeStage> {
  final LearnClassicPosition _position = LearnMateInOne.opera();
  final HeartBurstController _bursts = HeartBurstController();
  final LearnBoardTargets _targets = LearnBoardTargets();
  final GlobalKey _stackKey = GlobalKey();
  late final GlobalKey _boardKey = _targets.board;
  final GlobalKey _badgeKey = GlobalKey();
  late final ValueNotifier<_LikeBeat> _beat = ValueNotifier(
    _restingBeat(widget.driver.t.value),
  );

  /// The heart on its way to the save slot: from, to, and a serial so a
  /// new flight is a new widget.
  final ValueNotifier<(Offset, Offset, int)?> _flight = ValueNotifier(null);
  int _serial = 0;
  bool _spawned = false;
  double _lastT = -1;

  static _LikeBeat _restingBeat(double t) =>
      t >= LearnBoardLikeScene.likedBy && t < LearnBoardLikeScene.resetAt
      ? const _LikeBeat(true, LikeFlightPhase.idle)
      : _LikeBeat.rest;

  @override
  void initState() {
    super.initState();
    widget.driver.t.addListener(_onTick);
    // A stage that opens inside the burst's window plays it from there.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _onTick();
    });
  }

  @override
  void dispose() {
    widget.driver.t.removeListener(_onTick);
    _bursts.dispose();
    _beat.dispose();
    _flight.dispose();
    super.dispose();
  }

  void _onTick() {
    final t = widget.driver.t.value;
    final wrapped = t < _lastT;
    _lastT = t;
    if (wrapped || t >= LearnBoardLikeScene.resetAt) {
      _spawned = false;
      if (_beat.value.liked || _beat.value.phase != LikeFlightPhase.idle) {
        _beat.value = _LikeBeat.rest;
      }
      _flight.value = null;
      if (!wrapped) return;
    }
    if (!_spawned &&
        !widget.driver.still &&
        t >= LearnBoardLikeScene.spawnAt &&
        t < LearnBoardLikeScene.spawnUntil) {
      _spawned = true;
      _like();
      return;
    }
    final phase = _beat.value.phase;
    final inFlight =
        phase == LikeFlightPhase.bursting || phase == LikeFlightPhase.flying;
    if (!inFlight &&
        !_beat.value.liked &&
        t >= LearnBoardLikeScene.likedBy &&
        t < LearnBoardLikeScene.resetAt) {
      _beat.value = const _LikeBeat(true, LikeFlightPhase.idle);
    }
  }

  /// The board's like, on the stage: the burst at the tap, then the heart
  /// flies to the save slot's badge and lands.
  void _like() {
    final tap = LearnBoardLikeScene.tapOnBoard(widget.driver.canvas.width);
    _beat.value = const _LikeBeat(false, LikeFlightPhase.bursting);
    final serial = ++_serial;
    _bursts.spawn(
      position: tap,
      onFinished: () {
        if (!mounted || serial != _serial || !_spawned) return;
        final from = _onStack(_boardKey, tap);
        final badge = _rectOnStack(_badgeKey);
        if (from == null || badge == null) {
          _beat.value = const _LikeBeat(true, LikeFlightPhase.landed);
          return;
        }
        _beat.value = const _LikeBeat(false, LikeFlightPhase.flying);
        _flight.value = (from, badge.center, serial);
      },
    );
  }

  void _landed(int serial) {
    if (!mounted || serial != _serial || _flight.value?.$3 != serial) return;
    _flight.value = null;
    _beat.value = const _LikeBeat(true, LikeFlightPhase.landed);
  }

  Offset? _onStack(GlobalKey key, Offset local) {
    final stack = _stackKey.currentContext?.findRenderObject();
    final box = key.currentContext?.findRenderObject();
    if (stack is! RenderBox || box is! RenderBox) return null;
    return MatrixUtils.transformPoint(box.getTransformTo(stack), local);
  }

  Rect? _rectOnStack(GlobalKey key) {
    final stack = _stackKey.currentContext?.findRenderObject();
    final box = key.currentContext?.findRenderObject();
    if (stack is! RenderBox || box is! RenderBox || !box.hasSize) return null;
    return MatrixUtils.transformRect(
      box.getTransformTo(stack),
      Offset.zero & box.size,
    );
  }

  @override
  Widget build(BuildContext context) {
    final board = LearnBoardLikeScene.boardSize(widget.driver.canvas.width);
    final danger = context.colors.danger;
    final reduceMotion = MediaQuery.disableAnimationsOf(context);
    return LearnBoardTargetsHost(
      ring: widget.ring,
      targets: _targets,
      child: ClipRect(
        child: Stack(
          key: _stackKey,
          children: [
            Positioned.fill(
              child: OverflowBox(
                alignment: Alignment.topCenter,
                minHeight: 0,
                maxHeight: double.infinity,
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    ValueListenableBuilder<_LikeBeat>(
                      valueListenable: _beat,
                      builder: (context, beat, _) => LearnBoardAppBar(
                        games: [_position.game],
                        index: 0,
                        liked: beat.liked,
                        phase: beat.phase,
                        heartBadgeKey: _badgeKey,
                      ),
                    ),
                    LearnPlayerRow(position: _position, white: false),
                    SizedBox(height: 1.h),
                    RepaintBoundary(
                      child: LearnBoardRow(
                        position: _position,
                        size: board,
                        boardKey: _boardKey,
                        overlay: HeartBurstLayer(
                          controller: _bursts,
                          color: danger,
                          reduceMotion: reduceMotion,
                        ),
                      ),
                    ),
                    SizedBox(height: 1.h),
                    LearnPlayerRow(position: _position, white: true),
                  ],
                ),
              ),
            ),
            Positioned.fill(
              child: ValueListenableBuilder<(Offset, Offset, int)?>(
                valueListenable: _flight,
                builder: (context, flight, _) {
                  if (flight == null) return const SizedBox.shrink();
                  final (from, to, serial) = flight;
                  return FlyingHeart(
                    key: ValueKey(serial),
                    from: from,
                    to: to,
                    color: danger,
                    startSize: board * 0.55,
                    endSize: 11.sp,
                    duration: const Duration(milliseconds: 470),
                    onArrived: () => _landed(serial),
                  );
                },
              ),
            ),
          ],
        ),
      ),
    );
  }
}
