import 'dart:async';
import 'dart:math' as math;

import 'package:chessever2/repository/supabase/game/games.dart';
import 'package:chessever2/screens/favorites/tabs/favorites_players_tab.dart'
    show playerPhotoProvider;
import 'package:chessever2/screens/for_you/discovery/versus/versus_models.dart';
import 'package:chessever2/screens/for_you/discovery/versus/versus_provider.dart';
import 'package:chessever2/screens/for_you/discovery/widgets/discovery_common.dart'
    show DiscoveryMiniBoard;
import 'package:chessever2/screens/head_to_head/all_games_sheet.dart';
import 'package:chessever2/screens/head_to_head/head_to_head_catalog.dart';
import 'package:chessever2/screens/head_to_head/head_to_head_event.dart';
import 'package:chessever2/screens/head_to_head/match_ground.dart';
import 'package:chessever2/screens/head_to_head/player_ground.dart';
import 'package:chessever2/screens/head_to_head/score_bar.dart';
import 'package:chessever2/screens/head_to_head/shirt_color.dart';
import 'package:chessever2/screens/tour_detail/about/event_words.dart'
    show EventClock;
import 'package:chessever2/screens/tour_detail/bracket/widgets/knockout_match_sheet.dart'
    show knockoutMatchLegLabel;
import 'package:chessever2/screens/tour_detail/games_tour/models/games_tour_model.dart';
import 'package:chessever2/screens/tour_detail/games_tour/providers/event_no_spoilers_provider.dart';
import 'package:chessever2/screens/tour_detail/games_tour/providers/games_tour_provider.dart';
import 'package:chessever2/screens/tour_detail/games_tour/providers/knockout_tournament_state_provider.dart';
import 'package:chessever2/screens/chessboard/provider/game_pgn_stream_provider.dart'
    show LiveGamesBatchKey, gameUpdatesBatchStreamProvider;
import 'package:chessever2/screens/tour_detail/games_tour/widgets/game_card_wrapper/game_card_wrapper_provider.dart';
import 'package:chessever2/screens/tour_detail/games_tour/widgets/game_card_wrapper/live_game_card_provider.dart'
    show
        baseGameProvider,
        liveBatchKeysForGames,
        watchLiveGameLifecycle,
        watchLiveGamePosition;
import 'package:chessever2/theme/app_colors.dart';
import 'package:chessever2/utils/app_typography.dart';
import 'package:chessever2/utils/haptic_feedback_service.dart';
import 'package:chessever2/utils/responsive_helper.dart';
import 'package:chessever2/widgets/player_initials_avatar.dart';
import 'package:flutter/foundation.dart' show mapEquals;
import 'package:chessever2/widgets/game_filter/game_filter_model.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';

/// Whether [game] can open the head to head page: a game of an event, with
/// two named players on two different sides.
bool canOpenHeadToHead(GamesTourModel game) =>
    game.source == GameSource.supabase &&
    game.tourId.isNotEmpty &&
    !game.isCollectionGame &&
    game.whitePlayer.pair == null &&
    game.blackPlayer.pair == null &&
    game.whitePlayer.name.trim().isNotEmpty &&
    game.blackPlayer.name.trim().isNotEmpty &&
    eventPlayerKey(game.whitePlayer) != eventPlayerKey(game.blackPlayer);

/// What a bracket knows about the match the page was opened from.
class KnockoutMatchFacts {
  const KnockoutMatchFacts({
    required this.gameIds,
    required this.tourIds,
    required this.leftKey,
    this.stage = '',
    this.winnerKey,
  });

  final Set<String> gameIds;

  /// Where its games are: a stage can put its tiebreaks in a section of
  /// their own.
  final List<String> tourIds;
  final String leftKey;
  final String stage;
  final String? winnerKey;
}

/// Head to head inside an event. In a tournament: one player's rounds, each
/// opponent beside them with their game and everything the two played before.
/// In a knockout: the match game by game, over the same score.
class HeadToHeadScreen extends ConsumerStatefulWidget {
  const HeadToHeadScreen({
    super.key,
    required this.game,
    this.meKey,
    this.match,
  });

  /// The game the page opens on.
  final GamesTourModel game;

  /// The player on the left; White without it.
  final String? meKey;
  final KnockoutMatchFacts? match;

  static Future<void> open(
    BuildContext context,
    GamesTourModel game, {
    PlayerCard? me,
    KnockoutMatchFacts? match,
  }) async {
    HapticFeedbackService.navigation();
    // The page under this one pauses the live rows as it is covered. This
    // page shows a live game too, so it switches them back on for as long as
    // it is open, then leaves the switch as it was, as the board does.
    final container = ProviderScope.containerOf(context, listen: false);
    final streaming = container.read(shouldStreamProvider.notifier);
    final before = streaming.state;
    final route = MaterialPageRoute<void>(
      settings: const RouteSettings(name: '/head_to_head'),
      builder: (_) => HeadToHeadScreen(
        game: game,
        meKey: me == null ? null : eventPlayerKey(me),
        match: match,
      ),
    );
    final closed = Navigator.of(context).push(route);
    unawaited(Future.microtask(() => streaming.state = true));
    await closed;
    // Do not wait for route.completed (~300ms after pop) or overwrite the
    // visible TournamentDetailScreen's didPopNext() stream reactivation.
    Future.microtask(() {
      if (!container.read(tournamentDetailVisibleProvider)) {
        streaming.state = before;
      }
    });
  }

  @override
  ConsumerState<HeadToHeadScreen> createState() => _HeadToHeadScreenState();
}

