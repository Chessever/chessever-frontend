import 'package:chessever2/theme/app_colors.dart';
import 'package:flutter/material.dart';

/// Reads a knockout match score the way the pairing does: whoever is ahead
/// carries the brand ink, whoever trails carries the danger ink, and a level
/// match stays neutral so a tie never looks like a result.
///
/// Both tokens are the historic cyan / red in dark. In light they deepen for
/// paper (`accentText` 6.78:1, `danger` 5.17:1 on the card surface), where
/// raw brand cyan only reaches 2.29:1.
///
/// The match header's main score, its daily set scores and its time-control
/// segment scores all read through this one rule.
Color matchScoreColor(
  BuildContext context,
  double score,
  double opponentScore,
) {
  if (score == opponentScore) return context.colors.textPrimary;

  return score > opponentScore
      ? context.colors.accentText
      : context.colors.danger;
}
