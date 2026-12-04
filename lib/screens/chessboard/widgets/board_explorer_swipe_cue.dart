import 'dart:async';
import 'dart:math' as math;

import 'package:chessever2/screens/chessboard/utils/board_feature_teaching_tracker.dart';
import 'package:chessever2/screens/chessboard/widgets/board_feature_teaching_host.dart';
import 'package:chessever2/screens/learn/stage/learn_hand.dart';
import 'package:chessever2/theme/app_colors.dart';
import 'package:chessever2/utils/text_scale.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';

/// The demo may cross the selection midpoint, but should not trigger a
/// ballistic snap to the nearest page. Real gestures keep standard physics.
class BoardExplorerCuePagePhysics extends PageScrollPhysics {
  const BoardExplorerCuePagePhysics({required this.isPeeking, super.parent});

  final bool Function() isPeeking;

  @override
  BoardExplorerCuePagePhysics applyTo(ScrollPhysics? ancestor) =>
      BoardExplorerCuePagePhysics(
        isPeeking: isPeeking,
        parent: buildParent(ancestor),
      );

  @override
  Simulation? createBallisticSimulation(
    ScrollMetrics position,
    double velocity,
  ) => isPeeking() ? null : super.createBallisticSimulation(position, velocity);
}

/// Demonstrates the game's existing horizontal pager without selecting its
/// second page. The position and all chrome outside this tray stay put.
class BoardExplorerSwipeCue extends ConsumerStatefulWidget {
  const BoardExplorerSwipeCue({
    super.key,
    required this.controller,
    required this.positionKey,
    required this.onOpenExplorer,
    required this.child,
  });

  final PageController controller;

  /// Null while the active game is not showing eligible, unobstructed notation.
  final String? positionKey;
  final VoidCallback onOpenExplorer;
  final Widget child;

  @override
  ConsumerState<BoardExplorerSwipeCue> createState() =>
      BoardExplorerSwipeCueState();
}

