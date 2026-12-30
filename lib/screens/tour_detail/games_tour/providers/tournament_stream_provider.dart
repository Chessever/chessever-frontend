import 'package:chessever2/providers/event_video_provider.dart';
import 'package:chessever2/providers/game_video_sources_provider.dart'
    show addAnalysisVideoEnabled;
import 'package:chessever2/providers/local_game_videos_provider.dart';
import 'package:chessever2/screens/chessboard/video/video_metadata_cache.dart'
    show EventVideoMetadataCache;
import 'package:chessever2/screens/chessboard/video/video_stream.dart';
import 'package:chessever2/screens/tour_detail/combined/combined_category.dart';
import 'package:chessever2/screens/tour_detail/combined/combined_games_provider.dart';
import 'package:chessever2/screens/tour_detail/games_tour/models/games_tour_model.dart';
import 'package:chessever2/screens/tour_detail/games_tour/providers/games_app_bar_provider.dart';
import 'package:chessever2/screens/tour_detail/games_tour/providers/games_tour_grouped_provider.dart';
import 'package:chessever2/screens/tour_detail/games_tour/providers/games_tour_list_presentation_provider.dart';
import 'package:chessever2/screens/tour_detail/games_tour/providers/games_tour_screen_provider.dart';
import 'package:chessever2/screens/tour_detail/games_tour/providers/live_rounds_id_provider.dart';
import 'package:chessever2/screens/tour_detail/provider/tour_detail_mode_provider.dart';
import 'package:chessever2/screens/tour_detail/provider/tour_detail_screen_provider.dart';
import 'package:flutter/foundation.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';

// The event's stream at the top of its Games tab: off until the reader taps
// the floating camera, and off again as soon as they leave the tab. The board's
// own stream and its remembered visibility are a separate thing.
//
// A round without one offers to add a link, on the board's own sheet. ChessEver
// reviews videos game by game and takes none for a round, so a link added here
// stays on this device, under the round.

/// Where the reader is in the event: Combined or one section, and the round
/// they picked there (null while the list leads with its own).
typedef TournamentStreamPlace = ({
  bool combined,
  String? tourId,
  String? roundId,
});

/// The real rounds the stream button stands for.
@immutable
class TournamentStreamScope {
  const TournamentStreamScope({required this.place, required this.rounds});

  final TournamentStreamPlace place;
  final List<EventVideoKey> rounds;

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is TournamentStreamScope &&
          other.place == place &&
          listEquals(other.rounds, rounds);

  @override
  int get hashCode => Object.hash(place, Object.hashAll(rounds));
}

/// Where the streams the reader added to a round are kept in
/// [localGameVideosProvider], beside the games' own.
String tournamentStreamVideosKey(EventVideoKey round) =>
    'round:${round.roundId}';

/// The rounds of [TournamentStreamScope] that have a stream for this app,
/// added ones included.
@immutable
class TournamentStreams {
  const TournamentStreams({required this.place, required this.available});

  final TournamentStreamPlace place;
  final List<EventVideoKey> available;

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is TournamentStreams &&
          other.place == place &&
          listEquals(other.available, available);

  @override
  int get hashCode => Object.hash(place, Object.hashAll(available));
}

/// The real rounds behind the leading section of a Games list: the first one
/// in play, or the top one. A knockout stage or a Combined card holds several;
/// those in play come first.
List<EventVideoKey> leadingRoundKeys(
  Iterable<List<GamesTourModel>> sections, {
  required Set<String> liveRoundIds,
}) {
  bool isLive(GamesTourModel game) => liveRoundIds.contains(game.roundId);
  final filled = sections.where((games) => games.isNotEmpty);
  final leading =
      filled.where((games) => games.any(isLive)).firstOrNull ??
      filled.firstOrNull ??
      const <GamesTourModel>[];
  final streamable = leading.where(
    (game) =>
        game.source == GameSource.supabase &&
        game.tourId.isNotEmpty &&
        game.roundId.isNotEmpty,
  );
  EventVideoKey keyOf(GamesTourModel game) =>
      EventVideoKey(tourId: game.tourId, roundId: game.roundId);
  return {
    ...streamable.where(isLive).map(keyOf),
    ...streamable.map(keyOf),
  }.toList();
}

/// Null while the list is loading or shows a search's hits: neither says
/// anything about the round the reader is on.
final tournamentStreamScopeProvider =
    Provider.autoDispose<TournamentStreamScope?>((ref) {
      final liveRoundIds = {...?ref.watch(liveRoundsIdProvider).valueOrNull};
      if (ref.watch(combinedCategorySelectedProvider)) {
        final list = ref.watch(combinedGamesPresentationProvider);
        if (list.isLoading || list.isSearchMode) return null;
        return TournamentStreamScope(
          place: (combined: true, tourId: null, roundId: null),
          rounds: leadingRoundKeys(
            list.gamesByRound.values,
            liveRoundIds: liveRoundIds,
          ),
        );
      }
      final grouped = ref.watch(gamesTourGroupedProvider);
      final appBarSelection = ref.watch(
        gamesAppBarProvider.select((state) {
          final vm = state.valueOrNull;
          if (vm == null) return null;
          // Only an explicit round pick changes the stream scope; silent scroll
          // updates leave the leading section untouched.
          return (pickedRoundId: vm.userSelectedId ? vm.selectedId : null);
        }),
      );
      final tourId = ref.watch(
        tourDetailScreenProvider.select(
          (detail) => detail.valueOrNull?.aboutTourModel.id,
        ),
      );
      final searching = ref.watch(
        gamesTourScreenProvider.select(
          (screen) => screen.valueOrNull?.isSearchMode ?? false,
        ),
      );
      if (grouped.isLoading ||
          appBarSelection == null ||
          tourId == null ||
          searching) {
        return null;
      }
      final pickedRoundId = appBarSelection.pickedRoundId;
      final picked = pickedRoundId != null
          ? grouped.gamesByRound[pickedRoundId]
          : null;
      final hasPick = picked != null && picked.isNotEmpty;
      return TournamentStreamScope(
        place: (
          combined: false,
          tourId: tourId,
          roundId: hasPick ? pickedRoundId : null,
        ),
        rounds: leadingRoundKeys(
          hasPick
              ? [picked]
              : [
                  for (final round in ref.watch(gamesTourDisplayRoundsProvider))
                    grouped.gamesByRound[round.id] ?? const <GamesTourModel>[],
                ],
          liveRoundIds: liveRoundIds,
        ),
      );
    });

