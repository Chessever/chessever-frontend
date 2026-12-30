import 'dart:math' as math;

import 'package:chessever2/main.dart' show pageCoverObserver;
import 'package:chessever2/providers/country_dropdown_provider.dart';
import 'package:chessever2/providers/event_video_provider.dart';
import 'package:chessever2/providers/game_video_sources_provider.dart'
    show addAnalysisVideoEnabled;
import 'package:chessever2/providers/local_game_videos_provider.dart';
import 'package:chessever2/screens/chessboard/video/game_video_submission_sheet.dart';
import 'package:chessever2/screens/chessboard/video/video_stream.dart';
import 'package:chessever2/screens/chessboard/video/video_widgets.dart';
import 'package:chessever2/screens/tour_detail/games_tour/providers/games_tour_scroll_provider.dart';
import 'package:chessever2/screens/tour_detail/games_tour/providers/tournament_stream_provider.dart';
import 'package:chessever2/screens/tour_detail/provider/tour_detail_screen_provider.dart';
import 'package:chessever2/widgets/page_spring.dart';
import 'package:chessever2/widgets/search_mode/search_mode.dart';
import 'package:flutter/gestures.dart' show Drag;
import 'package:flutter/material.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';

/// The Games tab with the event's stream, when it is on, above everything in
/// it ([list]: one section's games or Combined). Off, there is no player and no
/// room taken.
///
/// The player stays in place while the list scrolls under it, and a vertical
/// drag that starts on it scrolls the list.
class GamesTabWithStream extends StatefulWidget {
  const GamesTabWithStream({super.key, required this.list});

  final Widget list;

  @override
  State<GamesTabWithStream> createState() => _GamesTabWithStreamState();
}

class _GamesTabWithStreamState extends State<GamesTabWithStream> {
  /// Inside the list that last scrolled or was laid out.
  BuildContext? _list;
  Drag? _drag;

  bool _noteScroll(ScrollNotification notification) {
    if (notification.depth == 0 && notification.metrics.axis == Axis.vertical) {
      _list = notification.context;
    }
    return false;
  }

  bool _noteMetrics(ScrollMetricsNotification notification) {
    if (notification.depth == 0 && notification.metrics.axis == Axis.vertical) {
      _list = notification.context;
    }
    return false;
  }

  void _start(DragStartDetails details) {
    final list = _list;
    if (list == null || !list.mounted) return;
    final position = list.findAncestorStateOfType<ScrollableState>()?.position;
    if (position == null ||
        !position.physics.shouldAcceptUserOffset(position)) {
      return;
    }
    _drag = position.drag(details, () => _drag = null);
  }

  @override
  void dispose() {
    _drag?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      GestureDetector(
        onVerticalDragStart: _start,
        onVerticalDragUpdate: (details) => _drag?.update(details),
        onVerticalDragEnd: (details) => _drag?.end(details),
        onVerticalDragCancel: () => _drag?.cancel(),
        child: const _StreamSlot(),
      ),
      Expanded(
        child: RepaintBoundary(
          child: NotificationListener<ScrollNotification>(
            onNotification: _noteScroll,
            child: NotificationListener<ScrollMetricsNotification>(
              onNotification: _noteMetrics,
              child: widget.list,
            ),
          ),
        ),
      ),
    ],
  );
}

/// Opens and closes on the page's spring. The player itself is gone the moment
/// the stream is turned off; only its room eases away.
class _StreamSlot extends ConsumerWidget {
  const _StreamSlot();

  static final SpringCurve _spring = SpringCurve.of(PageSpring.motion);

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final stream = tournamentStreamProvider(
      ref.watch(gamesTourScrollScopeProvider),
    );
    final round = ref.watch(stream);
    final panel = round == null
        ? const SizedBox(width: double.infinity)
        : _StreamPanel(
            round: round,
            onHidden: () => ref.read(stream.notifier).close(),
          );
    if (MediaQuery.disableAnimationsOf(context)) return panel;
    return AnimatedSize(
      duration: _spring.duration,
      curve: _spring,
      alignment: Alignment.topCenter,
      child: panel,
    );
  }
}

