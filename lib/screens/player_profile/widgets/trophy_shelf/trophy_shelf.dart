import 'dart:async';
import 'dart:math' as math;

import 'package:chessever2/repository/supabase/player_trophies/player_trophies.dart';
import 'package:chessever2/repository/supabase/player_trophies/player_trophies_provider.dart';
import 'package:chessever2/screens/player_profile/widgets/trophy_shelf/trophy_detail.dart';
import 'package:chessever2/screens/player_profile/widgets/trophy_shelf/trophy_lottie.dart';
import 'package:chessever2/screens/player_profile/widgets/trophy_shelf/trophy_plank.dart';
import 'package:chessever2/theme/app_colors.dart';
import 'package:chessever2/utils/app_typography.dart';
import 'package:chessever2/utils/responsive_helper.dart';
import 'package:chessever2/widgets/smooth_bottom_sheet.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart' show ScrollCacheExtent;
import 'package:heroine/heroine.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:lottie/lottie.dart';
import 'package:motor/motor.dart';

/// The player's trophy shelf on the About page. Shows nothing while loading,
/// when the player has no trophies, or when the read fails.
class PlayerTrophyShelfCard extends ConsumerStatefulWidget {
  const PlayerTrophyShelfCard({
    super.key,
    required this.fideId,
    this.padding = EdgeInsets.zero,
    this.animateOnFirstMount = false,
  });

  final int fideId;
  final EdgeInsetsGeometry padding;

  /// Forces a smooth [SizeTransition] when mounted post-first-frame (for
  /// example after biography resolution), even if trophies were already warm.
  final bool animateOnFirstMount;

  @override
  ConsumerState<PlayerTrophyShelfCard> createState() =>
      _PlayerTrophyShelfCardState();
}

