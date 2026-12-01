import 'package:chessever2/screens/learn/scenes/board_surface/board_explorer_scene.dart';
import 'package:chessever2/screens/learn/scenes/board_surface/board_like_scene.dart';
import 'package:chessever2/screens/learn/scenes/board_surface/board_pinch_scene.dart';
import 'package:chessever2/screens/learn/scenes/board_surface/board_swipe_games_scene.dart';
import 'package:chessever2/screens/learn/stage/learn_stage.dart';

/// Live demos for this group's lessons, by lesson id.
final Map<String, LearnLiveScene Function()> learnBoardSurfaceScenes = {
  'board-explorer': LearnBoardExplorerScene.new,
  'board-swipe-games': LearnBoardSwipeGamesScene.new,
  'board-like': LearnBoardLikeScene.new,
  'board-pinch': LearnBoardPinchScene.new,
};
