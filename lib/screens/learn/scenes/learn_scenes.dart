import 'package:chessever2/screens/learn/scenes/board_controls_scenes.dart';
import 'package:chessever2/screens/learn/scenes/board_surface_scenes.dart';
import 'package:chessever2/screens/learn/scenes/everywhere_scenes.dart';
import 'package:chessever2/screens/learn/scenes/games_scenes.dart';
import 'package:chessever2/screens/learn/scenes/news_scene.dart';
import 'package:chessever2/screens/learn/scenes/space_scenes.dart';
import 'package:chessever2/screens/learn/stage/learn_stage.dart';

final Map<String, LearnLiveScene> _scenes = {};

/// The live demo for the lesson [id]: the app's real widgets with the pen
/// hand on them. Made once per lesson and shared by every stage showing it.
LearnLiveScene? learnSceneFor(String id) {
  final cached = _scenes[id];
  if (cached != null) return cached;
  final make = {
    'games-news': LearnNewsScene.new,
    ...learnBoardSurfaceScenes,
    ...learnBoardControlsScenes,
    ...learnGamesScenes,
    ...learnSpaceScenes,
    ...learnEverywhereScenes,
  }[id];
  if (make == null) return null;
  return _scenes[id] = make();
}
