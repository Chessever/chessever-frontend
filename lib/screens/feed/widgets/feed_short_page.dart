import 'dart:async';
import 'dart:math' as math;

import 'package:chessever2/screens/feed/models/feed_short.dart';
import 'package:chessever2/screens/feed/widgets/feed_bars_on_tap.dart';
import 'package:chessever2/screens/feed/widgets/feed_short_player.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart' show RenderAbstractViewport;
import 'package:flutter/scheduler.dart';
import 'package:flutter_svg/flutter_svg.dart';

/// A Short's page. The preview stands until its player is mounted. The
/// player fills the frame on its own, then starts when the frame is visible.
///
/// The page owns no web view. The Feed's players outlive it, so a Short is
/// cued before its page is built and is still there, where it stopped, when
/// the viewer comes back up.
class FeedShortPage extends StatefulWidget {
  const FeedShortPage({
    super.key,
    required this.short,
    required this.players,
    required this.onOpened,
    this.playerInsets = EdgeInsets.zero,
  });

  final FeedShort short;
  final FeedShortPlayers players;

  /// The space outside the embed for system bars and the floating dock.
  final EdgeInsets playerInsets;

  /// The Short has played in view for [watchedAfter]: once per page.
  final VoidCallback onOpened;

  /// How long a Short plays in view before it counts as watched.
  static const Duration watchedAfter = Duration(seconds: 4);

  @override
  State<FeedShortPage> createState() => _FeedShortPageState();
}

class _FeedShortPageState extends State<FeedShortPage> {
  static const double _minPlayerSide = 200;

  bool _reported = false;
  Timer? _watch;

  @override
  void initState() {
    super.initState();
    widget.players.addListener(_onPlayers);
    _syncWatch();
  }

  @override
  void didUpdateWidget(covariant FeedShortPage oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.players != widget.players) {
      oldWidget.players.removeListener(_onPlayers);
      widget.players.addListener(_onPlayers);
    }
    if (oldWidget.short.id != widget.short.id) {
      _watch?.cancel();
      _watch = null;
    }
    _syncWatch();
  }

  @override
  void dispose() {
    widget.players.removeListener(_onPlayers);
    _watch?.cancel();
    super.dispose();
  }

  void _onPlayers() {
    if (!mounted) return;
    // The players are told the Feed is no longer seen the moment a route
    // lands on it, which can be while this tree is building.
    if (SchedulerBinding.instance.schedulerPhase ==
        SchedulerPhase.persistentCallbacks) {
      SchedulerBinding.instance.addPostFrameCallback((_) {
        if (mounted) _onPlayers();
      });
      return;
    }
    _syncWatch();
    setState(() {});
  }

  /// Whether this Short is the one in view and its picture is moving.
  bool get _watching {
    final player = widget.players.playerFor(widget.short.id);
    return player != null && player.active && player.playing;
  }

  /// Counts the Short as watched once it has played in view long enough.
  /// A stop, or the page left, starts the count over.
  void _syncWatch() {
    if (_reported || !_watching) {
      _watch?.cancel();
      _watch = null;
      return;
    }
    _watch ??= Timer(FeedShortPage.watchedAfter, () {
      _watch = null;
      if (!mounted || _reported || !_watching) return;
      _reported = true;
      widget.onOpened();
    });
  }

  @override
  Widget build(BuildContext context) {
    return ColoredBox(
      key: const ValueKey('feed_short_backdrop'),
      color: Colors.black,
      child: Padding(
        padding: widget.playerInsets,
        child: LayoutBuilder(
          builder: (context, constraints) {
            final players = widget.players;
            final short = widget.short;
            final player = players.playerFor(short.id);
            if (!players.supported ||
                players.cannotPlay(short.id) ||
                (player?.down ?? false) ||
                constraints.maxHeight < _minPlayerSide ||
                constraints.maxWidth < _minPlayerSide) {
              return const _ShortUnavailable();
            }
            // Neighbours cue without mounting a platform view. Keep the old
            // player mounted briefly while its page slides away.
            final showPlayer =
                player?.active == true || player?.outgoing == true;
            final view = showPlayer ? player?.view : null;
            return Center(
              child: AspectRatio(
                aspectRatio: math.max(
                  9 / 16,
                  _minPlayerSide / constraints.maxHeight,
                ),
                child: view == null
                    ? _ShortPreview(short: short, players: players)
                    : _VisibleShortSurface(
                        shortId: short.id,
                        player: player!,
                        child: view,
                      ),
              ),
            );
          },
        ),
      ),
    );
  }
}

