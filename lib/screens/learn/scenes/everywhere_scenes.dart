import 'package:chessever2/screens/learn/scenes/everywhere/retap_scene.dart';
import 'package:chessever2/screens/learn/scenes/everywhere/screenshot_scene.dart';
import 'package:chessever2/screens/learn/scenes/everywhere/start_screen_scene.dart';
import 'package:chessever2/screens/learn/stage/learn_stage.dart';

/// Live demos for this group's lessons, by lesson id.
final Map<String, LearnLiveScene Function()> learnEverywhereScenes = {
  'everywhere-retap': LearnRetapScene.new,
  'everywhere-start-screen': LearnStartScreenScene.new,
  'everywhere-screenshot': LearnScreenshotScene.new,
};