class _PlayerTrophyShelfCardState extends ConsumerState<PlayerTrophyShelfCard>
    with TickerProviderStateMixin {
  late final SingleMotionController _reveal;
  final GlobalKey _shelfKey = GlobalKey();
  bool _contentShown = false;
  bool _showImmediately = false;

  Timer? _glintTimer;
  Timer? _glintClearTimer;
  final ValueNotifier<int?> _glintIndex = ValueNotifier<int?>(null);
  int _glintCursor = 0;
  int _animatedCount = 0;
  ScrollPosition? _scrollPosition;

  @override
  void initState() {
    super.initState();
    _reveal = SingleMotionController(
      vsync: this,
      motion: const CupertinoMotion.snappy(),
      initialValue: 0,
    );
    if (!widget.animateOnFirstMount && widget.fideId > 0) {
      final existing = ref.read(playerTrophiesProvider(widget.fideId));
      _showImmediately = existing.valueOrNull?.trophies.isNotEmpty == true;
    }
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final position = Scrollable.maybeOf(context)?.position;
    if (!identical(position, _scrollPosition)) {
      _scrollPosition?.removeListener(_onScroll);
      _scrollPosition = position;
      _scrollPosition?.addListener(_onScroll);
    }
  }

  void _onScroll() {
    if (_glintIndex.value != null && !_isVisible()) {
      _glintClearTimer?.cancel();
      _glintIndex.value = null;
    }
  }

  bool _isVisible() {
    final context = _shelfKey.currentContext;
    if (context == null) return false;
    final renderObject = context.findRenderObject();
    if (renderObject is! RenderBox ||
        !renderObject.attached ||
        !renderObject.hasSize) {
      return false;
    }
    final rect = renderObject.localToGlobal(Offset.zero) & renderObject.size;
    if (rect.isEmpty || !rect.isFinite) return false;
    final screen = Offset.zero & MediaQuery.sizeOf(context);
    return rect.overlaps(screen) &&
        rect.bottom > screen.top &&
        rect.top < screen.bottom &&
        rect.right > screen.left &&
        rect.left < screen.right;
  }

  void _scheduleGlint({
    required bool reduceMotion,
    required int animatedCount,
  }) {
    if (reduceMotion || animatedCount <= 0) {
      _cancelGlint();
      return;
    }
    _glintTimer ??= Timer(const Duration(seconds: 4), () {
      _glintTimer = null;
      _maybeGlint();
    });
  }

  void _maybeGlint() {
    if (!mounted) return;
    final reduceMotion = MediaQuery.maybeDisableAnimationsOf(context) ?? false;
    final routeCurrent = ModalRoute.of(context)?.isCurrent ?? true;
    final lifecycle = WidgetsBinding.instance.lifecycleState;
    final resumed = lifecycle == null || lifecycle == AppLifecycleState.resumed;
    if (!reduceMotion &&
        routeCurrent &&
        resumed &&
        _animatedCount > 0 &&
        _isVisible()) {
      final index = _glintCursor % _animatedCount;
      _glintCursor++;
      _glintIndex.value = index;
      _glintClearTimer?.cancel();
      _glintClearTimer = Timer(const Duration(milliseconds: 1300), () {
        if (mounted) _glintIndex.value = null;
      });
    }
    _scheduleGlint(reduceMotion: reduceMotion, animatedCount: _animatedCount);
  }

  void _cancelGlint() {
    _glintTimer?.cancel();
    _glintTimer = null;
    _glintClearTimer?.cancel();
    _glintClearTimer = null;
    _glintIndex.value = null;
  }

  @override
  void dispose() {
    _scrollPosition?.removeListener(_onScroll);
    _glintTimer?.cancel();
    _glintClearTimer?.cancel();
    _glintIndex.dispose();
    _reveal.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final fideId = widget.fideId;
    if (fideId <= 0) return const SizedBox.shrink();
    final shelf = ref.watch(playerTrophiesProvider(fideId)).valueOrNull;
    if (shelf == null || shelf.trophies.isEmpty) {
      _cancelGlint();
      return const SizedBox.shrink();
    }

    final reduceMotion = MediaQuery.maybeDisableAnimationsOf(context) ?? false;
    if (!_contentShown) {
      _contentShown = true;
      if (_showImmediately || reduceMotion) {
        _reveal.value = 1;
      } else {
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (mounted) _reveal.animateTo(1);
        });
      }
    } else if (reduceMotion && _reveal.value < 1) {
      _reveal.value = 1;
    }

    final sorted = shelf.sortedTrophies;
    final shown = sorted.take(12).toList(growable: false);
    _animatedCount = math.min(8, shown.length);
    _scheduleGlint(reduceMotion: reduceMotion, animatedCount: _animatedCount);

    final itemWidth = ResponsiveHelper.adaptive(phone: 72.w, tablet: 84.0);
    final artHeight = itemWidth * 280 / 240;
    final plankHeight = ResponsiveHelper.adaptive(phone: 12.0, tablet: 12.0);
    final spacing = 6.w;
    final isLight = context.isLightTheme;
    final sidePadding = 18.sp;

    final card = Padding(
      padding: widget.padding,
      child: Container(
        key: _shelfKey,
        width: double.infinity,
        decoration: BoxDecoration(
          color: context.colors.surface,
          borderRadius: BorderRadius.circular(14.br),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Padding(
              padding: EdgeInsets.fromLTRB(sidePadding, 18.sp, sidePadding, 0),
              child: _ShelfHeader(
                title: 'Trophies',
                counts: shelf.counts,
                countLabel: shelf.countLabel,
                showSeeAll: sorted.length > 12,
                onSeeAll: () =>
                    showAllTrophiesSheet(context, shelf: shelf, fideId: fideId),
              ),
            ),
            SizedBox(height: 14.h),
            _ShelfBoard(
              trophies: shown,
              animatedCount: _animatedCount,
              glintListenable: _glintIndex,
              reduceMotion: reduceMotion,
              itemWidth: itemWidth,
              artHeight: artHeight,
              plankHeight: plankHeight,
              spacing: spacing,
              sidePadding: sidePadding,
              bottomPadding: 18.sp,
              fideId: fideId,
              isLight: isLight,
              onOpen: (trophy, heroTag, from) => showTrophyDetail(
                context,
                trophy: trophy,
                heroTag: heroTag,
                from: from,
              ),
            ),
          ],
        ),
      ),
    );

    if (_showImmediately || reduceMotion) return card;
    return SizeTransition(
      sizeFactor: _reveal,
      alignment: Alignment.topCenter,
      child: card,
    );
  }
}

class _ShelfHeader extends StatelessWidget {
  const _ShelfHeader({
    required this.title,
    required this.counts,
    required this.countLabel,
    required this.showSeeAll,
    required this.onSeeAll,
  });

  final String title;
  final PlayerTrophyCounts counts;
  final String countLabel;
  final bool showSeeAll;
  final VoidCallback onSeeAll;

  @override
  Widget build(BuildContext context) {
    return Row(
      crossAxisAlignment: CrossAxisAlignment.center,
      children: [
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Semantics(
                header: true,
                child: Text(
                  title,
                  style: AppTypography.textMdBold.copyWith(
                    color: context.colors.textPrimary,
                  ),
                ),
              ),
              if (counts.nonEmptyTiers.isNotEmpty || countLabel.isNotEmpty)
                Padding(
                  padding: EdgeInsets.only(top: 3.h),
                  child: _TrophyTierSummary(
                    counts: counts,
                    fallbackLabel: countLabel,
                  ),
                ),
            ],
          ),
        ),
        if (showSeeAll) ...[
          SizedBox(width: 8.w),
          TextButton(
            onPressed: onSeeAll,
            style: TextButton.styleFrom(
              foregroundColor: context.colors.accentText,
              minimumSize: const Size(44, 44),
              // The words end where the plank does.
              alignment: Alignment.centerRight,
              padding: EdgeInsets.only(left: 12.sp),
              tapTargetSize: MaterialTapTargetSize.shrinkWrap,
              textStyle: AppTypography.textSmMedium,
            ),
            child: const Text('See all'),
          ),
        ],
      ],
    );
  }
}

