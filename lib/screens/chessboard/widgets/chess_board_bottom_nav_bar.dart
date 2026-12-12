import 'dart:async';
import 'dart:math' as math;
import 'board_feature_teaching_host.dart';
import 'package:chessever2/screens/chessboard/utils/stream_scroll_coaching.dart';
import 'package:chessever2/e2e/e2e_ids.dart';
import 'package:chessever2/providers/engine_settings_provider.dart';
import 'package:chessever2/screens/chessboard/utils/live_stream_coachmark.dart';
import 'package:chessever2/screens/chessboard/video/video_session.dart';
import 'package:chessever2/screens/chessboard/video/video_widgets.dart';
import 'package:chessever2/screens/chessboard/widgets/board_arrow_key_shortcuts.dart';
import 'package:chessever2/screens/chessboard/widgets/chess_board_bottom_navbar.dart';
import 'package:chessever2/theme/app_colors.dart';
import 'package:chessever2/theme/app_theme.dart';
import 'package:chessever2/utils/app_typography.dart';
import 'package:chessever2/utils/responsive_helper.dart';
import 'package:chessever2/utils/svg_asset.dart';
import 'package:chessever2/widgets/discovery_dot.dart';
import 'package:flutter/material.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';

class ChessBoardBottomNavBar extends ConsumerStatefulWidget {
  final int gameIndex;
  final String? coachingGameId;
  final VoidCallback? onLeftMove;
  final VoidCallback? onRightMove;
  final VoidCallback onFlip;
  final VoidCallback? onVideoToggle;
  final bool videoVisible;

  /// With no video on the game, the camera's place adds one (the camera-plus
  /// opens the add-video sheet) instead of flipping the board; flipping stays
  /// in the board menu. Null keeps the flip button.
  final VoidCallback? onAddVideo;

  /// Whether this bar belongs to the currently visible game page. The camera
  /// tooltip only auto-shows on the active page so pre-built adjacent pages
  /// never pop a bubble for a stream the reader is not looking at.
  final bool isActivePage;
  final VoidCallback? toggleEngineVisibility;
  final VoidCallback? onEngineSettingsLongPress;
  final VoidCallback? onLongPressBackwardStart;
  final VoidCallback? onLongPressBackwardEnd;
  final VoidCallback? onLongPressForwardStart;
  final VoidCallback? onLongPressForwardEnd;
  final bool canMoveForward;
  final bool canMoveBackward;
  final bool showEngineAnalysis;
  final bool showEngineDepth;
  final bool usesToby;
  final bool showUnseenMoveBadge;
  final VoidCallback? onGamebaseToggle;
  final bool isGamebaseActive;
  final bool showGamebaseButton;

  /// When true (opening explorer page visible), the bar background is lightly
  /// translucent so explorer games under the bar stay faintly visible.
  final bool explorerPanelVisible;

  /// Override for tests. Production persists the hint through the app database.
  final LiveStreamCoachmarkTracker? liveStreamCoachmarkTracker;
  final LiveStreamCoachmarkTracker? restoreVideoCoachmarkTracker;

  const ChessBoardBottomNavBar({
    super.key,
    required this.gameIndex,
    this.coachingGameId,
    required this.onLeftMove,
    required this.onRightMove,
    required this.onFlip,
    this.onVideoToggle,
    this.videoVisible = false,
    this.onAddVideo,
    this.isActivePage = true,
    required this.canMoveForward,
    required this.canMoveBackward,
    required this.showEngineAnalysis,
    this.showEngineDepth = true,
    this.usesToby = false,
    required this.showUnseenMoveBadge,
    this.toggleEngineVisibility,
    this.onEngineSettingsLongPress,
    this.onLongPressBackwardStart,
    this.onLongPressBackwardEnd,
    this.onLongPressForwardStart,
    this.onLongPressForwardEnd,
    this.onGamebaseToggle,
    this.isGamebaseActive = false,
    this.showGamebaseButton = false,
    this.explorerPanelVisible = false,
    this.liveStreamCoachmarkTracker,
    this.restoreVideoCoachmarkTracker,
  });

