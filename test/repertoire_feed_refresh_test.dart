import 'dart:async';
import 'dart:convert';

import 'package:chessever2/repository/supabase/game/game_repository.dart';
import 'package:chessever2/repository/supabase/game/games.dart';
import 'package:chessever2/screens/group_event/smart_event/smart_aggregate_event_provider.dart';
import 'package:chessever2/screens/my_space/providers/repertoire_feed_refresher.dart';
import 'package:chessever2/screens/my_space/providers/repertoire_match.dart';
import 'package:chessever2/screens/tour_detail/games_tour/models/games_tour_model.dart';
import 'package:chessever2/widgets/game_filter/game_filter_model.dart';
import 'package:dartchess/dartchess.dart';
import 'package:fake_async/fake_async.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

/// A Repertoire feed refreshes itself by reading its newest days again and
/// merging them into what is loaded, by game id: the list is never thrown
/// away, a failed read never empties it, and a failed older page is kept as
/// state with a way to ask again.

final _today = DateTime(2026, 9, 29);
final _yesterday = DateTime(2026, 9, 28);
final _before = DateTime(2026, 9, 27);
final _noon = DateTime.utc(2026, 9, 29, 12);

Games _game(
  String id,
  DateTime day, {
  bool live = false,
  int rating = 2600,
  DateTime? moved,
  String? white,
}) => Games(
  id: id,
  roundId: 'round',
  roundSlug: 'round',
  tourId: 'tour',
  tourSlug: 'tour',
  name: id,
  eco: 'B90',
  timeControl: 'classical',
  gameDay: day,
  lastMoveTime: moved ?? day,
  fen: Chess.initial.fen,
  lastMove: 'e2e4',
  status: live ? '*' : '1-0',
  lastClockWhite: 500,
  lastClockBlack: 500,
  players: [
    for (final side in ['White', 'Black'])
      Player(
        name: side == 'White' && white != null ? white : '$id $side',
        title: 'GM',
        rating: rating,
        fideId: 0,
        fed: '',
        clock: 500,
        team: '',
      ),
  ],
);

/// The server, as a table of days. A live-only read sees the games in play.
class _Feed implements GameRepository {
  final days = <DateTime, List<Games>>{};
  final reads = <DateTime>[];
  final matches = <RepertoireMatch?>[];
  int probes = 0;

  /// A refresh's light reads, one per day, and its full reads by id.
  final stampReads = <DateTime>[];
  final idReads = <List<String>>[];

  /// Day reads of these days fail.
  final failing = <DateTime>{};

  /// Games the light read does not return yet: the index lagging a move.
  final lagging = <String>{};

  /// Games the read by id does not find: they left the day or the match
  /// between the light read and the full one.
  final vanishing = <String>{};

  List<Games> _on(DateTime day, bool liveOnly) => [
    for (final game in days[day] ?? const <Games>[])
      if (!liveOnly || game.status == '*') game,
  ];

  @override
  Future<DateTime?> getCurrentSmartEventDay({
    bool liveOnly = false,
    bool completedOnly = false,
    int? minGameAverageElo,
    int? maxGameAverageElo,
    List<String>? eventTimeControls,
    DateTime? before,
    String? searchQuery,
    GameFilter? extraFilter,
    RepertoireMatch? repertoire,
  }) async {
    probes++;
    matches.add(repertoire);
    final held = [
      for (final day in days.keys)
        if ((before == null || day.isBefore(before)) &&
            _on(day, liveOnly).isNotEmpty)
          day,
    ]..sort();
    return held.isEmpty ? null : held.last;
  }

  @override
  Future<CurrentSmartEventDayPage> getCurrentSmartEventGamesOnDay({
    required DateTime day,
    bool liveOnly = false,
    bool completedOnly = false,
    int? minGameAverageElo,
    int? maxGameAverageElo,
    List<String>? eventTimeControls,
    String? searchQuery,
    GameFilter? extraFilter,
    bool deferNextDayLookup = false,
    RepertoireMatch? repertoire,
  }) async {
    reads.add(day);
    matches.add(repertoire);
    if (failing.contains(day)) throw StateError('fixture: $day did not load');
    return CurrentSmartEventDayPage(
      day: day,
      games: _on(day, liveOnly),
      nextDay: day,
      nextDayIsBoundary: true,
    );
  }