class _TrophyTierSummary extends StatelessWidget {
  const _TrophyTierSummary({required this.counts, required this.fallbackLabel});

  final PlayerTrophyCounts counts;
  final String fallbackLabel;

  @override
  Widget build(BuildContext context) {
    final tiers = counts.nonEmptyTiers;
    if (tiers.isEmpty) {
      if (fallbackLabel.isEmpty) return const SizedBox.shrink();
      return Text(
        fallbackLabel,
        style: AppTypography.textXsRegular.copyWith(
          color: context.colors.textSecondary,
        ),
      );
    }

    final isLight = context.isLightTheme;
    final semanticsLabel = [
      for (final tier in tiers) '${counts.countForTier(tier)} ${tier.label}',
    ].join(', ');
    final dotSize = 7.w;
    final textStyle = AppTypography.textXsMedium.copyWith(
      color: context.colors.textSecondary,
      fontFeatures: const [FontFeature.tabularFigures()],
    );

    return Semantics(
      label: semanticsLabel,
      excludeSemantics: true,
      child: Wrap(
        spacing: 10.w,
        runSpacing: 4.h,
        crossAxisAlignment: WrapCrossAlignment.center,
        children: [
          for (final tier in tiers)
            Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Container(
                  width: dotSize,
                  height: dotSize,
                  decoration: BoxDecoration(
                    shape: BoxShape.circle,
                    color: TrophyTierStyle.of(tier, isLight: isLight).dotColor,
                  ),
                ),
                SizedBox(width: 4.w),
                Text(
                  '${counts.countForTier(tier)} ${tier.label}',
                  style: textStyle,
                ),
              ],
            ),
        ],
      ),
    );
  }
}

class _ShelfBoard extends StatefulWidget {
  const _ShelfBoard({
    required this.trophies,
    required this.animatedCount,
    required this.glintListenable,
    required this.reduceMotion,
    required this.itemWidth,
    required this.artHeight,
    required this.plankHeight,
    required this.spacing,
    required this.sidePadding,
    required this.bottomPadding,
    required this.fideId,
    required this.isLight,
    required this.onOpen,
  });

  final List<PlayerTrophy> trophies;
  final int animatedCount;
  final ValueListenable<int?> glintListenable;
  final bool reduceMotion;
  final double itemWidth;
  final double artHeight;
  final double plankHeight;
  final double spacing;
  final double sidePadding;
  final double bottomPadding;
  final int fideId;
  final bool isLight;
  final void Function(PlayerTrophy trophy, String heroTag, String from) onOpen;

  @override
  State<_ShelfBoard> createState() => _ShelfBoardState();
}

class _ShelfBoardState extends State<_ShelfBoard> {
  final ScrollController _controller = ScrollController();
  final ValueNotifier<({bool left, bool right})> _edges =
      ValueNotifier<({bool left, bool right})>((left: false, right: false));

  @override
  void initState() {
    super.initState();
    _controller.addListener(_syncEdges);
  }

