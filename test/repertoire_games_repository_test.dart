import 'dart:convert';

import 'package:chessever2/repository/api_utils/api_exceptions.dart';
import 'package:chessever2/repository/supabase/game/game_repository.dart';
import 'package:chessever2/repository/supabase/game/games.dart';
import 'package:chessever2/screens/my_space/providers/repertoire_match.dart';
import 'package:chessever2/widgets/game_filter/game_filter_model.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

/// A Repertoire feed reads `repertoire_games` and `repertoire_newest_day`
/// with the smart collections' own predicates, order and range, and a select
/// that names every column those filter or order on. A server that cannot
/// take the request (no such function, or a request shape it rejects) is
/// asked the ECO-only query for ten minutes, then the RPCs again; any other
/// failure is an error, never "no games".

class _Repository extends GameRepository {
  _Repository(this.client);
  final SupabaseClient client;
  @override
  SupabaseClient get supabase => client;
}

typedef _Answer = http.Response? Function(http.Request request);

Map<String, dynamic> _game(int id, {int rating = 2600}) => {
  'id': 'g$id',
  'round_id': 'round',
  'round_slug': 'round',
  'tour_id': 'tour',
  'tour_slug': 'tour',
  'status': '1-0',
  'game_day': '2026-09-29',
  'last_move_time': '2026-09-29T10:00:00Z',
  'tours': {
    'group_broadcasts': {'time_control': 'rapid'},
  },
  'players': [
    for (final name in ['White', 'Black'])
      {'name': name, 'rating': rating, 'fideId': id, 'fed': 'USA'},
  ],
};

http.Response _json(http.Request request, Object? body, [int status = 200]) =>
    http.Response(
      jsonEncode(body),
      status,
      request: request,
      headers: {'content-type': 'application/json'},
    );

http.Response _failure(http.Request request, String code, [String? message]) =>
    _json(request, {
      'code': code,
      'message': message ?? 'fixture $code',
    }, code == 'PGRST202' || code == '42883' ? 404 : 400);

/// Postgres's words for a function it does not have, naming the one asked.
String _missing(http.Request request) =>
    'function public.${_rpc(request)}(p_position_keys => text[]) does not '
    'exist';

bool _isRepertoireRpc(http.Request request) =>
    request.url.path.contains('/rpc/repertoire_');

/// A repository whose requests are recorded. [answer] may answer a request
/// itself; otherwise day probes answer 2026-09-29, the candidate-tour read a
/// rapid tour, and game reads one game.
({_Repository repo, List<http.Request> calls}) _recording([_Answer? answer]) {
  final calls = <http.Request>[];
  final client = SupabaseClient(
    'https://example.test',
    'placeholder',
    httpClient: MockClient((request) async {
      calls.add(request);
      final own = answer?.call(request);
      if (own != null) return own;
      if (request.url.path.endsWith('_day')) {
        return _json(request, '2026-09-29');
      }
      if (request.url.queryParameters['select']!.trim().startsWith('tour_id')) {
        return _json(request, [
          {
            'tour_id': 'tour',
            'tours': {
              'group_broadcasts': {'time_control': 'rapid'},
            },
          },
        ]);
      }
      return _json(request, [_game(1)]);
    }),
  );
  addTearDown(client.dispose);
  return (repo: _Repository(client), calls: calls);
}

final _instant = RegExp(r'\d{4}-\d{2}-\d{2}T[\d:.]+Z');

/// The query string as PostgREST reads it, with the clock taken out: the
/// predicates compare against "now", which moves between two calls.
Map<String, List<String>> _query(http.Request request) => {
  for (final entry in request.url.queryParametersAll.entries)
    entry.key: [
      for (final value in entry.value) value.replaceAll(_instant, '<now>'),
    ],
};

String _rpc(http.Request request) => request.url.pathSegments.last;

