import 'dart:convert';
import 'dart:io';

import 'package:chessever2/repository/supabase/game/game_repository.dart';
import 'package:chessever2/screens/tour_detail/games_tour/models/games_app_bar_view_model.dart';
import 'package:chessever2/screens/tour_detail/games_tour/models/games_tour_model.dart';
import 'package:chessever2/screens/tour_detail/games_tour/providers/games_list_view_mode_provider.dart';
import 'package:chessever2/screens/tour_detail/games_tour/providers/games_tour_flattened_layout.dart';
import 'package:chessever2/screens/tour_detail/games_tour/utils/match_time_controls.dart';
import 'package:chessever2/screens/tour_detail/games_tour/widgets/games_list_view.dart';
import 'package:chessever2/screens/tour_detail/games_tour/widgets/match_header_widget.dart';
import 'package:chessever2/screens/tour_detail/games_tour/widgets/match_time_control_segments_view.dart';
import 'package:chessever2/theme/app_colors.dart';
import 'package:chessever2/theme/app_theme.dart';
import 'package:chessever2/utils/match_time_control_segments.dart';
import 'package:chessever2/utils/responsive_helper.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

/// Speed Chess Championship XI, Round of 16: Caruana–Sindarov, 5+1 then 3+1
/// then 1+1 (`test/fixtures/scc_2026_r16_caruana_sindarov.json`, shared with
/// desktop). chess.com's broadcast showed 3/3/2.5 against 4/5/4.5.
final _fixture =
    jsonDecode(
          File(
            'test/fixtures/scc_2026_r16_caruana_sindarov.json',
          ).readAsStringSync(),
        )
        as Map<String, dynamic>;

final _caruana = _player('Caruana, Fabiano', 2020009);
final _sindarov = _player('Sindarov, Javokhir', 14205483);

PlayerCard _player(String name, int fideId) => PlayerCard(
  name: name,
  federation: 'FIDE',
  title: 'GM',
  rating: 2750,
  countryCode: 'FIDE',
  team: null,
  fideId: fideId,
);

GameStatus _status(String result) => switch (result) {
  '1-0' => GameStatus.whiteWins,
  '0-1' => GameStatus.blackWins,
  '1/2-1/2' => GameStatus.draw,
  _ => GameStatus.ongoing,
};

/// The match's rows, in board order. [clock] replaces every game's clock;
/// [deferPgn] leaves the PGN off, as lean rows do for finished games.
List<GamesTourModel> _matchGames({String? clock, bool deferPgn = false}) {
  final rows = [
    for (final row in _fixture['games'] as List) row as Map<String, dynamic>,
  ]..sort((a, b) => (a['round'] as String).compareTo(b['round'] as String));
  return [
    for (final (index, row) in rows.indexed)
      () {
        final white = row['white'] == _caruana.name ? _caruana : _sindarov;
        final black = identical(white, _caruana) ? _sindarov : _caruana;
        final result = row['status'] as String;
        return GamesTourModel(
          gameId: row['id'] as String,
          whitePlayer: white,
          blackPlayer: black,
          whiteTimeDisplay: '',
          blackTimeDisplay: '',
          whiteClockCentiseconds: 0,
          blackClockCentiseconds: 0,
          gameStatus: _status(result),
          roundId: '60IswAYI',
          roundSlug: 'round-of-16',
          tourId: 'fqCjSUpE',
          boardNr: index + 1,
          lastMove: 'e2e4',
          lastMoveTime: DateTime.parse(row['lastMoveTime'] as String),
          pgn: deferPgn
              ? null
              : [
                  '[Event "Speed Chess Championship 2026"]',
                  '[Round "${row['round']}"]',
                  '[White "${white.name}"]',
                  '[Black "${black.name}"]',
                  '[Result "$result"]',
                  '[TimeControl "${clock ?? row['timeControl']}"]',
                  '',
                  '1. e4 $result',
                ].join('\n'),
        );
      }(),
  ];
}

