import 'package:chessever2/screens/learn/scenes/board_controls/engine_lines_scene.dart';
import 'package:chessever2/screens/learn/scenes/board_controls/hold_arrows_scene.dart';
import 'package:chessever2/screens/learn/scenes/board_controls/hold_engine_scene.dart';
import 'package:chessever2/screens/learn/scenes/board_controls/hold_move_scene.dart';
import 'package:chessever2/screens/learn/stage/learn_stage.dart';

/// Live demos for this group's lessons, by lesson id.
final Map<String, LearnLiveScene Function()> learnBoardControlsScenes = {
  'board-hold-arrows': LearnHoldArrowsScene.new,
  'board-hold-engine': LearnHoldEngineScene.new,
  'board-hold-move': LearnHoldMoveScene.new,
  'board-engine-lines': LearnEngineLinesScene.new,
};
