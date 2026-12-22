// Data types only: nothing here computes a move's impact.

import 'package:chessever2/theme/app_colors.dart';
import 'package:flutter/material.dart';

/// Enum representing different types of impactful chess moves with their visual properties
/// This is kept active for receiving move impact data from Supabase edge function
enum MoveImpactType {
  // Interesting move (!?) - Missed opportunity for a much better move
  interesting(
    symbol: '?!',
    color: Color(0xFF1565C0), // Blue
    description: 'Inaccuracy - Draw-range mistake',
  ),

  // Mistake (?) - Suboptimal move with major disadvantage
  inaccuracy(
    symbol: '?',
    color: Color(0xFFFFC107), // Yellow
    description: 'Mistake - Course-changing misplay',
  ),

  // Blunder (??) - Very bad move causing significant disadvantage
  blunder(
    symbol: '??',
    color: Color(0xFFE53935), // Red
    description: 'Blunder - Very bad move causing significant disadvantage',
  ),

  // Normal move - No special annotation
  normal(
    symbol: '',
    color: Color(0xFFFAFAFA),
    description: 'Normal move',
  );

  final String symbol;
  final Color color;
  final String description;

  const MoveImpactType({
    required this.symbol,
    required this.color,
    required this.description,
  });
}

/// Data class containing move impact analysis results
/// This is kept active for receiving move impact data from Supabase edge function
class MoveImpactAnalysis {
  final MoveImpactType impact;
  final double evalChange;
  final double? bestMoveEval;
  final double? actualMoveEval;
  final String? bestMoveSan;
  final String actualMoveSan;
  final int moveIndex;

  const MoveImpactAnalysis({
    required this.impact,
    required this.evalChange,
    this.bestMoveEval,
    this.actualMoveEval,
    this.bestMoveSan,
    required this.actualMoveSan,
    required this.moveIndex,
  });
}
