// Renders the match time-control scorecard and game-list divider to PNGs for
// visual review, in light and dark, at phone (375) and wide (900) widths.
//
//   flutter test --no-pub test/match_time_control_segments_preview_test.dart \
//     --dart-define=SEGMENTS_PREVIEW_DIR=/tmp/segments/out
//
// Without SEGMENTS_PREVIEW_DIR the scenes still run as smoke tests and write
// nothing.
import 'dart:convert';
import 'dart:io';
import 'dart:ui' as ui;

import 'package:chessever2/screens/tour_detail/games_tour/models/games_tour_model.dart';
import 'package:chessever2/screens/tour_detail/games_tour/utils/knockout_match_detector.dart';
import 'package:chessever2/screens/tour_detail/games_tour/utils/match_time_controls.dart';
import 'package:chessever2/screens/tour_detail/games_tour/widgets/match_header_widget.dart';
import 'package:chessever2/screens/tour_detail/games_tour/widgets/match_time_control_segments_view.dart';
import 'package:chessever2/theme/app_colors.dart';
import 'package:chessever2/theme/app_theme.dart';
import 'package:chessever2/utils/match_time_control_segments.dart';
import 'package:chessever2/utils/responsive_helper.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';

const _outDir = String.fromEnvironment('SEGMENTS_PREVIEW_DIR');
const _capture = ValueKey('segments_capture');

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

List<GamesTourModel> _matchGames() {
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
          pgn: [
            '[Event "Speed Chess Championship 2026"]',
            '[Round "${row['round']}"]',
            '[White "${white.name}"]',
            '[Black "${black.name}"]',
            '[Result "$result"]',
            '[TimeControl "${row['timeControl']}"]',
            '',
            '1. e4 $result',
          ].join('\n'),
        );
      }(),
  ];
}

MatchHeaderModel _header(List<GamesTourModel> games) => MatchHeaderModel(
  matchKey: 'caruana-sindarov',
  player1: _caruana.name,
  player2: _sindarov.name,
  player1Score: 8.5,
  player2Score: 13.5,
  games: games,
  roundName: 'Round of 16',
  isComplete: true,
  playedAt: DateTime.utc(2026, 12, 16, 19),
  isMatchPlay: true,
);

List<MatchTimeControlSegment> _segments(List<GamesTourModel> games) {
  final clocks = {
    for (final game in games) game.gameId: pgnTimeControlTag(game.pgn),
  };
  return matchPlayTimeControlSegments(
    chronology: games,
    anchorIsWhiteById: KnockoutMatchDetector.matchPlayAnchorIsWhiteByGameId(
      games,
    ),
    timeControlOf: (id) => clocks[id],
  );
}

Future<void> _pumpScene(
  WidgetTester tester, {
  required bool light,
  required double width,
  required Widget body,
}) async {
  tester.view.devicePixelRatio = 1;
  tester.view.physicalSize = Size(width, 852);
  addTearDown(tester.view.resetDevicePixelRatio);
  addTearDown(tester.view.resetPhysicalSize);
  final palette = light ? AppColors.light : AppColors.dark;
  await tester.pumpWidget(
    ProviderScope(
      child: MaterialApp(
        debugShowCheckedModeBanner: false,
        theme: light ? AppTheme.lightTheme : AppTheme.darkTheme,
        home: Builder(
          builder: (context) {
            ResponsiveHelper.init(context);
            return Scaffold(
              backgroundColor: palette.background,
              body: SingleChildScrollView(
                padding: const EdgeInsets.all(16),
                child: Center(
                  child: RepaintBoundary(
                    key: _capture,
                    child: Container(
                      width: width - 32,
                      color: palette.background,
                      child: body,
                    ),
                  ),
                ),
              ),
            );
          },
        ),
      ),
    ),
  );
  await tester.pumpAndSettle();
  expect(tester.takeException(), isNull);
}

