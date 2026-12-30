import 'dart:async';
import 'dart:math' as math;

import 'package:chessever2/providers/favorite_players_provider.dart';
import 'package:chessever2/repository/favorites/models/favorite_player.dart';
import 'package:chessever2/screens/head_to_head/head_to_head_links.dart';
import 'package:chessever2/screens/head_to_head/head_to_head_event.dart';
import 'package:chessever2/screens/head_to_head/head_to_head_screen.dart';
import 'package:chessever2/screens/head_to_head/player_ground.dart';
import 'package:chessever2/screens/home/widget/bottom_nav_bar.dart'
    show botvinnikTabAvailableProvider;
import 'package:chessever2/screens/standings/player_standing_model.dart';
import 'package:chessever2/screens/tour_detail/about/boards_ground.dart';
import 'package:chessever2/screens/tour_detail/about/event_days.dart';
import 'package:chessever2/screens/tour_detail/about/event_page_provider.dart';
import 'package:chessever2/screens/tour_detail/about/event_pieces.dart';
import 'package:chessever2/screens/tour_detail/about/event_plan_view.dart';
import 'package:chessever2/screens/tour_detail/about/event_sheets.dart';
import 'package:chessever2/screens/tour_detail/about/event_story.dart';
import 'package:chessever2/screens/tour_detail/about/event_wall.dart';
import 'package:chessever2/screens/tour_detail/about/event_words.dart';
import 'package:chessever2/screens/tour_detail/about/knockout_ground.dart';
import 'package:chessever2/screens/tour_detail/about/knockout_story.dart';
import 'package:chessever2/screens/tour_detail/about/race_ground.dart';
import 'package:chessever2/screens/tour_detail/before_start/event_schedule.dart';
import 'package:chessever2/screens/tour_detail/before_start/event_star_reminder.dart';
import 'package:chessever2/screens/tour_detail/bracket/models/knockout_bracket.dart';
import 'package:chessever2/screens/tour_detail/combined/combined_games_provider.dart'
    show combinedRoundsKey, combinedRoundsProvider;
import 'package:chessever2/screens/tour_detail/games_tour/models/games_tour_model.dart';
import 'package:chessever2/screens/tour_detail/games_tour/widgets/game_card_wrapper/game_card_wrapper_provider.dart';
import 'package:chessever2/screens/tour_detail/provider/tour_detail_mode_provider.dart';
import 'package:chessever2/screens/tour_detail/provider/tour_detail_screen_provider.dart';
import 'package:chessever2/screens/tour_detail/team_tour/team_player_nav.dart';
import 'package:chessever2/utils/haptic_feedback_service.dart';
import 'package:flutter/foundation.dart' show setEquals;
import 'package:chessever2/utils/event_location.dart';
import 'package:flutter/material.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:chessever2/theme/app_colors.dart';
import 'package:intl/intl.dart';

/// The event as one picture: who is coming before it, who leads during it,
/// who won after it. A round robin and an open are a race for points, a
/// knockout is the ground of the last one standing, and a broadcast of the
/// top boards is a wall of its matches.
class EventPage extends ConsumerStatefulWidget {
  const EventPage({super.key, required this.data, required this.onOpenTab});

  final EventPageData data;
  final ValueChanged<TournamentDetailScreenMode> onOpenTab;

  @override
  ConsumerState<EventPage> createState() => _EventPageState();
}

