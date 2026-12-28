import 'dart:convert';
import 'dart:io';
import 'package:chessever2/repository/supabase/game/games.dart';
import 'package:chessever2/utils/board_customization_utils.dart';
import 'package:chessever2/watch/core/watch_eval.dart';
import 'package:chessever2/watch/core/watch_event_layout.dart';
import 'package:chessever2/watch/core/watch_models.dart';
import 'package:chessever2/watch/core/watch_replay.dart';
import 'package:chessever2/watch/core/watch_repository.dart';
import 'package:chessever2/watch/ui/watch_game_page.dart' show watchClock;
import 'package:chessever2/watch/ui/watch_live_clock.dart';
import 'package:chessground/chessground.dart' show ImageChessboardBackground;
import 'package:dartchess/dartchess.dart' show Chess, PgnComment, PgnGame, Setup;
import 'package:flutter_watchos/flutter_watchos.dart'
    show WatchAlwaysOn, WatchCrown, WatchOSNativeBindings;
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

class _CrownBindings extends WatchOSNativeBindings {
  _CrownBindings() : super.forTesting();
  int mode = 0;
  double pending = 0;
  bool dimmed = false;
  @override
  bool get alwaysOnActive => dimmed;
  @override
  set crownMode(int value) => mode = value;
  @override
  int get crownMode => mode;
  @override
  double consumeCrownDelta() {
    final delta = pending;
    pending = 0;
    return delta;
  }
}

