import 'package:chessever2/screens/chessboard/widgets/notation_action_menu.dart';
import 'package:chessever2/screens/chessboard/widgets/smooth_sheet_config.dart';
import 'package:chessever2/utils/responsive_helper.dart';
import 'package:chessever2/widgets/popup_glass.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';

/// The board's move menu as it rests over the page: the real list page on
/// the board's sheet glass (28 at the corners, no lit lip), without its
/// route. The glass is the solid plate here: a stage never blurs live.
///
/// [rise] slides it up from under the canvas (0 away, 1 at rest);
/// [pressed] holds one row pressed.
class LearnBoardMoveMenu extends StatelessWidget {
  const LearnBoardMoveMenu({
    super.key,
    required this.rise,
    required this.title,
    required this.actions,
    required this.travel,
    this.subtitle,
    this.pressed,
    this.tileKeys,
  });

  final ValueListenable<double> rise;
  final String title;
  final String? subtitle;
  final List<NotationActionItem> actions;

  /// How far below its rest the menu waits: the canvas height.
  final double travel;
  final ValueListenable<int?>? pressed;
  final List<Key?>? tileKeys;

  @override
  Widget build(BuildContext context) {
    Widget page(int? pressedIndex) => NotationActionListPage(
      title: title,
      subtitle: subtitle,
      actions: actions,
      pressedIndex: pressedIndex,
      tileKeys: tileKeys,
    );
    final press = pressed;
    final sheet = PopupGlassNoFrost(
      child: ChessSheetGlass(
        radius: 28.sp,
        lip: false,
        child: press == null
            ? page(null)
            : ValueListenableBuilder<int?>(
                valueListenable: press,
                builder: (context, index, _) => page(index),
              ),
      ),
    );
    // The sheet is rastered once; sliding it only moves its layer.
    return ValueListenableBuilder<double>(
      valueListenable: rise,
      child: RepaintBoundary(child: sheet),
      builder: (context, value, child) => Transform.translate(
        offset: Offset(0, (1 - value) * travel),
        child: child,
      ),
    );
  }
}