  @override
  Future<List<RepertoireRowStamp>> getRepertoireDayStamps({
    required DateTime day,
    required RepertoireMatch repertoire,
    bool liveOnly = false,
    bool completedOnly = false,
    int? minGameAverageElo,
    List<String>? eventTimeControls,
    String? searchQuery,
    GameFilter? extraFilter,
  }) async {
    stampReads.add(day);
    matches.add(repertoire);
    if (failing.contains(day)) throw StateError('fixture: $day did not load');
    return [
      for (final game in _on(day, liveOnly))
        if (!lagging.contains(game.id)) RepertoireRowStamp.ofGame(game),
    ];
  }

  @override
  Future<RepertoireGamesById> getRepertoireGamesByIds({
    required DateTime day,
    required Iterable<String> ids,
    bool liveOnly = false,
    bool completedOnly = false,
    int? minGameAverageElo,
    int? maxGameAverageElo,
    List<String>? eventTimeControls,
    String? searchQuery,
    GameFilter? extraFilter,
  }) async {
    final wanted = ids.toSet();
    idReads.add(wanted.toList()..sort());
    return RepertoireGamesById(
      games: [
        for (final game in _on(day, liveOnly))
          if (wanted.contains(game.id) && !vanishing.contains(game.id)) game,
      ],
      rejected: const {},
    );
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _Http extends GameRepository {
  _Http(this.client);
  final SupabaseClient client;
  @override
  SupabaseClient get supabase => client;
}

final _match = RepertoireMatch(
  positionKeys: const ['k7/8/8/8/8/8/8/K7 w - -'],
  ecoCodes: const ['B90'],
);

SmartEventRequest _request() => SmartEventRequest(
  source: SmartEventSource.forYou,
  tierLabel: 'My Repertoire',
  titleSuffix: '',
  minElo: GameFilter.defaultMinRating,
  maxElo: GameFilter.absoluteMaxRating,
  caption: '',
  countSingular: 'game',
  countPlural: 'games',
  events: const [],
);

SmartEventGamesQuery _query({bool live = false, RepertoireMatch? match}) =>
    SmartEventGamesQuery(
      request: _request(),
      filter: live ? GameFilter(live: GameLiveFilter.live) : null,
      repertoire: match ?? _match,
    );

/// A container on [feed], the states [query] went through, and its notifier
/// once the first load and its background days have landed.
Future<
  ({
    ProviderContainer container,
    List<AsyncValue<SmartAggregateEvent>> states,
    SmartAggregateEventNotifier notifier,
  })
>
_open(GameRepository feed, SmartEventGamesQuery query) async {
  final container = ProviderContainer(
    overrides: [gameRepositoryProvider.overrideWithValue(feed)],
  );
  addTearDown(container.dispose);
  final states = <AsyncValue<SmartAggregateEvent>>[];
  final provider = smartAggregateEventRepositoryProvider(query);
  container.listen(provider, (_, next) => states.add(next));
  await pumpEventQueue();
  return (
    container: container,
    states: states,
    notifier: container.read(provider.notifier),
  );
}

List<String> _ids(SmartAggregateEvent event) => [
  for (final game in event.games) game.gameId,
];

GamesTourModel _held(SmartAggregateEvent event, String id) =>
    event.games.singleWhere((game) => game.gameId == id);

void main() {
  setUpAll(() async {
    TestWidgetsFlutterBinding.ensureInitialized();
    SharedPreferences.setMockInitialValues({});
    await Supabase.initialize(
      url: 'https://placeholder.supabase.co',
      publishableKey: 'placeholder',
    );
  });

  setUp(GameRepository.debugResetRepertoireRpcs);
  tearDown(GameRepository.debugResetRepertoireRpcs);

  test('an equal match built again is the same feed, read once', () async {
    final feed = _Feed()..days[_today] = [_game('a', _today)];
    final again = RepertoireMatch(
      ecoCodes: const ['b90'],
      positionKeys: const ['k7/8/8/8/8/8/8/K7 w - -'],
    );
    expect(identical(again, _match), isFalse);
    expect(_query(match: again), _query());
    expect(_query(match: again).hashCode, _query().hashCode);
    expect(
      _query(),
      isNot(_query(match: RepertoireMatch(ecoCodes: const ['B91']))),
    );
    expect(_query(), isNot(SmartEventGamesQuery(request: _request())));

    final open = await _open(feed, _query());
    final probes = feed.probes;
    final reads = feed.reads.length;
    expect(
      open.container.read(
        smartAggregateEventRepositoryProvider(_query(match: again)).notifier,
      ),
      same(open.notifier),
    );
    await pumpEventQueue();
    expect(feed.probes, probes);
    expect(feed.reads, hasLength(reads));
    // Every request of the feed carried its match.
    expect(feed.matches, everyElement(_match));
  });

  test(
    'a refresh merges by id: new in, changed replaced, none twice',
    () async {
      final feed = _Feed()
        ..days[_today] = [
          _game('live', _today, live: true, rating: 2700),
          _game('done', _today, rating: 2650),
        ]
        ..days[_yesterday] = [_game('old', _yesterday)];
      final open = await _open(feed, _query());
      final loaded = open.states.last.requireValue;
      expect(_ids(loaded), ['live', 'done', 'old']);
      expect(loaded.hasMore, isFalse);

      feed.days[_today] = [
        _game('live', _today, rating: 2700),
        _game('done', _today, rating: 2650),
        _game('new', _today, live: true, rating: 2680),
      ];
      open.states.clear();
      feed.reads.clear();
      final probes = feed.probes;
      final pass = await open.notifier.refresh(now: _noon);

      // Only today is read again, light: no probe, no older day, no reload.
      // Full rows come only for the game that changed and the new one.
      expect(feed.stampReads, [_today]);
      expect(feed.reads, isEmpty);
      expect(feed.idReads, [
        ['live', 'new'],
      ]);
      expect(feed.probes, probes);
      expect(pass.reload, isFalse);
      expect(pass.failed, isFalse);
      expect(pass.days.keys, [_today]);
      expect(pass.largestDayRows, 3);
      expect(open.notifier.largestDayRows, 3);
      expect(open.states, hasLength(1));
      expect(open.states.single, isA<AsyncData<SmartAggregateEvent>>());
      final merged = open.states.single.requireValue;
      expect(_ids(merged), ['live', 'new', 'done', 'old']);
      expect(_held(merged, 'live').gameStatus.isFinished, isTrue);
      expect(_held(merged, 'new').gameStatus.isOngoing, isTrue);
      // Rows that did not change are the very instances the list holds.
      expect(_held(merged, 'done'), same(_held(loaded, 'done')));
      expect(_held(merged, 'old'), same(_held(loaded, 'old')));
      expect(merged.gameEventIds.keys, unorderedEquals(_ids(merged)));
      expect(merged.hasMore, loaded.hasMore);
      expect(merged.isLoadingMore, isFalse);
    },
  );

  test('a refresh with no news writes no state at all', () async {
    final feed = _Feed()..days[_today] = [_game('a', _today, live: true)];
    final open = await _open(feed, _query());
    final loaded = open.states.last;
    open.states.clear();

    await open.notifier.refresh(now: _noon);
    await open.notifier.refresh(now: _noon);

    expect(feed.reads.where((day) => day == _today), hasLength(1));
    expect(feed.stampReads, [_today, _today]);
    expect(feed.idReads, isEmpty, reason: 'nothing changed: no full row');
    expect(open.states, isEmpty);
    expect(
      open.container.read(smartAggregateEventRepositoryProvider(_query())),
      same(loaded),
    );
  });

  test('one pass serves the list and its Live section', () async {
    final feed = _Feed()..days[_today] = [_game('late', _today, live: true)];
    final main = await _open(feed, _query());
    final live = await _open(feed, _query(live: true));
    expect(_ids(main.states.last.requireValue), ['late']);
    expect(_ids(live.states.last.requireValue), ['late']);

    // It finished: the list keeps it on its day, Live lets it go, and Live
    // read nothing of its own.
    feed.days[_today] = [_game('late', _today)];
    feed.reads.clear();
    final pass = await main.notifier.refresh(now: _noon);
    live.notifier.absorbLive(pass, now: _noon);

    expect(feed.stampReads, [_today]);
    expect(feed.reads, isEmpty);
    expect(live.states.last.requireValue.games, isEmpty);
    final listed = main.states.last.requireValue;
    expect(_ids(listed), ['late']);
    expect(listed.games.single.gameStatus.isFinished, isTrue);

    // A new game in play reaches Live from the list's pass.
    feed.days[_today] = [
      _game('late', _today),
      _game('next', _today, live: true),
    ];
    live.notifier.absorbLive(
      await main.notifier.refresh(now: _noon),
      now: _noon,
    );
    expect(_ids(live.states.last.requireValue), ['next']);
  });

  test('a game in play past midnight keeps its day read', () async {
    final night = DateTime.utc(2026, 9, 29, 1);
    final feed = _Feed()
      ..days[_yesterday] = [
        _game(
          'late',
          _yesterday,
          live: true,
          moved: DateTime.utc(2026, 9, 28, 23, 30),
        ),
      ];
    final open = await _open(feed, _query());
    expect(_ids(open.states.last.requireValue), ['late']);

    feed.days[_yesterday] = [
      _game('late', _yesterday, moved: DateTime.utc(2026, 9, 29, 0, 40)),
    ];
    await open.notifier.refresh(now: night);
    expect(feed.stampReads, [_today, _yesterday]);
    expect(
      open.states.last.requireValue.games.single.gameStatus.isFinished,
      isTrue,
    );

    // Finished, its day is not read again; today still is.
    feed.stampReads.clear();
    await open.notifier.refresh(now: night);
    expect(feed.stampReads, [_today]);
  });

  test(
    'a game in play one read misses stays; the next miss drops it',
    () async {
      final feed = _Feed()
        ..days[_today] = [
          _game('live', _today, live: true),
          _game('a', _today),
        ];
      final open = await _open(feed, _query());
      expect(
        _ids(open.states.last.requireValue),
        unorderedEquals(['live', 'a']),
      );

      // The index has not caught up with its last move yet.
      feed.lagging.add('live');
      await open.notifier.refresh(now: _noon);
      expect(
        _ids(open.states.last.requireValue),
        unorderedEquals(['live', 'a']),
      );

      // Back on the next read: it stays, and one miss later it may stay again.
      feed.lagging.clear();
      await open.notifier.refresh(now: _noon);
      feed.lagging.add('live');
      await open.notifier.refresh(now: _noon);
      expect(
        _ids(open.states.last.requireValue),
        unorderedEquals(['live', 'a']),
      );

      // Two reads in a row without it: it leaves.
      await open.notifier.refresh(now: _noon);
      expect(_ids(open.states.last.requireValue), ['a']);
    },
  );

  test('a game in play read under another day moves at once', () async {
    final night = DateTime.utc(2026, 9, 29, 1);
    final feed = _Feed()
      ..days[_today] = [_game('x', _today, live: true)]
      ..days[_yesterday] = [
        _game(
          'y',
          _yesterday,
          live: true,
          moved: DateTime.utc(2026, 9, 29, 0, 30),
        ),
      ];
    final open = await _open(feed, _query());
    expect(_ids(open.states.last.requireValue), unorderedEquals(['x', 'y']));

    // The relay corrected its day: no second read is waited for.
    feed.days[_today] = [];
    feed.days[_yesterday] = [
      ...feed.days[_yesterday]!,
      _game('x', _yesterday, live: true),
    ];
    await open.notifier.refresh(now: night);
    final moved = open.states.last.requireValue;
    expect(_ids(moved), unorderedEquals(['x', 'y']));
    final x = moved.games.singleWhere((game) => game.gameId == 'x');
    expect(x.gameDay, _yesterday);
  });

  test('a feed last read over a week ago asks for a reload', () async {
    final feed = _Feed()..days[_today] = [_game('a', _today)];
    final open = await _open(feed, _query());
    final loaded = open.states.last;
    open.states.clear();

    final pass = await open.notifier.refresh(
      now: DateTime.now().add(const Duration(days: smartEventRefreshDayCap)),
    );
    expect(pass.reload, isTrue);
    expect(feed.stampReads, isEmpty, reason: 'nothing read to merge');
    expect(open.states, isEmpty);
    expect(
      open.container.read(smartAggregateEventRepositoryProvider(_query())),
      same(loaded),
    );
  });

  test('a server that moved to the ECO-only read asks for a reload', () async {
    final feed = _Feed()..days[_today] = [_game('a', _today)];
    final open = await _open(feed, _query());
    expect(open.states.last.requireValue.repertoireEcoOnly, isFalse);

    GameRepository.debugRejectRepertoireRpcs();
    final pass = await open.notifier.refresh(now: _noon);
    expect(pass.reload, isTrue);
    expect(feed.idReads, isEmpty);
  });

  test('a game no longer on its day leaves, others stay', () async {
    final feed = _Feed()
      ..days[_today] = [_game('a', _today), _game('gone', _today)]
      ..days[_yesterday] = [_game('b', _yesterday)];
    final open = await _open(feed, _query());
    feed.days[_today] = [_game('a', _today)];

    await open.notifier.refresh(now: _noon);

    final merged = open.states.last.requireValue;
    expect(_ids(merged), ['a', 'b']);
    expect(merged.gameEventIds.containsKey('gone'), isFalse);
    expect(merged.gameEventNames.containsKey('gone'), isFalse);
  });

  test(
    'an id the read by id does not find is asked for once per stamp',
    () async {
      final feed = _Feed()
        ..days[_today] = [
          _game('a', _today),
          _game('live', _today, live: true),
        ];
      final open = await _open(feed, _query());

      // Listed by the light read, gone by the time its full row is read.
      feed.days[_today] = [
        _game('a', _today),
        _game('live', _today, live: true),
        _game('new', _today, rating: 2500),
      ];
      feed.vanishing.add('new');
      await open.notifier.refresh(now: _noon);
      expect(feed.idReads, [
        ['new'],
      ]);
      expect(
        _ids(open.states.last.requireValue),
        unorderedEquals(['a', 'live']),
      );

      // The same stamp on the next tick: not asked for again.
      await open.notifier.refresh(now: _noon);
      expect(feed.idReads, hasLength(1));

      // Its stamp changes: asked once more, and listed once found.
      feed.vanishing.clear();
      feed.days[_today] = [
        _game('a', _today),
        _game('live', _today, live: true),
        _game('new', _today, rating: 2500, moved: _noon),
      ];
      await open.notifier.refresh(now: _noon);
      expect(feed.idReads, [
        ['new'],
        ['new'],
      ]);
      expect(
        _ids(open.states.last.requireValue),
        unorderedEquals(['a', 'live', 'new']),
      );

      // A loaded game in play that moved and is not found keeps its one
      // miss, is read again because it is loaded, then leaves for good.
      feed.idReads.clear();
      feed.days[_today] = [
        _game('a', _today),
        _game('live', _today, live: true, moved: _noon),
        _game('new', _today, rating: 2500, moved: _noon),
      ];
      feed.vanishing.add('live');
      await open.notifier.refresh(now: _noon);
      expect(feed.idReads, [
        ['live'],
      ]);
      expect(_ids(open.states.last.requireValue), contains('live'));
      await open.notifier.refresh(now: _noon);
      expect(feed.idReads, [
        ['live'],
        ['live'],
      ]);
      expect(
        _ids(open.states.last.requireValue),
        unorderedEquals(['a', 'new']),
      );
      await open.notifier.refresh(now: _noon);
      expect(feed.idReads, hasLength(2));
    },
  );

  test('a finished game whose players were corrected is read again', () async {
    final feed = _Feed()
      ..days[_today] = [_game('done', _today, white: 'Carlsen, Magnu')];
    final open = await _open(feed, _query());
    final loaded = open.states.last.requireValue;

    // Same status, same last move: only the relay's spelling changed.
    feed.days[_today] = [_game('done', _today, white: 'Carlsen, Magnus')];
    await open.notifier.refresh(now: _noon);

    expect(feed.idReads, [
      ['done'],
    ]);
    final merged = open.states.last.requireValue;
    expect(_held(merged, 'done').whitePlayer.name, 'Carlsen, Magnus');
    expect(_held(loaded, 'done').whitePlayer.name, 'Carlsen, Magnu');

    // Read once: the next tick has nothing to ask for.
    await open.notifier.refresh(now: _noon);
    expect(feed.idReads, hasLength(1));
  });

  test('a feed with no games gains the first one without reloading', () async {
    final feed = _Feed();
    final open = await _open(feed, _query());
    expect(open.states.last.requireValue.games, isEmpty);
    open.states.clear();

    feed.days[_today] = [_game('first', _today, live: true)];
    await open.notifier.refresh(now: _noon);

    expect(open.states, hasLength(1));
    expect(_ids(open.states.single.requireValue), ['first']);
  });

  test('a refresh that fails changes nothing', () async {
    final feed = _Feed()..days[_today] = [_game('a', _today)];
    final open = await _open(feed, _query());
    final loaded = open.states.last;
    open.states.clear();

    feed.failing.add(_today);
    final pass = await open.notifier.refresh(now: _noon);
    expect(pass.failed, isTrue);
    expect(open.states, isEmpty);
    expect(
      open.container.read(smartAggregateEventRepositoryProvider(_query())),
      same(loaded),
    );

    // The next one asks again.
    feed.failing.clear();
    feed.days[_today] = [_game('a', _today), _game('b', _today, rating: 2500)];
    await open.notifier.refresh(now: _noon);
    expect(_ids(open.states.last.requireValue), ['a', 'b']);
  });

  test('a first load that failed loads again on refresh', () async {
    final feed = _Feed()
      ..days[_today] = [_game('a', _today)]
      ..failing.add(_today);
    final open = await _open(feed, _query());
    expect(open.states.last.hasError, isTrue);

    feed.failing.clear();
    await open.notifier.refresh(now: _noon);
    await pumpEventQueue();

    expect(open.states.any((state) => state.isLoading), isFalse);
    expect(_ids(open.states.last.requireValue), ['a']);
  });

  test(
    'an older day that fails to load is kept as state, with a retry',
    () async {
      final feed = _Feed()
        ..days[_today] = [_game('a', _today)]
        ..days[_yesterday] = [_game('b', _yesterday)]
        ..days[_before] = [_game('c', _before)]
        ..failing.add(_yesterday);
      final open = await _open(feed, _query());

      final stuck = open.states.last.requireValue;
      expect(_ids(stuck), ['a'], reason: 'the loaded games stay');
      // The background's older days stop at the failure: the reader's
      // retry asks again, not the prefetch behind it.
      expect(feed.reads.where((day) => day == _yesterday), hasLength(1));
      expect(stuck.loadMoreError, isA<StateError>());
      expect(stuck.hasMore, isTrue, reason: 'not the end of the list');
      expect(stuck.isLoadingMore, isFalse);

      // A refresh carries the paging state over.
      feed.days[_today] = [
        _game('a', _today),
        _game('a2', _today, rating: 2500),
      ];
      await open.notifier.refresh(now: _noon);
      final refreshed = open.states.last.requireValue;
      expect(_ids(refreshed), ['a', 'a2']);
      expect(refreshed.loadMoreError, isA<StateError>());
      expect(refreshed.hasMore, isTrue);

      feed.failing.clear();
      open.states.clear();
      await open.notifier.loadMore();
      expect(open.states.first.requireValue.isLoadingMore, isTrue);
      expect(open.states.first.requireValue.loadMoreError, isNull);
      final retried = open.states.last.requireValue;
      expect(_ids(retried), ['a', 'a2', 'b']);
      expect(retried.loadMoreError, isNull);

      await open.notifier.loadMore();
      expect(_ids(open.states.last.requireValue), ['a', 'a2', 'b', 'c']);
    },
  );

  test('the days a refresh reads: since the last read, and those in play', () {
    GamesTourModel on(DateTime day, {bool live = false, DateTime? moved}) =>
        GamesTourModel.fromGame(
          _game('g${day.day}$live$moved', day, live: live, moved: moved),
        );
    final finished = [on(_today), on(_yesterday), on(_before)];

    expect(smartEventRefreshDays(finished, now: _noon), [_today]);
    expect(smartEventRefreshDays(const [], now: _noon), [_today]);
    // Every day from the last read through today.
    expect(smartEventRefreshDays(finished, now: _noon, lastReadDay: _before), [
      _today,
      _yesterday,
      _before,
    ]);
    expect(
      smartEventRefreshDays(
        const [],
        now: _noon,
        lastReadDay: DateTime(2026, 9, 23),
      ),
      hasLength(smartEventRefreshDayCap),
    );
    // Past that, the feed loads again from the top.
    expect(
      smartEventRefreshDays(
        const [],
        now: _noon,
        lastReadDay: DateTime(2026, 9, 22),
      ),
      isNull,
    );
    // A last read dated after today reads today.
    expect(
      smartEventRefreshDays(
        const [],
        now: _noon,
        lastReadDay: DateTime(2026, 9, 30),
      ),
      [_today],
    );
    // A game still in play brings its day back; one that has not moved for
    // a while (GameFilterHelper.isInPlay) or is dated after today does not.
    expect(
      smartEventRefreshDays([
        on(_yesterday, live: true, moved: DateTime.utc(2026, 9, 29, 11, 0)),
        on(_before, live: true, moved: DateTime.utc(2026, 9, 27, 18)),
        on(DateTime(2026, 9, 30), live: true),
      ], now: _noon),
      [_today, _yesterday],
    );
    // The day is the UTC day, whatever the device's zone.
    expect(
      smartEventRefreshDays(
        const [],
        now: DateTime.utc(2026, 9, 29, 23, 30).toLocal(),
      ),
      [_today],
    );
  });

  test('a server without the RPCs marks the feed as answered by ECO', () async {
    http.Response json(
      http.Request request,
      Object? body, [
      int status = 200,
    ]) => http.Response(
      jsonEncode(body),
      status,
      request: request,
      headers: {'content-type': 'application/json'},
    );
    final client = SupabaseClient(
      'https://example.test',
      'placeholder',
      httpClient: MockClient((request) async {
        if (request.url.path.contains('/rpc/repertoire_')) {
          return json(request, {'code': 'PGRST202', 'message': 'fixture'}, 404);
        }
        if (request.url.path.endsWith('/get_current_smart_event_day')) {
          return json(
            request,
            jsonDecode(request.body)['p_before'] == null ? '2026-09-29' : null,
          );
        }
        return json(request, [
          {
            'id': 'g1',
            'round_id': 'round',
            'round_slug': 'round',
            'tour_id': 'tour',
            'tour_slug': 'tour',
            'status': '1-0',
            'game_day': '2026-09-29',
            'players': [
              for (final name in ['White', 'Black'])
                {'name': name, 'rating': 2600, 'fideId': 1, 'fed': 'USA'},
            ],
          },
        ]);
      }),
    );
    addTearDown(client.dispose);
    final container = ProviderContainer(
      overrides: [gameRepositoryProvider.overrideWithValue(_Http(client))],
    );
    addTearDown(container.dispose);

    Future<SmartAggregateEvent> load(RepertoireMatch match) {
      final loaded = Completer<SmartAggregateEvent>();
      container.listen(
        smartAggregateEventRepositoryProvider(_query(match: match)),
        (_, next) {
          if (loaded.isCompleted) return;
          if (next.hasError) loaded.completeError(next.error!);
          if (next.hasValue) loaded.complete(next.requireValue);
        },
        fireImmediately: true,
      );
      return loaded.future.timeout(const Duration(seconds: 5));
    }

    // Openings still bring their ECO code's games; positions bring none.
    final byEco = await load(
      RepertoireMatch(
        positionKeys: const ['k7/8/8/8/8/8/8/K7 w - -'],
        fallbackEcoCodes: const ['B90'],
      ),
    );
    expect(_ids(byEco), ['g1']);
    expect(byEco.repertoireEcoOnly, isTrue);

    final positions = await load(
      RepertoireMatch(positionKeys: const ['8/8/8/8/8/8/8/Kk6 b - -']),
    );
    expect(positions.games, isEmpty);
    expect(positions.repertoireEcoOnly, isTrue);

    // Other smart collections never carry the mark.
    final plain = Completer<SmartAggregateEvent>();
    container.listen(
      smartAggregateEventRepositoryProvider(
        SmartEventGamesQuery(request: _request()),
      ),
      (_, next) {
        if (!plain.isCompleted && next.hasValue) {
          plain.complete(next.requireValue);
        }
      },
      fireImmediately: true,
    );
    expect(
      (await plain.future.timeout(
        const Duration(seconds: 5),
      )).repertoireEcoOnly,
      isFalse,
    );
  });

  group('RepertoireFeedRefresher', () {
    test('ticks while seen, stops when hidden or disposed', () {
      fakeAsync((async) {
        var clock = DateTime.utc(2026, 9, 29, 12);
        void pass(Duration time) {
          clock = clock.add(time);
          async.elapse(time);
        }

        var refreshes = 0;
        final refresher = RepertoireFeedRefresher(
          onRefresh: () async => refreshes++,
          now: () => clock,
        );
        expect(refresher.isRunning, isFalse, reason: 'not seen yet');

        // First shown: the feed's own load is the first read.
        refresher.setVisible(true);
        pass(const Duration(seconds: 29));
        expect(refreshes, 0);
        pass(const Duration(seconds: 1));
        expect(refreshes, 1);
        pass(const Duration(seconds: 60));
        expect(refreshes, 3);

        // Covered by a route, or the app in the background: no timer left.
        refresher.setVisible(false);
        expect(refresher.isRunning, isFalse);
        expect(async.pendingTimers, isEmpty);
        pass(const Duration(minutes: 10));
        expect(refreshes, 3);

        // Seen again after a while: at once, then on its interval.
        refresher.setVisible(true);
        pass(Duration.zero);
        expect(refreshes, 4);
        pass(const Duration(seconds: 30));
        expect(refreshes, 5);

        // Seen again within seconds of a read: it waits for its timer.
        refresher.setVisible(false);
        pass(const Duration(seconds: 2));
        refresher.setVisible(true);
        pass(Duration.zero);
        expect(refreshes, 5);
        pass(const Duration(seconds: 30));
        expect(refreshes, 6);

        refresher.dispose();
        expect(async.pendingTimers, isEmpty);
        pass(const Duration(minutes: 5));
        refresher.setVisible(true);
        pass(const Duration(minutes: 5));
        expect(refreshes, 6);
      });
    });

    test('reads again just after the UTC day turns', () {
      fakeAsync((async) {
        var clock = DateTime.utc(2026, 9, 29, 23, 59, 50);
        void pass(Duration time) {
          clock = clock.add(time);
          async.elapse(time);
        }

        final refreshedAt = <DateTime>[];
        var newDays = 0;
        final refresher = RepertoireFeedRefresher(
          onRefresh: () async => refreshedAt.add(clock),
          onDayChanged: () => newDays++,
          now: () => clock,
        )..setVisible(true);

        pass(const Duration(seconds: 11));
        expect(refreshedAt, isEmpty, reason: 'midnight plus the margin');
        expect(newDays, 0);
        pass(const Duration(seconds: 1));
        expect(refreshedAt, [DateTime.utc(2026, 9, 30, 0, 0, 2)]);
        expect(newDays, 1);
        pass(const Duration(seconds: 30));
        expect(refreshedAt, hasLength(2));
        expect(newDays, 1);

        // Hidden over midnight: the day is noticed when it is seen again.
        refresher.setVisible(false);
        pass(const Duration(hours: 24));
        refresher.setVisible(true);
        pass(Duration.zero);
        expect(refreshedAt, hasLength(3));
        expect(newDays, 2);
        refresher.dispose();
      });
    });

    test('a busy day is read every minute', () {
      expect(
        RepertoireFeedRefresher.intervalFor(
          RepertoireFeedRefresher.busyDayRows - 1,
        ),
        RepertoireFeedRefresher.quietInterval,
      );
      expect(
        RepertoireFeedRefresher.intervalFor(
          RepertoireFeedRefresher.busyDayRows,
        ),
        const Duration(seconds: 60),
      );
      fakeAsync((async) {
        var clock = DateTime.utc(2026, 9, 29, 12);
        void pass(Duration time) {
          clock = clock.add(time);
          async.elapse(time);
        }

        late final RepertoireFeedRefresher refresher;
        var refreshes = 0;
        refresher = RepertoireFeedRefresher(
          onRefresh: () async {
            refreshes++;
            refresher.interval = RepertoireFeedRefresher.intervalFor(300);
          },
          now: () => clock,
        )..setVisible(true);

        pass(const Duration(seconds: 30));
        expect(refreshes, 1);
        pass(const Duration(seconds: 59));
        expect(refreshes, 1);
        pass(const Duration(seconds: 1));
        expect(refreshes, 2);
        refresher.dispose();
      });
    });

    test('one read at a time, the next counted from its end', () {
      fakeAsync((async) {
        var clock = DateTime.utc(2026, 9, 29, 12);
        void pass(Duration time) {
          clock = clock.add(time);
          async.elapse(time);
        }

        var started = 0;
        var slow = Completer<void>();
        final refresher = RepertoireFeedRefresher(
          onRefresh: () {
            started++;
            return slow.future;
          },
          now: () => clock,
        )..setVisible(true);

        pass(const Duration(seconds: 30));
        expect(started, 1);
        pass(const Duration(minutes: 2));
        expect(started, 1, reason: 'a slow read is not stacked');

        // A read that fails still arms the next one.
        slow.completeError(StateError('fixture'));
        slow = Completer<void>();
        pass(const Duration(seconds: 29));
        expect(started, 1);
        pass(const Duration(seconds: 1));
        expect(started, 2);
        slow.complete();
        refresher.dispose();
      });
    });
  });
}
