import 'package:chessever2/screens/chessboard/view_model/chess_board_state_new.dart';
import 'package:chessever2/theme/app_colors.dart';
import 'package:chessever2/theme/app_theme.dart';
import 'package:chessever2/utils/app_typography.dart';
import 'package:chessever2/utils/figurine_notation.dart';
import 'package:chessever2/utils/responsive_helper.dart';
import 'package:chessground/chessground.dart';
import 'package:flutter/material.dart';

/// One piece of a formatted engine line: a move number ("12.", "12...")
/// with no [moveIndex], or a move with its index in the line.
class EnginePvToken {
  const EnginePvToken({required this.text, this.moveIndex});

  final String text;
  final int? moveIndex;

  bool get isMove => moveIndex != null;
}

/// Splits a formatted engine line (formatEnginePvNotation's output) into
/// move numbers and indexed moves.
List<EnginePvToken> enginePvTokens(List<String> formattedMoves) {
  final tokens = <EnginePvToken>[];
  var moveCursor = -1;
  for (final entry in formattedMoves) {
    if (entry.trim().isEmpty) continue;
    final trimmed = entry.trim();
    // White: "1.", Black: "1..." (a number followed by one or three periods).
    final isNumber = RegExp(r'^\d+\.\.?\.?$').hasMatch(trimmed);
    if (isNumber) {
      tokens.add(EnginePvToken(text: entry));
    } else {
      moveCursor++;
      tokens.add(EnginePvToken(text: entry, moveIndex: moveCursor));
    }
  }
  return tokens;
}

/// The text style every token of an engine line is set in.
TextStyle enginePvBaseStyle(BuildContext context) =>
    AppTypography.textXsMedium.copyWith(
      color: context.colors.textPrimary.withValues(alpha: 0.95),
      fontWeight: FontWeight.w600,
    );

/// The spans of one engine line as the board's engine lines draw them: move
/// numbers as text, each move a tappable plate, the move at
/// [previewMoveIndex] highlighted whole (piece and square).
///
/// The board passes [onTapMove] and [onLongPressMove] with its haptics and
/// actions; a demo passes none. [selectedMoveKey] tags the highlighted move
/// so a list can scroll to it (or a demo can find it).
List<InlineSpan> buildEnginePvMoveSpans(
  BuildContext context, {
  required List<EnginePvToken> tokens,
  int? previewMoveIndex,
  bool useFigurine = true,
  PieceAssets? pieceAssets,
  GlobalKey? selectedMoveKey,
  void Function(EnginePvToken token)? onTapMove,
  void Function(EnginePvToken token)? onLongPressMove,
}) {
  final spans = <InlineSpan>[];
  final baseStyle = enginePvBaseStyle(context);

  for (final token in tokens) {
    final isMove = token.moveIndex != null;
    final isSelectedMove = isMove && token.moveIndex == previewMoveIndex;

    if (!isMove) {
      spans.add(TextSpan(text: '${token.text} ', style: baseStyle));
      continue;
    }

    // Highlight the WHOLE move token (piece figurine + square, e.g. "Rh7")
    // when selected, not just the destination square.
    final moveStyle = isSelectedMove
        ? baseStyle.copyWith(color: context.colors.textPrimary)
        : baseStyle;

    Widget inner;
    if (useFigurine && pieceAssets != null) {
      final figurineSpans = buildFigurineSpans(
        text: token.text,
        pieceAssets: pieceAssets,
        style: moveStyle,
        pieceSize: 12.sp,
      );
      inner = Text.rich(TextSpan(children: figurineSpans));
    } else {
      inner = Text(token.text, style: moveStyle);
    }

    final Widget moveContent = isSelectedMove
        ? Container(
            padding: EdgeInsets.symmetric(horizontal: 3.sp, vertical: 1.sp),
            decoration: BoxDecoration(
              color: kPrimaryColor.withValues(alpha: 0.4),
              borderRadius: BorderRadius.circular(3.sp),
            ),
            child: inner,
          )
        : inner;

    // A trailing gap separates moves without becoming part of the highlight.
    final Widget spanChild = Padding(
      padding: EdgeInsets.only(right: 4.sp),
      child: GestureDetector(
        onTap: onTapMove == null ? null : () => onTapMove(token),
        onLongPress: onLongPressMove == null
            ? null
            : () => onLongPressMove(token),
        child: Material(color: Colors.transparent, child: moveContent),
      ),
    );

    spans.add(
      WidgetSpan(
        alignment: PlaceholderAlignment.middle,
        child: (isSelectedMove && selectedMoveKey != null)
            ? KeyedSubtree(key: selectedMoveKey, child: spanChild)
            : spanChild,
      ),
    );
  }
  return spans;
}

/// The eval label of an engine line: the line's own label, else "#+3" /
/// "#-2" for a mate, else "+0.4" / "-1.2", or "--" with no evaluation.
String enginePvEvalLabel(AnalysisLine line) {
  final label = line.evalLabel;
  if (label != null) return label;
  if (line.isMate) {
    final mate = line.mate ?? 0;
    final absMate = mate.abs();
    final prefix = mate >= 0 ? '#+' : '#-';
    return '$prefix$absMate';
  }

  final eval = line.evaluation;
  if (eval == null) {
    return '--';
  }

  final formatted = eval.abs().toStringAsFixed(1);
  return eval >= 0 ? '+$formatted' : '-$formatted';
}
