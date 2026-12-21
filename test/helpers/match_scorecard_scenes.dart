// Shared scenes for the match header's time-control scorecard tests: real
// fonts (so widths and wrapping are what a phone draws) and synthetic
// match-play matches built from a compact result script.
import 'dart:io';

import 'package:chessever2/screens/tour_detail/games_tour/models/games_tour_model.dart';
import 'package:chessever2/screens/tour_detail/games_tour/utils/knockout_match_detector.dart';
import 'package:flutter/services.dart';

/// Loads InterDisplay (the app family) and the Material icon font, so text
/// measures and renders as on device instead of in the square test font.
Future<void> loadScorecardFonts() async {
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
}

PlayerCard scenePlayer(String name, String federation, int rating) =>
    PlayerCard(
      name: name,
      federation: federation,
      title: 'GM',
      rating: rating,
      countryCode: federation,
      team: null,
      fideId: name.hashCode.abs(),
    );

final sceneNakamura = scenePlayer('Nakamura, Hikaru', 'USA', 2800);
final sceneNihal = scenePlayer('Nihal Sarin', 'IND', 2721);

/// One run of games at [clock] (PGN `TimeControl`, e.g. `300+1`). [results]
/// reads per game from player 1's side: `1` win, `0` loss, `=` draw, `*`
/// still in play.
typedef SceneRun = ({String clock, String results});

/// A match-play match between [player1] (White in game 1, side A) and
/// [player2], one game per character of each run, in order.
MatchHeaderModel sceneMatch(
  List<SceneRun> runs, {
  PlayerCard? player1,
  PlayerCard? player2,
}) {
  final a = player1 ?? sceneNakamura;
  final b = player2 ?? sceneNihal;
  final games = <GamesTourModel>[];
  var aScore = 0.0;
  var bScore = 0.0;
  var live = false;
  for (final run in runs) {
    for (final result in run.results.split('')) {
      final index = games.length;
      final aWhite = index.isEven;
      final white = aWhite ? a : b;
      final black = aWhite ? b : a;
      final (pgnResult, status) = switch (result) {
        '1' =>
          aWhite
              ? ('1-0', GameStatus.whiteWins)
              : ('0-1', GameStatus.blackWins),
        '0' =>
          aWhite
              ? ('0-1', GameStatus.blackWins)
              : ('1-0', GameStatus.whiteWins),
        '=' => ('1/2-1/2', GameStatus.draw),
        _ => ('*', GameStatus.ongoing),
      };
      switch (result) {
        case '1':
          aScore += 1;
        case '0':
          bScore += 1;
        case '=':
          aScore += 0.5;
          bScore += 0.5;
        default:
          live = true;
      }
      final round = (index + 1).toString().padLeft(2, '0');
      games.add(
        GamesTourModel(
          gameId: 'scene-$round',
          whitePlayer: white,
          blackPlayer: black,
          whiteTimeDisplay: '',
          blackTimeDisplay: '',
          whiteClockCentiseconds: 0,
          blackClockCentiseconds: 0,
          gameStatus: status,
          roundId: 'scene-round',
          roundSlug: 'round-of-16',
          tourId: 'scene-tour',
          boardNr: index + 1,
          lastMove: 'e2e4',
          lastMoveTime: DateTime.utc(2026, 12, 16, 17, index),
          pgn: [
            '[Event "Speed Chess Championship 2026"]',
            '[Round "1.$round"]',
            '[White "${white.name}"]',
            '[Black "${black.name}"]',
            '[Result "$pgnResult"]',
            '[TimeControl "${run.clock}"]',
            '',
            '1. e4 e5 $pgnResult',
          ].join('\n'),
        ),
      );
    }
  }
  return MatchHeaderModel(
    matchKey: 'scene-${a.name}-${b.name}',
    player1: a.name,
    player2: b.name,
    player1Score: aScore,
    player2Score: bScore,
    games: games,
    roundName: 'Round of 16',
    isComplete: !live,
    playedAt: DateTime.utc(2026, 12, 16, 19),
    isMatchPlay: true,
  );
}

/// Berkay's screenshot: 5+1 2–5, 3+1 2.5–4.5 (4.5–9.5 overall).
MatchHeaderModel twoSegmentMatch() => sceneMatch([
  (clock: '300+1', results: '1100000'),
  (clock: '180+1', results: '1=10000'),
]);

/// SCC shape: 5+1, 3+1, 1+1, all finished.
MatchHeaderModel threeSegmentMatch() => sceneMatch([
  (clock: '300+1', results: '1100=00'),
  (clock: '180+1', results: '1=1000=0'),
  (clock: '60+1', results: '1=0=0='),
]);

/// Twenty-four games a clock: 12.5–11.5 and 11–13.
MatchHeaderModel longScoreMatch({bool threeSegments = false}) => sceneMatch([
  (clock: '300+1', results: '${'10' * 11}1='),
  (clock: '180+1', results: '${'10' * 11}00'),
  if (threeSegments) (clock: '60+1', results: '${'10' * 11}1='),
]);

/// Three segments, the last one still being played.
MatchHeaderModel liveSegmentMatch() => sceneMatch([
  (clock: '300+1', results: '1100000'),
  (clock: '180+1', results: '1=10001'),
  (clock: '60+1', results: '1=1*'),
]);

/// One clock throughout: no strip.
MatchHeaderModel oneClockMatch() =>
    sceneMatch([(clock: '300+1', results: '1100=00')]);
