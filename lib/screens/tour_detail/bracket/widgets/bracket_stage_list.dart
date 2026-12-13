import 'package:chessever2/screens/tour_detail/bracket/models/knockout_bracket.dart';
import 'package:chessever2/screens/tour_detail/bracket/widgets/knockout_match_card.dart';
import 'package:chessever2/theme/app_colors.dart';
import 'package:flutter/widgets.dart';

/// The bracket tab when no single tree can be drawn with confidence: double
/// elimination (Upper/Lower Bracket, Grand Final Reset) or games no stage can
/// hold (knockout round-name contract §4.5). Each stage is a header over its
/// match cards, the live stage first, then newest first, as the Games tab
/// orders them. A card opens the same match sheet as the bracket.
class BracketStageListView extends StatelessWidget {
  const BracketStageListView({
    required this.bracket,
    required this.onMatchTap,
    this.bottomInset = 0,
    super.key,
  });

  final KnockoutBracket bracket;
  final ValueChanged<KnockoutMatch> onMatchTap;
  final double bottomInset;

  /// Stages in list order: live first, then latest stage first.
  @visibleForTesting
  static List<KnockoutStage> orderedStages(KnockoutBracket bracket) {
    final withMatches = [
      for (final stage in bracket.stages.reversed)
        if (stage.matches.isNotEmpty) stage,
    ];
    return [
      ...withMatches.where((stage) => stage.isLive),
      ...withMatches.where((stage) => !stage.isLive),
    ];
  }

  @override
  Widget build(BuildContext context) {
    final stages = orderedStages(bracket);
    return ColoredBox(
      color: context.colors.background,
      child: ListView.builder(
        key: const ValueKey('knockout-bracket-stage-list'),
        padding: EdgeInsets.fromLTRB(16, 16, 16, 24 + bottomInset),
        itemCount: stages.length,
        itemBuilder: (context, index) {
          final stage = stages[index];
          return Padding(
            padding: const EdgeInsets.only(bottom: 20),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                _StageListHeader(stage: stage),
                const SizedBox(height: 10),
                Wrap(
                  spacing: 12,
                  runSpacing: 12,
                  children: [
                    for (final match in stage.matches)
                      KnockoutMatchCard(
                        match: match,
                        isUpcoming: match.games.isEmpty,
                        onTap: () => onMatchTap(match),
                      ),
                  ],
                ),
              ],
            ),
          );
        },
      ),
    );
  }
}

class _StageListHeader extends StatelessWidget {
  const _StageListHeader({required this.stage});

  final KnockoutStage stage;

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final count = stage.matches.length;
    return Semantics(
      header: true,
      label: '${stage.label}, $count ${count == 1 ? 'match' : 'matches'}',
      excludeSemantics: true,
      child: Row(
        children: [
          Flexible(
            child: Text(
              stage.label,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                fontFamily: 'InterDisplay',
                color: colors.textPrimary,
                fontSize: 15,
                height: 1.1,
                fontWeight: FontWeight.w700,
              ),
            ),
          ),
          if (stage.isLive) ...[
            const SizedBox(width: 8),
            Text(
              'LIVE',
              style: TextStyle(
                fontFamily: 'InterDisplay',
                color: colors.accentText,
                fontSize: 9.5,
                height: 1,
                fontWeight: FontWeight.w700,
                letterSpacing: 0.35,
              ),
            ),
          ],
        ],
      ),
    );
  }
}