/// The top-level names of a PostgREST `select`: columns, aliases taken off,
/// and each embed by its table with the columns inside it.
({Set<String> columns, Map<String, Set<String>> embeds}) _selected(
  String select,
) {
  final columns = <String>{};
  final embeds = <String, Set<String>>{};
  var depth = 0;
  var start = 0;
  void take(String item) {
    item = item.trim();
    if (item.isEmpty) return;
    final open = item.indexOf('(');
    if (open < 0) {
      columns.add(item.split(':').last.split('->').first.trim());
      return;
    }
    final table = item.substring(0, open).split(':').last.split('!').first;
    embeds[table.trim()] = _selected(
      item.substring(open + 1, item.lastIndexOf(')')),
    ).columns;
  }

  for (var i = 0; i < select.length; i++) {
    final char = select[i];
    if (char == '(') depth++;
    if (char == ')') depth--;
    if (char == ',' && depth == 0) {
      take(select.substring(start, i));
      start = i + 1;
    }
  }
  take(select.substring(start));
  return (columns: columns, embeds: embeds);
}

final _operator = RegExp(
  r'(?:^|[(,])([a-z_]+)\.(?:not\.)?'
  r'(?:eq|neq|gt|gte|lt|lte|like|ilike|is|in|cs|cd)\.',
);

/// Every column [request]'s filters and order name, by table: `''` for the
/// RPC's own rows, an embed's name for its columns.
Map<String, Set<String>> _filtered(http.Request request) {
  final named = <String, Set<String>>{};
  void add(String table, String column) =>
      (named[table] ??= <String>{}).add(column);
  for (final entry in request.url.queryParametersAll.entries) {
    final key = entry.key;
    if (const {'select', 'offset', 'limit'}.contains(key)) continue;
    for (final value in entry.value) {
      if (key == 'order') {
        for (final term in value.split(',')) {
          add('', term.split('.').first);
        }
        continue;
      }
      final dot = key.lastIndexOf('.');
      final table = key == 'or' || key == 'and'
          ? ''
          : key.endsWith('.or') || key.endsWith('.and')
          ? key.substring(0, dot)
          : '';
      if (key == 'or' || key == 'and' || key.endsWith('.or')) {
        for (final match in _operator.allMatches(value)) {
          add(table, match.group(1)!);
        }
      } else {
        add(table, key);
      }
    }
  }
  return named;
}

/// What [request] filters or orders on that its `select` does not name.
List<String> _unselected(http.Request request) {
  final selected = _selected(request.url.queryParameters['select']!);
  return [
    for (final MapEntry(key: table, value: columns) in _filtered(
      request,
    ).entries)
      for (final column in columns)
        if (!(table.isEmpty
            ? selected.columns.contains(column)
            : selected.embeds[table]?.contains(column) ?? false))
          table.isEmpty ? column : '$table.$column',
  ];
}

/// Every filter the feed's reads can apply at once.
final _everyFilter = GameFilter(
  live: GameLiveFilter.live,
  result: GameResultFilter.whiteWins,
  online: GameOnlineFilter.otb,
  minYear: 2020,
  maxYear: 2024,
  minRating: 2400,
  eco: GameEcoFilter.forCode('B90'),
);