class _HeadToHeadScreenState extends ConsumerState<HeadToHeadScreen>
    with WidgetsBindingObserver {
  late String _me = widget.meKey ?? eventPlayerKey(widget.game.whitePlayer);

  /// The round on screen; null is the newest one.
  late String? _gameId = widget.game.gameId;

  /// Players in the order the page is swiped, fixed when it opens: a result
  /// must not move the player under the reader's finger.
  List<String> _order = const [];
  PageController? _pages;
  Timer? _play;
  bool _match = false;

  /// The event's rows by game, for the names of a match's games.
  Map<String, Games> _rows = const {};
  HeadToHeadCatalog? _catalog;
  HeadToHeadEvent? _baseEvent;
  Map<String, LiveGamesBatchKey> _liveBatchKeys = const {};

  /// The base event with its live games as they stand, and what it was made
  /// of: the same games give the same event.
  HeadToHeadEvent? _liveEvent;
  HeadToHeadEvent? _liveBase;
  Map<String, GamesTourModel> _liveGames = const {};

  /// The event on screen, for what outlives the build that started it.
  HeadToHeadEvent? _current;

  String get _catalogKey =>
      headToHeadCatalogKey([widget.game.tourId, ...?widget.match?.tourIds]);

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _play?.cancel();
    _pages?.dispose();
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    super.didChangeAppLifecycleState(state);
    if (!mounted) return;
    if (state == AppLifecycleState.paused ||
        state == AppLifecycleState.detached) {
      _stop();
      if (_inSight) ref.read(shouldStreamProvider.notifier).state = false;
    } else if (state == AppLifecycleState.resumed && _inSight) {
      ref.read(shouldStreamProvider.notifier).state = true;
      // This page's own channels: the rest of the app looks after its own.
      for (final key in _liveBatchKeys.values.toSet()) {
        ref.invalidate(gameUpdatesBatchStreamProvider(key));
      }
    }
  }

  /// Whether the page is on screen, a sheet over it included. A page that
  /// covers it (the board) switches the live rows for itself; the navigator
  /// stops the tickers of whatever such a page covers.
  bool get _inSight =>
      (ModalRoute.of(context)?.isCurrent ?? false) ||
      TickerMode.getValuesNotifier(context).value.enabled;

  void _stop() {
    if (_play == null) return;
    _play?.cancel();
    setState(() => _play = null);
  }

  /// The event's games as they stand now. The event itself is worked out by
  /// [headToHeadCatalogProvider], away from this page's builds.
  HeadToHeadEvent? _event() {
    final catalog = ref.watch(headToHeadCatalogProvider(_catalogKey));
    if (catalog == null) return null;
    if (!identical(catalog, _catalog)) {
      _catalog = catalog;
      _baseEvent = catalog.eventWith(widget.game);
    }
    final baseEvent = _baseEvent!;
    final rows = _rows = catalog.rows;
    final isKnockout =
        widget.match == null &&
        rows.isNotEmpty &&
        ref.watch(
          knockoutTournamentStateProvider(
            widget.game.tourId,
          ).select((state) => state.isKnockout),
        );
    _match =
        widget.match != null ||
        rows.isNotEmpty && (baseEvent.players.length == 2 || isKnockout);

    final liveTargets = <GamesTourModel>[];
    if (_match) {
      final whiteKey = eventPlayerKey(widget.game.whitePlayer);
      final blackKey = eventPlayerKey(widget.game.blackPlayer);
      var pair = baseEvent.between(whiteKey, blackKey);
      final matchIds = widget.match?.gameIds;
      if (matchIds != null) {
        pair = [
          for (final round in pair)
            if (matchIds.contains(round.game.gameId)) round,
        ];
      }
      for (final round in pair) {
        if (!round.game.gameStatus.isFinished) {
          liveTargets.add(round.game);
          if (liveTargets.length >= 6) break;
        }
      }
    } else {
      final rounds = baseEvent.roundsOf(_me);
      if (rounds.isNotEmpty) {
        final current = rounds[_index(rounds)].game;
        if (!current.gameStatus.isFinished) {
          liveTargets.add(current);
        }
      }
    }

    _liveBatchKeys = liveBatchKeysForGames(
      games: liveTargets,
      scopePrefix: 'head_to_head',
    );
    final overrides = <String, GamesTourModel>{};
    for (final target in liveTargets) {
      final updated = watchLiveGameLifecycle(
        ref,
        target,
        batchKey: _liveBatchKeys[target.gameId],
      );
      if (!identical(updated, target)) {
        overrides[target.gameId] = updated;
      }
    }
    if (overrides.isEmpty) return baseEvent;
    if (!identical(baseEvent, _liveBase) || !mapEquals(overrides, _liveGames)) {
      _liveBase = baseEvent;
      _liveGames = overrides;
      _liveEvent = baseEvent.withUpdatedGames(overrides);
    }
    return _liveEvent;
  }

  int _index(List<EventRound> rounds) {
    final at = rounds.indexWhere((round) => round.game.gameId == _gameId);
    return at >= 0 ? at : _newest(rounds);
  }

  int _newest(List<EventRound> rounds) {
    final at = rounds.lastIndexWhere(
      (round) => round.live || round.hidden || round.points != null,
    );
    return at < 0 ? 0 : at;
  }

  void _pick(EventRound round) {
    if (round.game.gameId == _gameId) return;
    HapticFeedbackService.selection();
    setState(() => _gameId = round.game.gameId);
  }

  void _playRounds() {
    if (_play != null) return _stop();
    // Asked for at every step: a result can come in while it plays.
    List<EventRound> rounds() => _current?.roundsOf(_me) ?? const [];
    final first = rounds();
    if (first.isEmpty) return;
    final at = _index(first);
    var next = at >= _newest(first) ? 0 : at + 1;
    HapticFeedbackService.cardTap();
    _playEvery(const Duration(milliseconds: 1100), () {
      final now = rounds();
      if (now.isEmpty) return false;
      final last = _newest(now);
      _gameId = now[math.min(next, last)].game.gameId;
      return next++ < last;
    });
  }

  /// Takes [step] now and then every [pause], for as long as it says there is
  /// more. Each step is one build, the first and the last included.
  void _playEvery(Duration pause, bool Function() step) {
    void take() {
      if (!mounted) return;
      setState(() {
        if (step()) return;
        _play?.cancel();
        _play = null;
      });
    }

    _play = Timer.periodic(pause, (_) => take());
    take();
  }

  /// The opponent on the right becomes the player of the page, on the same
  /// game.
  void _goTo(String key, String gameId) {
    _stop();
    final page = _order.indexOf(key);
    if (page < 0) return;
    HapticFeedbackService.navigation();
    setState(() {
      _me = key;
      _gameId = gameId;
    });
    _pages?.jumpToPage(page);
  }

  Future<void> _open(EventRound round, List<EventRound> among) async {
    HapticFeedbackService.navigation();
    _stop();
    final games = [
      for (final other in among)
        if (other.game.hasStarted || other.game.gameId == round.game.gameId)
          ref.read(baseGameProvider(other.game.gameId)) ?? other.game,
    ];
    await ref
        .read(gameCardWrapperProvider)
        .navigateToChessBoard(
          context: context,
          orderedGames: games,
          gameIndex: games.indexWhere(
            (game) => game.gameId == round.game.gameId,
          ),
          onReturnFromChessboard: null,
        );
  }

  @override
  Widget build(BuildContext context) {
    final event = _current = _event();
    if (event != null && !_match && _order.isEmpty) {
      _order = event.ranked();
      _pages = PageController(initialPage: math.max(0, _order.indexOf(_me)));
    } else if (event != null &&
        !_match &&
        _order.length < event.players.length) {
      _order = {..._order, ...event.players.keys}.toList();
    }
    return MediaQuery.withClampedTextScaling(
      maxScaleFactor: 1.15,
      child: AnnotatedRegion<SystemUiOverlayStyle>(
        value: context.isLightTheme
            ? SystemUiOverlayStyle.dark
            : SystemUiOverlayStyle.light,
        child: Scaffold(
          backgroundColor: context.colors.background,
          body: SafeArea(
            child: event == null
                ? _frame(context, words: ('', ''))
                : _match
                ? _games(context, event)
                : _rounds(context, event),
          ),
        ),
      ),
    );
  }

  // ------------------------------------------------------------ tournament

  Widget _rounds(BuildContext context, HeadToHeadEvent event) {
    final rounds = event.roundsOf(_me);
    if (rounds.isEmpty) return _frame(context, words: ('', ''));
    final index = _index(rounds);
    final round = rounds[index];
    final page = _order.indexOf(_me);
    void go(int by) {
      _stop();
      unawaited(
        _pages!.animateToPage(
          page + by,
          duration: const Duration(milliseconds: 280),
          curve: Curves.easeOutCubic,
        ),
      );
    }

    return _frame(
      context,
      words: roundWords(event, round, day: _day),
      onPrevious: page > 0 ? () => go(-1) : null,
      onNext: page < _order.length - 1 ? () => go(1) : null,
      ground: PageView.builder(
        controller: _pages,
        itemCount: _order.length,
        onPageChanged: (page) {
          final key = _order[page];
          if (key == _me) return;
          _stop();
          setState(() {
            _me = key;
            _gameId = null;
          });
        },
        itemBuilder: (context, page) {
          final key = _order[page];
          final theirs = event.roundsOf(key);
          if (theirs.isEmpty) return const SizedBox.shrink();
          final shown = key == _me ? round : theirs[_newest(theirs)];
          return _Duo(
            key: ValueKey(key),
            event: event,
            round: shown,
            liveBatchKey: key == _me ? _liveBatchKeys[shown.game.gameId] : null,
            // A page that only slides past asks for nothing.
            deferPast: key != _me,
            onOpponent: () =>
                _goTo(eventPlayerKey(shown.opponent), shown.game.gameId),
            onBoard: () => _open(shown, theirs),
            onReveal: () => _reveal(shown.game.gameId),
          );
        },
      ),
      caption: '${event.shortName(round.me)}’s games',
      railHeight: 72,
      // The board on the page opens the game itself.
      action: _canOpen(round) && !_Duo.showsBoard(round)
          ? (
              round.live ? 'Watch the game' : 'Open the game',
              () => _open(round, rounds),
            )
          : null,
      rail: _Faces(
        rounds: rounds,
        selected: index,
        playing: _play != null,
        onPlay: _newest(rounds) > 0 ? _playRounds : null,
        onPick: (at) {
          _stop();
          _pick(rounds[at]);
        },
      ),
    );
  }

  bool _canOpen(EventRound round) =>
      round.game.hasStarted || round.game.effectiveGameStatus.isFinished;

  void _reveal(String gameId) {
    HapticFeedbackService.cardTap();
    ref.read(eventNoSpoilersRevealedGamesProvider.notifier).reveal(gameId);
  }

  // ----------------------------------------------------------------- match

  /// How many finished games the match has reached; null is all of them.
  int? _reached;
  double? _whatIf;

  Widget _games(BuildContext context, HeadToHeadEvent event) {
    final facts = widget.match;
    final left = facts?.leftKey ?? '';
    final whiteKey = eventPlayerKey(widget.game.whitePlayer);
    final blackKey = eventPlayerKey(widget.game.blackPlayer);
    var pair = event.between(whiteKey, blackKey);
    if (facts != null) {
      pair = [
        for (final round in pair)
          if (facts.gameIds.contains(round.game.gameId)) round,
      ];
    }
    if (pair.isEmpty) return _frame(context, words: ('', ''));
    // The left side is the bracket's, else White of the first game.
    final aKey = left == whiteKey || left == blackKey
        ? left
        : eventPlayerKey(pair.first.game.whitePlayer);
    final games = [
      for (final round in pair)
        eventPlayerKey(round.me) == aKey
            ? round
            : EventRound(
                game: round.game,
                meWhite: !round.meWhite,
                number: round.number,
                startsAt: round.startsAt,
                hidden: round.hidden,
              ),
    ];
    final a = games.first.me;
    final b = games.first.opponent;
    final played = [
      for (final game in games)
        if (game.points != null) game,
    ];
    final live = games.where((game) => game.live).firstOrNull;
    final reached = math.min(_reached ?? played.length, played.length);
    final raw = [for (final game in games) ?_rows[game.game.gameId]];
    String label(int index) => raw.length == games.length
        ? knockoutMatchLegLabel(raw, index)
        : 'Game ${index + 1}';
    final whatIf = live == null || _reached != null ? null : _whatIf;
    final winner = facts?.winnerKey;
    final won = winner == aKey
        ? true
        : winner == eventPlayerKey(b)
        ? false
        : _decided(games)
        ? _lead(played) > 0
        : null;
    final next = live ?? (played.isEmpty ? null : played.last);
    final hidden = games.where((game) => game.hidden).toList();

    return _frame(
      context,
      stage: facts?.stage,
      words: matchWords(
        a: event.shortName(a),
        b: event.shortName(b),
        games: games,
        upTo: reached,
        label: label,
        day: _day,
        stage: facts?.stage ?? '',
        won: won,
        whatIf: whatIf,
      ),
      ground: _MatchStage(
        event: event,
        games: games,
        played: played,
        live: live,
        reached: reached,
        whatIf: whatIf,
        won: won,
        label: label,
        onGame: (round) => _open(round, games),
        onReveal: hidden.isEmpty
            ? null
            : () {
                for (final game in hidden) {
                  _reveal(game.game.gameId);
                }
              },
      ),
      caption: live != null
          ? 'What if'
          : played.length > 1
          ? 'Game by game'
          : '',
      action: next == null || !_canOpen(next)
          ? null
          : (
              live != null
                  ? 'Watch ${label(games.indexOf(live)).toLowerCase()}'
                  : 'Open the last game',
              () => _open(next, games),
            ),
      rail: live != null
          ? _WhatIf(
              a: event.shortName(a),
              b: event.shortName(b),
              value: whatIf,
              onChanged: (value) {
                HapticFeedbackService.selection();
                setState(() {
                  _reached = null;
                  _whatIf = _whatIf == value ? null : value;
                });
              },
            )
          : played.length > 1
          ? _MatchRail(
              played: played,
              reached: reached,
              playing: _play != null,
              onPlay: () => _playMatch(played.length),
              onPick: (at) {
                _stop();
                if (at == reached) return;
                HapticFeedbackService.selection();
                setState(() => _reached = at == played.length ? null : at);
              },
            )
          : const SizedBox.shrink(),
    );
  }

  static double _lead(List<EventRound> played) =>
      played.fold(0, (sum, game) => sum + game.points! - .5);

  /// Without a bracket to say so: every game is over, somebody is ahead and
  /// nothing has been played for a day and a half.
  static bool _decided(List<EventRound> games) {
    if (games.any((game) => game.points == null) || _lead(games) == 0) {
      return false;
    }
    final days = [
      for (final game in games)
        if (game.startsAt ?? versusPlayedOn(game.game) case final day?) day,
    ];
    if (days.isEmpty) return false;
    final last = days.reduce((a, b) => b.isAfter(a) ? b : a);
    return DateTime.now().difference(last) > const Duration(hours: 36);
  }

  void _playMatch(int count) {
    if (_play != null) return _stop();
    var next = 0;
    HapticFeedbackService.cardTap();
    _playEvery(
      Duration(milliseconds: (6000 / count).clamp(260, 950).round()),
      () {
        _reached = next == count ? null : next;
        return next++ < count;
      },
    );
  }

  // ----------------------------------------------------------------- frame

  /// In the reader's own time and clock, as on the event's About tab.
  String _day(DateTime at) => EventClock(
    now: DateTime.now(),
    day24: MediaQuery.alwaysUse24HourFormatOf(context),
  ).dayAndTime(at);

  Widget _frame(
    BuildContext context, {
    required (String, String) words,
    String? stage,
    Widget? ground,
    VoidCallback? onPrevious,
    VoidCallback? onNext,
    String caption = '',
    (String, VoidCallback)? action,
    Widget rail = const SizedBox.shrink(),
    double railHeight = 58,
  }) {
    final colors = context.colors;
    final section = stage ?? widget.game.sectionName ?? '';
    Widget arrow(IconData icon, String label, VoidCallback? onTap) =>
        IconButton(
          tooltip: label,
          onPressed: onTap,
          icon: Icon(icon, size: 26),
          color: colors.textPrimary,
          disabledColor: colors.textPrimary.withValues(alpha: .25),
        );
    return Column(
      children: [
        SizedBox(
          height: 48,
          child: Row(
            children: [
              IconButton(
                tooltip: MaterialLocalizations.of(context).backButtonTooltip,
                onPressed: () => Navigator.of(context).maybePop(),
                icon: const Icon(Icons.arrow_back_ios_new_outlined, size: 22),
                color: colors.textPrimary,
              ),
              Expanded(
                child: Text(
                  section.isEmpty ? 'Head to head' : section,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: AppTypography.textSmMedium.copyWith(
                    color: colors.textSecondary,
                  ),
                ),
              ),
              if (onPrevious != null || onNext != null) ...[
                arrow(
                  Icons.chevron_left_rounded,
                  'Previous player',
                  onPrevious,
                ),
                arrow(Icons.chevron_right_rounded, 'Next player', onNext),
              ] else
                const SizedBox(width: 18),
            ],
          ),
        ),
        Padding(
          padding: const EdgeInsets.fromLTRB(18, 0, 18, 10),
          child: SizedBox(
            height: sized(66),
            width: double.infinity,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                SnugText(
                  words.$1,
                  least: .64,
                  style: AppTypography.textXlBold.copyWith(
                    fontSize: 22.f,
                    height: 28 / 22,
                    color: colors.textPrimary,
                  ),
                ),
                Flexible(
                  child: Text(
                    words.$2,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: AppTypography.textSmRegular.copyWith(
                      height: 18 / 14,
                      color: colors.textPrimaryMuted,
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
        Expanded(
          child: ground ?? const Center(child: CircularProgressIndicator()),
        ),
        SizedBox(
          height: math.max(40, sized(40)),
          child: Padding(
            padding: const EdgeInsets.only(left: 18, right: 6),
            child: Row(
              children: [
                Expanded(
                  child: Text(
                    caption,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: AppTypography.textSmRegular.copyWith(
                      color: colors.textSecondary,
                    ),
                  ),
                ),
                if (action case (final label, final onTap))
                  TextButton(
                    onPressed: onTap,
                    child: Text(
                      label,
                      style: AppTypography.textSmMedium.copyWith(
                        color: colors.accentText,
                      ),
                    ),
                  ),
              ],
            ),
          ),
        ),
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 0, 16, 10),
          child: SizedBox(
            height: math.max(railHeight - 4, sized(railHeight)),
            child: rail,
          ),
        ),
      ],
    );
  }
}

// ------------------------------------------------------------------ the past

/// The score bar of two players, with this event's games on top of their
/// past. Nothing without both FIDE ids: a name alone finds other people.
class _Past extends ConsumerStatefulWidget {
  const _Past({
    required this.event,
    required this.a,
    required this.b,
    required this.games,
    required this.shown,
    required this.aGround,
    required this.bGround,
    this.unit = 'game',
    this.compact = false,
    this.whatIf,
    this.defer = false,
    this.block = false,
  });

  /// On its own ground, apart from the game above it.
  final bool block;

  final HeadToHeadEvent event;
  final PlayerCard a;
  final PlayerCard b;

  /// Every game of the two in this event, seen from [a].
  final List<EventRound> games;

  /// The part of [games] the page has reached.
  final List<EventRound> shown;
  final Color aGround;
  final Color bGround;
  final String unit;
  final bool compact;
  final double? whatIf;

  /// True while the user drags across the round strip: defers uncached
  /// lookups until the finger pauses or lifts.
  final bool defer;

  static VersusPair? pairOf(PlayerCard a, PlayerCard b) {
    final aId = a.fideId;
    final bId = b.fideId;
    if (aId == null || bId == null || aId <= 0 || bId <= 0 || aId == bId) {
      return null;
    }
    VersusSide side(PlayerCard player, int id) => VersusSide.player(
      fideId: id,
      name: player.name,
      title: player.title,
      rating: player.rating,
      federation: player.countryCode,
    );
    return VersusPair(side(a, aId), side(b, bId));
  }

  /// The room over the block, inside its top, and under it.
  static const _over = 16.0, _head = 6.0, _under = 6.0;

  static double blockHeightFor(PlayerCard a, PlayerCard b) =>
      pairOf(a, b) == null ? 0 : ScoreBar.height + _over + _head + _under;

  static double heightFor(PlayerCard a, PlayerCard b, {bool compact = false}) =>
      pairOf(a, b) == null
      ? 0
      : compact
      ? ScoreBar.compactHeight
      : ScoreBar.height;

  @override
  ConsumerState<_Past> createState() => _PastState();
}

class _PastState extends ConsumerState<_Past> {
  VersusPair? _activePair;
  Timer? _debounce;
  VersusResult? _lastResult;
  VersusPair? _lastPair;
  String _lastEventSig = '';
  String _lastShownSig = '';
  double? _lastWhatIf;
  ({VersusScore score, List<GamesTourModel> games})? _cachedAll;
  HeadToHeadHistory? _cachedHistory;

  @override
  void initState() {
    super.initState();
    final pair = _Past.pairOf(widget.a, widget.b);
    if (pair != null && (!widget.defer || hasCachedVersusResult(ref, pair))) {
      _activePair = pair;
    }
  }

  @override
  void didUpdateWidget(_Past old) {
    super.didUpdateWidget(old);
    final next = _Past.pairOf(widget.a, widget.b);
    if (next == null) {
      _debounce?.cancel();
      _activePair = null;
      _lastResult = null;
      _lastPair = null;
      _cachedAll = null;
      _cachedHistory = null;
      return;
    }
    if (next == _activePair) {
      // Back where it was: what it passed on the way is not asked for.
      _debounce?.cancel();
      return;
    }
    // One tap, a page that has arrived or a finger that let go: at once.
    if (!widget.defer || hasCachedVersusResult(ref, next)) {
      _debounce?.cancel();
      _activePair = next;
      return;
    }
    // A build that leaves the pair as it was does not put its wait off.
    if (next == _Past.pairOf(old.a, old.b)) return;
    _debounce?.cancel();
    _debounce = Timer(const Duration(milliseconds: 180), () {
      if (!mounted) return;
      setState(() => _activePair = next);
    });
  }

  @override
  void dispose() {
    _debounce?.cancel();
    super.dispose();
  }

  static String _roundsSig(List<EventRound> rounds) {
    if (rounds.isEmpty) return '';
    return [
      for (final r in rounds)
        '${r.game.gameId}:${r.game.gameStatus.name}:${r.hidden ? 1 : 0}:'
            '${r.game.hasStarted ? 1 : 0}',
    ].join('|');
  }

  @override
  Widget build(BuildContext context) {
    final bar = _bar(context);
    if (!widget.block || _Past.pairOf(widget.a, widget.b) == null) return bar;
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, _Past._over, 16, _Past._under),
      child: DecoratedBox(
        decoration: BoxDecoration(
          color: context.colors.surface,
          borderRadius: BorderRadius.circular(14),
        ),
        child: Padding(
          padding: const EdgeInsets.only(top: _Past._head),
          child: bar,
        ),
      ),
    );
  }

  Color _ground(BuildContext context) =>
      widget.block ? Colors.transparent : context.colors.background;

  Widget _bar(BuildContext context) {
    final pair = _Past.pairOf(widget.a, widget.b);
    if (pair == null) return const SizedBox.shrink();
    if (_activePair != pair) {
      return ColoredBox(
        color: _ground(context),
        child: ScoreBar(
          history: null,
          aGround: widget.aGround,
          bGround: widget.bGround,
          aName: widget.event.shortName(widget.a),
          bName: widget.event.shortName(widget.b),
          aRating: widget.a.rating,
          bRating: widget.b.rating,
          unit: widget.unit,
          compact: widget.compact,
        ),
      );
    }
    final result = ref.watch(versusResultProvider(pair));
    if (result.hasError && !result.hasValue) {
      return SizedBox(
        height: _Past.heightFor(widget.a, widget.b, compact: widget.compact),
        child: Center(
          child: TextButton(
            onPressed: () => invalidateVersusResult(ref, pair),
            child: Text(
              'Their past games did not load. Try again',
              style: AppTypography.textSmMedium.copyWith(
                color: context.colors.accentText,
              ),
            ),
          ),
        ),
      );
    }
    final raw = result.valueOrNull;
    final eventSig = _roundsSig(widget.games);
    final shownSig = _roundsSig(widget.shown);
    final needsRecompute = raw == null
        ? (_cachedAll != null || _cachedHistory != null)
        : (!identical(raw, _lastResult) ||
              pair != _lastPair ||
              eventSig != _lastEventSig ||
              shownSig != _lastShownSig ||
              widget.whatIf != _lastWhatIf);
    if (needsRecompute) {
      _lastResult = raw;
      _lastPair = pair;
      _lastEventSig = eventSig;
      _lastShownSig = shownSig;
      _lastWhatIf = widget.whatIf;
      if (raw == null) {
        _cachedAll = null;
        _cachedHistory = null;
      } else {
        // Chess960 counts only beside a Chess960 game: Head to Head leaves it
        // out too, and the two pages show one score.
        final all = raw
            .withEventGames(pair, [
              for (final round in widget.games)
                if (versusCountsGame(round.game)) round.game,
            ])
            .narrowed(
              pair,
              VersusNarrowing(
                filter: GameFilter(
                  addChess960: widget.games.any(
                    (round) => versusBroadcastFormat(round.game) == 'freestyle',
                  ),
                ),
              ),
            );
        var history = HeadToHeadHistory.of(
          pair,
          score: all.score,
          games: all.games,
          event: widget.games,
          shown: widget.shown,
        );
        if (widget.whatIf != null) {
          history = HeadToHeadHistory(
            before: history.before,
            added:
                history.added +
                VersusTally(
                  aWins: widget.whatIf == 1 ? 1 : 0,
                  draws: widget.whatIf == .5 ? 1 : 0,
                  bWins: widget.whatIf == 0 ? 1 : 0,
                ),
            since: history.since,
            last: history.last,
            classical: history.classical,
          );
        }
        _cachedAll = all;
        _cachedHistory = history;
      }
    }
    final all = _cachedAll;
    final history = _cachedHistory;
    final hides = widget.games.any((round) => round.hidden);
    return ColoredBox(
      color: _ground(context),
      child: ScoreBar(
        history: history,
        aGround: widget.aGround,
        bGround: widget.bGround,
        aName: widget.event.shortName(widget.a),
        bName: widget.event.shortName(widget.b),
        aRating: widget.a.rating,
        bRating: widget.b.rating,
        unit: widget.unit,
        compact: widget.compact,
        onAllGames: all == null || all.games.isEmpty || hides
            ? null
            : () => showHeadToHeadGames(
                context,
                ref,
                pair: pair,
                aName: widget.event.shortName(widget.a),
                bName: widget.event.shortName(widget.b),
                games: all.games,
                total: all.score.total.games,
              ),
      ),
    );
  }
}