Future<void> _shot(WidgetTester tester, String name, bool light) async {
  if (_outDir.isEmpty) return;
  await tester.runAsync(() async {
    final boundary = tester.renderObject<RenderRepaintBoundary>(
      find.byKey(_capture),
    );
    final image = await boundary.toImage(pixelRatio: 3);
    final bytes = await image.toByteData(format: ui.ImageByteFormat.png);
    image.dispose();
    await Directory(_outDir).create(recursive: true);
    await File(
      '$_outDir/${name}_${light ? 'light' : 'dark'}.png',
    ).writeAsBytes(bytes!.buffer.asUint8List());
  });
}

class _FakeGameCard extends StatelessWidget {
  const _FakeGameCard();

  @override
  Widget build(BuildContext context) {
    return Container(
      height: 48,
      decoration: BoxDecoration(
        color: context.colors.surface,
        borderRadius: BorderRadius.circular(10.br),
      ),
      padding: const EdgeInsets.symmetric(horizontal: 14),
      alignment: Alignment.centerLeft,
      child: Text(
        'Game card',
        style: TextStyle(color: context.colors.textSecondary, fontSize: 13),
      ),
    );
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUpAll(() async {
    Future<void> family(String name, List<String> files) async {
      final loader = FontLoader(name);
      for (final file in files) {
        loader.addFont(
          Future.value(ByteData.sublistView(File(file).readAsBytesSync())),
        );
      }
      await loader.load();
    }

    final inter = [
      for (final weight in ['Regular', 'Medium', 'Bold'])
        'assets/fonts/Inter-$weight.otf',
    ];
    await family('InterDisplay', inter);
    await family('Inter', inter);
    await family('Roboto', inter);
    final flutterRoot =
        Platform.environment['FLUTTER_ROOT'] ??
        File(Platform.resolvedExecutable).parent.parent.parent.parent.path;
    final icons = File(
      '$flutterRoot/bin/cache/artifacts/material_fonts/MaterialIcons-Regular.otf',
    );
    if (icons.existsSync()) await family('MaterialIcons', [icons.path]);
  });

  for (final light in [false, true]) {
    final theme = light ? 'light' : 'dark';
    for (final width in [375.0, 900.0]) {
      final label = width == 375.0 ? 'phone' : 'wide';
      testWidgets('match scorecard and dividers, $theme, $label', (
        tester,
      ) async {
        final games = _matchGames();
        final segments = _segments(games);
        await _pumpScene(
          tester,
          light: light,
          width: width,
          body: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              MatchHeader(match: _header(games)),
              const SizedBox(height: 8),
              MatchSegmentDivider(segment: segments.last),
              const _FakeGameCard(),
              const SizedBox(height: 8),
              MatchSegmentDivider(segment: segments[1]),
              const _FakeGameCard(),
              const SizedBox(height: 8),
              MatchSegmentDivider(segment: segments.first),
              const _FakeGameCard(),
            ],
          ),
        );
        await _shot(tester, 'match_segments_$label', light);
      });
    }

    testWidgets('narrow single-line scorecard, $theme', (tester) async {
      final segments = _segments(_matchGames());
      await _pumpScene(
        tester,
        light: light,
        width: 375,
        body: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            SizedBox(width: 190, child: MatchSegmentStrip(segments: segments)),
            const SizedBox(height: 12),
            MatchSegmentStrip(segments: segments, hideScores: true),
          ],
        ),
      );
      await _shot(tester, 'match_segments_narrow', light);
    });

    testWidgets('live segment scorecard, $theme', (tester) async {
      final segments = _segments(_matchGames());
      final live = [
        ...segments.take(segments.length - 1),
        MatchTimeControlSegment(
          timeControl: segments.last.timeControl,
          label: segments.last.label,
          tempo: segments.last.tempo,
          firstGame: segments.last.firstGame,
          lastGame: segments.last.lastGame,
          gameIds: segments.last.gameIds,
          aPoints: 2.5,
          bPoints: 1.5,
          finishedGames: 4,
        ),
      ];
      await _pumpScene(
        tester,
        light: light,
        width: 375,
        body: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            MatchSegmentStrip(segments: live),
            const SizedBox(height: 12),
            MatchSegmentStrip(segments: live, hideScores: true),
          ],
        ),
      );
      await _shot(tester, 'match_segments_live', light);
    });
  }
}
