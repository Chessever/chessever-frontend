import 'package:chessever2/screens/learn/learn_gesture.dart';
import 'package:flutter/widgets.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';

/// Where in the app a lesson lives; Learn lists its lessons in this order.
enum LearnArea {
  board('On the board', 'More on the board'),
  games('Finding games', 'More ways to find games'),
  space('Your things', 'More for your things'),
  everywhere('Everywhere', 'More that works everywhere');

  const LearnArea(this.label, this.moreLabel);
  final String label;

  /// The heading over a lesson's neighbours in its area.
  final String moreLabel;
}

/// One line of a lesson: what to do, in bold, then what it does.
@immutable
class LearnStep {
  const LearnStep(this.lead, this.text);

  final String lead;
  final String text;
}

/// Takes the reader to the feature and shows it. It runs from the lesson's
/// context; it handles its own sign-in gates and failures.
typedef LearnShowMe =
    Future<void> Function(BuildContext context, WidgetRef ref);

/// A hidden feature, taught: its demo, its words and the way there.
@immutable
class LearnLesson {
  const LearnLesson({
    required this.id,
    required this.area,
    required this.gesture,
    required this.title,
    required this.summary,
    required this.scene,
    required this.where,
    required this.steps,
    required this.showMe,
  });

  /// Stable id: analytics and tests name a lesson by it.
  final String id;
  final LearnArea area;
  final LearnGesture gesture;

  /// The lesson's headline: the gesture and what it gets you.
  final String title;

  /// One line for the list.
  final String summary;
  final LearnScene scene;

  /// The way there, screen by screen ("Any game · the moves").
  final String where;
  final List<LearnStep> steps;
  final LearnShowMe showMe;
}