void main() {
  const pgn = '1. e4 e5 2. Nf3 Nc6 *';

  test(
    'replay follows mainline, highlights moves, and respects FEN starts',
    () {
      final positions = watchReplayPositions('1. e4 (1. d4 d5) e5 2. Nf3 *');
      expect(positions, hasLength(4));
      expect(positions[1].lastMove, 'e2e4');
      expect(positions.last.lastMove, 'g1f3');
      expect(positions.last.label, '2. Nf3');
      final custom = watchReplayPositions(
        '[SetUp "1"]\n'
        '[FEN "7k/8/8/8/8/8/8/K7 b - - 0 42"]\n\n42... Kg7 *',
      );
      expect(custom, hasLength(2));
      expect(custom.last.label, '42… Kg7');
      expect(custom.last.lastMove, 'h8g7');
      expect(watchReplayPositions(null), isEmpty);
      expect(watchReplayPositions('1. e4 e5 2. e4 *'), isEmpty);
      expect(watchReplayPositions('No published moves'), isEmpty);
    },
  );

  // The native watch apps replay these same games in Swift and Kotlin, so a
  // change to the rules here must be carried over there.
  test('the phone agrees with the rules shared with the native watches', () {
    final file = File('watch/fixtures/rules.json');
    final json = jsonDecode(file.readAsStringSync()) as Map<String, dynamic>;
    final before = jsonEncode(json);
    List<Map<String, dynamic>> cases(String key) =>
        (json[key] as List).cast<Map<String, dynamic>>();
    for (final game in cases('games')) {
      final pgn = game['pgn'] as String;
      final comments = [
        for (final move in PgnGame.parsePgn(pgn).moves.mainline())
          (move.comments ?? const []).map(PgnComment.fromPgn).toList(),
      ];
      game['positions'] = [
        for (final (i, p) in watchReplayPositions(pgn).indexed)
          {
            'fen': p.fen,
            'label': p.label,
            'uci': p.lastMove,
            if (i > 0)
              for (final c in comments[i - 1]) ...{
                if (c.clock != null) 'clock': c.clock!.inMilliseconds / 1000,
                if (c.eval?.pawns != null) 'cp': (c.eval!.pawns! * 100).round(),
                if (c.eval?.mate != null) 'mate': c.eval!.mate,
              },
          },
      ];
    }
    final now = DateTime.parse(json['now'] as String);
    for (final c in cases('clocks')) {
      final row = Games.fromJson(c['row'] as Map<String, dynamic>);
      c['white'] = watchRemainingSeconds(row, white: true, now: now);
      c['black'] = watchRemainingSeconds(row, white: false, now: now);
    }
    for (final c in cases('clockTexts')) {
      c['text'] = watchClock(c['seconds'] as int);
    }
    for (final c in cases('evalLabels')) {
      c['label'] = WatchEval(cp: c['cp'], mate: c['mate']).label;
    }
    // After checkmate the bar is full for the winner, as on the phone's cards.
    for (final c in cases('mates')) {
      final setup = Setup.parseFen(c['fen'] as String);
      final mated = Chess.fromSetup(setup).isCheckmate;
      c['won'] = mated ? setup.turn.opposite.name : null;
    }
    final dial = json['dial'] as Map<String, dynamic>;
    final turning = WatchReplayDial();
    var index = dial['start'] as int;
    dial['stops'] = [
      for (final turn in dial['turns'] as List)
        index = turning.turn(
          (turn as num).toDouble(),
          index: index,
          last: dial['last'] as int,
        ),
    ];
    for (final c in cases('standings')) {
      final tour = WatchTour.fromJson({'id': 't', 'players': c['players']});
      c['order'] = [for (final p in tour.standings) p.name];
    }
    for (final c in cases('scores')) {
      c['text'] = watchScore((c['value'] as num).toDouble());
    }
    for (final c in cases('events')) {
      List<Map<String, dynamic>> rows(String key) =>
          (c[key] as List).cast<Map<String, dynamic>>();
      c['order'] = [
        for (final s in watchEventSections(
          tours: rows('tours').map(WatchTour.fromJson).toList(),
          rounds: rows('rounds').map(WatchRound.fromJson).toList(),
          games: rows('games').map(Games.fromJson).toList(),
          now: DateTime.parse(c['now'] as String),
          eventName: c['name'] as String?,
        ))
          {
            'label': '${s.label} ${s.round.name}',
            'games': [for (final g in s.games) g.id],
            'matches': [
              for (final m in s.matches ?? const <WatchTeamMatch>[])
                '${m.home} ${watchScore(m.homeScore)} ${m.away} ${watchScore(m.awayScore)} ${m.games.length}',
            ],
          },
      ];
    }
    String hex(int color) =>
        (color & 0xFFFFFF).toRadixString(16).padLeft(6, '0').toUpperCase();
    json['boards'] = [
      for (final board in kBoardThemes)
        {
          'name': board.name,
          'light': hex(board.colorScheme.lightSquare.toARGB32()),
          'dark': hex(board.colorScheme.darkSquare.toARGB32()),
          'image': switch (board.colorScheme.background) {
            final ImageChessboardBackground b =>
              b.image.assetName.split('/').last,
            _ => null,
          },
        },
    ];
    json['pieceSets'] = [
      for (final set in kPieceSets)
        set.assets.values.first.assetName.split('/').reversed.elementAt(1),
    ];
    if (Platform.environment['UPDATE_WATCH_RULES'] == '1') {
      file.writeAsStringSync(
        '${const JsonEncoder.withIndent(' ').convert(json)}\n',
      );
    } else {
      expect(jsonEncode(json) == before, isTrue, reason: 'see "about" there');
    }
  });

  test(
    'dial accumulates detents, clamps and reverses immediately at limits',
    () {
      final dial = WatchReplayDial();
      expect(dial.turn(0.1, index: 2, last: 4), 2);
      expect(dial.turn(0.15, index: 2, last: 4), 3);
      expect(dial.turn(50, index: 3, last: 4), 4);
      expect(dial.turn(-0.25, index: 4, last: 4), 3);
      expect(dial.turn(-50, index: 3, last: 4), 0);
      expect(dial.turn(0.25, index: 0, last: 4), 1);
      expect(dial.turn(double.nan, index: 1, last: 4), 1);
    },
  );

  test('PGN is fetched separately from lightweight game lists', () async {
    final repository = WatchRepository(
      apiKey: 'key',
      client: MockClient((request) async {
        expect(request.url.path, '/rest/v1/games');
        expect(request.url.queryParameters, {
          'select': 'pgn',
          'id': 'eq.game-1',
          'limit': '1',
        });
        return http.Response(
          jsonEncode([
            {'pgn': pgn},
          ]),
          200,
        );
      }),
    );
    expect(await repository.gamePgn('game-1'), pgn);
    expect(WatchRepository.gameColumns.split(','), isNot(contains('pgn')));
    repository.dispose();
  });

  late _CrownBindings bindings;
  late WatchEvalSource previousEvalSource;
  setUp(() {
    bindings = _CrownBindings();
    WatchAlwaysOn.bindingsOverride = bindings;
    WatchCrown.instance.bindingsOverride = bindings;
    WatchCrown.instance.debugAutoTick = false;
    previousEvalSource = WatchEvalSource.shared;
    WatchEvalSource.shared = WatchEvalSource(
      client: MockClient((_) async => http.Response('', 404)),
    );
  });
  tearDown(() {
    WatchAlwaysOn.bindingsOverride = null;
    WatchCrown.instance.bindingsOverride = null;
    WatchCrown.instance.debugAutoTick = true;
    WatchEvalSource.shared.dispose();
    WatchEvalSource.shared = previousEvalSource;
  });

  /// Two boards of one round, each with the same short game, served the
  /// way the feed serves them; the moves can be withheld for a first try.
}