/// Both players' grounds, told apart.
(Color, Color) _groundsOf(WidgetRef ref, PlayerCard a, PlayerCard b) =>
    apart(watchGround(ref, a), watchGround(ref, b));

// ----------------------------------------------------------------- one round

class _LiveMiniBoard extends ConsumerWidget {
  const _LiveMiniBoard({required this.game, required this.size, this.batchKey});

  final GamesTourModel game;
  final double size;
  final LiveGamesBatchKey? batchKey;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final live = game.gameStatus.isFinished
        ? game
        : watchLiveGamePosition(ref, game, batchKey: batchKey);
    final fen = live.fen ?? game.fen;
    if (fen == null) return const SizedBox.shrink();
    return DiscoveryMiniBoard(fen: fen, size: size, lastMove: live.lastMove);
  }
}

/// Two players and their game: both photos whole and side by side, the board
/// between them, and their score under it.
class _Duo extends ConsumerWidget {
  const _Duo({
    super.key,
    required this.event,
    required this.round,
    this.liveBatchKey,
    this.deferPast = false,
    required this.onOpponent,
    required this.onBoard,
    required this.onReveal,
  });

  final HeadToHeadEvent event;
  final EventRound round;
  final LiveGamesBatchKey? liveBatchKey;
  final bool deferPast;
  final VoidCallback onOpponent;
  final VoidCallback onBoard;
  final VoidCallback onReveal;

