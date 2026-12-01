import 'dart:math' as math;

import 'package:chessever2/screens/learn/learn_models.dart';
import 'package:chessever2/screens/learn/scenes/learn_scenes.dart';
import 'package:chessever2/screens/learn/stage/learn_stage.dart';
import 'package:flutter/material.dart';

/// A lesson's demo wherever it shows: the live stage of the app's real
/// widgets, with the pen hand performing the gesture on them.
///
/// With a [heroScope] the demo flies between the Learn list and the lesson,
/// as a News cover flies into its article. Both ends read the same shared
/// clock, so the flight only changes the box, never the frame.
class LearnDemo extends StatelessWidget {
  const LearnDemo({
    super.key,
    required this.lesson,
    this.heroScope,
    this.aspectRatio,
    this.maxHeight = double.infinity,
    this.radius = 4,
  });

  final LearnLesson lesson;
  final Object? heroScope;

  /// The box's shape. Null takes the scene's own, so the whole canvas
  /// shows, up to [maxHeight].
  final double? aspectRatio;
  final double maxHeight;
  final double radius;

  @override
  Widget build(BuildContext context) {
    final scene = learnSceneFor(lesson.id);
    assert(scene != null, 'Lesson ${lesson.id} has no live demo.');
    if (scene == null) return const SizedBox.shrink();
    return LayoutBuilder(
      builder: (context, constraints) {
        final width = constraints.maxWidth;
        final cw = learnCanvasWidth(context);
        final ratio = aspectRatio ?? cw / scene.canvasHeight(cw);
        final height = math.min(width / ratio, maxHeight);
        final Widget demo = SizedBox(
          width: width,
          height: height,
          child: LearnStage(id: lesson.id, scene: scene, radius: radius),
        );
        final scope = heroScope;
        if (scope == null || MediaQuery.disableAnimationsOf(context)) {
          return demo;
        }
        return Hero(
          tag: (scope, lesson.id),
          transitionOnUserGestures: true,
          child: demo,
        );
      },
    );
  }
}
