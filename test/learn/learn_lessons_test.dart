import 'package:chessever2/screens/chessboard/analysis/chess_game.dart';
import 'package:chessever2/screens/learn/learn_classic_games.dart';
import 'package:chessever2/screens/learn/learn_lessons.dart';
import 'package:chessever2/screens/learn/learn_models.dart';
import 'package:chessever2/screens/learn/scenes/board_controls/board_controls_kit.dart';
import 'package:chessever2/screens/learn/scenes/board_surface/board_stage_parts.dart';
import 'package:chessever2/screens/learn/scenes/everywhere/everywhere_kit.dart';
import 'package:chessever2/screens/learn/scenes/learn_scenes.dart';
import 'package:chessever2/providers/engine_settings_provider.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';

void main() {
  group('Learn catalogue', () {
    test('every lesson has a unique id, words and steps', () {
      final ids = <String>{};
      for (final lesson in learnLessons) {
        expect(ids.add(lesson.id), isTrue, reason: 'duplicate ${lesson.id}');
        expect(lesson.title.trim(), isNotEmpty);
        expect(lesson.summary.trim(), isNotEmpty);
        expect(lesson.where.trim(), isNotEmpty);
        expect(lesson.steps, isNotEmpty, reason: lesson.id);
      }
    });

    test('every lesson has a live demo of the real app', () {
      for (final lesson in learnLessons) {
        expect(learnSceneFor(lesson.id), isNotNull, reason: lesson.id);
      }
    });

    test('the notation swipe leads, and every area has lessons', () {
      expect(learnLessons.first.id, 'board-explorer');
      for (final area in LearnArea.values) {
        expect(
          learnLessons.where((l) => l.area == area),
          isNotEmpty,
          reason: area.name,
        );
      }
    });

    test('lessons are grouped by area in the order Learn lists them', () {
      final order = learnLessons.map((l) => l.area.index).toList();
      expect(order, [...order]..sort());
    });

    test('copy keeps to plain punctuation', () {
      final words = [
        for (final l in learnLessons) ...[
          l.title,
          l.summary,
          l.where,
          for (final s in l.steps) ...[s.lead, s.text],
        ],
      ];
      for (final text in words) {
        expect(text.contains('—'), isFalse, reason: text);
      }
    });
  });

  test('a demo shows the default engine settings, never the reader\'s own', () {
    final app = ProviderContainer();
    addTearDown(app.dispose);
    for (final overrides in [
      learnBoardSurfaceOverrides(),
      learnBoardBarOverrides(),
      learnDockOverrides(),
    ]) {
      final demo = ProviderContainer(parent: app, overrides: overrides);
      addTearDown(demo.dispose);
      expect(
        demo.read(boardEngineSettingsProvider).valueOrNull,
        demo.read(engineSettingsProviderNew).requireValue,
      );
    }
  });

  group('Learn classics', () {
    test('parse whole, every one ending in mate', () {
      final games = [
        for (final (i, pgn) in learnClassicPgns.indexed)
          ChessGame.fromPgn('learn-classic-$i', pgn),
      ];
      // Opera Game, Immortal Game, Evergreen Game, in plies.
      expect(games.map((g) => g.mainline.length), [33, 45, 47]);
      for (final game in games) {
        expect(game.mainline.last.san, endsWith('#'));
      }
    });

    test('open as board games with their full PGN', () {
      final games = learnClassicGames();
      expect(games, hasLength(3));
      for (final game in games) {
        expect(game.pgn, contains('1-0'));
        expect(game.gameId, startsWith('learn-classic-'));
      }
      expect(games.first.whitePlayer.displayName, contains('Morphy'));
    });
  });
}
