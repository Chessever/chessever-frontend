import 'package:chessever2/screens/learn/scenes/games/board_explorer_scene.dart';
import 'package:chessever2/screens/learn/scenes/games/feed_scene.dart';
import 'package:chessever2/screens/learn/scenes/games/hold_card_scene.dart';
import 'package:chessever2/screens/learn/scenes/games/standings_scene.dart';
import 'package:chessever2/screens/learn/scenes/games/stories_scene.dart';
import 'package:chessever2/screens/learn/stage/learn_stage.dart';

/// Live demos for this group's lessons, by lesson id.
final Map<String, LearnLiveScene Function()> learnGamesScenes = {
  'games-hold-card': LearnHoldCardScene.new,
  'games-standings': LearnStandingsScene.new,
  'games-feed': LearnFeedScene.new,
  'games-stories': LearnStoriesScene.new,
  'games-board-explorer': LearnBoardExplorerGamesScene.new,
};