  @override
  void didUpdateWidget(covariant _ShelfBoard oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.trophies.length != widget.trophies.length) {
      WidgetsBinding.instance.addPostFrameCallback((_) => _syncEdges());
    }
  }

  @override
  void dispose() {
    _controller.removeListener(_syncEdges);
    _controller.dispose();
    _edges.dispose();
    super.dispose();
  }

  double get _contentWidth =>
      widget.trophies.length * widget.itemWidth +
      math.max(0, widget.trophies.length - 1) * widget.spacing;

  ({bool left, bool right}) _edgesFor(ScrollMetrics metrics, double viewWidth) {
    final pixels = metrics.pixels;
    final canLeft = pixels > 0.5;
    final canRight = pixels + viewWidth < _contentWidth - 0.5;
    return (left: canLeft, right: canRight);
  }

  double _viewportWidth = 0;

  void _syncEdges() {
    if (!mounted || !_controller.hasClients) return;
    _updateEdges(_edgesFor(_controller.position, _viewportWidth));
  }

  void _updateEdges(({bool left, bool right}) next) {
    final current = _edges.value;
    if (next.left != current.left || next.right != current.right) {
      _edges.value = next;
    }
  }

  Widget _buildItem(int index) {
    final trophy = widget.trophies[index];
    final heroTag = 'trophy_shelf_${widget.fideId}_${trophy.id}';
    final key = ValueKey(
      '${trophy.id}|${trophy.assetPath}|${trophy.artUrl ?? ''}',
    );
    final animate = index < widget.animatedCount;
    if (!animate || widget.reduceMotion) {
      return TrophyShelfItem(
        key: key,
        trophy: trophy,
        width: widget.itemWidth,
        artHeight: widget.artHeight,
        plankHeight: widget.plankHeight,
        animate: animate,
        glint: false,
        reduceMotion: widget.reduceMotion,
        heroTag: heroTag,
        onOpen: () => widget.onOpen(trophy, heroTag, 'shelf'),
      );
    }
    return ValueListenableBuilder<int?>(
      key: key,
      valueListenable: widget.glintListenable,
      builder: (context, glintingIndex, _) => TrophyShelfItem(
        trophy: trophy,
        width: widget.itemWidth,
        artHeight: widget.artHeight,
        plankHeight: widget.plankHeight,
        animate: true,
        glint: glintingIndex == index,
        reduceMotion: widget.reduceMotion,
        heroTag: heroTag,
        onOpen: () => widget.onOpen(trophy, heroTag, 'shelf'),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final trophies = widget.trophies;
    final contentWidth = _contentWidth;
    final overlap = widget.artHeight * TrophyPlankPainter.artBaseInsetFraction;
    final surface = context.colors.surface;
    final plank = Positioned(
      left: 0,
      right: 0,
      top: widget.artHeight - overlap,
      height: widget.plankHeight,
      child: RepaintBoundary(
        child: CustomPaint(
          painter: TrophyPlankPainter(isLight: widget.isLight),
        ),
      ),
    );
    return LayoutBuilder(
      builder: (context, constraints) {
        final maxWidth = constraints.maxWidth;
        final viewWidth = math.max(0.0, maxWidth - widget.sidePadding * 2);
        _viewportWidth = viewWidth;
        final fits = contentWidth <= viewWidth - 2;
        if (fits) {
          return Padding(
            padding: EdgeInsets.fromLTRB(
              widget.sidePadding,
              0,
              widget.sidePadding,
              widget.bottomPadding,
            ),
            child: Stack(
              children: [
                plank,
                Center(
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    crossAxisAlignment: CrossAxisAlignment.end,
                    children: [
                      for (var i = 0; i < trophies.length; i++) ...[
                        if (i > 0) SizedBox(width: widget.spacing),
                        _buildItem(i),
                      ],
                    ],
                  ),
                ),
              ],
            ),
          );
        }

        final initialEdges = _controller.hasClients
            ? _edgesFor(_controller.position, viewWidth)
            : (left: false, right: contentWidth > viewWidth - 0.5);
        _updateEdges(initialEdges);

        final labelHeight = math.max(
          22.0,
          MediaQuery.textScalerOf(context).scale(16.0) + 6.0,
        );
        final listHeight =
            widget.artHeight +
            (widget.plankHeight - overlap) +
            4.h +
            labelHeight +
            widget.bottomPadding;
        final fadeWidth = math.min(30.0, viewWidth * 0.14);

        final board = Stack(
          children: [
            plank,
            SizedBox(
              height: listHeight,
              child: NotificationListener<ScrollMetricsNotification>(
                onNotification: (notification) {
                  if (notification.depth == 0) {
                    _updateEdges(_edgesFor(notification.metrics, viewWidth));
                  }
                  return false;
                },
                child: ListView.separated(
                  controller: _controller,
                  scrollDirection: Axis.horizontal,
                  physics: const BouncingScrollPhysics(),
                  scrollCacheExtent: ScrollCacheExtent.pixels(
                    widget.itemWidth * 2,
                  ),
                  padding: EdgeInsets.only(bottom: widget.bottomPadding),
                  itemCount: trophies.length,
                  separatorBuilder: (_, _) => SizedBox(width: widget.spacing),
                  itemBuilder: (_, i) => Align(
                    alignment: Alignment.topCenter,
                    child: _buildItem(i),
                  ),
                ),
              ),
            ),
            if (fadeWidth > 0)
              Positioned.fill(
                child: IgnorePointer(
                  child: ValueListenableBuilder<({bool left, bool right})>(
                    valueListenable: _edges,
                    builder: (context, edges, _) => Stack(
                      children: [
                        if (edges.left)
                          Positioned(
                            left: 0,
                            top: 0,
                            bottom: 0,
                            width: fadeWidth,
                            child: DecoratedBox(
                              decoration: BoxDecoration(
                                gradient: LinearGradient(
                                  begin: Alignment.centerLeft,
                                  end: Alignment.centerRight,
                                  colors: [
                                    surface,
                                    surface.withValues(alpha: 0),
                                  ],
                                ),
                              ),
                            ),
                          ),
                        if (edges.right)
                          Positioned(
                            right: 0,
                            top: 0,
                            bottom: 0,
                            width: fadeWidth,
                            child: DecoratedBox(
                              decoration: BoxDecoration(
                                gradient: LinearGradient(
                                  begin: Alignment.centerRight,
                                  end: Alignment.centerLeft,
                                  colors: [
                                    surface,
                                    surface.withValues(alpha: 0),
                                  ],
                                ),
                              ),
                            ),
                          ),
                      ],
                    ),
                  ),
                ),
              ),
          ],
        );

        return Padding(
          padding: EdgeInsets.symmetric(horizontal: widget.sidePadding),
          child: board,
        );
      },
    );
  }
}

