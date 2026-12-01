import 'package:chessever2/screens/learn/stage/learn_stage.dart';
import 'package:flutter/widgets.dart';

/// Where one stage's real widgets are, for the hand to aim at. The keys are
/// made by the stage's own State, so two stages showing one scene (a list
/// cover and its lesson) never share one.
class GamesTargets {
  /// Fills the scene's canvas: tells which stage the keys belong to.
  final GlobalKey root = GlobalKey(debugLabel: 'learn games root');
  final Map<String, GlobalKey> _keys = {};

  /// The key named [id], made on first use.
  GlobalKey operator [](String id) =>
      _keys.putIfAbsent(id, () => GlobalKey(debugLabel: 'learn games $id'));
}

/// The targets of every stage showing one scene.
class GamesTargetSets {
  final List<GamesTargets> _sets = [];

  /// The targets laid out on [find]'s own canvas, or null before layout.
  GamesTargets? of(LearnFinder find) {
    final canvas = find.canvas;
    if (canvas.isEmpty) return null;
    for (final targets in _sets) {
      final rect = find.rect(targets.root);
      if (rect == null) continue;
      if (rect.topLeft.distance < 0.5 &&
          (rect.bottomRight - Offset(canvas.width, canvas.height)).distance <
              0.5) {
        return targets;
      }
    }
    return null;
  }

  /// [key]'s box on [find]'s canvas, or null.
  Rect? rect(LearnFinder find, String key) {
    final targets = of(find);
    return targets == null ? null : find.rect(targets[key]);
  }
}

/// Registers its own [GamesTargets] with [sets] while mounted, filling the
/// canvas with [GamesTargets.root], and hands them to [builder].
class GamesTargetsHost extends StatefulWidget {
  const GamesTargetsHost({
    super.key,
    required this.sets,
    required this.builder,
  });

  final GamesTargetSets sets;
  final Widget Function(BuildContext context, GamesTargets targets) builder;

  @override
  State<GamesTargetsHost> createState() => _GamesTargetsHostState();
}

class _GamesTargetsHostState extends State<GamesTargetsHost> {
  final GamesTargets _targets = GamesTargets();

  @override
  void initState() {
    super.initState();
    widget.sets._sets.add(_targets);
  }

  @override
  void dispose() {
    widget.sets._sets.remove(_targets);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => SizedBox.expand(
    key: _targets.root,
    child: widget.builder(context, _targets),
  );
}