class _EventPageState extends ConsumerState<EventPage>
    with SingleTickerProviderStateMixin {
  static final DateFormat _fullDayFormat = DateFormat('EEEE, MMMM d');
  static final DateFormat _shortDateFormat = DateFormat('MMM d');

  /// Which round the page is at. It follows the event until the reader moves
  /// the slider.
  late final AnimationController _at = AnimationController.unbounded(
    vsync: this,
    value: _last.toDouble(),
  );
  Timer? _play;
  bool _playing = false;
  bool _startedPlayAtWall = false;
  int? _day;
  int? _calendar;
  bool _reveal = false;

  /// Cached outside AnimatedBuilder so scrubbing/playing does not regroup
  /// boards or scan favorites on every frame.
  List<FavoritePlayer>? _favSource;
  bool Function(PlayerCard)? _lovedFn;
  List<List<EventRacer>> _lanes = const [];
  EventRace? _lanesOf;
  Set<String> _lanesFor = const {};
  List<GamesTourModel>? _boardsGames;
  EventSteps? _boardsSteps;
  EventProgress? _boardsProgress;
  List<FavoritePlayer>? _boardsFavs;
  EventBoards? _cachedBoards;

  EventPageData get _data => widget.data;
  bool get _hidden => _data.hidden && !_reveal;

  int get _last =>
      _data.race?.last ??
      _data.knockout?.done ??
      (_data.boards != null ? _data.progress.reached : 0);

  /// The first stop: a wall of boards has none before its first round.
  int get _first => _data.boards != null && _data.race == null ? 1 : 0;

  @override
  void didUpdateWidget(EventPage old) {
    super.didUpdateWidget(old);
    if (widget.data.hidden && !old.data.hidden) {
      _reveal = false;
    }
    final was =
        old.data.race?.last ??
        old.data.knockout?.done ??
        (old.data.boards != null ? old.data.progress.reached : 0);
    if (_last < was) {
      _at.value = math.min(_at.value, _last.toDouble());
    } else if (_last > was && !_playing && _at.value >= was - .01) {
      // A new result, while the reader looks at the latest.
      unawaited(_go(_last, const Duration(milliseconds: 700)));
    }
  }

  @override
  void dispose() {
    _play?.cancel();
    _at.dispose();
    super.dispose();
  }

  void _stop() {
    _play?.cancel();
    _play = null;
    _at.stop();
    _startedPlayAtWall = false;
    if (_playing && mounted) setState(() => _playing = false);
    _playing = false;
  }

  /// Stops, and never between two rounds.
  void _halt() {
    _stop();
    final nearest = _at.value.round();
    if ((_at.value - nearest).abs() > .001) {
      unawaited(_go(nearest, const Duration(milliseconds: 220)));
    }
  }

  Future<void> _go(int to, Duration duration) async {
    if (MediaQuery.disableAnimationsOf(context)) {
      _at.value = to.toDouble();
      return;
    }
    try {
      await _at
          .animateTo(to.toDouble(), duration: duration, curve: Curves.linear)
          .orCancel;
    } on TickerCanceled {
      // The reader took over.
    }
  }

  void _togglePlay() {
    HapticFeedbackService.cardTap();
    if (_playing) return _halt();
    if (_at.value >= _last - .01) {
      // Avoid a throwaway 190ms EventWall mount when replaying from the end.
      _startedPlayAtWall = false;
      _at.value = _first.toDouble();
    } else {
      _startedPlayAtWall =
          _data.race != null && _data.race!.byRound && _at.value < .2;
    }
    setState(() => _playing = true);
    _play = Timer(const Duration(milliseconds: 500), _step);
  }

  Future<void> _step() async {
    if (!mounted || !_playing) return;
    final to = (_at.value + 1e-6).floor() + 1;
    if (to > _last) return _stop();
    await _go(to, _stepTime(to));
    if (!mounted || !_playing) return;
    if (to >= _last) return _stop();
    _play = Timer(
      Duration(milliseconds: _data.knockout != null ? 1500 : 800),
      _step,
    );
  }

  Duration _stepTime(int to) {
    final story = _data.knockout;
    if (story == null) return const Duration(milliseconds: 950);
    final games = story.stages[to - 1].fold(
      1,
      (most, slot) => math.max(most, slot.duel?.results.length ?? 0),
    );
    return Duration(milliseconds: math.min(5200, 900 + games * 420));
  }

  // --------------------------------------------------------------- the ways on

  Future<void> _openPlayer(EventRacer racer, int step) async {
    final live = racer.liveIn(step);
    final here = live ?? racer.rounds[step]?.lastOrNull;
    final latest =
        here ??
        (racer.rounds.keys.toList()..sort())
            .where((round) => round <= math.max(1, step))
            .map((round) => racer.rounds[round]!.last)
            .lastOrNull;
    if (latest != null && canOpenHeadToHead(latest.game)) {
      return HeadToHeadScreen.open(context, latest.game, me: racer.card);
    }
    _openCard(racer.card, racer.standing);
  }

  void _openCard(PlayerCard card, [PlayerStandingModel? standing]) {
    HapticFeedbackService.navigation();
    openPlayerScoreCard(
      context,
      ref,
      standing ??
          PlayerStandingModel(
            countryCode: card.countryCode,
            title: card.title.isEmpty ? null : card.title,
            name: card.name,
            score: card.rating,
            scoreChange: 0,
            hasRatingDiff: false,
            hasRating: card.rating > 0,
            matchScore: null,
            fideId: card.fideId,
          ),
    );
  }

  /// Before the start: the pairing if there is one, else the player.
  Future<void> _openComing(WallPlayer player) async {
    final game = _data.event?.roundsOf(player.key).firstOrNull?.game;
    if (game != null && canOpenHeadToHead(game)) {
      return HeadToHeadScreen.open(context, game, me: player.card);
    }
    _openCard(player.card);
  }

  void _openDuel(KnockoutDuel duel) {
    final stage = _data.knockout!.stages.indexWhere(
      (slots) => slots.any((slot) => slot.duel?.match.key == duel.match.key),
    );
    final facts = headToHeadOfMatch(
      duel.match,
      stage: stage < 0 ? '' : _data.knockout!.labels[stage],
    );
    if (facts == null) return;
    unawaited(HeadToHeadScreen.open(context, facts.$1, match: facts.$2));
  }

  Future<void> _watch(GamesTourModel game, List<GamesTourModel> among) {
    HapticFeedbackService.navigation();
    return ref
        .read(gameCardWrapperProvider)
        .navigateToChessBoard(
          context: context,
          orderedGames: among,
          gameIndex: among.indexWhere((other) => other.gameId == game.gameId),
          onReturnFromChessboard: null,
        );
  }

  void _details() {
    final tour = _data.tour;
    if (tour == null) return;
    HapticFeedbackService.cardTap();
    unawaited(
      showEventDetails(
        context,
        tour: tour,
        players: _data.players.length,
        plan: _data.plan,
      ),
    );
  }

  void _howItWorks() {
    final tour = _data.tour;
    final plan = _data.plan;
    if (tour == null || plan == null) return;
    HapticFeedbackService.cardTap();
    unawaited(
      showEventPlan(
        context,
        plan: plan,
        event: tour.groupBroadcastId,
        tour: tour.id,
      ),
    );
  }

  // ----------------------------------------------------------------- the page

  @override
  Widget build(BuildContext context) {
    // Another tab in front: nothing plays behind it.
    ref.listen(selectedTourModeProvider, (_, mode) {
      if (mode != TournamentDetailScreenMode.about && _playing) _halt();
    });
    final clearCorner = ref.watch(botvinnikTabAvailableProvider);
    final day24 = MediaQuery.alwaysUse24HourFormatOf(context);
    if (_data.moment == EventMoment.soon) {
      return _soon(context, clearCorner: clearCorner, day24: day24);
    }
    if (_data.moment == EventMoment.before) {
      return _before(context, clearCorner: clearCorner, day24: day24);
    }
    if (_hidden) {
      return _covered(context, clearCorner: clearCorner, day24: day24);
    }
    final favorites =
        ref.watch(favoritePlayersProviderNew).valueOrNull ??
        const <FavoritePlayer>[];
    if (!identical(favorites, _favSource) || _lovedFn == null) {
      _favSource = favorites;
      _lovedFn = favoritesMatcher(favorites);
    }
    final loved = _lovedFn!;
    DateTime? raceNextStart;
    if (_data.race case final race?) {
      final keys = {
        for (final racer in race.racers)
          if (loved(racer.card)) racer.key,
      };
      if (_lanesOf != race || !setEquals(_lanesFor, keys)) {
        _lanesOf = race;
        _lanesFor = keys;
        _lanes = race.lanes(
          front: race.progress.playing ? 5 : 6,
          isLoved: (racer) => keys.contains(racer.key),
        );
      }
      final now = DateTime.now();
      raceNextStart = [
        for (final s in race.steps.timed)
          if (s.number > race.progress.reached && s.startsAt!.isAfter(now))
            s.startsAt!,
      ].firstOrNull;
    } else if (_data.knockout == null && _data.boards != null) {
      if (!identical(_boardsGames, _data.boards) ||
          !identical(_boardsSteps, _data.steps) ||
          _boardsProgress?.done != _data.progress.done ||
          _boardsProgress?.playing != _data.progress.playing ||
          !identical(_boardsFavs, favorites)) {
        _boardsGames = _data.boards;
        _boardsSteps = _data.steps;
        _boardsProgress = _data.progress;
        _boardsFavs = favorites;
        _cachedBoards = EventBoards.of(
          steps: _data.steps!,
          progress: _data.progress,
          games: _data.boards!,
          isFavorite: loved,
        );
      }
    }
    return AnimatedBuilder(
      animation: _at,
      builder: (context, _) => switch (_data) {
        EventPageData(:final knockout?) => _knockout(
          context,
          knockout,
          loved: loved,
          clearCorner: clearCorner,
          day24: day24,
        ),
        EventPageData(:final race?) => _race(
          context,
          race,
          loved: loved,
          lovedKeys: _lanesFor,
          nextStart: raceNextStart,
          clearCorner: clearCorner,
          day24: day24,
        ),
        _ => _boards(
          context,
          boards: _cachedBoards!,
          loved: loved,
          clearCorner: clearCorner,
          day24: day24,
        ),
      },
    );
  }

  String get _title => _data.tour?.name ?? '';

  EventClock _clockFor(bool day24) =>
      EventClock(now: DateTime.now(), day24: day24);

  Widget _frame({
    required (String, String) words,
    required Widget ground,
    required bool clearCorner,
    (String, String)? caption,
    (String, VoidCallback)? action,
    Widget? foot,

    /// [ground] shows how the event is played itself, and scrolls it away.
    bool planInGround = false,
  }) => EventPageFrame(
    title: _title,
    words: words,
    onDetails: _details,
    ground: ground,
    caption: caption,
    action: action,
    foot: foot,
    clearCorner: clearCorner,
    plan: planInGround ? null : _planStrip(),
  );

  Widget? _planStrip() => switch (_data.plan) {
    final plan? when !plan.isEmpty => EventPlanStrip(
      plan: plan,
      event: _data.tour?.groupBroadcastId,
      tour: _data.tour?.id ?? '',
      onTap: _howItWorks,
    ),
    _ => null,
  };

  Widget _slider({required List<String> labels, required String name}) => Row(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      PlayButton(
        playing: _playing,
        label: 'Play the event',
        onPressed: _togglePlay,
      ),
      const SizedBox(width: 6),
      Expanded(
        child: SizedBox(
          height: math.max(48, sized(48)),
          child: EventRail(
            labels: labels,
            at: _at.value - _first,
            name: name,
            onScrub: (at) {
              _stop();
              _at.value = at + _first;
            },
            onRelease: (stop) {
              _stop();
              unawaited(_go(stop + _first, const Duration(milliseconds: 260)));
            },
          ),
        ),
      ),
    ],
  );

  Widget _soon(
    BuildContext context, {
    required bool clearCorner,
    required bool day24,
  }) {
    final tour = _data.tour!;
    final broadcast = ref.watch(selectedBroadcastModelProvider);
    final models = ref.watch(
      tourDetailScreenProvider.select((state) => state.valueOrNull?.tours),
    );
    final rounds = ref
        .watch(combinedRoundsProvider(combinedRoundsKey([tour.id])))
        .valueOrNull;
    final lanes = rounds == null
        ? const <EventScheduleLane>[]
        : buildEventSchedule(
            categories: [
              for (final model in models ?? const [])
                if (model.tour.id == tour.id) model,
            ],
            roundsByTourId: rounds,
            groupName: broadcast?.name,
          );
    final played = lanes.firstOrNull?.days ?? const <EventScheduleDay>[];
    // A single day needs no calendar: the words say when it is.
    final days = played.length > 1 ? played : const <EventScheduleDay>[];
    final clock = _clockFor(day24);
    final start = _data.startsAt;
    final shape = shapeText(
      steps: _data.steps!,
      format: tour.info.format,
      knockout: _data.knockoutFormat,
    );
    final picked = _day != null && _day! < days.length ? days[_day!] : null;
    final place = tour.info.location?.trim() ?? '';
    return _frame(
      clearCorner: clearCorner,
      words: picked != null
          ? (picked.summary, '${_dayAndTimes(clock, picked)}, your time.')
          : (
              start == null ? 'Coming up' : 'Starts ${clock.away(start)}',
              [
                if (days.isEmpty && start != null)
                  '${_fullDayFormat.format(start.toLocal())}.',
                shape,
                'The players aren’t known yet.',
              ].where((text) => text.isNotEmpty).join(' '),
            ),
      caption: days.isEmpty ? null : ('Tap a day to see ', 'when it starts'),
      ground: LayoutBuilder(
        builder: (context, box) {
          final picture = EventPicture(
            url: tour.image ?? '',
            name: tour.name,
            place: place,
            country: eventLocationCountryCode(place) ?? '',
          );
          if (days.isEmpty) return SizedBox.expand(child: picture);
          return Column(
            children: [
              SizedBox(
                // The days come first where there is little room.
                height:
                    (box.maxHeight - EventDays.heightFor(days, box.maxWidth))
                        .clamp(
                          box.maxHeight * .24,
                          math.max(
                            box.maxHeight * .24,
                            math.min(box.maxWidth / 2, box.maxHeight * .5),
                          ),
                        ),
                width: double.infinity,
                child: picture,
              ),
              Expanded(
                child: EventDays(
                  days: days,
                  picked: picked == null ? null : _day,
                  onPick: (day) {
                    HapticFeedbackService.selection();
                    setState(() => _day = _day == day ? null : day);
                  },
                ),
              ),
            ],
          );
        },
      ),
      foot: broadcast == null
          ? null
          : EventStarReminder(
              broadcast: broadcast,
              kinds: starAlertKinds(lanes, broadcast.timeControl),
              heart: true,
            ),
    );
  }

  static String _dayAndTimes(EventClock clock, EventScheduleDay day) {
    final starts = {
      for (final round in day.rounds)
        if (round.startsAt case final at?) clock.time(at),
    }.toList();
    final when = _fullDayFormat.format(day.date);
    return starts.length > 3
        ? '$when, from ${starts.first}'
        : '$when at ${listText(starts)}';
  }

  Widget _before(
    BuildContext context, {
    required bool clearCorner,
    required bool day24,
  }) {
    final clock = _clockFor(day24);
    final start = _data.startsAt;
    final timed = _calendarSteps();
    final story = _data.knockout;
    final pairs = story != null && story.stages.first.length <= 16;
    final players = _data.players;
    final count = players.length;
    final format = _data.tour?.info.format;
    final picked = _calendar == null || _calendar! >= timed.length
        ? null
        : timed[_calendar!];
    final top = players.firstOrNull;
    final sameDay =
        timed.length > 1 &&
        DateUtils.isSameDay(
          timed.first.startsAt!.toLocal(),
          timed.last.startsAt!.toLocal(),
        );
    final (String, String) words;
    if (picked != null) {
      words = (
        picked.name,
        '${capital(clock.dayAndTime(picked.startsAt!))}, your time.',
      );
    } else {
      final title = start == null ? 'Coming up' : 'Starts ${clock.away(start)}';
      words = (
        title,
        _data.knockoutFormat
            ? '$count players, one winner.${pairs ? ' Tap a player to see who they meet.' : ''}'
            : isRoundRobinFormat(format)
            ? '$count players are in. ${meetsText(format)}'
            : top == null || top.rating <= 0
            ? '$count players are in.'
            : '$count players are in. The top seed is '
                  '${_data.event!.shortName(top)}, rated ${top.rating}.',
      );
    }
    return _frame(
      clearCorner: clearCorner,
      words: words,
      ground: pairs
          ? KnockoutGround(
              story: story,
              at: 0,
              nameOf: _participantName,
              isLoved: watchFavorites(ref),
              onDuel: _openDuel,
            )
          : _wall(),
      caption: timed.length > 1 ? ('Drag to see ', 'every round') : null,
      foot: timed.length < 2
          ? null
          : SizedBox(
              height: math.max(48, sized(48)),
              child: EventRail(
                labels: [
                  for (final (i, step) in timed.indexed)
                    i == 0 || i == timed.length - 1
                        ? sameDay
                              ? clock.time(step.startsAt!)
                              : _shortDateFormat.format(
                                  step.startsAt!.toLocal(),
                                )
                        : step.playoff
                        ? 'Playoff'
                        : step.name == 'Round ${step.number}'
                        ? '${step.number}'
                        : '',
                ],
                at: (_calendar ?? 0).toDouble(),
                name: 'Round',
                onScrub: (at) {
                  final next = at.round();
                  if (next != _calendar) setState(() => _calendar = next);
                },
                onRelease: (stop) {
                  HapticFeedbackService.selection();
                  if (stop != _calendar) setState(() => _calendar = stop);
                },
              ),
            ),
    );
  }

  /// The rounds a reader can look up. The games of one stage ("Semifinals |
  /// Game 2") are one entry, at the first of them.
  List<EventStep> _calendarSteps() {
    final names = <String>{};
    return [
      for (final step in _data.steps?.timed ?? const <EventStep>[])
        if (step.name.split('|').first.trim() case final name
            when names.add(name))
          EventStep(
            number: step.number,
            name: name,
            startsAt: step.startsAt,
            playoff: step.playoff,
          ),
    ];
  }

  Widget _wall([bool Function(PlayerCard)? isLoved]) {
    final loved = isLoved ?? watchFavorites(ref);
    return EventWall(
      onPlayer: (player) => unawaited(_openComing(player)),
      onEveryone: () =>
          widget.onOpenTab(TournamentDetailScreenMode.standings),
      players: [
        for (final card in _data.players)
          WallPlayer(
            key: eventPlayerKey(card),
            card: card,
            name: _data.event!.shortName(card),
            loved: loved(card),
          ),
      ],
    );
  }

  /// No Spoilers: who plays, and not how it went.
  Widget _covered(
    BuildContext context, {
    required bool clearCorner,
    required bool day24,
  }) => _frame(
    clearCorner: clearCorner,
    words: (
      'Results are hidden',
      'No Spoilers is on for this event. Everyone who plays is here.',
    ),
    ground: _wall(),
    caption: ('${_data.players.length} ', 'players'),
    action: ('Show results', () => setState(() => _reveal = true)),
  );

  // ------------------------------------------------------------------ the race

  Widget _race(
    BuildContext context,
    EventRace race, {
    required bool Function(PlayerCard) loved,
    required Set<String> lovedKeys,
    required DateTime? nextStart,
    required bool clearCorner,
    required bool day24,
  }) {
    String nameOf(EventRacer racer) => _data.event!.shortName(racer.card);
    final at = _at.value.clamp(0.0, race.last.toDouble());
    final step = (at + .02).floor();
    final moving = at - step > .02;
    final now = moving ? step + 1 : step;
    final steps = race.steps;
    final playing = race.progress.playing && step == race.last && !moving;
    final named = steps.steps
        .where((s) => s.number == (race.byRound ? now : race.progress.reached))
        .firstOrNull;
    final caption = race.byRound && now == 0
        ? ('Before ', 'the first round')
        : named == null
        ? null
        : (moving || playing ? 'During ' : 'After ', named.inWords);
    final live = playing ? _firstBoard(race.last) : null;
    void standings() => widget.onOpenTab(TournamentDetailScreenMode.standings);
    // The faces step aside first, then the lanes come and start to move.
    // Skip mounting EventWall during replay from the end.
    final useWallTransition =
        race.byRound && at < 1 && (!_playing || _startedPlayAtWall);
    final wall = useWallTransition && at < .2 ? 1 - glide(at / .2) : 0.0;
    final raceOpacity = useWallTransition ? glide((at - .12) / .2) : 1.0;
    final raceAt = useWallTransition && at > 0
        ? math.max(0.0, (at - .3) / .7)
        : at;
    final strip = _planStrip();
    final head = strip == null
        ? null
        : Padding(
            padding: const EdgeInsets.fromLTRB(16, 0, 16, 12),
            child: strip,
          );
    final raceGround = RaceGround(
      head: head,
      race: race,
      lanes: _lanes,
      at: raceAt,
      nameOf: nameOf,
      lovedKeys: lovedKeys,
      over: _data.over,
      onPlayer: (racer) {
        _halt();
        unawaited(
          _openPlayer(racer, race.byRound ? step : race.progress.reached),
        );
      },
      onCrowd: standings,
    );
    return _frame(
      clearCorner: clearCorner,
      words: raceWords(
        race,
        at: at,
        over: _data.over,
        ranked: _data.ranked,
        qualifies: _data.qualifies,
        nameOf: nameOf,
        lovedKeys: lovedKeys,
        clock: _clockFor(day24),
        nextStart: nextStart,
      ),
      planInGround: true,
      ground: Stack(
        fit: StackFit.expand,
        children: [
          if (wall < 1)
            raceOpacity >= 1
                ? raceGround
                : FadeTransition(
                    opacity: AlwaysStoppedAnimation<double>(raceOpacity),
                    child: raceGround,
                  ),
          if (wall > 0)
            IgnorePointer(
              ignoring: wall < 1,
              child: FadeTransition(
                opacity: AlwaysStoppedAnimation<double>(wall),
                child: RepaintBoundary(
                  child: ColoredBox(
                    color: context.colors.background,
                    child: Column(
                      children: [
                        ?head,
                        Expanded(child: _wall(loved)),
                      ],
                    ),
                  ),
                ),
              ),
            ),
        ],
      ),
      caption: caption,
      action: race.small && live != null
          ? ('Watch board 1', () => unawaited(_watch(live.$1, live.$2)))
          : ('Full standings', standings),
      foot: race.byRound && race.last > 0
          ? _slider(
              labels: [
                for (var i = 0; i <= race.last; i++)
                  i > steps.total ? 'Playoff' : '$i',
              ],
              name: 'Round',
            )
          : null,
    );
  }

  /// The first board still going in [step], among the round's games.
  (GamesTourModel, List<GamesTourModel>)? _firstBoard(int step) {
    final seen = <String>{};
    final games = [
      for (final racer in _data.race!.racers)
        for (final round in racer.rounds[step] ?? const <EventRound>[])
          if (seen.add(round.game.gameId)) round.game,
    ]..sort((a, b) => (a.boardNr ?? 9999).compareTo(b.boardNr ?? 9999));
    final live = games
        .where((game) => !game.effectiveGameStatus.isFinished)
        .firstOrNull;
    return live == null ? null : (live, games);
  }

  // ------------------------------------------------------- only the top boards

  Widget _boards(
    BuildContext context, {
    required EventBoards boards,
    required bool Function(PlayerCard) loved,
    required bool clearCorner,
    required bool day24,
  }) {
    final last = math.max(1, boards.last);
    final at = _at.value.clamp(1.0, last.toDouble());
    final step = at.round();
    final count = boards.games[step]?.length ?? 0;
    return _frame(
      clearCorner: clearCorner,
      words: boardsWords(
        boards,
        at: at,
        over: _data.over,
        nameOf: _data.event!.shortName,
      ),
      ground: BoardsGround(
        boards: boards,
        at: at,
        nameOf: _data.event!.shortName,
        isLoved: loved,
        onGame: (game) {
          _halt();
          if (canOpenHeadToHead(game)) {
            unawaited(HeadToHeadScreen.open(context, game));
          } else {
            unawaited(_watch(game, boards.games[step]!));
          }
        },
      ),
      caption: (
        '$count board${count == 1 ? '' : 's'} in ',
        boards.steps.steps
                .where((s) => s.number == step)
                .firstOrNull
                ?.inWords ??
            'this round',
      ),
      action: (
        'All boards',
        () => widget.onOpenTab(TournamentDetailScreenMode.games),
      ),
      foot: last < 2
          ? null
          : _slider(
              labels: [
                for (var i = 1; i <= last; i++)
                  boards.steps.steps
                              .where((s) => s.number == i)
                              .firstOrNull
                              ?.playoff ??
                          false
                      ? 'Playoff'
                      : '$i',
              ],
              name: 'Round',
            ),
    );
  }

  // --------------------------------------------------------------- a knockout

  String _participantName(BracketParticipant player) =>
      _data.event!.shortName(cardOfParticipant(player));

  Widget _knockout(
    BuildContext context,
    KnockoutStory story, {
    required bool Function(PlayerCard) loved,
    required bool clearCorner,
    required bool day24,
  }) {
    final at = _at.value.clamp(0.0, story.done.toDouble());
    final stage = (at + 1e-6).floor();
    final moving = at - stage > .001;
    final now = stage == story.done && !story.over;
    final current =
        moving || now && (story.playing || story.decided(stage).isNotEmpty);
    final about = current ? stage : stage - 1;
    final out = moving || about < 0
        ? const <KnockoutDuel>[]
        : story.decided(about);
    final lastOut = out.isEmpty && !moving && stage > 0
        ? story.decided(stage - 1)
        : out;
    final outStage = out.isEmpty ? stage - 1 : about;
    return _frame(
      clearCorner: clearCorner,
      words: knockoutWords(
        story,
        at: at,
        nameOf: _participantName,
        isLoved: (player) => loved(cardOfParticipant(player)),
      ),
      ground: KnockoutGround(
        story: story,
        at: at,
        nameOf: _participantName,
        isLoved: loved,
        onDuel: (duel) {
          _halt();
          _openDuel(duel);
        },
      ),
      caption: about < 0
          ? ('Before ', 'the first match')
          : (current ? 'During ' : 'After ', stageInWords(story.labels[about])),
      action: lastOut.isEmpty
          ? null
          : (
              'Who went out',
              () async {
                _halt();
                final duel = await showWhoWentOut(
                  context,
                  stage: story.labels[outStage],
                  duels: lastOut,
                  nameOf: _participantName,
                );
                if (duel != null && mounted) _openDuel(duel);
              },
            ),
      foot: story.done == 0
          ? null
          : _slider(
              labels: [
                for (var i = 0; i <= story.done; i++) '${story.left(i)}',
              ],
              name: 'Players left',
            ),
    );
  }
}