  /// Whether [round]'s position stands between the two players.
  static bool showsBoard(EventRound round) =>
      !round.hidden &&
      !round.unplayed &&
      round.game.hasStarted &&
      round.game.fen != null;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final a = round.me;
    final b = round.opponent;
    final (aGround, bGround) = _groundsOf(ref, a, b);
    final points = round.points;
    final board = showsBoard(round) ? round.game.fen : null;
    final barHeight = _Past.blockHeightFor(a, b);
    final meetings = event.between(eventPlayerKey(a), eventPlayerKey(b));
    final at = meetings.indexWhere(
      (other) => other.game.gameId == round.game.gameId,
    );

    return LayoutBuilder(
      builder: (context, box) {
        final width = box.maxWidth;
        final height = box.maxHeight;
        final free = height - barHeight;
        final size = board == null
            ? 0.0
            : (free * .37).clamp(88.0, math.min(230.0, width * .36));
        final names =
            free -
            (board == null ? sized(52) : math.max(sized(48), size * .42));
        final side = (width - (board == null ? 24 : size + 16)) / 2 - 14;
        final top = names - size * .58;
        final pill = round.hidden
            ? null
            : points != null
            ? resultText(points, unplayed: round.unplayed)
            : board != null
            ? null
            : round.live
            ? 'playing'
            : 'v';
        return Stack(
          clipBehavior: Clip.hardEdge,
          children: [
            Positioned.fill(
              bottom: barHeight,
              // A move on the board between them does not paint them again.
              child: RepaintBoundary(
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    for (final (player, ground, lost) in [
                      (a, aGround, points == 0),
                      (b, bGround, points == 1),
                    ])
                      Expanded(
                        child: PlayerGround(
                          key: ValueKey(eventPlayerKey(player)),
                          player: player,
                          ground: ground,
                          faded: lost,
                          photoHeight: names,
                        ),
                      ),
                  ],
                ),
              ),
            ),
            Positioned(
              left: width / 2 - 1,
              width: 2,
              top: 0,
              height: free,
              child: ColoredBox(color: context.colors.background),
            ),
            Positioned(left: 0, top: 0, child: PlayerHeart(player: a)),
            Positioned(right: 0, top: 0, child: PlayerHeart(player: b)),
            Positioned(
              left: 14,
              top: names - 2,
              width: side,
              child: PlayerNameplate(
                player: a,
                name: event.shortName(a),
                faded: points == 0,
              ),
            ),
            Positioned(
              right: 14,
              top: names - 2,
              width: side,
              child: Semantics(
                button: true,
                child: GestureDetector(
                  behavior: HitTestBehavior.opaque,
                  onTap: onOpponent,
                  child: PlayerNameplate(
                    player: b,
                    name: event.shortName(b),
                    right: true,
                    faded: points == 1,
                  ),
                ),
              ),
            ),
            if (board != null)
              // Its shadow ends with the photos: below them it would read, on a
              // light page, as the board hanging out of the picture.
              Positioned(
                left: 0,
                right: 0,
                top: 0,
                height: free,
                child: ClipRect(
                  child: Stack(
                    children: [
                      Positioned(
                        left: (width - size) / 2,
                        top: top,
                        child: Semantics(
                          button: true,
                          label: round.live
                              ? 'Watch the game'
                              : 'Open the game',
                          child: GestureDetector(
                            onTap: onBoard,
                            child: Container(
                              decoration: BoxDecoration(
                                borderRadius: BorderRadius.circular(8),
                                boxShadow: const [
                                  BoxShadow(
                                    color: Color(0x66000000),
                                    blurRadius: 10,
                                    offset: Offset(0, 4),
                                  ),
                                ],
                              ),
                              child: ClipRRect(
                                borderRadius: BorderRadius.circular(8),
                                child: _LiveMiniBoard(
                                  game: round.game,
                                  size: size.toDouble(),
                                  batchKey: liveBatchKey,
                                ),
                              ),
                            ),
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            if (pill != null)
              Positioned(
                left: 0,
                right: 0,
                top: board != null ? top - 32 : names + 4,
                child: Center(child: ResultPill(text: pill)),
              ),
            if (round.hidden)
              Positioned(
                left: 0,
                right: 0,
                top: names - 40,
                child: Center(
                  child: ResultPill(text: 'Show result', onTap: onReveal),
                ),
              ),
            Positioned(
              left: 0,
              right: 0,
              bottom: 0,
              height: barHeight,
              child: _Past(
                event: event,
                a: a,
                b: b,
                games: meetings,
                shown: [
                  for (final other in meetings.take(at + 1))
                    if (other.points != null) other,
                ],
                aGround: aGround,
                bGround: bGround,
                defer: deferPast,
                block: true,
              ),
            ),
          ],
        );
      },
    );
  }
}

/// The player's event as a strip of faces, the result under each. A tap goes
/// to that round; more of them than fit scroll sideways, the one on the page
/// in the middle.
class _Faces extends StatefulWidget {
  const _Faces({
    required this.rounds,
    required this.selected,
    required this.playing,
    required this.onPlay,
    required this.onPick,
  });

  final List<EventRound> rounds;
  final int selected;
  final bool playing;
  final VoidCallback? onPlay;
  final ValueChanged<int> onPick;

  @override
  State<_Faces> createState() => _FacesState();
}

class _FacesState extends State<_Faces> {
  /// The photos on the strip, by player and size. A drag over the rounds moves
  /// the ring alone, and the same widget is not built again.
  final _photos = <(String, double), Widget>{};
  final _strip = ScrollController();

  /// The room of one round: a face of 36, its ring and a gap.
  static double get _slot => sized(48);

  /// The scroll that puts the round on the page in the middle of the strip.
  double _middle(double width) {
    final most = math.max(0.0, widget.rounds.length * _slot - width);
    return (_slot * (widget.selected + .5) - width / 2).clamp(0.0, most);
  }

  void _follow({required bool jump}) {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || !_strip.hasClients) return;
      final to = _middle(_strip.position.viewportDimension);
      if (jump || MediaQuery.disableAnimationsOf(context)) {
        _strip.jumpTo(to);
      } else {
        unawaited(
          _strip.animateTo(
            to,
            duration: const Duration(milliseconds: 260),
            curve: Curves.easeOutCubic,
          ),
        );
      }
    });
  }

  @override
  void initState() {
    super.initState();
    _follow(jump: true);
  }

  @override
  void dispose() {
    _strip.dispose();
    super.dispose();
  }

  @override
  void didUpdateWidget(_Faces old) {
    super.didUpdateWidget(old);
    final other =
        old.rounds.firstOrNull?.game.gameId !=
        widget.rounds.firstOrNull?.game.gameId;
    if (other || old.selected != widget.selected) _follow(jump: other);
    // Another player's rounds have other faces.
    if (old.rounds.firstOrNull?.game.gameId !=
            widget.rounds.firstOrNull?.game.gameId ||
        old.rounds.length != widget.rounds.length) {
      _photos.clear();
    }
  }

  Widget _photo(PlayerCard player, double size) =>
      _photos[(eventPlayerKey(player), size)] ??= _FacePhoto(
        player: player,
        size: size,
      );

  @override
  Widget build(BuildContext context) {
    final _Faces(:rounds, :selected, :playing, :onPlay, :onPick) = widget;
    final colors = context.colors;
    return Row(
      children: [
        if (onPlay != null) ...[
          PlayButton(
            playing: playing,
            label: 'Play the rounds',
            onPressed: onPlay,
          ),
          const SizedBox(width: 12),
        ],
        Expanded(
          child: LayoutBuilder(
            builder: (context, box) {
              final slot = _slot;
              return SingleChildScrollView(
                controller: _strip,
                scrollDirection: Axis.horizontal,
                primary: false,
                child: Row(
                  children: [
                    for (final (i, round) in rounds.indexed)
                      SizedBox(
                        width: slot,
                        child: Semantics(
                          button: true,
                          selected: i == selected,
                          label: '${round.roundName}, ${round.opponent.name}',
                          onTap: () => onPick(i),
                          child: GestureDetector(
                            behavior: HitTestBehavior.opaque,
                            excludeFromSemantics: true,
                            onTap: () => onPick(i),
                            child: ExcludeSemantics(
                              child: Column(
                                mainAxisAlignment: MainAxisAlignment.center,
                                children: [
                                  _Face(
                                    key: ValueKey(
                                      eventPlayerKey(round.opponent),
                                    ),
                                    selected: i == selected,
                                    child: _photo(round.opponent, sized(43)),
                                  ),
                                  const SizedBox(height: 4),
                                  FittedBox(
                                    fit: BoxFit.scaleDown,
                                    child: _mark(colors, round, i),
                                  ),
                                ],
                              ),
                            ),
                          ),
                        ),
                      ),
                  ],
                ),
              );
            },
          ),
        ),
      ],
    );
  }

  Widget _mark(AppColors colors, EventRound round, int index) {
    final points = round.points;
    if (points == null) {
      return round.live
          ? Container(
              width: 7,
              height: 16,
              alignment: Alignment.center,
              child: CircleAvatar(radius: 3, backgroundColor: colors.brand),
            )
          : Text(
              round.hidden ? '?' : 'R${round.number ?? index + 1}',
              style: AppTypography.textXsMedium.copyWith(
                fontSize: 11.f,
                height: 16 / 11,
                color: colors.textSecondary,
              ),
            );
    }
    return Text(
      pointsText(points),
      style: AppTypography.textXsBold.copyWith(
        fontSize: 13.f,
        height: 16 / 13,
        color: points == 1
            ? colors.success
            : points == 0
            ? colors.danger
            : colors.textPrimaryMuted,
      ),
    );
  }
}

/// A face with the ring that says it is the one on the page.
class _Face extends StatelessWidget {
  const _Face({super.key, required this.selected, required this.child});

