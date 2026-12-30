import 'dart:math' as math;

import 'package:chessever2/screens/standings/performance/performance_look.dart';
import 'package:chessever2/screens/standings/performance/performance_path.dart';
import 'package:chessever2/screens/standings/performance/performance_story.dart';
import 'package:chessever2/screens/standings/performance/performance_tower_view.dart';
import 'package:chessever2/theme/app_colors.dart';
import 'package:chessever2/utils/app_typography.dart';
import 'package:chessever2/utils/text_scale.dart';
import 'package:flutter/material.dart';

/// The Stage tab of a knockout: every match with its games, and what comes
/// next.
class PerformanceStages extends StatelessWidget {
  const PerformanceStages({
    super.key,
    required this.story,
    required this.actions,
    required this.now,
  });

  final PerformanceStory story;
  final PerformanceActions actions;
  final DateTime now;

  @override
  Widget build(BuildContext context) => CappedTextScale(
    maxScale: 1.15,
    child: Center(
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: performanceColumn),
        child: LayoutBuilder(
          builder: (context, box) {
            final u = math.min(box.maxWidth / 393, 1.4);
            final colors = context.colors;
            final next = story.live ? story.nextStage : null;
            final start = story.event?.nextRoundStart?.toLocal();
            final score = AppTypography.textLgBold.copyWith(
              fontSize: 20 * u,
              letterSpacing: -.4,
              color: colors.textPrimary,
            );
            return Column(
              children: [
                Padding(
                  padding: EdgeInsets.symmetric(horizontal: 16 * u),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      for (final match in story.matches)
                        PerformancePanel(
                          u: u,
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.stretch,
                            children: [
                              PerformanceMatchTop(
                                match: match,
                                u: u,
                                end: performanceMatchResult(match),
                                endBold: match.won != null,
                                endColor: match.won == null
                                    ? colors.textSecondary
                                    : match.won!
                                    ? colors.success
                                    : colors.danger,
                              ),
                              PerformanceMatchOpponent(
                                match: match,
                                u: u,
                                actions: actions,
                                end: match.finished == 0
                                    ? null
                                    : Text.rich(
                                        TextSpan(
                                          text: performancePoints(match.mine),
                                          children: [
                                            TextSpan(
                                              text:
                                                  ' – ${performancePoints(match.theirs)}',
                                              style: TextStyle(
                                                color: colors.textSecondary,
                                              ),
                                            ),
                                          ],
                                        ),
                                        style: score,
                                      ),
                              ),
                              LayoutBuilder(
                                builder: (context, box) => Wrap(
                                  children: [
                                    for (final game in match.games)
                                      if (game.score != null || game.isPlaying)
                                        Semantics(
                                          button: true,
                                          label:
                                              '${game.title}, '
                                              '${switch (game.score) {
                                                1 => 'won',
                                                0 => 'lost',
                                                .5 => 'drawn',
                                                _ => 'being played',
                                              }}. Open it',
                                          excludeSemantics: true,
                                          child: GestureDetector(
                                            behavior: HitTestBehavior.opaque,
                                            onTap: () => actions.openGame(game),
                                            child: SizedBox(
                                              width: (box.maxWidth / 10)
                                                  .floorToDouble(),
                                              height: 37 * u,
                                              child: Center(
                                                child: PerformanceDisc(
                                                  game,
                                                  size: 28 * u,
                                                ),
                                              ),
                                            ),
                                          ),
                                        ),
                                  ],
                                ),
                              ),
                            ],
                          ),
                        ),
                      if (next != null)
                        Container(
                          margin: EdgeInsets.only(top: 12 * u),
                          padding: EdgeInsets.symmetric(
                            horizontal: 12 * u,
                            vertical: 16 * u,
                          ),
                          decoration: BoxDecoration(
                            borderRadius: BorderRadius.circular(14 * u),
                            border: Border.all(
                              color: colors.dividerStrong,
                              width: 1.5,
                            ),
                          ),
                          child: Row(
                            children: [
                              Expanded(
                                child: Text(
                                  next,
                                  style: AppTypography.textMdBold.copyWith(
                                    fontSize: 17 * u,
                                    color: colors.textPrimary,
                                  ),
                                ),
                              ),
                              Text(
                                start == null
                                    ? 'Next'
                                    : performanceWhen(context, start, now),
                                style: AppTypography.textSmMedium.copyWith(
                                  fontSize: 14 * u,
                                  color: colors.textSecondary,
                                ),
                              ),
                            ],
                          ),
                        ),
                    ],
                  ),
                ),
                PerformanceLinks(actions: actions),
              ],
            );
          },
        ),
      ),
    ),
  );
}
