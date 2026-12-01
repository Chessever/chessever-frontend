import 'dart:io';

import 'package:chessever2/providers/board_settings_provider_new.dart';
import 'package:chessever2/providers/engine_settings_provider.dart';
import 'package:chessever2/screens/chessboard/widgets/board_game_title_chip.dart';
import 'package:chessever2/screens/chessboard/widgets/notation_move_chip.dart';
import 'package:chessever2/screens/feed/providers/feed_provider.dart';
import 'package:chessever2/screens/gamebase/widgets/move_statistics_panel.dart';
import 'package:chessever2/screens/feed/widgets/feed_live_board.dart';
import 'package:chessever2/screens/learn/learn_classic_games.dart';
import 'package:chessever2/screens/learn/scenes/games_scenes.dart';
import 'package:chessever2/screens/learn/stage/learn_stage.dart';
import 'package:chessever2/screens/library/widgets/library_context_menu.dart';
import 'package:chessever2/screens/standings/score_card_screen.dart';
import 'package:chessever2/screens/stories/story_pages.dart';
import 'package:chessever2/screens/standings/widget/scoreboard_card_widget.dart';
import 'package:chessever2/screens/tour_detail/player_tour/player_tour_screen.dart';
import 'package:chessever2/widgets/event_card/event_card.dart';
import 'package:chessever2/utils/responsive_helper.dart';
import 'package:chessground/chessground.dart';
import 'package:dartchess/dartchess.dart' show Chess, Piece, Setup, Square;
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../support/feed_shell_harness.dart' show loadFeedFonts;
import '../../support/learn_stage_harness.dart';

/// Fonts the app has on a phone (the system face stands in as Inter) and
/// the board's pieces and textures, decoded for real once so every frame of
/// a snapshot has them.
Future<void> _loadAppFonts() async {
  await loadFeedFonts();
  for (final family in ['Roboto', 'FlutterTest']) {
    final platform = FontLoader(family);
    for (final weight in ['Regular', 'Medium', 'Bold']) {
      platform.addFont(
        Future.value(
          ByteData.sublistView(
            File('assets/fonts/Inter-$weight.otf').readAsBytesSync(),
          ),
        ),
      );
    }
    await platform.load();
  }
}

Future<void> _prepareSnapshot(
  WidgetTester tester,
  String id,
  LearnLiveScene scene,
) async {
  tester.view.physicalSize = const Size(393, 852);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  await tester.runAsync(
    () => ChessgroundImages.instance.loadAll(
      const BoardSettingsNew().pieceAssets,
      devicePixelRatio: 2,
    ),
  );
  for (final t in [0.05, 0.3, scene.stillAt]) {
    LearnClock.debugPhase = t;
    await tester.pumpWidget(
      learnStageHost(id, scene, width: 393, overrides: _appOverrides),
    );
    await tester.pump(const Duration(milliseconds: 100));
    await tester.runAsync(() async {
      for (final element in find.byType(Image).evaluate()) {
        try {
          await precacheImage((element.widget as Image).image, element);
        } catch (_) {}
      }
      await Future<void>.delayed(const Duration(milliseconds: 100));
    });
  }
  LearnClock.debugPhase = null;
}

/// Pumps [id]'s stage held at [t], on a 393-wide phone.
Future<void> _pumpAt(
  WidgetTester tester,
  String id,
  LearnLiveScene scene,
  double t,
) async {
  tester.view.physicalSize = const Size(393, 852);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  addTearDown(() => LearnClock.debugPhase = null);
  LearnClock.debugPhase = t;
  await tester.pumpWidget(learnStageHost(id, scene, overrides: _appOverrides));
  await tester.pump(const Duration(milliseconds: 100));
  await tester.pump(const Duration(milliseconds: 100));
}

/// The app's own local settings, which the stage lets the real widgets
/// read from the app: here, the defaults.
final _appOverrides = [
  engineSettingsProviderNew.overrideWith(_EngineDefaults.new),
  boardSettingsProviderNew.overrideWith(_BoardDefaults.new),
];