GamesTourFlattenedLayout _layout(List<GamesTourModel> games) {
  const stage = 'knockout-stage-round-of-16';
  return buildGamesTourFlattenedLayout(
    rounds: [
      GamesAppBarModel(
        id: stage,
        name: 'Round of 16',
        startsAt: DateTime.utc(2026, 12, 16, 17),
        roundStatus: RoundStatus.completed,
      ),
    ],
    gamesByRound: {stage: games},
    mode: GamesListViewMode.gamesCard,
    matchExpansionState: const {},
    roundExpansionState: const {},
    isKnockoutTournament: true,
    displayMode: GameDisplayMode.all,
  );
}

/// The match header, then each board with its divider slot, as the Games
/// list draws them ([GamesListView]); each board is a one-line stand-in.
Future<void> _pumpMatch(
  WidgetTester tester,
  GamesTourFlattenedLayout layout, {
  bool hideScores = false,
  bool light = false,
  Size size = const Size(393, 4000),
  List<Override> overrides = const [],
}) async {
  tester.view.devicePixelRatio = 1;
  tester.view.physicalSize = size;
  addTearDown(tester.view.resetDevicePixelRatio);
  addTearDown(tester.view.resetPhysicalSize);
  await tester.pumpWidget(
    ProviderScope(
      overrides: overrides,
      child: MaterialApp(
        theme: light ? AppTheme.lightTheme : AppTheme.darkTheme,
        home: Builder(
          builder: (context) {
            ResponsiveHelper.init(context);
            return Scaffold(
              body: SingleChildScrollView(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    for (final entry in layout.entries)
                      switch (entry) {
                        GamesTourMatchHeaderEntry(:final matchHeader) =>
                          MatchHeader(
                            match: matchHeader,
                            hideScores: hideScores,
                          ),
                        GamesTourGameRowEntry(
                          :final game1,
                          :final matchPlayMatch,
                          :final matchPlayGameIds,
                        ) =>
                          Column(
                            key: ValueKey('row-${game1.gameId}'),
                            crossAxisAlignment: CrossAxisAlignment.stretch,
                            children: [
                              if (matchPlayMatch != null &&
                                  matchPlayGameIds != null)
                                MatchSegmentDividerSlot(
                                  match: matchPlayMatch,
                                  gameId: game1.gameId,
                                  gameIds: matchPlayGameIds,
                                  hideScore: hideScores,
                                ),
                              SizedBox(height: 20, child: Text(game1.gameId)),
                            ],
                          ),
                        _ => const SizedBox.shrink(),
                      },
                  ],
                ),
              ),
            );
          },
        ),
      ),
    ),
  );
  await tester.pumpAndSettle();
}

/// Each divider's clock with the game it sits above, top to bottom.
List<(String, String)> _dividers(WidgetTester tester) => [
  for (final element in find.byType(MatchSegmentDivider).evaluate())
    (
      (element.widget as MatchSegmentDivider).segment.label,
      (element.findAncestorWidgetOfExactType<Column>()!.key!
              as ValueKey<String>)
          .value
          .substring('row-'.length),
    ),
];

class _PgnServer extends GameRepository {
  _PgnServer(this.pgns);

  final Map<String, String> pgns;
  final List<List<String>> requests = [];

  @override
  Future<Map<String, String>> getGamePgns(List<String> ids) async {
    requests.add(ids);
    return {
      for (final id in ids)
        if (pgns[id] case final pgn?) id: pgn,
    };
  }
}