  final bool selected;
  final Widget child;

  @override
  Widget build(BuildContext context) => Container(
    padding: const EdgeInsets.all(1.5),
    decoration: BoxDecoration(
      shape: BoxShape.circle,
      border: Border.all(
        width: 2,
        color: selected ? context.colors.brand : Colors.transparent,
      ),
    ),
    child: child,
  );
}

class _FacePhoto extends ConsumerWidget {
  const _FacePhoto({required this.player, required this.size});

  final PlayerCard player;
  final double size;

  @override
  Widget build(BuildContext context, WidgetRef ref) => PlayerInitialsAvatar(
    photoUrl: ref.watch(playerPhotoProvider(player.fideId)).valueOrNull,
    initials: playerInitials(player.name),
    size: math.max(6, size - 7),
    isCircular: true,
  );
}

// ------------------------------------------------------------------- a match

class _MatchStage extends ConsumerWidget {
  const _MatchStage({
    required this.event,
    required this.games,
    required this.played,
    required this.live,
    required this.reached,
    required this.whatIf,
    required this.won,
    required this.label,
    required this.onGame,
    required this.onReveal,
  });

  final HeadToHeadEvent event;
  final List<EventRound> games;
  final List<EventRound> played;
  final EventRound? live;
  final int reached;
  final double? whatIf;
  final bool? won;
  final String Function(int index) label;
  final ValueChanged<EventRound> onGame;
  final VoidCallback? onReveal;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final a = games.first.me;
    final b = games.first.opponent;
    final (aGround, bGround) = _groundsOf(ref, a, b);
    final compact = played.isNotEmpty || live != null;
    final bar = _Past.heightFor(a, b, compact: compact);
    return Column(
      children: [
        Expanded(
          child: MatchGround(
            a: a,
            b: b,
            aName: event.shortName(a),
            bName: event.shortName(b),
            aGround: aGround,
            bGround: bGround,
            results: [for (final game in played) game.points!, ?whatIf],
            reached: whatIf == null ? reached : played.length + 1,
            trying: whatIf != null,
            out: whatIf == null && reached == played.length ? won : null,
            nowLabel: live == null
                ? null
                : '${label(games.indexOf(live!))}, now',
            labelOf: (index) => label(
              index < played.length
                  ? games.indexOf(played[index])
                  : games.indexOf(live!),
            ),
            onGame: (index) =>
                onGame(index < played.length ? played[index] : live!),
            onReveal: onReveal,
          ),
        ),
        SizedBox(
          height: bar,
          child: _Past(
            event: event,
            a: a,
            b: b,
            games: games,
            shown: played.take(reached).toList(),
            aGround: aGround,
            bGround: bGround,
            unit: 'match',
            compact: compact,
            whatIf: whatIf,
          ),
        ),
      ],
    );
  }
}