class _EngineDefaults extends EngineSettingsNotifierNew {
  @override
  Future<EngineSettings> build() => SynchronousFuture(const EngineSettings());
}

class _BoardDefaults extends BoardSettingsNotifierNew {
  @override
  Future<BoardSettingsNew> build() =>
      SynchronousFuture(const BoardSettingsNew());
}

/// Whether [finder] has a widget painted at least partly inside the stage
/// and not under an invisible ancestor.
bool _onScreen(Finder finder) => finder.evaluate().any((e) {
  final box = e.renderObject;
  if (box is! RenderBox || !box.attached || !box.hasSize) return false;
  final stage =
      find.byType(LearnStage).evaluate().first.renderObject! as RenderBox;
  final window = stage.localToGlobal(Offset.zero) & stage.size;
  final corners = [
    box.localToGlobal(Offset.zero),
    box.localToGlobal(box.size.bottomRight(Offset.zero)),
  ];
  final rect = Rect.fromPoints(corners[0], corners[1]);
  if (!rect.overlaps(window.deflate(1))) return false;
  var hidden = false;
  e.visitAncestorElements((a) {
    final w = a.widget;
    if (w is Visibility && !w.visible) hidden = true;
    if (w is Opacity && w.opacity == 0) hidden = true;
    return !hidden;
  });
  return !hidden;
});

