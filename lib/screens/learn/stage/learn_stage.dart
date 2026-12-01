import 'dart:math' as math;

import 'package:chessever2/screens/learn/stage/learn_hand.dart';
import 'package:chessever2/theme/app_colors.dart';
import 'package:chessever2/utils/responsive_helper.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/scheduler.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';

export 'package:chessever2/screens/learn/stage/learn_hand.dart';

/// One loop of every demo.
const Duration kLearnLoop = Duration(milliseconds: 3400);

/// A lesson's demo: the app's own widgets, laid out at the reader's real
/// screen width with fixture data, and a pen hand performing the gesture on
/// them while the stage drives their real answer.
///
/// A scene is built once per stage. It moves by listening to
/// [LearnSceneDriver.t] (controller offsets, a few [ValueNotifier]s for
/// discrete beats), never by rebuilding the tree each frame.
abstract class LearnLiveScene {
  const LearnLiveScene();

  /// The canvas height for a canvas [width] wide. The real widgets lay out
  /// at exactly this size; the stage scales the picture.
  double canvasHeight(double width);

  /// Where a stage of another shape crops to (a list cover is 4:3).
  Alignment get focus => Alignment.center;

  /// The frame reduced motion holds: the gesture's answer on screen.
  double get stillAt => 0.6;

  /// Lets the real widgets run their own springs and bursts. Off, the
  /// stage tells them animations are disabled and drives every beat.
  bool get ownMotion => false;

  /// Fixture values for the providers the real widgets read. Fixed for the
  /// life of a stage.
  List<Override> get overrides => const [];

  /// The real widgets, wired to [driver].
  Widget build(BuildContext context, LearnSceneDriver driver);

  /// The hand at [t], placed with [find].
  LearnHand hand(double t, LearnFinder find);
}

/// What a scene is handed to move by.
class LearnSceneDriver {
  LearnSceneDriver._(this.canvas, this.still);

  /// The loop's phase, 0..1, every frame while the stage plays.
  ValueListenable<double> get t => _t;
  final ValueNotifier<double> _t = ValueNotifier(0);

  /// Counts loops. Remount a real widget that keeps its own state (a
  /// spring, a dismissed row) on a new `ValueKey(cycle.value)`.
  ValueListenable<int> get cycle => _cycle;
  final ValueNotifier<int> _cycle = ValueNotifier(0);

  /// The canvas the real widgets lay out in.
  final Size canvas;

  /// Reduced motion: [t] holds at the scene's still frame.
  final bool still;

  void _dispose() {
    _t.dispose();
    _cycle.dispose();
  }
}

/// Finds where the scene's real widgets are, in canvas coordinates.
class LearnFinder {
  LearnFinder._(this._canvas);

  final GlobalKey _canvas;

  /// The canvas size, for scenes that place by fraction.
  Size get canvas =>
      (_canvas.currentContext?.findRenderObject() as RenderBox?)?.size ??
      Size.zero;

  /// [key]'s box on the canvas, or null before it lays out.
  Rect? rect(GlobalKey key) {
    final canvasBox = _canvas.currentContext?.findRenderObject();
    final box = key.currentContext?.findRenderObject();
    if (canvasBox is! RenderBox || box is! RenderBox) return null;
    if (!box.attached || !box.hasSize || !canvasBox.attached) return null;
    final m = box.getTransformTo(canvasBox);
    return MatrixUtils.transformRect(m, Offset.zero & box.size);
  }

  /// [key]'s centre, or [fallback] before it lays out.
  Offset centre(GlobalKey key, Offset fallback) =>
      rect(key)?.center ?? fallback;
}

/// The loop's one clock: the frame's own timestamp, which every stage
/// drawn in a frame shares. A demo flying from the Learn list into its
/// lesson therefore shows the same moment at both ends, and tests drive it
/// with the frames they pump.
abstract final class LearnClock {
  /// Holds every stage at one phase: for tests and snapshots.
  @visibleForTesting
  static double? debugPhase;

  static Duration get elapsed =>
      SchedulerBinding.instance.currentSystemFrameTimeStamp;

  /// A lesson's own offset into the loop, so the covers on one screen do
  /// not all press at once.
  static Duration offsetFor(String id) => Duration(
    milliseconds:
        (id.codeUnits.fold<int>(7, (h, c) => (h * 31 + c) & 0xffff) %
        kLearnLoop.inMilliseconds),
  );
}

/// The width the real widgets lay out at: the reader's own screen, so the
/// demo is their app, capped where a tablet's Learn column ends.
double learnCanvasWidth(BuildContext context) {
  double width;
  try {
    width = ResponsiveHelper.screenWidth;
  } catch (_) {
    width = MediaQuery.sizeOf(context).width;
  }
  return width.clamp(320.0, 720.0);
}