/// The match as a line of scores, dragged or played.
class _MatchRail extends StatelessWidget {
  const _MatchRail({
    required this.played,
    required this.reached,
    required this.playing,
    required this.onPlay,
    required this.onPick,
  });

  final List<EventRound> played;
  final int reached;
  final bool playing;
  final VoidCallback onPlay;
  final ValueChanged<int> onPick;

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final count = played.length;
    var a = 0.0;
    final scores = <String>['0–0'];
    for (final (i, game) in played.indexed) {
      a += game.points!;
      scores.add('${pointsText(a)}–${pointsText(i + 1 - a)}');
    }
    return Row(
      children: [
        PlayButton(
          playing: playing,
          label: 'Play the match',
          onPressed: onPlay,
        ),
        const SizedBox(width: 10),
        Expanded(
          child: Semantics(
            slider: true,
            label: 'Game',
            value: scores[reached],
            increasedValue: scores[math.min(count, reached + 1)],
            decreasedValue: scores[math.max(0, reached - 1)],
            onIncrease: () => onPick(math.min(count, reached + 1)),
            onDecrease: () => onPick(math.max(0, reached - 1)),
            child: ExcludeSemantics(
              child: LayoutBuilder(
                builder: (context, box) {
                  const inset = 20.0;
                  final width = box.maxWidth - inset * 2;
                  double x(int at) => inset + width * at / count;
                  int at(double dx) =>
                      ((dx - inset) / width * count).round().clamp(0, count);
                  final every = (count / 6).ceil();
                  return GestureDetector(
                    behavior: HitTestBehavior.opaque,
                    onTapDown: (d) => onPick(at(d.localPosition.dx)),
                    onHorizontalDragUpdate: (d) =>
                        onPick(at(d.localPosition.dx)),
                    child: Stack(
                      children: [
                        Positioned(
                          left: inset,
                          right: inset,
                          top: 19,
                          height: 3,
                          child: ColoredBox(color: colors.dividerStrong),
                        ),
                        AnimatedPositioned(
                          duration: const Duration(milliseconds: 250),
                          left: inset,
                          width: width * reached / count,
                          top: 19,
                          height: 3,
                          child: ColoredBox(color: colors.brand),
                        ),
                        for (var i = 0; i <= count; i++) ...[
                          Positioned(
                            left: x(i) - (i == reached ? 9 : 4),
                            top: 20.5 - (i == reached ? 9 : 4),
                            child: CircleAvatar(
                              radius: i == reached ? 9 : 4,
                              backgroundColor: i == reached
                                  ? colors.brand
                                  : i < reached
                                  ? colors.textPrimary
                                  : colors.tabInactive,
                            ),
                          ),
                          if (i == reached ||
                              i % every == 0 && (i - reached).abs() >= every ||
                              i == count && count - reached >= every)
                            Positioned(
                              left: i == count ? null : x(i) - 30,
                              right: i == count ? 0 : null,
                              width: i == count ? null : 60,
                              top: 36,
                              child: Text(
                                scores[i],
                                textAlign: TextAlign.center,
                                maxLines: 1,
                                softWrap: false,
                                overflow: TextOverflow.visible,
                                style: AppTypography.textXsMedium.copyWith(
                                  height: 16 / 12,
                                  color: i == reached
                                      ? colors.textPrimary
                                      : colors.textSecondary,
                                  fontWeight: i == reached
                                      ? FontWeight.w700
                                      : null,
                                ),
                              ),
                            ),
                        ],
                      ],
                    ),
                  );
                },
              ),
            ),
          ),
        ),
      ],
    );
  }
}