void main() {
  setUpAll(() async {
    TestWidgetsFlutterBinding.ensureInitialized();
    SharedPreferences.setMockInitialValues({});
    // The fake repository's base class reads the client; nothing is sent.
    await Supabase.initialize(
      url: 'https://placeholder.supabase.co',
      publishableKey: 'placeholder-anon-key',
    );
  });

  setUp(resetMatchTimeControlCacheForTesting);

  testWidgets('the header reads 3/3/2.5 against 4/5/4.5, one line', (
    tester,
  ) async {
    final layout = _layout(_matchGames());
    final header = layout.entries.whereType<GamesTourMatchHeaderEntry>().single;
    expect(header.matchHeader.isMatchPlay, isTrue);
    expect(header.matchHeader.player1, _caruana.name);
    expect(header.matchHeader.player1Score, 8.5);
    expect(header.matchHeader.player2Score, 13.5);

    await _pumpMatch(tester, layout);

    final strip = find.byType(MatchSegmentStrip);
    expect(strip, findsOneWidget);
    String stripText() => [
      for (final text in tester.widgetList<Text>(
        find.descendant(of: strip, matching: find.byType(Text)),
      ))
        (text.data ?? text.textSpan!.toPlainText())
            .replaceAll('\uFFFC', '')
            .trim(),
    ].join(' ');
    expect(stripText(), '5+1 3–4 3+1 3–5 1+1 2.5–4.5');
    final icons = [
      for (final icon in tester.widgetList<Icon>(
        find.descendant(of: strip, matching: find.byType(Icon)),
      ))
        icon.icon,
    ];
    expect(icons, [
      Icons.bolt_rounded,
      Icons.bolt_rounded,
      Icons.rocket_launch_rounded,
    ]);
  });

  testWidgets('the list opens each run with its divider, newest first', (
    tester,
  ) async {
    final games = _matchGames();
    final layout = _layout(games);
    final rows = layout.entries.whereType<GamesTourGameRowEntry>().toList();
    expect(rows, hasLength(22));
    expect(rows.every((row) => row.matchPlayMatch != null), isTrue);
    // Finished games newest first: game 22 leads.
    expect(rows.first.game1.gameId, games.last.gameId);

    await _pumpMatch(tester, layout);

    // Games 22, 15 and 7 (fixture order) open the 1+1, 3+1 and 5+1 runs.
    expect(_dividers(tester), [
      ('1+1', games[21].gameId),
      ('3+1', games[14].gameId),
      ('5+1', games[6].gameId),
    ]);
    final scores = [
      for (final divider in tester.widgetList<MatchSegmentDivider>(
        find.byType(MatchSegmentDivider),
      ))
        matchSegmentScoreLabel(divider.segment),
    ];
    expect(scores, ['2.5–4.5', '3–5', '3–4']);
    expect(find.text('2.5–4.5'), findsNWidgets(2));
  });

  testWidgets('No Spoilers keeps the clocks and drops the scores', (
    tester,
  ) async {
    await _pumpMatch(tester, _layout(_matchGames()), hideScores: true);

    expect(find.byType(MatchSegmentStrip), findsOneWidget);
    expect(find.byType(MatchSegmentDivider), findsNWidgets(3));
    expect(find.textContaining('1+1'), findsNWidgets(2));
    expect(find.textContaining('–'), findsNothing);
    final semanticsLabels = [
      for (final semantics in tester.widgetList<Semantics>(
        find.byType(Semantics),
      ))
        if (semantics.properties.label case final label?)
          if (label.contains('games 1 to 7')) label,
    ];
    expect(semanticsLabels, isNotEmpty);
    expect(semanticsLabels.join(' '), isNot(contains('–')));
    expect(semanticsLabels.join(' '), contains('5+1, games 1 to 7'));
  });

  // Type scale, colours, live fill, wrapping and the header height are
  // proven with real fonts in match_time_control_segments_preview_test.dart.

  testWidgets('the game-list divider is legible and matches the scorecard', (
    tester,
  ) async {
    await _pumpMatch(tester, _layout(_matchGames()));
    final divider = find.byType(MatchSegmentDivider).first;
    final texts = tester
        .widgetList<Text>(
          find.descendant(of: divider, matching: find.byType(Text)),
        )
        .toList();
    expect(texts, hasLength(2));
    final label = texts[0];
    final score = texts[1];
    expect(score.style!.fontSize!, greaterThan(label.style!.fontSize!));
    expect(score.style!.fontWeight, FontWeight.w700);
    final context = tester.element(divider);
    expect(
      wcagContrast(label.style!.color!, context.colors.background),
      greaterThanOrEqualTo(4.5),
    );
    // 2.5–4.5: Caruana trails, so red, a neutral dash, then cyan, as the
    // main score colours the two players.
    final sides = (score.textSpan! as TextSpan).children!.cast<TextSpan>();
    expect([for (final side in sides) side.text], ['2.5', '–', '4.5']);
    expect(sides[0].style!.color, context.colors.danger);
    expect(sides[1].style!.color, context.colors.textSecondary);
    expect(sides[2].style!.color, context.colors.accentText);
  });

  testWidgets('a match at one clock renders as before', (tester) async {
    await _pumpMatch(tester, _layout(_matchGames(clock: '300+1')));

    expect(find.byType(MatchSegmentStrip), findsNothing);
    expect(find.byType(MatchSegmentDivider), findsNothing);
  });

  testWidgets('rows without a PGN read the tags once, in one request', (
    tester,
  ) async {
    final withPgn = _matchGames();
    final server = _PgnServer({
      for (final game in withPgn) game.gameId: game.pgn!,
    });
    final layout = _layout(_matchGames(deferPgn: true));

    await _pumpMatch(
      tester,
      layout,
      overrides: [gameRepositoryProvider.overrideWithValue(server)],
    );

    expect(server.requests, hasLength(1));
    expect(server.requests.single, hasLength(22));
    expect(find.byType(MatchSegmentStrip), findsOneWidget);
    expect(find.byType(MatchSegmentDivider), findsNWidgets(3));

    // The tags are kept for the session: drawing the match again asks for
    // nothing.
    await tester.pumpWidget(const SizedBox.shrink());
    await _pumpMatch(
      tester,
      layout,
      overrides: [gameRepositoryProvider.overrideWithValue(server)],
    );
    expect(server.requests, hasLength(1));
    expect(find.byType(MatchSegmentDivider), findsNWidgets(3));
  });

  testWidgets('a played game whose clock cannot be read turns it off', (
    tester,
  ) async {
    final withPgn = _matchGames();
    final server = _PgnServer({
      for (final game in withPgn.skip(1)) game.gameId: game.pgn!,
    });

    await _pumpMatch(
      tester,
      _layout(_matchGames(deferPgn: true)),
      overrides: [gameRepositoryProvider.overrideWithValue(server)],
    );

    expect(find.byType(MatchSegmentStrip), findsNothing);
    expect(find.byType(MatchSegmentDivider), findsNothing);
  });

  test('runs split rows in render order; shells stay with the run before', () {
    final segments = matchTimeControlSegments([
      const MatchSegmentGame(
        id: 'g1',
        timeControl: '300+1',
        played: true,
        aPoints: 1,
        bPoints: 0,
      ),
      const MatchSegmentGame(
        id: 'g2',
        timeControl: '60+1',
        played: true,
        aPoints: 0,
        bPoints: 1,
      ),
      const MatchSegmentGame(id: 'g3', timeControl: '60+1', played: true),
      const MatchSegmentGame(id: 'shell', timeControl: null, played: false),
    ]);
    // The game in play, finished newest first, then the shell.
    const order = ['g3', 'g2', 'g1', 'shell'];
    final runs = matchTimeControlRuns(order, segments);
    expect([for (final run in runs) (run.start, run.end)], [(0, 2), (2, 4)]);
    expect([for (final run in runs) run.segment?.label], ['1+1', '5+1']);
    expect(matchTimeControlDividerBefore('g3', order, segments)?.label, '1+1');
    expect(matchTimeControlDividerBefore('g2', order, segments), isNull);
    expect(matchTimeControlDividerBefore('g1', order, segments)?.label, '5+1');
    expect(matchTimeControlDividerBefore('shell', order, segments), isNull);
    expect(matchTimeControlRuns(order, const []), [
      (start: 0, end: 4, segment: null),
    ]);
  });
}