/// Reports the actual viewport after paint. Removing the view stops playback,
/// including when a small window can no longer fit a YouTube embed.
class _VisibleShortSurface extends StatefulWidget {
  const _VisibleShortSurface({
    required this.shortId,
    required this.player,
    required this.child,
  });

  final String shortId;
  final FeedShortPlayer player;
  final Widget child;

  @override
  State<_VisibleShortSurface> createState() => _VisibleShortSurfaceState();
}

class _VisibleShortSurfaceState extends State<_VisibleShortSurface> {
  Animation<double>? _entering;
  Animation<double>? _covered;
  bool _scheduled = false;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final route = ModalRoute.of(context);
    _entering?.removeStatusListener(_routeChanged);
    _covered?.removeStatusListener(_routeChanged);
    _entering = route?.animation?..addStatusListener(_routeChanged);
    _covered = route?.secondaryAnimation?..addStatusListener(_routeChanged);
  }

  @override
  void didUpdateWidget(covariant _VisibleShortSurface oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.player != widget.player ||
        oldWidget.shortId != widget.shortId) {
      oldWidget.player.setVisible(oldWidget.shortId, false);
    }
  }

  void _routeChanged(AnimationStatus _) => _reportAfterPaint();

  void _reportAfterPaint() {
    if (_scheduled) return;
    _scheduled = true;
    SchedulerBinding.instance.addPostFrameCallback((_) {
      _scheduled = false;
      if (!mounted || !widget.player.active) return;
      widget.player.setVisible(widget.shortId, _isVisible());
    });
  }

  bool _isVisible() {
    if (_entering?.isCompleted == false || _covered?.isDismissed == false) {
      return false;
    }
    final box = context.findRenderObject();
    if (box is! RenderBox ||
        !box.attached ||
        !box.hasSize ||
        box.size.isEmpty) {
      return false;
    }
    final frame = MatrixUtils.transformRect(
      box.getTransformTo(null),
      Offset.zero & box.size,
    );
    final view = View.of(context);
    var available = Offset.zero & (view.physicalSize / view.devicePixelRatio);
    final RenderObject? viewport = RenderAbstractViewport.maybeOf(box);
    if (viewport is RenderBox && viewport.hasSize) {
      available = available.intersect(
        MatrixUtils.transformRect(
          viewport.getTransformTo(null),
          Offset.zero & viewport.size,
        ),
      );
    }
    final visible = frame.intersect(available);
    return !visible.isEmpty &&
        visible.width * visible.height > frame.width * frame.height / 2;
  }

  @override
  void dispose() {
    _entering?.removeStatusListener(_routeChanged);
    _covered?.removeStatusListener(_routeChanged);
    widget.player.setVisible(widget.shortId, false);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    _reportAfterPaint();
    return IgnorePointer(
      ignoring: !widget.player.active,
      child: FeedKeepsBars(child: widget.child),
    );
  }
}

class _ShortPreview extends StatelessWidget {
  const _ShortPreview({required this.short, required this.players});

  final FeedShort short;
  final FeedShortPlayers players;

  @override
  Widget build(BuildContext context) {
    return Column(
      children: [
        Expanded(
          child: Image(
            image: players.coverOf(short.id),
            fit: BoxFit.contain,
            excludeFromSemantics: true,
            errorBuilder: (context, _, _) => Image(
              image: players.fallbackCoverOf(short.id),
              fit: BoxFit.contain,
              excludeFromSemantics: true,
              errorBuilder: (_, _, _) => const SizedBox.expand(),
            ),
          ),
        ),
        Padding(
          padding: const EdgeInsets.only(left: 12),
          child: Row(
            children: [
              Expanded(
                child: Text(
                  short.title,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(color: Colors.white),
                ),
              ),
              FeedKeepsBars(
                child: IconButton(
                  tooltip: 'Watch on YouTube',
                  onPressed: () =>
                      unawaited(players.openYouTube(short.watchUrl)),
                  icon: SvgPicture.asset(
                    'assets/svgs/brand_youtube.svg',
                    width: 26,
                    height: 26,
                  ),
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }
}

class _ShortUnavailable extends StatelessWidget {
  const _ShortUnavailable();

  @override
  Widget build(BuildContext context) {
    return const Center(
      child: Icon(
        Icons.videocam_off_outlined,
        color: Colors.white70,
        semanticLabel: 'Short unavailable',
      ),
    );
  }
}