/// One trophy standing on a shelf plank. Its art rests at the front view in
/// the middle of the "turn" marker and glints occasionally when [glint] is
/// true. The year sits under the plank under the trophy.
class TrophyShelfItem extends StatefulWidget {
  const TrophyShelfItem({
    super.key,
    required this.trophy,
    required this.width,
    required this.artHeight,
    required this.plankHeight,
    required this.animate,
    required this.glint,
    required this.reduceMotion,
    required this.heroTag,
    required this.onOpen,
  });

  final PlayerTrophy trophy;
  final double width;
  final double artHeight;
  final double plankHeight;
  final bool animate;
  final bool glint;
  final bool reduceMotion;
  final String heroTag;
  final VoidCallback onOpen;

  @override
  State<TrophyShelfItem> createState() => _TrophyShelfItemState();
}

class _TrophyShelfItemState extends State<TrophyShelfItem>
    with SingleTickerProviderStateMixin {
  LottieComposition? _composition;
  TrophyMarkers? _markers;
  AnimationController? _controller;
  bool _failed = false;
  bool _glinting = false;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    final cached = TrophyLottieCache.peek(widget.trophy);
    if (cached != null) _apply(cached);
    await for (final art in TrophyLottieCache.artFor(widget.trophy)) {
      if (!mounted) return;
      if (identical(art, _composition) && art != null) continue;
      setState(() {
        if (art != null) {
          _apply(art);
        } else if (_composition == null) {
          _failed = true;
        }
      });
    }
  }

  void _apply(LottieComposition composition) {
    _composition = composition;
    _markers = TrophyMarkers.fromComposition(composition);
    if (widget.animate) {
      _controller ??= AnimationController(vsync: this);
      _controller!.duration = composition.duration;
      _controller!.value = _markers!.restProgress;
    }
    if (widget.glint && !widget.reduceMotion) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) _playGlint();
      });
    }
  }

  @override
  void didUpdateWidget(covariant TrophyShelfItem oldWidget) {
    super.didUpdateWidget(oldWidget);
    final start = widget.glint && !oldWidget.glint;
    final stop =
        (!widget.glint && oldWidget.glint) ||
        (widget.reduceMotion && !oldWidget.reduceMotion);
    if (!start && !stop) return;
    // Moving the controller redraws the artwork below, which may not be asked
    // for while this build runs.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      if (widget.glint && !widget.reduceMotion) {
        _playGlint();
      } else {
        _controller?.stop();
        _glinting = false;
        if (_controller != null && _markers != null) {
          _controller!.value = _markers!.restProgress;
        }
      }
    });
  }

  void _playGlint() {
    final composition = _composition;
    final markers = _markers;
    final controller = _controller;
    if (composition == null ||
        markers == null ||
        controller == null ||
        widget.reduceMotion ||
        !widget.animate ||
        _glinting) {
      return;
    }
    _glinting = true;
    controller.stop();
    controller.value = markers.glintStart;
    controller
        .animateTo(
          markers.glintEnd,
          duration: TrophyMarkers.segmentDuration(
            composition,
            markers.glintStart,
            markers.glintEnd,
          ),
          curve: Curves.easeInOut,
        )
        .whenCompleteOrCancel(() {
          _glinting = false;
          if (mounted && _controller != null && _markers != null) {
            _controller!.value = _markers!.restProgress;
          }
        });
  }

  @override
  void dispose() {
    _controller?.dispose();
    super.dispose();
  }

  Widget _buildArt() {
    final composition = _composition;
    final markers = _markers;
    if (composition != null && markers != null) {
      final Animation<double> progress = widget.animate && _controller != null
          ? _controller!
          : AlwaysStoppedAnimation<double>(markers.restProgress);
      return TrophyLottieFrame(
        composition: composition,
        progress: progress,
        width: widget.width,
        height: widget.artHeight,
      );
    }
    if (_failed) {
      return TrophyArtFallback(
        trophy: widget.trophy,
        width: widget.width,
        height: widget.artHeight,
      );
    }
    return SizedBox(width: widget.width, height: widget.artHeight);
  }

  @override
  Widget build(BuildContext context) {
    final isLight = context.isLightTheme;
    final shadowColor = Colors.black.withValues(alpha: isLight ? 0.24 : 0.50);
    final overlap = widget.artHeight * TrophyPlankPainter.artBaseInsetFraction;
    final year = widget.trophy.yearLabel;
    final shortBadge = widget.trophy.shortMedalBadge;
    return Semantics(
      button: true,
      label: widget.trophy.semanticsLabel,
      excludeSemantics: true,
      onTap: widget.onOpen,
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: widget.onOpen,
        onLongPress: widget.onOpen,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            SizedBox(
              width: widget.width,
              height: widget.artHeight,
              child: Stack(
                clipBehavior: Clip.none,
                alignment: Alignment.bottomCenter,
                children: [
                  Positioned(
                    bottom: overlap - 3.5,
                    child: IgnorePointer(
                      child: Container(
                        width: widget.width * 0.62,
                        height: 7,
                        decoration: BoxDecoration(
                          borderRadius: BorderRadius.all(
                            Radius.elliptical(widget.width * 0.29, 3.5),
                          ),
                          gradient: RadialGradient(
                            colors: [
                              shadowColor,
                              shadowColor.withValues(alpha: 0),
                            ],
                          ),
                        ),
                      ),
                    ),
                  ),
                  Positioned.fill(
                    child: Heroine(
                      tag: widget.heroTag,
                      motion: widget.reduceMotion
                          ? const Motion.none()
                          : const CupertinoMotion.bouncy(),
                      flightShuttleBuilder: const FadeShuttleBuilder(),
                      child: _buildArt(),
                    ),
                  ),
                ],
              ),
            ),
            SizedBox(height: widget.plankHeight - overlap),
            SizedBox(height: 4.h),
            // The place stands with the year, clear of the artwork.
            SizedBox(
              width: widget.width,
              child: FittedBox(
                fit: BoxFit.scaleDown,
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    if (shortBadge != null) ...[
                      _CompactTierBadge(
                        label: shortBadge,
                        tier: widget.trophy.tier,
                        isLight: isLight,
                      ),
                      if (year.isNotEmpty) SizedBox(width: 4.w),
                    ],
                    Text(
                      year,
                      maxLines: 1,
                      style: AppTypography.textXxsMedium.copyWith(
                        color: context.colors.textSecondary,
                        fontFeatures: const [FontFeature.tabularFigures()],
                      ),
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

class _CompactTierBadge extends StatelessWidget {
  const _CompactTierBadge({
    required this.label,
    required this.tier,
    required this.isLight,
  });

  final String label;
  final PlayerTrophyTier tier;
  final bool isLight;

  @override
  Widget build(BuildContext context) {
    final style = TrophyTierStyle.of(tier, isLight: isLight);
    return Container(
      padding: EdgeInsets.symmetric(horizontal: 4.w, vertical: 1.h),
      decoration: BoxDecoration(
        color: Color.alphaBlend(style.badgeFill, context.colors.surface),
        borderRadius: BorderRadius.circular(5.br),
        border: Border.all(color: style.badgeBorder, width: 0.75),
      ),
      child: Text(
        label,
        maxLines: 1,
        style: AppTypography.textXxsBold.copyWith(
          fontSize: 9.5.f,
          height: 1.15,
          color: style.inkColor,
          fontFeatures: const [FontFeature.tabularFigures()],
        ),
      ),
    );
  }
}

Future<void> showAllTrophiesSheet(
  BuildContext context, {
  required PlayerTrophyShelf shelf,
  required int fideId,
}) {
  final reduceMotion = MediaQuery.maybeDisableAnimationsOf(context) ?? false;
  final localizations = MaterialLocalizations.of(context);
  return Navigator.of(context).push<void>(
    PageRouteBuilder<void>(
      opaque: false,
      barrierColor: glassSheetBarrier(context),
      barrierDismissible: true,
      barrierLabel: localizations.modalBarrierDismissLabel,
      transitionDuration: reduceMotion
          ? Duration.zero
          : const Duration(milliseconds: 280),
      reverseTransitionDuration: reduceMotion
          ? Duration.zero
          : const Duration(milliseconds: 220),
      pageBuilder: (routeContext, animation, secondaryAnimation) {
        return Builder(
          builder: (sheetContext) {
            return _SheetBarrierGuard(
              child: Material(
                type: MaterialType.transparency,
                child: Align(
                  alignment: Alignment.bottomCenter,
                  child: ConstrainedBox(
                    constraints:
                        ResponsiveHelper.bottomSheetConstraints ??
                        const BoxConstraints(),
                    child: SizedBox(
                      width: double.infinity,
                      child: GlassSheet(
                        radius: 16.br,
                        tone: sheetContext.colors.surface,
                        child: ConstrainedBox(
                          constraints: BoxConstraints(
                            maxHeight:
                                MediaQuery.sizeOf(sheetContext).height * 0.86,
                          ),
                          child: _AllTrophiesSheetContent(
                            shelf: shelf,
                            fideId: fideId,
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
              ),
            );
          },
        );
      },
      transitionsBuilder: (context, animation, secondaryAnimation, child) {
        if (reduceMotion) return child;
        final curved = CurvedAnimation(
          parent: animation,
          curve: Curves.easeOutCubic,
          reverseCurve: Curves.easeInCubic,
        );
        return FadeTransition(
          opacity: curved,
          child: SlideTransition(
            position: Tween<Offset>(
              begin: const Offset(0, 0.06),
              end: Offset.zero,
            ).animate(curved),
            child: child,
          ),
        );
      },
    ),
  );
}

class _AllTrophiesSheetContent extends StatefulWidget {
  const _AllTrophiesSheetContent({required this.shelf, required this.fideId});

  final PlayerTrophyShelf shelf;
  final int fideId;

  @override
  State<_AllTrophiesSheetContent> createState() =>
      _AllTrophiesSheetContentState();
}

class _AllTrophiesSheetContentState extends State<_AllTrophiesSheetContent> {
  final ScrollController _scrollController = ScrollController();
  PlayerTrophyTier? _selectedTier;

  @override
  void dispose() {
    _scrollController.dispose();
    super.dispose();
  }

  void _selectTier(PlayerTrophyTier? tier) {
    if (_selectedTier == tier) return;
    setState(() => _selectedTier = tier);
    if (_scrollController.hasClients) {
      _scrollController.jumpTo(0);
    }
  }

  @override
  Widget build(BuildContext context) {
    final itemWidth = ResponsiveHelper.adaptive(phone: 72.w, tablet: 84.0);
    final artHeight = itemWidth * 280 / 240;
    final plankHeight = ResponsiveHelper.adaptive(phone: 12.0, tablet: 12.0);
    final spacing = 6.w;
    final isLight = context.isLightTheme;
    final sheetReduceMotion =
        MediaQuery.maybeDisableAnimationsOf(context) ?? false;

    final allTrophies = widget.shelf.sortedTrophies;
    final loadedCounts = PlayerTrophyCounts.fromTrophies(allTrophies);
    final availableTiers = loadedCounts.nonEmptyTiers;
    final activeTier =
        _selectedTier != null && availableTiers.contains(_selectedTier)
        ? _selectedTier
        : null;
    final visibleTrophies = filterPlayerTrophiesByTier(allTrophies, activeTier);

    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        Padding(
          padding: EdgeInsets.fromLTRB(20.sp, 10.sp, 8.sp, 4.sp),
          child: Row(
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Semantics(
                      header: true,
                      child: Text(
                        'All trophies',
                        style: AppTypography.textMdBold.copyWith(
                          color: context.colors.textPrimary,
                        ),
                      ),
                    ),
                    // With filters under it, they say the same numbers.
                    if (availableTiers.length < 2 &&
                        (widget.shelf.counts.nonEmptyTiers.isNotEmpty ||
                            widget.shelf.countLabel.isNotEmpty))
                      Padding(
                        padding: EdgeInsets.only(top: 3.h),
                        child: _TrophyTierSummary(
                          counts: widget.shelf.counts,
                          fallbackLabel: widget.shelf.countLabel,
                        ),
                      ),
                  ],
                ),
              ),
              IconButton(
                onPressed: () => Navigator.of(context).pop(),
                icon: const Icon(Icons.close_rounded),
                tooltip: 'Close',
                color: context.colors.textSecondary,
              ),
            ],
          ),
        ),
        if (availableTiers.length > 1)
          Align(
            alignment: Alignment.centerLeft,
            child: SingleChildScrollView(
              scrollDirection: Axis.horizontal,
              physics: const BouncingScrollPhysics(),
              padding: EdgeInsets.fromLTRB(20.sp, 0, 20.sp, 14.h),
              child: Row(
                children: [
                  _TrophyFilterChip(
                    label: 'All',
                    count: allTrophies.length,
                    selected: activeTier == null,
                    swatchColor: null,
                    onTap: () => _selectTier(null),
                  ),
                  for (final tier in availableTiers) ...[
                    SizedBox(width: 6.w),
                    _TrophyFilterChip(
                      label: tier.label,
                      count: loadedCounts.countForTier(tier),
                      selected: activeTier == tier,
                      swatchColor: TrophyTierStyle.of(
                        tier,
                        isLight: isLight,
                      ).dotColor,
                      onTap: () => _selectTier(tier),
                    ),
                  ],
                ],
              ),
            ),
          ),
        Flexible(
          child: LayoutBuilder(
            builder: (context, constraints) {
              final usableWidth = constraints.maxWidth - 32.sp;
              final perRow = math.max(
                3,
                (usableWidth / (itemWidth + spacing)).floor(),
              );
              final rows = <List<PlayerTrophy>>[];
              for (var i = 0; i < visibleTrophies.length; i += perRow) {
                rows.add(
                  visibleTrophies.sublist(
                    i,
                    math.min(i + perRow, visibleTrophies.length),
                  ),
                );
              }
              return ListView.builder(
                controller: _scrollController,
                physics: const BouncingScrollPhysics(),
                padding: EdgeInsets.fromLTRB(
                  16.sp,
                  4.sp,
                  16.sp,
                  16.sp + MediaQuery.viewPaddingOf(context).bottom,
                ),
                itemCount: rows.length,
                itemBuilder: (context, index) {
                  final row = rows[index];
                  return Padding(
                    padding: EdgeInsets.only(bottom: 14.h),
                    child: _AllTrophiesRow(
                      trophies: row,
                      perRow: perRow,
                      itemWidth: itemWidth,
                      artHeight: artHeight,
                      plankHeight: plankHeight,
                      spacing: spacing,
                      fideId: widget.fideId,
                      isLight: isLight,
                      reduceMotion: sheetReduceMotion,
                      onOpen: (trophy) => showTrophyDetail(
                        context,
                        trophy: trophy,
                        heroTag: 'trophy_all_${widget.fideId}_${trophy.id}',
                        from: 'all',
                      ),
                    ),
                  );
                },
              );
            },
          ),
        ),
      ],
    );
  }
}

class _TrophyFilterChip extends StatelessWidget {
  const _TrophyFilterChip({
    required this.label,
    required this.count,
    required this.selected,
    required this.swatchColor,
    required this.onTap,
  });

  final String label;
  final int count;
  final bool selected;
  final Color? swatchColor;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final background = selected
        ? context.colors.textPrimary
        : context.isLightTheme
        ? context.colors.surfaceElevated
        : context.colors.surfaceRecessed;
    final foreground = selected
        ? context.colors.background
        : context.colors.textPrimary;
    final borderRadius = BorderRadius.circular(8.br);

    return Semantics(
      button: true,
      selected: selected,
      label: '$label, $count',
      excludeSemantics: true,
      child: Material(
        color: Colors.transparent,
        child: InkWell(
          onTap: onTap,
          borderRadius: borderRadius,
          child: Ink(
            decoration: BoxDecoration(
              color: background,
              borderRadius: borderRadius,
              border: selected
                  ? null
                  : Border.all(color: context.colors.divider, width: 0.75),
            ),
            child: ConstrainedBox(
              constraints: const BoxConstraints(minHeight: 38),
              child: Padding(
                padding: EdgeInsets.symmetric(horizontal: 10.w, vertical: 6.h),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    if (swatchColor != null) ...[
                      Container(
                        width: 7.w,
                        height: 7.w,
                        decoration: BoxDecoration(
                          shape: BoxShape.circle,
                          color: swatchColor,
                        ),
                      ),
                      SizedBox(width: 6.w),
                    ],
                    Text.rich(
                      TextSpan(
                        text: label,
                        children: [
                          TextSpan(
                            text: '  $count',
                            style: TextStyle(
                              color: foreground.withValues(alpha: .66),
                            ),
                          ),
                        ],
                      ),
                      maxLines: 1,
                      style: AppTypography.textXsMedium.copyWith(
                        color: foreground,
                        fontFeatures: const [FontFeature.tabularFigures()],
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// Holds back the barrier tap for a moment after opening so the second tap of
/// a quick double tap on "See all" does not dismiss the sheet at once. The
/// close button still works.
class _SheetBarrierGuard extends StatefulWidget {
  const _SheetBarrierGuard({required this.child});

  final Widget child;

  @override
  State<_SheetBarrierGuard> createState() => _SheetBarrierGuardState();
}

class _SheetBarrierGuardState extends State<_SheetBarrierGuard> {
  bool _ready = false;
  Timer? _timer;

  @override
  void initState() {
    super.initState();
    _timer = Timer(const Duration(milliseconds: 350), () {
      if (mounted) setState(() => _ready = true);
    });
  }

  @override
  void dispose() {
    _timer?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) =>
      PopScope(canPop: _ready, child: widget.child);
}

class _AllTrophiesRow extends StatelessWidget {
  const _AllTrophiesRow({
    required this.trophies,
    required this.perRow,
    required this.itemWidth,
    required this.artHeight,
    required this.plankHeight,
    required this.spacing,
    required this.fideId,
    required this.isLight,
    required this.reduceMotion,
    required this.onOpen,
  });

  final List<PlayerTrophy> trophies;

  /// How many a full row holds: a shorter last row keeps the same columns.
  final int perRow;
  final double itemWidth;
  final double artHeight;
  final double plankHeight;
  final double spacing;
  final int fideId;
  final bool isLight;
  final bool reduceMotion;
  final ValueChanged<PlayerTrophy> onOpen;

  @override
  Widget build(BuildContext context) {
    final overlap = artHeight * TrophyPlankPainter.artBaseInsetFraction;
    return Stack(
      children: [
        Positioned(
          left: 0,
          right: 0,
          top: artHeight - overlap,
          height: plankHeight,
          child: RepaintBoundary(
            child: CustomPaint(painter: TrophyPlankPainter(isLight: isLight)),
          ),
        ),
        Row(
          crossAxisAlignment: CrossAxisAlignment.end,
          mainAxisAlignment: MainAxisAlignment.spaceEvenly,
          children: [
            for (final trophy in trophies)
              TrophyShelfItem(
                key: ValueKey(
                  '${trophy.id}|${trophy.assetPath}|${trophy.artUrl ?? ''}',
                ),
                trophy: trophy,
                width: itemWidth,
                artHeight: artHeight,
                plankHeight: plankHeight,
                animate: false,
                glint: false,
                reduceMotion: reduceMotion,
                heroTag: 'trophy_all_${fideId}_${trophy.id}',
                onOpen: () => onOpen(trophy),
              ),
            for (var i = trophies.length; i < perRow; i++)
              SizedBox(width: itemWidth),
          ],
        ),
      ],
    );
  }
}