  @override
  ConsumerState<ChessBoardBottomNavBar> createState() =>
      _ChessBoardBottomNavBarState();
}

class _ChessBoardBottomNavBarState extends ConsumerState<ChessBoardBottomNavBar>
    with SingleTickerProviderStateMixin, WidgetsBindingObserver {
  final GlobalKey _videoToggleTargetKey = GlobalKey();
  OverlayEntry? _videoCoachmarkEntry;
  bool _videoCoachmarkScheduled = false;
  bool _restoringVideo = false;
  int _coachmarkGeneration = 0;
  EventVideoSession? _videoSession;
  int _chipDismissals = 0;
  bool _contextPulseRequested = false;
  ValueChanged<bool>? _announce;
  Timer? _hintWatch;
  Timer? _pulseEnd;
  bool _foreground = true;

  bool get _teachingAllowed =>
      _foreground &&
      (ModalRoute.of(context)?.isCurrent ?? true) &&
      BoardFeatureTeachingHost.allowsContextual(context, owner: this) &&
      (widget.coachingGameId == null ||
          (!ref
                  .read(streamScrollCoachingProvider(widget.coachingGameId!))
                  .showing &&
              !ref
                  .read(streamScrollCoachingProvider(widget.coachingGameId!))
                  .pulsing));

  // Retry only while waiting for another tutorial, or watching a visible hint.
  // This also removes root-overlay content when another route covers the board.
  void _watchHint() {
    _hintWatch ??= Timer.periodic(const Duration(milliseconds: 500), (_) {
      if (!mounted) return;
      if (_videoCoachmarkEntry != null) {
        if (!_teachingAllowed || !_canShowCoachmark(_restoringVideo)) {
          _hideVideoCoachmark();
        }
      } else if (_canShowCoachmark(_restoringVideo) && _teachingAllowed) {
        _scheduleVideoCoachmark(restore: _restoringVideo);
      }
    });
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    _foreground = state == AppLifecycleState.resumed;
    if (!_foreground) {
      _hideVideoCoachmark();
    } else if (_canShowCoachmark(false)) {
      _scheduleVideoCoachmark();
    }
  }

  @override
  void didChangeMetrics() => _hideVideoCoachmark();

  late final AnimationController _cameraPulse;
  late final Animation<double> _cameraScale = TweenSequence<double>([
    TweenSequenceItem(
      tween: Tween(
        begin: 1.0,
        end: 1.12,
      ).chain(CurveTween(curve: Curves.easeInOut)),
      weight: 1,
    ),
    TweenSequenceItem(
      tween: Tween(
        begin: 1.12,
        end: 1.0,
      ).chain(CurveTween(curve: Curves.easeInOut)),
      weight: 1,
    ),
  ]).animate(_cameraPulse);

  bool get _hasVideoToggle => widget.onVideoToggle != null;
  LiveStreamCoachmarkTracker get _coachmarkTracker =>
      widget.liveStreamCoachmarkTracker ?? liveStreamCoachmarkTracker;
  LiveStreamCoachmarkTracker get _restoreTracker =>
      widget.restoreVideoCoachmarkTracker ?? liveStreamRestoreCoachmarkTracker;

  bool _canShowCoachmark(bool restore) =>
      _hasVideoToggle &&
      widget.isActivePage &&
      (restore ? !widget.videoVisible : widget.videoVisible);

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _announce ??= BoardFeatureTeachingHost.contextualVisibility(context, this);
    if (_videoCoachmarkEntry != null && !_teachingAllowed) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted && !_teachingAllowed) _hideVideoCoachmark();
      });
    }
    final session = EventVideoScope.maybeOf(context)?.session;
    if (!identical(session, _videoSession)) {
      _videoSession = session;
      _chipDismissals = session?.chipDismissals ?? 0;
    } else if (session != null && _chipDismissals != session.chipDismissals) {
      _chipDismissals = session.chipDismissals;
      _hideVideoCoachmark();
      if (_canShowCoachmark(true)) _scheduleVideoCoachmark(restore: true);
    }
    if (MediaQuery.disableAnimationsOf(context) ||
        MediaQuery.accessibleNavigationOf(context)) {
      _cameraPulse.reset();
    }
  }

  @override
  void initState() {
    super.initState();
    // Create while the element is active, even on pages without a stream.
    _cameraPulse = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 1000),
    );
    WidgetsBinding.instance.addObserver(this);
    _foreground =
        WidgetsBinding.instance.lifecycleState == null ||
        WidgetsBinding.instance.lifecycleState == AppLifecycleState.resumed;
    if (_hasVideoToggle && widget.videoVisible) {
      _scheduleVideoCoachmark();
    }
  }

  @override
  void didUpdateWidget(covariant ChessBoardBottomNavBar oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.isActivePage &&
        !widget.isActivePage &&
        widget.coachingGameId != null) {
      final coach = ref.read(
        streamScrollCoachingProvider(widget.coachingGameId!),
      );
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted && !widget.isActivePage) coach.setActive(false);
      });
    }
    if (!_canShowCoachmark(_restoringVideo)) {
      _hideVideoCoachmark();
    }
    final toggleAppeared = oldWidget.onVideoToggle == null;
    final becameActive = !oldWidget.isActivePage;
    final streamOpened = widget.videoVisible && !oldWidget.videoVisible;
    final gameChanged = widget.gameIndex != oldWidget.gameIndex;
    if (widget.videoVisible &&
        (toggleAppeared || becameActive || streamOpened || gameChanged)) {
      _scheduleVideoCoachmark();
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _hintWatch?.cancel();
    _pulseEnd?.cancel();
    _announce?.call(false);
    _coachmarkGeneration++;
    _videoCoachmarkEntry?.remove();
    _videoCoachmarkEntry = null;
    _cameraPulse.dispose();
    super.dispose();
  }

  /// Readers miss the camera switch, so its first live appearance gets one
  /// persistent, anchored hint. Tapping its close button or camera clears it.
  void _scheduleVideoCoachmark({bool restore = false}) {
    if (_videoCoachmarkScheduled || _videoCoachmarkEntry != null) return;
    final tracker = restore ? _restoreTracker : _coachmarkTracker;
    // Seen users must not keep the retry timer (and its frames) alive.
    if (tracker.settled) {
      _hintWatch?.cancel();
      _hintWatch = null;
      return;
    }
    _videoCoachmarkScheduled = true;
    _restoringVideo = restore;
    final generation = ++_coachmarkGeneration;
    WidgetsBinding.instance.scheduleFrame();
    WidgetsBinding.instance.addPostFrameCallback((_) async {
      if (!mounted || generation != _coachmarkGeneration) return;
      if (!_canShowCoachmark(restore)) {
        _videoCoachmarkScheduled = false;
        _hintWatch?.cancel();
        _hintWatch = null;
        return;
      }
      _watchHint();
      final route = ModalRoute.of(context);
      if (!_teachingAllowed) {
        _videoCoachmarkScheduled = false;
        return;
      }
      final claimed = await tracker.claim();
      if (!mounted || generation != _coachmarkGeneration) {
        if (claimed) tracker.release();
        return;
      }
      _videoCoachmarkScheduled = false;
      if (!claimed) {
        _hintWatch?.cancel();
        _hintWatch = null;
        return;
      }
      if (!_canShowCoachmark(restore) ||
          !_teachingAllowed ||
          (route != null && !route.isCurrent)) {
        if (claimed) tracker.release();
        return;
      }
      final overlay = Overlay.maybeOf(context, rootOverlay: true);
      if (overlay == null) {
        tracker.release();
        return;
      }
      _videoCoachmarkEntry = OverlayEntry(
        builder: (_) => _LiveStreamCoachmark(
          targetKey: _videoToggleTargetKey,
          onClose: _hideVideoCoachmark,
          message: restore
              ? 'Show video here'
              : 'Tap the camera to hide the stream.',
        ),
      );
      _announce?.call(true);
      overlay.insert(_videoCoachmarkEntry!);
      if (!MediaQuery.disableAnimationsOf(context) &&
          !MediaQuery.accessibleNavigationOf(context)) {
        if (restore) {
          _cameraPulse.forward(from: 0);
        } else {
          _cameraPulse.repeat();
          _pulseEnd = Timer(const Duration(milliseconds: 2500), () {
            if (mounted) _cameraPulse.reset();
          });
        }
      }
      setState(() {});
      await tracker.markShown();
    });
  }

  void _hideVideoCoachmark() {
    _coachmarkGeneration++;
    _videoCoachmarkScheduled = false;
    _hintWatch?.cancel();
    _hintWatch = null;
    _pulseEnd?.cancel();
    _pulseEnd = null;
    _announce?.call(false);
    _cameraPulse.reset();
    if (_videoCoachmarkEntry == null) return;
    _videoCoachmarkEntry?.remove();
    _videoCoachmarkEntry = null;
    if (mounted) setState(() {});
  }

  @override
  Widget build(BuildContext context) {
    final contextual = widget.coachingGameId == null
        ? null
        : ref.watch(streamScrollCoachingProvider(widget.coachingGameId!));
    final requested =
        contextual?.pulsing == true &&
        widget.isActivePage &&
        widget.videoVisible;
    if (requested != _contextPulseRequested) {
      _contextPulseRequested = requested;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted) return;
        if (_contextPulseRequested &&
            !MediaQuery.disableAnimationsOf(context) &&
            !MediaQuery.accessibleNavigationOf(context)) {
          _cameraPulse.repeat();
        } else {
          _cameraPulse.reset();
        }
      });
    }
    final buttonCount = widget.showGamebaseButton ? 5 : 4;
    final fullWidth = MediaQuery.of(context).size.width;

    // Tablet-specific layout calculations
    final isTablet = ResponsiveHelper.isTablet;
    final isTabletLandscape = isTablet && ResponsiveHelper.isLandscape;
    final isTabletPortrait = isTablet && !ResponsiveHelper.isLandscape;

    // Calculate content width based on orientation
    // Portrait: Match the body content width (85% capped at 720)
    // Landscape: Use full width but with refined max button sizes
    double contentWidth;
    if (isTabletPortrait) {
      contentWidth = math.min(fullWidth * 0.85, 720.0);
    } else if (isTabletLandscape) {
      // In landscape, constrain to a comfortable max width
      contentWidth = math.min(fullWidth, 800.0);
    } else {
      contentWidth = fullWidth;
    }

    // Button sizing with tablet refinements
    final rawButtonWidth = contentWidth / buttonCount;
    // On tablets, limit individual button width for better touch targets
    final buttonWidth = isTablet
        ? math.min(rawButtonWidth, 140.0)
        : rawButtonWidth;
    final barHeight = isTablet
        ? kBottomNavigationBarHeight + 14.0
        : kBottomNavigationBarHeight;

    // Only the depth number shows. The tracker re-emits on every engine
    // report to refresh its timestamp (the eval watchdog reads it), which
    // rebuilt this bar on each one.
    final gaugeDepth = ref.watch(
      engineDepthStatusProvider.select((s) => s?.progress.depth),
    );

    // Check if user wants to see depth overlay
    final engineSettings = ref.watch(engineSettingsProviderNew).valueOrNull;
    final showDepthOverlay = engineSettings?.showDepthOverlay ?? true;
    // Toby has no search depth and never reports one. With Toby chosen the
    // overlay shows only when Stockfish is actually searching (threats mode,
    // or a position Toby cannot read), never the loading dots for a Toby read.
    final usesToby = widget.usesToby;

    // Format depth text like "D:12"; show "..." while loading if overlay is enabled
    String? depthText;
    if (showDepthOverlay) {
      if (gaugeDepth != null) {
        depthText = 'D:${gaugeDepth.clamp(0, 99).toString().padLeft(2, '0')}';
      } else if (!usesToby) {
        depthText = '...';
      }
    }

    // Build the navigation buttons row
    final buttonsRow = Row(
      mainAxisSize: isTablet ? MainAxisSize.min : MainAxisSize.max,
      mainAxisAlignment: MainAxisAlignment.center,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        // Gamebase Explorer Toggle (only shown when showGamebaseButton is true)
        if (widget.showGamebaseButton)
          DiscoveryDotAnchor(
            id: 'board.bar.explorer',
            alignment: Alignment.center,
            offset: const Offset(14, -14),
            child: ChessSvgBottomNavbar(
              key: e2eKey(E2eIds.boardGamebaseToggle),
              width: buttonWidth,
              svgPath: SvgAsset.libraryNavIcon,
              onPressed: widget.onGamebaseToggle,
              isActive: widget.isGamebaseActive,
            ),
          ),

        // Computer/Engine Analysis Toggle Button
        DiscoveryDotAnchor(
          id: 'board.bar.engine',
          alignment: Alignment.center,
          offset: const Offset(14, -14),
          child: ChessSvgBottomNavbar(
            key: e2eKey(E2eIds.boardEngineToggle),
            width: buttonWidth,
            svgPath: SvgAsset.laptop,
            onPressed: widget.toggleEngineVisibility,
            onLongPress: widget.onEngineSettingsLongPress,
            isActive: widget.showEngineAnalysis,
            depthText: widget.showEngineAnalysis && widget.showEngineDepth
                ? depthText
                : null,
          ),
        ),

        // Events with streams expose video here and board swap in the menu.
        if (widget.onVideoToggle != null)
          SizedBox(
            key: _videoToggleTargetKey,
            width: buttonWidth,
            child: Tooltip(
              message: widget.videoVisible
                  ? 'Turn off the live stream'
                  : 'Turn on the live stream',
              // The bar sits at the screen edge, so the bubble must open up.
              preferBelow: false,
              showDuration: const Duration(seconds: 4),
              // Match the high-contrast coachmark over the dark board bar.
              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
              decoration: BoxDecoration(
                // Inverse ink capsule: white over the dark bar, ink over paper.
                color: context.colors.surfaceInverse,
                // Light: the ink capsule already clears mint paper by ~15:1,
                // so it only needs a tight ink-tinted contact shadow and the
                // 4px house radius. Dark keeps the shipped coachmark lift.
                borderRadius: BorderRadius.circular(
                  context.isLightTheme ? 4 : 12,
                ),
                boxShadow: [
                  context.isLightTheme
                      ? BoxShadow(
                          color: context.colors.shadow,
                          blurRadius: 2,
                          offset: const Offset(0, 1),
                        )
                      : BoxShadow(
                          color: Colors.black.withValues(alpha: 0.35),
                          blurRadius: 12,
                          offset: const Offset(0, 4),
                        ),
                ],
              ),
              textStyle: AppTypography.textSmSemiBold.copyWith(
                color: context.isLightTheme
                    ? context.colors.textInverse
                    : kBackgroundColor,
              ),
              child: IconButton(
                key: const ValueKey('board_video_toggle'),
                // No default 8 pt padding: on a tablet the glyph is taller than
                // the bar's row minus that padding, which pushed it ~4 pt
                // under the other icons.
                padding: EdgeInsets.zero,
                iconSize: 28.sp,
                onPressed: () {
                  Tooltip.dismissAllToolTips();
                  _hideVideoCoachmark();
                  contextual?.dismiss();
                  widget.onVideoToggle?.call();
                },
                icon: ScaleTransition(
                  key: const ValueKey('video_camera_pulse'),
                  scale: _cameraScale,
                  child: Icon(
                    widget.videoVisible
                        ? Icons.videocam_off_outlined
                        : Icons.videocam_outlined,
                    // Material camera glyphs have more inset than the SVG controls.
                    size: 28.sp,
                    color: _videoCoachmarkEntry != null || requested
                        ? context.colors.accentText
                        : context.colors.iconPrimary,
                  ),
                ),
              ),
            ),
          )
        else if (widget.onAddVideo case final addVideo?)
          // The camera toggle's own button, glyph family, size and ink, with
          // a + in the camera: one icon whether a game has a video or not.
          SizedBox(
            width: buttonWidth,
            child: Semantics(
              button: true,
              label: 'Add a video',
              excludeSemantics: true,
              onTap: addVideo,
              child: GestureDetector(
                onLongPress: addVideo,
                child: IconButton(
                  key: const ValueKey('board_add_video'),
                  // As the toggle above: centred with the other icons.
                  padding: EdgeInsets.zero,
                  iconSize: 28.sp,
                  onPressed: addVideo,
                  icon: Icon(
                    Icons.video_call_outlined,
                    size: 28.sp,
                    color: context.colors.iconPrimary,
                  ),
                ),
              ),
            ),
          )
        else
          ChessSvgBottomNavbar(
            key: e2eKey(E2eIds.boardFlip),
            width: buttonWidth,
            svgPath: SvgAsset.refresh,
            onPressed: widget.onFlip,
          ),
        ChessSvgBottomNavbarWithLongPress(
          key: e2eKey(E2eIds.boardMoveBack),
          svgPath: SvgAsset.left_arrow,
          width: buttonWidth,
          onPressed: widget.canMoveBackward ? widget.onLeftMove : null,
          onLongPressStart: widget.onLongPressBackwardStart,
          onLongPressEnd: widget.onLongPressBackwardEnd,
        ),

        ChessSvgBottomNavbarWithLongPress(
          key: e2eKey(E2eIds.boardMoveForward),
          svgPath: SvgAsset.right_arrow,
          width: buttonWidth,
          onPressed: widget.canMoveForward ? widget.onRightMove : null,
          onLongPressStart: widget.onLongPressForwardStart,
          onLongPressEnd: widget.onLongPressForwardEnd,
          showBadge: widget.showUnseenMoveBadge,
        ),
      ],
    );

    // Subtle translucency only while the explorer panel is open — enough to
    // hint that more games sit under the bar, without washing out the chrome.
    const explorerBarAlpha = 0.86;
    final barColor = widget.explorerPanelVisible
        ? context.colors.background.withValues(alpha: explorerBarAlpha)
        : context.colors.background;
    final tabletSurface = widget.explorerPanelVisible
        ? context.colors.surface.withValues(alpha: explorerBarAlpha)
        : context.colors.surface;

    // Tablet-refined container with subtle top border
    final bar = Container(
      width: fullWidth,
      decoration: BoxDecoration(
        color: barColor,
        // Add subtle top border for visual separation on tablets
        border: isTablet
            ? Border(
                top: BorderSide(
                  color: context.isLightTheme
                      ? context.colors.divider
                      : Colors.white.withValues(alpha: 0.06),
                  width: 1,
                ),
              )
            : null,
      ),
      child: SafeArea(
        top: false,
        child: SizedBox(
          height: barHeight,
          child: Center(
            child: isTablet
                // Tablet: Container with refined styling
                ? Container(
                    height: barHeight - 12,
                    decoration: BoxDecoration(
                      color: tabletSurface,
                      borderRadius: BorderRadius.circular(12),
                    ),
                    margin: EdgeInsets.symmetric(vertical: 4),
                    padding: EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                    child: buttonsRow,
                  )
                // Phone: Full width row
                : SizedBox(width: contentWidth, child: buttonsRow),
          ),
        ),
      ),
    );

    // Bottom nav always stays put so explorer game-card focus arrows remain
    // usable while browsing inline games (games expand covers PV + table instead).
    return BoardArrowKeyShortcuts(
      isActivePage: widget.isActivePage,
      // The same enabled tap callbacks the two arrow buttons above get.
      onPrevious: widget.canMoveBackward ? widget.onLeftMove : null,
      onNext: widget.canMoveForward ? widget.onRightMove : null,
      child: isTabletLandscape
          ? GestureDetector(
              // Absorb horizontal drags so taps in the bottom bar don't trigger
              // the parent PageView on tablet landscape.
              onHorizontalDragStart: (_) {},
              onHorizontalDragUpdate: (_) {},
              onHorizontalDragEnd: (_) {},
              behavior: HitTestBehavior.opaque,
              child: bar,
            )
          : bar,
    );
  }
}