void main() {
  setUpAll(() async {
    TestWidgetsFlutterBinding.ensureInitialized();
    // The app has measured the screen before Learn asks a scene its height.
    ResponsiveHelper.initFromSize(const Size(393, 852));
    // Text measured as the app measures it (the system face stands in as
    // Inter), so an overflow check means what it says: the test font's
    // square glyphs are far wider than any real face.
    await _loadAppFonts();
  });

  for (final id in learnGamesScenes.keys) {
    testWidgets('$id runs its loop at every size', (tester) async {
      await expectLearnSceneRuns(
        tester,
        id,
        learnGamesScenes[id]!(),
        overrides: _appOverrides,
      );
    });
  }

  testWidgets('games-hold-card: the hold opens the card\'s real menu', (
    tester,
  ) async {
    final scene = learnGamesScenes['games-hold-card']!();
    await _pumpAt(tester, 'games-hold-card', scene, 0.05);
    expect(find.byType(EventCard), findsNWidgets(3));
    expect(find.byType(FocusMenuPanel), findsNothing);
    await _pumpAt(tester, 'games-hold-card', scene, 0.62);
    expect(find.byType(FocusMenuPanel), findsOneWidget);
    for (final label in [
      'Open event',
      'Turn on No Spoilers',
      'Share',
      'Copy PGN',
      'Add to My Space',
    ]) {
      expect(_onScreen(find.text(label)), isTrue, reason: label);
    }
    await _pumpAt(tester, 'games-hold-card', scene, 0.95);
    expect(find.byType(FocusMenuPanel), findsNothing);
  });

  testWidgets('games-standings: the tap opens the winner\'s scorecard', (
    tester,
  ) async {
    final scene = learnGamesScenes['games-standings']!();
    await _pumpAt(tester, 'games-standings', scene, 0.05);
    expect(find.byType(StandingsPlayerRow), findsAtLeastNWidgets(4));
    expect(find.byType(ScoreboardCardWidget), findsNothing);
    await _pumpAt(tester, 'games-standings', scene, 0.56);
    expect(find.byType(ScorecardPlayerHeader), findsOneWidget);
    expect(find.byType(ScoreboardCardWidget), findsNWidgets(4));
    expect(_onScreen(find.text('Chigorin, Mikhail').last), isTrue);
    expect(find.text('2608'), findsWidgets);
    await _pumpAt(tester, 'games-standings', scene, 0.95);
    expect(find.byType(ScoreboardCardWidget), findsNothing);
  });

  testWidgets('games-feed: the swipe brings the next game, replaying', (
    tester,
  ) async {
    final scene = learnGamesScenes['games-feed']!();
    final immortal = feedWatchItem(
      learnClassicGames()[1],
      learnClassicPgns[1],
    )!;
    final opera = feedWatchItem(learnClassicGames()[0], learnClassicPgns[0])!;
    // The post in view: the page the Feed's pages stand at.
    String inView() {
      final at = tester.widget<LearnPages>(find.byType(LearnPages)).offset;
      return at.value.round() == 0 ? 'immortal' : 'opera';
    }

    String fenOf(int page) => tester
        .widgetList<FeedLiveBoard>(find.byType(FeedLiveBoard))
        .elementAt(page)
        .controller
        .fen;

    await _pumpAt(tester, 'games-feed', scene, 0.05);
    expect(inView(), 'immortal');
    // 17.Nd5, the Immortal replaying.
    expect(fenOf(0), immortal.plies[33].fen);
    await _pumpAt(tester, 'games-feed', scene, 0.6);
    expect(inView(), 'opera');
    // 4.dxe5: the Opera Game, replaying from move 4.
    expect(fenOf(1), opera.plies[7].fen);
    expect(
      find.textContaining('Paul Morphy', findRichText: true),
      findsWidgets,
    );
    await _pumpAt(tester, 'games-feed', scene, 0.97);
    expect(inView(), 'immortal');
  });

  testWidgets('games-stories: the swipe opens the game at the story move', (
    tester,
  ) async {
    final scene = learnGamesScenes['games-stories']!();
    await _pumpAt(tester, 'games-stories', scene, 0.05);
    expect(find.byType(StoryCollectionPage), findsOneWidget);
    expect(find.text('Queen sacrifice'), findsOneWidget);
    expect(find.byType(NotationMainlinePanel), findsNothing);
    await _pumpAt(tester, 'games-stories', scene, 0.64);
    expect(find.byType(BoardGameTitleChip), findsOneWidget);
    // The board stands at 16.Qb8+, the story's move, current in the list.
    // The board page's board, over the story face's own.
    final board = tester
        .widgetList<StaticChessboard>(find.byType(StaticChessboard))
        .last;
    final operaAfterQb8 = Chess.fromSetup(
      Setup.parseFen(board.fen),
    ).board.pieceAt(Square.fromName('b8'));
    expect(operaAfterQb8, Piece.whiteQueen);
    final current = tester
        .widgetList<NotationMoveChip>(find.byType(NotationMoveChip))
        .where((chip) => chip.isCurrent);
    expect(current, hasLength(1));
    await _pumpAt(tester, 'games-stories', scene, 0.97);
    expect(find.byType(NotationMainlinePanel), findsNothing);
  });

  testWidgets('games-board-explorer: the moves played change the table', (
    tester,
  ) async {
    final scene = learnGamesScenes['games-board-explorer']!();
    List<String> rows() => [
      for (final row in tester.widgetList<ExplorerMoveRow>(
        find.byType(ExplorerMoveRow),
      ))
        row.aggregate.uci,
    ];
    await _pumpAt(tester, 'games-board-explorer', scene, 0.05);
    expect(rows(), ['e2e4']);
    await _pumpAt(tester, 'games-board-explorer', scene, 0.35);
    expect(rows(), ['e7e5']);
    await _pumpAt(tester, 'games-board-explorer', scene, 0.64);
    expect(rows(), ['g1f3', 'f2f4']);
    expect(find.byType(ExplorerMovesSummaryRow), findsOneWidget);
    // Held back to the start for the loop's next turn.
    await _pumpAt(tester, 'games-board-explorer', scene, 0.95);
    expect(rows(), ['e2e4']);
  });

  testWidgets('snapshot', (tester) async {
    final only = Platform.environment['LEARN_SNAPSHOT_ONLY'];
    for (final id in learnGamesScenes.keys) {
      if (only != null && only != id) continue;
      await _prepareSnapshot(tester, id, learnGamesScenes[id]!());
      await writeLearnSnapshot(
        tester,
        id,
        learnGamesScenes[id]!(),
        overrides: _appOverrides,
      );
    }
  }, skip: Platform.environment['LEARN_SNAPSHOT'] == null);
}
