import 'dart:async';
import 'dart:math' as math;

import 'package:chessever2/screens/head_to_head/head_to_head_screen.dart';
import 'package:chessever2/screens/library/widgets/library_context_menu.dart';
import 'package:chessever2/screens/tour_detail/bracket/models/knockout_bracket.dart';
import 'package:chessever2/screens/tour_detail/games_tour/models/games_tour_model.dart';
import 'package:chessever2/theme/app_colors.dart';
import 'package:chessever2/utils/app_typography.dart';
import 'package:flutter/material.dart';

/// A knockout match as the head to head page opens it: the game to open on
/// and what the bracket knows of the match. Null without a game.
(GamesTourModel, KnockoutMatchFacts)? headToHeadOfMatch(
  KnockoutMatch match, {
  String stage = '',
}) {
  GamesTourModel? game;
  // The last one that can be read, looked for from the end.
  for (final row in match.games.reversed) {
    try {
      game = GamesTourModel.fromGameIndex(row);
      break;
    } catch (_) {
      // A game without its two players yet.
    }
  }
  if (game == null || !canOpenHeadToHead(game)) return null;
  String keyOf(BracketParticipant participant) {
    final id = participant.fideId;
    return id != null && id > 0 ? '$id' : participant.name.trim().toLowerCase();
  }

  final winner = match.winner;
  return (
    game,
    KnockoutMatchFacts(
      gameIds: match.sourceGameIds.toSet(),
      tourIds: match.sourceTourIds,
      leftKey: keyOf(match.participant1),
      stage: stage,
      winnerKey: winner == null ? null : keyOf(winner),
    ),
  );
}

/// "Head to head" in a game's long-press menu. Without two players of one
/// event there is nothing to show, so no row.
List<LibraryMenuAction> headToHeadMenuActions(
  BuildContext context,
  GamesTourModel game, {
  PlayerCard? me,
}) => [
  if (canOpenHeadToHead(game))
    LibraryMenuAction(
      icon: Icons.people_alt_outlined,
      label: 'Head to head',
      onSelected: () {
        if (context.mounted) {
          unawaited(HeadToHeadScreen.open(context, game, me: me));
        }
      },
    ),
];

/// A section heading with "Head to head" at its end.
class HeadToHeadHeading extends StatelessWidget {
  const HeadToHeadHeading({
    super.key,
    required this.heading,
    required this.onOpen,
    this.above = 0,
    this.below = 0,
  });

  final Widget heading;

  /// Null leaves the heading as it was.
  final VoidCallback? onOpen;

  /// The space around the heading. The link's touch room is taken from it,
  /// so what stands below stays where it was.
  final double above;
  final double below;

  static const _touch = 10.0;

  @override
  Widget build(BuildContext context) {
    final open = onOpen;
    if (open == null) {
      return Padding(
        padding: EdgeInsets.only(top: above, bottom: below),
        child: heading,
      );
    }
    return Padding(
      padding: EdgeInsets.only(
        top: math.max(0, above - _touch),
        bottom: math.max(0, below - _touch),
      ),
      child: Row(
        children: [
          Expanded(child: heading),
          Semantics(
            button: true,
            child: InkWell(
              borderRadius: BorderRadius.circular(8),
              onTap: open,
              child: Padding(
                padding: const EdgeInsets.symmetric(
                  horizontal: 8,
                  vertical: _touch,
                ),
                child: Text(
                  'Head to head',
                  style: AppTypography.textSmMedium.copyWith(
                    color: context.colors.accentText,
                  ),
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}