/// Reads what the app has already fetched for the lists and boards: nothing is
/// requested for the button. Null while that is not known yet.
final tournamentStreamsProvider = Provider.autoDispose<TournamentStreams?>((
  ref,
) {
  final scope = ref.watch(tournamentStreamScopeProvider);
  if (scope == null) return null;
  final cache = ref.watch(eventVideoMetadataProvider);
  final added = ref.watch(localGameVideosProvider);
  final available = [
    for (final key in scope.rounds)
      if (_hasStream(cache, added, key)) key,
  ];
  if (available.isEmpty &&
      cache.enabled &&
      scope.rounds.any((key) => cache.peek(key) == null)) {
    return null;
  }
  return TournamentStreams(place: scope.place, available: available);
});

bool _hasStream(
  EventVideoMetadataCache cache,
  Map<String, List<LocalGameVideo>> added,
  EventVideoKey round,
) =>
    (added[tournamentStreamVideosKey(round)]?.isNotEmpty ?? false) ||
    (cache
            .peek(round)
            ?.streams
            .any(
              (stream) => stream.supportsPlatform(VideoClientPlatform.mobile),
            ) ??
        false);

/// The round whose stream plays at the top of the Games tab, or null while it
/// is off. One per event page, by its scroll scope.
final tournamentStreamProvider = StateNotifierProvider.autoDispose
    .family<TournamentStreamNotifier, EventVideoKey?, String>(
      (ref, scopeId) => TournamentStreamNotifier(ref),
    );

/// What a tap on the Games tab's stream button does.
enum TournamentStreamAction { watch, hide, add }

/// Null with no button: a list with no broadcast round in it.
final tournamentStreamActionProvider = Provider.autoDispose
    .family<TournamentStreamAction?, String>((ref, scopeId) {
      if (ref.watch(tournamentStreamProvider(scopeId)) != null) {
        return TournamentStreamAction.hide;
      }
      if (ref.watch(tournamentStreamsProvider)?.available.isNotEmpty ?? false) {
        return TournamentStreamAction.watch;
      }
      final rounds = ref.watch(tournamentStreamScopeProvider)?.rounds;
      return addAnalysisVideoEnabled && rounds != null && rounds.isNotEmpty
          ? TournamentStreamAction.add
          : null;
    });

class TournamentStreamNotifier extends StateNotifier<EventVideoKey?> {
  TournamentStreamNotifier(this._ref) : super(null);

  final Ref _ref;

  /// Listening only while a stream is on.
  final _subscriptions = <ProviderSubscription<Object?>>[];
  TournamentStreamPlace? _place;

  void open() {
    if (state != null) return;
    final streams = _ref.read(tournamentStreamsProvider);
    final first = streams?.available.firstOrNull;
    if (first == null ||
        _ref.read(selectedTourModeProvider) !=
            TournamentDetailScreenMode.games) {
      return;
    }
    _place = streams!.place;
    state = first;
    _subscriptions
      ..add(
        _ref.listen<TournamentDetailScreenMode>(selectedTourModeProvider, (
          _,
          mode,
        ) {
          if (mode != TournamentDetailScreenMode.games) close();
        }),
      )
      ..add(
        _ref.listen<TournamentStreams?>(
          tournamentStreamsProvider,
          (_, now) => _follow(now),
        ),
      );
  }

  void close() {
    for (final subscription in _subscriptions) {
      subscription.close();
    }
    _subscriptions.clear();
    _place = null;
    if (mounted) state = null;
  }

  @override
  void dispose() {
    for (final subscription in _subscriptions) {
      subscription.close();
    }
    _subscriptions.clear();
    _place = null;
    super.dispose();
  }

  /// Only the reader's own move to another section or round changes what
  /// plays. The next round's pairings landing, or another section's games
  /// ending, never cuts a stream that is still there.
  void _follow(TournamentStreams? now) {
    final open = state;
    if (open == null || now == null) return;
    final stays =
        now.available.contains(open) ||
        (now.place == _place &&
            _hasStream(
              _ref.read(eventVideoMetadataProvider),
              _ref.read(localGameVideosProvider),
              open,
            ));
    _place = now.place;
    if (stays) return;
    final next = now.available.firstOrNull;
    next == null ? close() : state = next;
  }
}