class _LiveStreamCoachmark extends StatelessWidget {
  const _LiveStreamCoachmark({
    required this.targetKey,
    required this.onClose,
    required this.message,
  });

  final GlobalKey targetKey;
  final VoidCallback onClose;
  final String message;

  @override
  Widget build(BuildContext context) {
    // Light: the ink capsule, same as the camera tooltip; dark unchanged.
    final isLight = context.isLightTheme;
    final fill = isLight ? context.colors.surfaceInverse : kBlack3Color;
    final ink = isLight ? context.colors.textInverse : kWhiteColor;
    final screenWidth = MediaQuery.sizeOf(context).width;
    final screenHeight = MediaQuery.sizeOf(context).height;
    final popupWidth = math.min(screenWidth - 32, 380.0);
    final targetBox =
        targetKey.currentContext?.findRenderObject() as RenderBox?;
    final overlayBox =
        Overlay.of(context, rootOverlay: true).context.findRenderObject()
            as RenderBox;
    final targetTop = targetBox == null
        ? screenHeight
        : overlayBox.globalToLocal(targetBox.localToGlobal(Offset.zero)).dy;
    final targetCenterX = targetBox == null
        ? screenWidth / 2
        : overlayBox
              .globalToLocal(
                targetBox.localToGlobal(Offset(targetBox.size.width / 2, 0)),
              )
              .dx;
    final centeredLeft = targetCenterX - popupWidth / 2;
    final clampedLeft = centeredLeft.clamp(16.0, screenWidth - popupWidth - 16);
    final arrowLeft = (targetCenterX - clampedLeft - 8).clamp(
      0.0,
      popupWidth - 16,
    );
    return Positioned.fill(
      child: Stack(
        children: [
          Positioned(
            left: clampedLeft,
            bottom: screenHeight - targetTop + 6,
            width: popupWidth,
            child: Material(
              color: Colors.transparent,
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Container(
                    key: const ValueKey('live_stream_toggle_coachmark'),
                    padding: const EdgeInsets.fromLTRB(18, 12, 8, 12),
                    decoration: BoxDecoration(
                      color: fill,
                      borderRadius: BorderRadius.circular(14),
                      boxShadow: [
                        isLight
                            ? BoxShadow(
                                color: context.colors.shadow,
                                blurRadius: 2,
                                offset: const Offset(0, 1),
                              )
                            : BoxShadow(
                                color: Colors.black.withValues(alpha: 0.35),
                                blurRadius: 12,
                                offset: const Offset(0, 4),
                              ),
                      ],
                    ),
                    child: Row(
                      children: [
                        Expanded(
                          child: Text(
                            message,
                            textAlign: TextAlign.left,
                            style: AppTypography.textSmSemiBold.copyWith(
                              color: ink,
                            ),
                          ),
                        ),
                        const SizedBox(width: 8),
                        IconButton(
                          key: const ValueKey('close_live_stream_coachmark'),
                          onPressed: onClose,
                          tooltip: 'Close',
                          visualDensity: VisualDensity.compact,
                          constraints: const BoxConstraints(
                            minWidth: 36,
                            minHeight: 36,
                          ),
                          padding: EdgeInsets.zero,
                          icon: Icon(Icons.close, size: 19, color: ink),
                        ),
                      ],
                    ),
                  ),
                  SizedBox(
                    height: 8,
                    child: Stack(
                      children: [
                        Positioned(
                          left: arrowLeft,
                          child: CustomPaint(
                            key: const ValueKey(
                              'live_stream_toggle_coachmark_arrow',
                            ),
                            size: const Size(16, 8),
                            painter: _DownArrowPainter(fill),
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _DownArrowPainter extends CustomPainter {
  const _DownArrowPainter(this.color);

  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    final path = Path()
      ..moveTo(0, 0)
      ..lineTo(size.width, 0)
      ..lineTo(size.width / 2, size.height)
      ..close();
    canvas.drawPath(path, Paint()..color = color);
  }

  @override
  bool shouldRepaint(covariant _DownArrowPainter oldDelegate) =>
      oldDelegate.color != color;
}