/// Hosts a [LearnLiveScene]: decoration for the words beside it, so it is
/// out of the semantics tree, focus and hit testing, and sealed so nothing
/// inside reaches the real screen (scroll notifications, the primary
/// scroll controller, page storage, snacks, overlays, Hero flights).
class LearnStage extends StatefulWidget {
  const LearnStage({
    super.key,
    required this.id,
    required this.scene,
    this.radius = 4,
  });

  /// The lesson's id: its offset into the shared loop.
  final String id;
  final LearnLiveScene scene;
  final double radius;

  @override
  State<LearnStage> createState() => _LearnStageState();
}

class _LearnStageState extends State<LearnStage>
    with SingleTickerProviderStateMixin {
  final GlobalKey _canvasKey = GlobalKey();
  final PageStorageBucket _bucket = PageStorageBucket();
  final ValueNotifier<LearnHand> _hand = ValueNotifier(LearnHand.none);
  late final Ticker _ticker = createTicker(_tick);
  late final LearnFinder _finder = LearnFinder._(_canvasKey);
  LearnSceneDriver? _driver;
  OverlayEntry? _entry;
  bool _still = false;
  double _lastT = 0;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final still = MediaQuery.disableAnimationsOf(context);
    if (still != _still || _driver == null) {
      _still = still;
      _rebuildDriver();
    }
  }

  @override
  void didUpdateWidget(LearnStage old) {
    super.didUpdateWidget(old);
    if (old.scene != widget.scene) {
      _rebuildDriver();
      _entry?.markNeedsBuild();
    }
  }

  void _rebuildDriver() {
    final old = _driver;
    _driver = null;
    // The canvas is sized in build; the driver is made there.
    if (old != null) {
      WidgetsBinding.instance.addPostFrameCallback((_) => old._dispose());
    }
    _entry?.markNeedsBuild();
    if (_still) {
      _ticker.stop();
    } else if (!_ticker.isActive) {
      _ticker.start();
    }
  }

  LearnSceneDriver _driverFor(Size canvas) {
    final driver = _driver;
    if (driver != null && driver.canvas == canvas) return driver;
    if (driver != null) {
      WidgetsBinding.instance.addPostFrameCallback((_) => driver._dispose());
    }
    final next = LearnSceneDriver._(canvas, _still);
    next._t.value = _still ? widget.scene.stillAt : _phase().$1;
    _driver = next;
    _entry?.markNeedsBuild();
    // Place the hand once the real widgets have laid out.
    WidgetsBinding.instance.addPostFrameCallback((_) => _placeHand());
    return next;
  }

  (double, int) _phase() {
    final fixed = LearnClock.debugPhase;
    if (fixed != null) return (fixed, 0);
    final ms =
        LearnClock.elapsed.inMilliseconds +
        LearnClock.offsetFor(widget.id).inMilliseconds;
    final loop = kLearnLoop.inMilliseconds;
    return ((ms % loop) / loop, ms ~/ loop);
  }

  void _tick(Duration _) {
    final driver = _driver;
    if (driver == null || _still) return;
    final (t, cycle) = _phase();
    if (cycle != driver._cycle.value) driver._cycle.value = cycle;
    driver._t.value = t;
    _lastT = t;
    _placeHand();
  }

  void _placeHand() {
    if (!mounted) return;
    final t = _still ? widget.scene.stillAt : _lastT;
    _hand.value = widget.scene.hand(t, _finder);
  }

  @override
  void dispose() {
    _ticker.dispose();
    _hand.dispose();
    _driver?._dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final outer = MediaQuery.of(context);
    return Semantics(
      excludeSemantics: true,
      child: ExcludeFocus(
        child: IgnorePointer(
          child: LayoutBuilder(
            builder: (context, constraints) {
              final cw = learnCanvasWidth(context);
              final ch = widget.scene.canvasHeight(cw);
              final w = constraints.maxWidth;
              final h = constraints.hasBoundedHeight
                  ? constraints.maxHeight
                  : w * ch / cw;
              final scale = math.max(w / cw, h / ch);
              final focus = widget.scene.focus;
              final origin = Offset(
                (w - cw * scale) * (focus.x + 1) / 2,
                (h - ch * scale) * (focus.y + 1) / 2,
              );
              final driver = _driverFor(Size(cw, ch));
              return SizedBox(
                width: w,
                height: h,
                child: ClipRRect(
                  borderRadius: BorderRadius.circular(widget.radius),
                  child: ColoredBox(
                    color: colors.background,
                    child: Stack(
                      fit: StackFit.expand,
                      children: [
                        RepaintBoundary(
                          child: FittedBox(
                            fit: BoxFit.cover,
                            alignment: focus,
                            clipBehavior: Clip.hardEdge,
                            child: SizedBox(
                              key: _canvasKey,
                              width: cw,
                              height: ch,
                              child: _sealed(context, outer, driver),
                            ),
                          ),
                        ),
                        RepaintBoundary(
                          child: CustomPaint(
                            painter: LearnHandPainter(
                              hand: _hand,
                              origin: origin,
                              scale: scale,
                              ink: colors.textPrimary,
                              paper: colors.background,
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              );
            },
          ),
        ),
      ),
    );
  }

  Widget _sealed(
    BuildContext context,
    MediaQueryData outer,
    LearnSceneDriver driver,
  ) {
    final scene = widget.scene;
    final canvas = driver.canvas;
    final entry = _entry ??= OverlayEntry(
      builder: (context) {
        final d = _driver;
        if (d == null) return const SizedBox.shrink();
        // A new driver (another canvas width, reduced motion switched)
        // remounts the scene, so no listener outlives its driver.
        return ProviderScope(
          key: ObjectKey(widget.scene),
          overrides: widget.scene.overrides,
          child: Material(
            type: MaterialType.transparency,
            child: KeyedSubtree(
              key: ObjectKey(d),
              child: widget.scene.build(context, d),
            ),
          ),
        );
      },
    );
    return NotificationListener<Notification>(
      // A driven scroll inside must never move or wake the page outside.
      onNotification: (_) => true,
      child: PrimaryScrollController.none(
        child: PageStorage(
          bucket: _bucket,
          child: HeroMode(
            enabled: false,
            child: MediaQuery(
              data: outer.copyWith(
                size: canvas,
                padding: EdgeInsets.zero,
                viewPadding: EdgeInsets.zero,
                viewInsets: EdgeInsets.zero,
                systemGestureInsets: EdgeInsets.zero,
                textScaler: outer.textScaler.clamp(maxScaleFactor: 1.3),
                disableAnimations: scene.ownMotion
                    ? outer.disableAnimations
                    : true,
              ),
              child: ScaffoldMessenger(child: Overlay(initialEntries: [entry])),
            ),
          ),
        ),
      ),
    );
  }
}

/// A value that follows the loop: [of] applied to the driver's phase. For
/// handing a real widget one number (an offset, a progress) that moves with
/// the demo, without a State to listen in.
class LearnFollow extends ChangeNotifier implements ValueListenable<double> {
  LearnFollow(this._t, this.of);

  final ValueListenable<double> _t;
  final double Function(double t) of;

  @override
  double get value => of(_t.value);

  @override
  void addListener(VoidCallback listener) {
    if (!hasListeners) _t.addListener(notifyListeners);
    super.addListener(listener);
  }

  @override
  void removeListener(VoidCallback listener) {
    super.removeListener(listener);
    if (!hasListeners) _t.removeListener(notifyListeners);
  }

  @override
  void dispose() {
    _t.removeListener(notifyListeners);
    super.dispose();
  }
}

/// Real pages side by side, [offset] pages along: exactly what a PageView
/// paints mid-swipe, with no physics to snap them between frames and no
/// scroll notifications. Each page is laid out once at the full size and
/// rastered on its own layer, so moving them repaints nothing inside.
class LearnPages extends StatelessWidget {
  const LearnPages({
    super.key,
    required this.offset,
    required this.children,
    this.axis = Axis.horizontal,
  });

  final ValueListenable<double> offset;
  final List<Widget> children;
  final Axis axis;

  @override
  Widget build(BuildContext context) => ClipRect(
    child: Flow(
      delegate: _PagesFlow(offset, axis),
      children: [for (final child in children) RepaintBoundary(child: child)],
    ),
  );
}

class _PagesFlow extends FlowDelegate {
  _PagesFlow(this.offset, this.axis) : super(repaint: offset);

  final ValueListenable<double> offset;
  final Axis axis;

  @override
  BoxConstraints getConstraintsForChild(int i, BoxConstraints constraints) =>
      BoxConstraints.tight(constraints.biggest);

  @override
  void paintChildren(FlowPaintingContext context) {
    final size = context.size;
    final extent = axis == Axis.horizontal ? size.width : size.height;
    final at = offset.value;
    for (var i = 0; i < context.childCount; i++) {
      final shift = (i - at) * extent;
      // Only the pages that touch the window are painted.
      if (shift <= -extent || shift >= extent) continue;
      context.paintChild(
        i,
        transform: axis == Axis.horizontal
            ? Matrix4.translationValues(shift, 0, 0)
            : Matrix4.translationValues(0, shift, 0),
      );
    }
  }

  @override
  bool shouldRepaint(_PagesFlow old) =>
      old.offset != offset || old.axis != axis;
}