class BoardExplorerSwipeCueState extends ConsumerState<BoardExplorerSwipeCue>
    with WidgetsBindingObserver {
  static const _idleDelay = Duration(seconds: 3);
  static const _hintDuration = Duration(seconds: 12);
  static const _peekFraction = .62;
  static const _instruction = 'Swipe left for Opening Explorer';

  Timer? _idle;
  Timer? _turnaround;
  Timer? _expiry;
  int _generation = 0;
  final _pointers = <int>{};
  bool _isCurrent = false;
  bool _foreground = true;
  bool _reduceMotion = false;
  bool _keepHint = false;
  bool _peeking = false;
  bool _outbound = false;
  bool _hint = false;
  bool _restore = false;
  bool _scheduled = false;
  ValueChanged<bool>? _announce;

  /// Suppresses any page-select event from a layout change during the demo.
  bool get isPeeking => _peeking || _restore;

  bool get _active =>
      mounted && widget.positionKey != null && _isCurrent && _foreground;

  bool get _eligible =>
      _active &&
      widget.controller.hasClients &&
      BoardFeatureTeachingHost.allowsContextual(context, owner: this);

  @override
  void initState() {
    super.initState();
    final lifecycle = WidgetsBinding.instance.lifecycleState;
    _foreground = lifecycle == null || lifecycle == AppLifecycleState.resumed;
    WidgetsBinding.instance.addObserver(this);
    GestureBinding.instance.pointerRouter.addGlobalRoute(_onPointer);
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final current = ModalRoute.isCurrentOf(context) ?? false;
    final reduced = MediaQuery.disableAnimationsOf(context);
    _keepHint = MediaQuery.accessibleNavigationOf(context);
    _announce ??= BoardFeatureTeachingHost.contextualVisibility(context, this);
    if (_isCurrent != current || _reduceMotion != reduced) {
      _isCurrent = current;
      _reduceMotion = reduced;
      _clear();
    }
    _syncAfterFrame();
  }

  @override
  void didUpdateWidget(BoardExplorerSwipeCue oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.positionKey != widget.positionKey) {
      _clear();
      _syncAfterFrame();
    }
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    _foreground = state == AppLifecycleState.resumed;
    _pointers.clear();
    cancel();
    _arm();
  }

  @override
  void didChangeMetrics() {
    // A resize can change the pager's half-way point. Never restore using
    // the old viewport during layout or let a demo claim the Explorer page.
    _clear();
    _syncAfterFrame();
    if (mounted) setState(() {});
  }

  void _syncAfterFrame() {
    if (_scheduled) return;
    _scheduled = true;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _scheduled = false;
      if (!mounted) return;
      _restoreNotation();
      _arm();
    });
  }

  void _clear() {
    _generation++;
    _idle?.cancel();
    _idle = null;
    _turnaround?.cancel();
    _expiry?.cancel();
    _restore = _restore || _peeking;
    _peeking = false;
    _outbound = false;
    _hint = false;
    _announce?.call(false);
  }

  void _restoreNotation() {
    if (!_restore) return;
    if (widget.controller.hasClients) widget.controller.jumpToPage(0);
    _restore = false;
  }

  /// Does not touch the actual page unless undoing our own partial preview.
  void cancel() {
    final redraw = _peeking || _hint;
    _clear();
    _restoreNotation();
    if (redraw && mounted) setState(() {});
  }

  void _onPointer(PointerEvent event) {
    if (event is PointerDownEvent) {
      _pointers.add(event.pointer);
      // Don't dismiss the caption on a pointer down: its buttons must receive
      // the matching pointer up. Only the demo itself is interrupted here.
      if (!_hint) cancel();
    } else if (event is PointerUpEvent || event is PointerCancelEvent) {
      _pointers.remove(event.pointer);
      _arm();
    } else if (event is PointerSignalEvent && !_hint) {
      cancel();
      _arm();
    }
  }

  void _arm() {
    if (!_active ||
        _pointers.isNotEmpty ||
        _peeking ||
        _hint ||
        _idle?.isActive == true) {
      return;
    }
    _idle = Timer(_idleDelay, () {
      _idle = null;
      unawaited(_start());
    });
  }

  bool _canPresent(int generation) =>
      _generation == generation &&
      _eligible &&
      _pointers.isEmpty &&
      _hasVisibleRoom();

  bool _hasVisibleRoom() {
    final box = context.findRenderObject();
    if (box is! RenderBox ||
        !box.attached ||
        !box.hasSize ||
        box.size.width < 240 ||
        box.size.height < context.textExtent(106)) {
      return false;
    }
    // Respect ancestor viewport clipping as well as the window bounds, e.g.
    // the stacked video layout can leave a mounted notation below the fold.
    var visible = Offset.zero & MediaQuery.sizeOf(context);
    RenderObject child = box;
    while (child.parent != null) {
      final parent = child.parent!;
      final clip = parent.describeApproximatePaintClip(child);
      if (clip != null) {
        visible = visible.intersect(
          MatrixUtils.transformRect(parent.getTransformTo(null), clip),
        );
      }
      child = parent;
    }
    final width = math.min(280.0, box.size.width - 24);
    final height = context.textExtent(96);
    final wanted = Rect.fromLTWH(
      (box.size.width - width) / 2,
      box.size.height - height - 10,
      width,
      height,
    );
    final global = MatrixUtils.transformRect(box.getTransformTo(null), wanted);
    return visible.inflate(0.5).contains(global.topLeft) &&
        visible.inflate(0.5).contains(global.bottomRight);
  }

  Future<void> _start() async {
    final generation = _generation;
    if (!_canPresent(generation) ||
        _hint ||
        _peeking ||
        widget.controller.position.isScrollingNotifier.value ||
        (Scrollable.maybeOf(context)?.position.isScrollingNotifier.value ??
            false) ||
        widget.controller.page != 0) {
      return;
    }
    final tracker = ref.read(boardFeatureTeachingTrackerProvider);
    if (!await tracker.canOfferExplorerCue() ||
        !_canPresent(generation) ||
        widget.controller.position.isScrollingNotifier.value ||
        widget.controller.page != 0) {
      return;
    }
    _announce?.call(true);
    if (!_reduceMotion) {
      final controller = widget.controller;
      setState(() {
        _peeking = true;
        _outbound = true;
      });
      // The pager ignores selection and snapping while the cue owns it.
      await controller.animateTo(
        controller.position.viewportDimension * _peekFraction,
        duration: const Duration(milliseconds: 640),
        curve: Curves.easeInOutCubic,
      );
      if (!_continue(generation)) return;
      setState(() => _outbound = false);
      _turnaround = Timer(const Duration(milliseconds: 250), () {
        unawaited(_returnToNotation(generation, tracker));
      });
      return;
    }
    await _showHint(generation, tracker);
  }

  Future<void> _returnToNotation(
    int generation,
    BoardFeatureTeachingTracker tracker,
  ) async {
    if (!_continue(generation)) return;
    await widget.controller.animateToPage(
      0,
      duration: const Duration(milliseconds: 490),
      curve: Curves.easeInOutCubic,
    );
    if (!_continue(generation)) return;
    setState(() => _peeking = false);
    await _showHint(generation, tracker);
  }

  Future<void> _showHint(
    int generation,
    BoardFeatureTeachingTracker tracker,
  ) async {
    await tracker.tryShowExplorerCue(() {
      if (!_canPresent(generation) || widget.controller.page != 0) return false;
      setState(() => _hint = true);
      if (!_keepHint) _expiry = Timer(_hintDuration, cancel);
      return true;
    });
    if (mounted && generation == _generation && !_hint) _announce?.call(false);
  }

  bool _continue(int generation) {
    if (_canPresent(generation)) return true;
    if (mounted && generation == _generation) cancel();
    return false;
  }

  void _disable() {
    final tracker = ref.read(boardFeatureTeachingTrackerProvider);
    cancel();
    unawaited(tracker.disable(BoardTeachingFeature.notationSwipe));
  }

  void _open() {
    if (!_eligible) return;
    cancel();
    widget.onOpenExplorer();
  }

  @override
  void dispose() {
    _clear();
    GestureBinding.instance.pointerRouter.removeGlobalRoute(_onPointer);
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => Stack(
    fit: StackFit.expand,
    children: [
      widget.child,
      if (_peeking && _outbound)
        Positioned.fill(
          child: IgnorePointer(
            child: ExcludeSemantics(
              child: ClipRect(
                child: LayoutBuilder(
                  builder: (context, constraints) {
                    final start = Offset(
                      constraints.maxWidth * .76,
                      math.min(
                        constraints.maxHeight * .38,
                        constraints.maxHeight - 62,
                      ),
                    );
                    final colors = context.colors;
                    return AnimatedBuilder(
                      animation: widget.controller,
                      builder: (context, _) {
                        final controller = widget.controller;
                        final pixels = controller.hasClients
                            ? controller.offset
                            : 0.0;
                        final travel = pixels.clamp(0.0, start.dx - 16);
                        final touch = LearnTouch(
                          at: start - Offset(travel, 0),
                          from: start,
                        );
                        return CustomPaint(
                          key: const ValueKey('board-explorer-cue-finger'),
                          painter: LearnHandPainter(
                            hand: AlwaysStoppedAnimation(LearnHand([touch])),
                            origin: Offset.zero,
                            scale: 1,
                            ink: colors.accentText,
                            paper: colors.surfaceElevated,
                          ),
                          child: const SizedBox.expand(),
                        );
                      },
                    );
                  },
                ),
              ),
            ),
          ),
        ),
      if (_hint)
        Positioned(
          left: 12,
          right: 12,
          bottom: 10,
          child: Center(
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 280),
              child: Material(
                color: context.colors.surfaceElevated,
                elevation: 3,
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(12),
                  side: BorderSide(color: context.colors.divider),
                ),
                clipBehavior: Clip.antiAlias,
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    TextButton(
                      style: TextButton.styleFrom(
                        foregroundColor: context.colors.textPrimary,
                        minimumSize: const Size(0, 44),
                        tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                        padding: const EdgeInsets.symmetric(
                          horizontal: 12,
                          vertical: 6,
                        ),
                      ),
                      onPressed: _open,
                      child: Row(
                        children: [
                          Icon(
                            Icons.arrow_back,
                            size: 16,
                            color: context.colors.accentText,
                          ),
                          const SizedBox(width: 8),
                          const Expanded(child: Text(_instruction)),
                        ],
                      ),
                    ),
                    Divider(height: 1, color: context.colors.divider),
                    Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 4),
                      child: Row(
                        children: [
                          Expanded(
                            child: _action(
                              'Don’t show again',
                              context.colors.textSecondary,
                              _disable,
                            ),
                          ),
                          _action('Got it', context.colors.accentText, cancel),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
    ],
  );

  Widget _action(String label, Color ink, VoidCallback callback) => TextButton(
    style: TextButton.styleFrom(
      foregroundColor: ink,
      minimumSize: const Size(48, 44),
      tapTargetSize: MaterialTapTargetSize.shrinkWrap,
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 6),
    ),
    onPressed: callback,
    child: Text(label, textAlign: TextAlign.center),
  );
}