/// The board's add-video sheet for [round]. The link is on the round at once,
/// on this device only, and the stream opens on it.
Future<void> addTournamentStream(
  BuildContext context,
  WidgetRef ref,
  EventVideoKey round,
) async {
  final stream = ref.read(
    tournamentStreamProvider(ref.read(gamesTourScrollScopeProvider)).notifier,
  );
  final added = await showGameVideoSubmissionSheet(
    context,
    gameKey: tournamentStreamVideosKey(round),
    sendForReview: false,
    title: 'Add Stream',
    about: 'A live stream of this round, from YouTube, Twitch or Kick.',
  );
  if (added != null && context.mounted) stream.open();
}

class _StreamPanel extends ConsumerStatefulWidget {
  const _StreamPanel({required this.round, required this.onHidden});

  final EventVideoKey round;
  final VoidCallback onHidden;

  @override
  ConsumerState<_StreamPanel> createState() => _StreamPanelState();
}

class _StreamPanelState extends ConsumerState<_StreamPanel> {
  final _host = GlobalKey<EventVideoHostState>();

  /// The round shown, and the stream added to it last.
  EventVideoKey? _round;
  String? _newest;
  List<LocalGameVideo>? _cachedRawAdded;
  EventVideoKey? _cachedAddedRound;
  List<EventVideoStream> _cachedAdded = const [];

  List<EventVideoStream> _readAdded(
    EventVideoKey round,
    List<LocalGameVideo>? raw,
  ) {
    if (_cachedAddedRound == round && identical(_cachedRawAdded, raw)) {
      return _cachedAdded;
    }
    _cachedAddedRound = round;
    _cachedRawAdded = raw;
    return _cachedAdded = EventVideoStream.readList(
      withLocalGameVideos(const [], raw),
    );
  }

  /// A stream just added plays, and so does the added one a round opens on
  /// when it has no other, as a tap on its flag would.
  void _playAdded(List<EventVideoStream> added) {
    final newest = added.firstOrNull?.id;
    final opened = _round != widget.round;
    final isNew = newest != null && (opened || newest != _newest);
    _round = widget.round;
    _newest = newest;
    if (!isNew) return;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      final session = _host.currentState?.session;
      if (!mounted || session == null || !session.foreground) return;
      if (opened && session.broadcastStreams.isNotEmpty) return;
      session.select(newest);
    });
  }

  @override
  Widget build(BuildContext context) {
    final round = widget.round;
    // The search is the list alone: the stream waits, silent, under it.
    final searching = SearchModeScope.maybeOf(context)?.isSearching ?? false;
    // Read as one string, so a refresh that changes nothing rebuilds nothing.
    final sections = ref.watch(
      tourDetailScreenProvider.select(
        (detail) =>
            detail.valueOrNull?.tours.map((tour) => tour.tour.id).join(','),
      ),
    );
    final rawAdded = ref.watch(
      localGameVideosProvider.select(
        (videos) => videos[tournamentStreamVideosKey(round)],
      ),
    );
    final added = _readAdded(round, rawAdded);
    _playAdded(added);
    return EventVideoHost(
      key: _host,
      gameId: 'tournament',
      tourId: round.tourId,
      roundId: round.roundId,
      eventTourIds: {...?sections?.split(',').where((id) => id.isNotEmpty)},
      analysisStreams: added,
      metadata: ref.watch(eventVideoMetadataProvider.notifier),
      configuration: ref.watch(eventVideoConfigurationProvider),
      preferredCountry: ref
          .watch(effectiveCountryProvider)
          .valueOrNull
          ?.countryCode,
      pageObserver: pageCoverObserver,
      covered: searching,
      onHidden: widget.onHidden,
      child: searching
          ? const SizedBox(width: double.infinity)
          : Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                EventVideoFlagSlot(
                  leading: addAnalysisVideoEnabled
                      ? EventVideoAddChip(
                          label: 'Add Stream',
                          onPressed: () =>
                              addTournamentStream(context, ref, round),
                        )
                      : null,
                ),
                // On a wide, short window the list keeps most of the height.
                ConstrainedBox(
                  constraints: BoxConstraints(
                    maxWidth: math.max(
                      320,
                      MediaQuery.sizeOf(context).height * .4 * 16 / 9,
                    ),
                  ),
                  child: const RepaintBoundary(child: EventVideoSurface()),
                ),
              ],
            ),
    );
  }
}