void main() {
  final day = DateTime(2026, 9, 29);
  final match = RepertoireMatch(
    positionKeys: const ['k7/8/8/8/8/8/8/K7 w - -', '8/8/8/8/8/8/8/Kk6 b - -'],
    ecoCodes: const ['c42', 'B90'],
    fallbackEcoCodes: const ['B33'],
  );
  final view = GameFilter(
    result: GameResultFilter.whiteWins,
    online: GameOnlineFilter.otb,
  );
  // A stale ECO pick in the view filter must not narrow a match feed.
  final viewWithEco = view.copyWith(eco: GameEcoFilter.forCode('E60'));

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

  test('the RPC arguments carry both lists, empty when a side is unused', () {
    expect(
      repertoireGamesRpcParams(match, from: day, to: DateTime(2026, 10, 2)),
      {
        'p_position_keys': [
          '8/8/8/8/8/8/8/Kk6 b - -',
          'k7/8/8/8/8/8/8/K7 w - -',
        ],
        'p_eco_codes': ['B90', 'C42'],
        // The named line's code, for games the server has not indexed yet.
        'p_unindexed_eco_codes': ['B33'],
        'p_day_from': '2026-09-29',
        'p_day_to': '2026-10-02',
      },
    );
    expect(
      repertoireGamesRpcParams(
        RepertoireMatch(ecoCodes: const ['A00']),
        from: day,
        to: day,
      )['p_unindexed_eco_codes'],
      isEmpty,
    );
    expect(
      repertoireGamesRpcParams(
        RepertoireMatch(ecoCodes: const ['A00']),
        from: day,
        to: day,
      )['p_position_keys'],
      isEmpty,
    );
  });

  test(
    'a day is repertoire_games, narrowed and ordered as a smart day',
    () async {
      for (final timeControls in [
        null,
        const ['rapid'],
      ]) {
        final plain = _recording();
        final matched = _recording();
        Future<CurrentSmartEventDayPage> read(
          _Repository repo,
          GameFilter filter,
          RepertoireMatch? repertoire,
        ) => repo.getCurrentSmartEventGamesOnDay(
          day: day,
          liveOnly: true,
          minGameAverageElo: 2500,
          eventTimeControls: timeControls,
          searchQuery: 'carlsen',
          extraFilter: filter,
          deferNextDayLookup: true,
          repertoire: repertoire,
        );

        final plainPage = await read(plain.repo, view, null);
        final matchedPage = await read(matched.repo, viewWithEco, match);

        expect(matchedPage.games.map((game) => game.id), ['g1']);
        expect(plainPage.games.map((game) => game.id), ['g1']);
        expect(matchedPage.nextDay, plainPage.nextDay);
        expect(matchedPage.nextDayIsBoundary, isTrue);
        // One read: the time control is applied to the rows, never through
        // a tour list that would run the match again.
        expect(plain.calls, hasLength(timeControls == null ? 1 : 2));
        final call = matched.calls.single;
        final twin = plain.calls.last;
        expect(twin.method, 'GET');
        expect(twin.url.path, endsWith('/games'));
        expect(call.method, 'POST');
        expect(call.url.path, endsWith('/rpc/repertoire_games'));
        expect(jsonDecode(call.body), {
          'p_position_keys': match.positionKeys,
          'p_eco_codes': ['B90', 'C42'],
          'p_unindexed_eco_codes': ['B33'],
          'p_day_from': '2026-09-29',
          'p_day_to': '2026-09-29',
        });
        // Same predicates, order and range; the day travels as the RPC's
        // arguments, the tour list is not asked, and no ECO filter narrows
        // the match.
        final expected = _query(twin)
          ..remove('game_day')
          ..remove('tour_id')
          ..remove('select');
        expect(_query(call)..remove('select'), expected);
        expect(_query(twin)['game_day'], ['eq.2026-09-29']);
        expect(_query(call).containsKey('eco'), isFalse);
        expect(_query(call)['order'], isNotEmpty);
        expect(_query(call)['offset'], ['0']);
        expect(_query(call)['limit'], isNotEmpty);
        // The smart day's columns, and the ones its filters name besides.
        final select = _selected(call.url.queryParameters['select']!);
        final plainSelect = _selected(twin.url.queryParameters['select']!);
        expect(select.columns, {
          ...plainSelect.columns,
          'is_mirror',
          'player_max_rating',
        });
        expect(select.embeds, plainSelect.embeds);
        expect(_unselected(call), isEmpty);
      }
      expect(GameRepository.repertoireRpcsMissing, isFalse);
    },
  );

  test('every column a Repertoire read filters or orders on is selected', () {
    Future<void> check(Future<void> Function(_Repository repo) read) async {
      final rec = _recording();
      await read(rec.repo);
      final rpcs = rec.calls.where(_isRepertoireRpc).toList();
      expect(rpcs, isNotEmpty);
      for (final call in rpcs) {
        if (_rpc(call) != 'repertoire_games') continue;
        expect(
          _unselected(call),
          isEmpty,
          reason: '${call.url.queryParameters['select']}',
        );
      }
    }

    return Future.forEach(
      [
        (liveOnly: true, completedOnly: false, search: 'carlsen'),
        (liveOnly: false, completedOnly: true, search: null),
        (liveOnly: false, completedOnly: false, search: ' nf3 '),
      ],
      (options) async {
        for (final filter in [null, view, _everyFilter]) {
          for (final timeControls in [
            null,
            const ['rapid', 'blitz'],
          ]) {
            await check(
              (repo) => repo.getCurrentSmartEventGamesOnDay(
                day: day,
                liveOnly: options.liveOnly,
                completedOnly: options.completedOnly,
                minGameAverageElo: 2500,
                maxGameAverageElo: 2800,
                eventTimeControls: timeControls,
                searchQuery: options.search,
                extraFilter: filter,
                deferNextDayLookup: true,
                repertoire: match,
              ),
            );
            await check(
              (repo) => repo.getRepertoireDayStamps(
                day: day,
                repertoire: match,
                liveOnly: options.liveOnly,
                completedOnly: options.completedOnly,
                minGameAverageElo: 2500,
                eventTimeControls: timeControls,
                searchQuery: options.search,
                extraFilter: filter,
              ),
            );
          }
        }
      },
    );
  });

  test('the column check fails when a filtered column is left out', () {
    final request = http.Request(
      'POST',
      Uri.parse(
        'https://example.test/rest/v1/rpc/repertoire_games'
        '?select=id,status,rounds!games_round_id_fkey!inner(starts_at)'
        '&is_mirror=eq.false'
        '&rounds.or=(starts_at.is.null,starts_at.lte.2026-09-29T10:00:00Z)'
        '&or=(name.ilike.*a*,and(last_move_time.is.null,game_day.eq.x))'
        '&order=last_move_time.desc.nullslast,id.asc',
      ),
    );
    expect(
      _unselected(request),
      unorderedEquals(['is_mirror', 'name', 'last_move_time', 'game_day']),
    );
  });

  test(
    'the day probe is repertoire_newest_day with the same arguments',
    () async {
      final plain = _recording();
      final matched = _recording();
      Future<DateTime?> probe(
        _Repository repo,
        GameFilter filter,
        RepertoireMatch? repertoire,
      ) => repo.getCurrentSmartEventDay(
        completedOnly: true,
        minGameAverageElo: 2500,
        maxGameAverageElo: 2800,
        eventTimeControls: const ['Rapid', 'blitz '],
        before: day,
        searchQuery: ' carlsen ',
        extraFilter: filter,
        repertoire: repertoire,
      );

      expect(await probe(plain.repo, view, null), day);
      expect(await probe(matched.repo, viewWithEco, match), day);

      expect(_rpc(plain.calls.single), 'get_current_smart_event_day');
      expect(_rpc(matched.calls.single), 'repertoire_newest_day');
      expect(matched.calls.single.method, 'POST');
      final plainArgs = jsonDecode(plain.calls.single.body) as Map;
      expect(plainArgs['p_eco_codes'], isNull);
      expect(plainArgs['p_results'], ['1-0']);
      expect(plainArgs['p_online'], isFalse);
      expect(jsonDecode(matched.calls.single.body), {
        ...plainArgs,
        'p_eco_codes': ['B90', 'C42'],
        'p_position_keys': match.positionKeys,
        'p_unindexed_eco_codes': ['B33'],
      });
    },
  );

  test('a page that resolves its next day probes with the match too', () async {
    final rec = _recording(
      (request) =>
          request.url.path.endsWith('_day') ? _json(request, null) : null,
    );
    final page = await rec.repo.getCurrentSmartEventGamesOnDay(
      day: day,
      repertoire: match,
    );
    expect(page.games, hasLength(1));
    expect(page.nextDay, isNull);
    expect(rec.calls.map(_rpc), ['repertoire_games', 'repertoire_newest_day']);
    expect(jsonDecode(rec.calls.last.body)['p_before'], '2026-09-29');
  });

  test('an empty match asks for nothing and holds nothing', () async {
    final rec = _recording();
    expect(
      await rec.repo.getCurrentSmartEventDay(repertoire: RepertoireMatch.empty),
      isNull,
    );
    final page = await rec.repo.getCurrentSmartEventGamesOnDay(
      day: day,
      repertoire: RepertoireMatch.empty,
    );
    expect(page.games, isEmpty);
    expect(page.hasMore, isFalse);
    expect(rec.calls, isEmpty);
  });

  for (final code in [
    'PGRST202',
    '42883',
    'PGRST100',
    'PGRST200',
    'PGRST203',
    '42703',
  ]) {
    test(
      'a server that cannot take the request ($code) is asked by ECO code',
      () async {
        http.Response? refuse(http.Request request) => _isRepertoireRpc(request)
            ? _failure(
                request,
                code,
                code == '42883' ? _missing(request) : null,
              )
            : null;
        final rec = _recording(refuse);

        final page = await rec.repo.getCurrentSmartEventGamesOnDay(
          day: day,
          extraFilter: viewWithEco,
          deferNextDayLookup: true,
          repertoire: match,
        );
        expect(page.games.map((game) => game.id), ['g1']);
        expect(GameRepository.repertoireRpcsMissing, isTrue);
        expect(rec.calls, hasLength(2));
        expect(_rpc(rec.calls.first), 'repertoire_games');

        // The second request is the query builds up to 39.34.1 send: every
        // opening's ECO code, named lines included, over `games`.
        final eco = GameEcoFilter.anyOf([
          for (final code in ['B33', 'B90', 'C42']) GameEcoFilter(code: code),
        ]);
        expect(repertoireEcoOnlyFilter(match, viewWithEco)!.eco, eco);
        final legacy = _recording();
        await legacy.repo.getCurrentSmartEventGamesOnDay(
          day: day,
          extraFilter: view.copyWith(eco: eco),
          deferNextDayLookup: true,
        );
        expect(rec.calls.last.method, 'GET');
        expect(rec.calls.last.url.path, endsWith('/games'));
        expect(_query(rec.calls.last), _query(legacy.calls.single));
        for (final code in ['B33', 'B90', 'C42']) {
          expect(_query(rec.calls.last)['eco']!.single, contains(code));
        }

        // Latched, across repository instances: neither RPC is asked again
        // for a while.
        rec.calls.clear();
        await rec.repo.getCurrentSmartEventGamesOnDay(
          day: day,
          deferNextDayLookup: true,
          repertoire: match,
        );
        final other = _recording(refuse);
        expect(
          await other.repo.getCurrentSmartEventDay(repertoire: match),
          day,
        );
        expect([...rec.calls, ...other.calls].where(_isRepertoireRpc), isEmpty);
        expect(_rpc(other.calls.single), 'get_current_smart_event_day');
        expect(jsonDecode(other.calls.single.body)['p_eco_codes'], [
          'B33',
          'B90',
          'C42',
        ]);
        expect(
          jsonDecode(other.calls.single.body).containsKey('p_position_keys'),
          isFalse,
        );
      },
    );
  }

  test('the probe latches too, and positions alone then ask nothing', () async {
    final rec = _recording(
      (request) =>
          _isRepertoireRpc(request) ? _failure(request, 'PGRST202') : null,
    );
    final positions = RepertoireMatch(positionKeys: match.positionKeys);

    // No ECO code can stand in for a position: never "every game".
    expect(
      await rec.repo.getCurrentSmartEventDay(repertoire: positions),
      isNull,
    );
    expect(GameRepository.repertoireRpcsMissing, isTrue);
    expect(rec.calls.map(_rpc), ['repertoire_newest_day']);

    rec.calls.clear();
    final page = await rec.repo.getCurrentSmartEventGamesOnDay(
      day: day,
      repertoire: positions,
    );
    expect(page.games, isEmpty);
    expect(page.hasMore, isFalse);
    expect(
      await rec.repo.getCurrentSmartEventDay(repertoire: positions),
      isNull,
    );
    expect(rec.calls, isEmpty);
  });

  test('the fallback rule, code by code', () {
    PostgrestException error(String code, [String message = 'fixture']) =>
        PostgrestException(message: message, code: code);
    for (final code in [
      'PGRST202',
      'PGRST100',
      'PGRST200',
      'PGRST203',
      '42703',
    ]) {
      expect(repertoireRpcRejected(error(code)), isTrue, reason: code);
    }
    // Missing: one of the two RPCs, never a helper missing inside one.
    expect(
      repertoireRpcRejected(
        error(
          '42883',
          'function public.repertoire_games(text[]) does not exist',
        ),
      ),
      isTrue,
    );
    expect(
      repertoireRpcRejected(
        error(
          '42883',
          'function public.repertoire_newest_day() does not exist',
        ),
      ),
      isTrue,
    );
    expect(
      repertoireRpcRejected(
        error('42883', 'function lower(jsonb) does not exist'),
      ),
      isFalse,
    );
    for (final code in ['57014', '42501', 'PGRST301', '500', '']) {
      expect(repertoireRpcRejected(error(code)), isFalse, reason: code);
    }
  });

  for (final failure in [
    ('57014', null),
    ('42883', 'function lower(jsonb) does not exist'),
  ]) {
    test(
      'any other failure is an error (${failure.$1}): no latch, no ECO query',
      () async {
        final rec = _recording(
          (request) => _isRepertoireRpc(request)
              ? _failure(request, failure.$1, failure.$2)
              : null,
        );

        await expectLater(
          rec.repo.getCurrentSmartEventGamesOnDay(
            day: day,
            deferNextDayLookup: true,
            repertoire: match,
          ),
          throwsA(isA<GenericApiException>()),
        );
        await expectLater(
          rec.repo.getCurrentSmartEventDay(repertoire: match),
          throwsA(isA<GenericApiException>()),
        );
        await expectLater(
          rec.repo.getRepertoireDayStamps(day: day, repertoire: match),
          throwsA(isA<GenericApiException>()),
        );
        expect(GameRepository.repertoireRpcsMissing, isFalse);
        expect(rec.calls.every(_isRepertoireRpc), isTrue);
      },
    );
  }

  test('a network failure is an error too', () async {
    final client = SupabaseClient(
      'https://example.test',
      'placeholder',
      httpClient: MockClient(
        (request) async => throw http.ClientException('offline', request.url),
      ),
    );
    addTearDown(client.dispose);
    await expectLater(
      _Repository(client).getCurrentSmartEventGamesOnDay(
        day: day,
        deferNextDayLookup: true,
        repertoire: match,
      ),
      throwsA(anything),
    );
    expect(GameRepository.repertoireRpcsMissing, isFalse);
  });

  test(
    'the fallback holds ten minutes, then the RPCs are asked again',
    () async {
      var now = DateTime.utc(2026, 9, 29, 12);
      GameRepository.debugResetRepertoireRpcs(clock: () => now);
      var refuse = true;
      final rec = _recording(
        (request) => refuse && _isRepertoireRpc(request)
            ? _failure(request, 'PGRST202')
            : null,
      );
      final container = ProviderContainer();
      addTearDown(container.dispose);
      final seen = <bool>[];
      container.listen(
        repertoireRpcsMissingProvider,
        (_, missing) => seen.add(missing),
        fireImmediately: true,
      );
      Future<void> read() => rec.repo.getCurrentSmartEventGamesOnDay(
        day: day,
        deferNextDayLookup: true,
        repertoire: match,
      );

      await read();
      expect(rec.calls.where(_isRepertoireRpc), hasLength(1));
      expect(GameRepository.repertoireRpcsMissing, isTrue);

      now = now.add(const Duration(minutes: 9, seconds: 59));
      rec.calls.clear();
      await read();
      expect(rec.calls.where(_isRepertoireRpc), isEmpty);

      // Ten minutes on, the RPCs are asked again; still refused, the fallback
      // holds another ten.
      now = now.add(const Duration(seconds: 1));
      rec.calls.clear();
      await read();
      expect(rec.calls.where(_isRepertoireRpc), hasLength(1));
      rec.calls.clear();
      await read();
      expect(rec.calls.where(_isRepertoireRpc), isEmpty);

      // A pull to refresh asks at once; answered, the feed is a position feed
      // again and what watches it hears so.
      refuse = false;
      GameRepository.retryRepertoireRpcs();
      rec.calls.clear();
      await read();
      expect(rec.calls.map(_rpc), ['repertoire_games']);
      expect(GameRepository.repertoireRpcsMissing, isFalse);
      await pumpEventQueue();
      expect(seen, [false, true, false]);
    },
  );

  test(
    'a refresh reads stamps through the same RPC, then full rows by id',
    () async {
      final rec = _recording((request) {
        if (_isRepertoireRpc(request)) {
          return _json(request, [
            {
              'id': 'g1',
              'status': '*',
              'last_move_time': '2026-09-29T10:00:00Z',
              'game_day': '2026-09-29',
              'tours': {
                'group_broadcasts': {'time_control': 'rapid'},
              },
            },
            {
              'id': 'g2',
              'status': '1-0',
              'last_move_time': '2026-09-29T09:00:00Z',
              'game_day': '2026-09-29',
              'tours': {
                'group_broadcasts': {'time_control': 'blitz'},
              },
            },
          ]);
        }
        return null;
      });
      final stamps = await rec.repo.getRepertoireDayStamps(
        day: day,
        repertoire: match,
        liveOnly: true,
        minGameAverageElo: 2500,
        eventTimeControls: const ['rapid'],
        searchQuery: 'carlsen',
        extraFilter: viewWithEco,
      );
      // The time control is the broadcast's, read with the stamp.
      expect(stamps.map((stamp) => stamp.id), ['g1']);
      expect(
        stamps.single.key,
        '*|${DateTime.utc(2026, 9, 29, 10).microsecondsSinceEpoch}'
        '|2026-09-29|',
      );
      final call = rec.calls.single;
      expect(call.method, 'POST');
      expect(_rpc(call), 'repertoire_games');
      expect(jsonDecode(call.body)['p_unindexed_eco_codes'], ['B33']);
      expect(
        call.url.queryParameters['select'],
        repertoireStampSelectColumns(search: true, timeControls: true),
      );
      expect(_query(call)['order'], ['id.asc.nullslast']);
      expect(_query(call).containsKey('eco'), isFalse);
      expect(_unselected(call), isEmpty);

      // Full rows: `games` by id on the day, a hundred ids to a request,
      // with the feed's filters and no ECO code, selected as a smart day is.
      final plain = _recording();
      await plain.repo.getCurrentSmartEventGamesOnDay(
        day: day,
        deferNextDayLookup: true,
      );
      final plainSelect = plain.calls.single.url.queryParameters['select'];
      final byIds = _recording(
        (request) => _json(request, [
          for (final id
              in request.url.queryParameters['id']!
                  .replaceAll(RegExp(r'^in\.\(|\)$|"'), '')
                  .split(','))
            _game(int.parse(id.substring(1)), rating: id == 'g3' ? 2000 : 2600),
        ]),
      );
      final read = await byIds.repo.getRepertoireGamesByIds(
        day: day,
        ids: [for (var i = 150; i >= 1; i--) 'g$i'],
        minGameAverageElo: 2500,
        extraFilter: viewWithEco,
      );
      expect(byIds.calls, hasLength(2));
      for (final call in byIds.calls) {
        expect(call.method, 'GET');
        expect(call.url.path, endsWith('/games'));
        expect(_query(call)['game_day'], ['eq.2026-09-29']);
        expect(_query(call).containsKey('eco'), isFalse);
        expect(_query(call)['status'], ['eq.1-0']);
        expect(call.url.queryParameters['select'], plainSelect);
      }
      expect(
        byIds.calls.first.url.queryParameters['id']!.split(','),
        hasLength(100),
      );
      expect(read.games, hasLength(149));
      expect(read.rejected, {'g3'}, reason: 'under the rating floor');
      expect(
        await byIds.repo.getRepertoireGamesByIds(day: day, ids: const []),
        same(RepertoireGamesById.none),
      );
    },
  );

  test('a stamp carries the players, as a decoded game does', () {
    // The light read's row and the full row of one game: one stamp.
    final row = _game(7, rating: 2731);
    final stamp = RepertoireRowStamp.fromJson(row);
    expect(stamp.key, RepertoireRowStamp.ofGame(Games.fromJson(row)).key);
    expect(stamp.key, endsWith('White~~2731~7~USA;Black~~2731~7~USA'));
    expect(
      repertoireStampSelectColumns(
        search: false,
        timeControls: false,
      ).split(','),
      contains('players'),
    );

    // The clock moves with the game, which the last move already says.
    final ticked = _game(7, rating: 2731);
    for (final player in ticked['players'] as List) {
      (player as Map)['clock'] = 1234;
    }
    expect(RepertoireRowStamp.fromJson(ticked).key, stamp.key);

    // A relay's correction of a finished game's name or rating, with its
    // status and last move unchanged, is a changed game.
    final renamed = _game(7, rating: 2731);
    ((renamed['players'] as List).first as Map)['name'] = 'Whyte';
    expect(RepertoireRowStamp.fromJson(renamed).key, isNot(stamp.key));
    final rerated = _game(7, rating: 2731);
    ((rerated['players'] as List).last as Map)['rating'] = 2701;
    expect(RepertoireRowStamp.fromJson(rerated).key, isNot(stamp.key));
  });

  test('stamps fall back to the ECO-only read with the rest', () async {
    final rec = _recording(
      (request) =>
          _isRepertoireRpc(request) ? _failure(request, 'PGRST202') : null,
    );
    await rec.repo.getRepertoireDayStamps(
      day: day,
      repertoire: match,
      extraFilter: viewWithEco,
    );
    expect(rec.calls.map(_rpc), ['repertoire_games', 'games']);
    final legacy = rec.calls.last;
    expect(legacy.method, 'GET');
    expect(_query(legacy)['game_day'], ['eq.2026-09-29']);
    for (final code in ['B33', 'B90', 'C42']) {
      expect(_query(legacy)['eco']!.single, contains(code));
    }
    // Positions alone have nothing to ask a server without the feed.
    rec.calls.clear();
    expect(
      await rec.repo.getRepertoireDayStamps(
        day: day,
        repertoire: RepertoireMatch(positionKeys: match.positionKeys),
      ),
      isEmpty,
    );
    expect(rec.calls, isEmpty);
  });

  test(
    'any other failure is an error: no latch, no ECO query, no empty day',
    () async {
      final rec = _recording(
        (request) =>
            _isRepertoireRpc(request) ? _failure(request, '57014') : null,
      );

      await expectLater(
        rec.repo.getCurrentSmartEventGamesOnDay(
          day: day,
          deferNextDayLookup: true,
          repertoire: match,
        ),
        throwsA(isA<GenericApiException>()),
      );
      await expectLater(
        rec.repo.getCurrentSmartEventDay(repertoire: match),
        throwsA(isA<GenericApiException>()),
      );
      expect(GameRepository.repertoireRpcsMissing, isFalse);
      expect(rec.calls.every(_isRepertoireRpc), isTrue);
      expect(rec.calls.map(_rpc), [
        'repertoire_games',
        'repertoire_newest_day',
      ]);
    },
  );
}
