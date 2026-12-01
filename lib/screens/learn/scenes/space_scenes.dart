import 'package:chessever2/screens/learn/scenes/space/likes_swipe_scene.dart';
import 'package:chessever2/screens/learn/scenes/space/prep_star_scene.dart';
import 'package:chessever2/screens/learn/scenes/space/space_edit_scene.dart';
import 'package:chessever2/screens/learn/stage/learn_stage.dart';

/// Live demos for this group's lessons, by lesson id.
final Map<String, LearnLiveScene Function()> learnSpaceScenes = {
  'space-edit': LearnSpaceEditScene.new,
  'space-swipe-cards': LearnLikesSwipeScene.new,
  'space-prep-star': LearnPrepStarScene.new,
};