/// The three ways the game being played can end.
class _WhatIf extends StatelessWidget {
  const _WhatIf({
    required this.a,
    required this.b,
    required this.value,
    required this.onChanged,
  });

  final String a;
  final String b;
  final double? value;
  final ValueChanged<double> onChanged;

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    return Row(
      spacing: 8,
      children: [
        for (final (result, text, flex) in [
          (1.0, '$a wins', 3),
          (.5, 'Draw', 2),
          (0.0, '$b wins', 3),
        ])
          Expanded(
            flex: flex,
            child: Semantics(
              button: true,
              selected: value == result,
              child: InkWell(
                borderRadius: BorderRadius.circular(12),
                onTap: () => onChanged(result),
                child: Container(
                  height: sized(46),
                  alignment: Alignment.center,
                  padding: const EdgeInsets.symmetric(horizontal: 8),
                  decoration: BoxDecoration(
                    color: value == result ? colors.brand : null,
                    borderRadius: BorderRadius.circular(12),
                    border: Border.all(color: colors.brand, width: 1.5),
                  ),
                  child: FittedBox(
                    fit: BoxFit.scaleDown,
                    child: Text(
                      text,
                      style: AppTypography.textSmBold.copyWith(
                        color: value == result
                            ? colors.inkOnAccent
                            : colors.textPrimary,
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ),
      ],
    );
  }
}
