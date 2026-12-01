import 'package:chessever2/providers/board_settings_provider_new.dart';
import 'package:chessever2/screens/chessboard/notation/notation_token_builder.dart';
import 'package:chessever2/screens/chessboard/notation/notation_tree.dart';
import 'package:chessever2/screens/chessboard/widgets/notation_action_menu.dart';
import 'package:chessever2/screens/chessboard/widgets/notation_move_chip.dart';
import 'package:chessever2/screens/learn/scenes/board_controls/board_controls_kit.dart';
import 'package:chessever2/screens/learn/scenes/board_controls/board_move_menu.dart';
import 'package:chessever2/screens/learn/stage/learn_stage.dart';
import 'package:chessever2/services/lichess_move_annotations_service.dart';
import 'package:chessever2/theme/app_colors.dart';
import 'package:chessever2/utils/responsive_helper.dart';
import 'package:flutter/material.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';

/// Hold a move: the foot of the real board on 13...Rxd7 and the board's
/// real notation panel under it, with the Opera Game. The finger holds 14.Rd1 and the board's real move
/// menu rises with the rows a main-line move of a game has: Comment,
/// Annotate, Delete.
class LearnHoldMoveScene extends LearnLiveScene {
  LearnHoldMoveScene();

  final LearnTargetSets _sets = LearnTargetSets();

  /// The move on the board (13...Rxd7) and the move held (14.Rd1), as
  /// notation pointer ids: the main-line index.
  static const String current = '25';
  static const String held = '26';

  /// The menu opens once the hold has lasted a long press.
  static const double opens = 0.30;

  static double rise(double t) =>
      learnSpan(t, opens, 0.44, curve: Curves.easeOutCubic) *
      (1 - learnSpan(t, 0.8, 0.92, curve: Curves.easeInCubic));

  /// The main line's notation tree, built once.
  static final NotationTree tree = NotationTreeBuilder.build(learnOperaGame);

  /// The main line as the notation draws it: move and ellipsis tokens.
  static final List<NotationDisplayToken> tokens = () {
    final all = buildNotationTokens(
      tree.mainline,
      depth: 0,
      startingPly: tree.startingPly,
      pointerMap: <String, NotationMoveNode>{},
      forcedOpenIds: const <String>{},
      variationComments: const <String, String>{},
      lichessAnnotations: const <int, LichessMoveAnnotation>{},
      collapsedVariationIds: const <String>{},
      expandedVariationIds: const <String>{},
    );
    return [
      for (final token in all)
        if (token.type == NotationTokenType.move ||
            token.type == NotationTokenType.ellipsis)
          token,
    ];
  }();

  /// The ply of the move on the board, as the chips' ink reads it.
  static final int currentPly = tokens
      .firstWhere((token) => token.pointerId == current)
      .node!
      .ply;

  /// The held move's text, as its chip and the menu's title read it.
  static final String heldText = tokens
      .firstWhere((token) => token.pointerId == held)
      .text;

  @override
  double canvasHeight(double width) => width * 1.16;

  /// A cover keeps the held move and the menu's title and first rows.
  @override
  Alignment get focus => const Alignment(0, 0.4);

  @override
  double get stillAt => 0.6;

  @override
  Widget build(BuildContext context, LearnSceneDriver driver) =>
      _HoldMove(driver: driver, sets: _sets);

  @override
  LearnHand hand(double t, LearnFinder find) {
    final targets = _sets.of(find);
    final chip = targets == null ? null : find.rect(targets['chip']);
    if (chip == null) return LearnHand.none;
    final touch = LearnHands.hold(
      t,
      chip.center,
      press: 0.1,
      answer: opens,
      leave: 0.42,
    );
    return LearnHand([?touch]);
  }
}

/// The rows the board's menu has for a main-line move of a game whose
/// position is not in My Space, in its order, labels, icons and colours.
List<NotationActionItem> learnMainlineMoveActions(BuildContext context) => [
  NotationActionItem(
    icon: Icons.add_comment_outlined,
    label: 'Comment',
    color: context.colors.textPrimary,
    triggersCommentEditor: true,
    onSelected: (_) {},
  ),
  NotationActionItem(
    icon: Icons.label_important_outline_rounded,
    label: 'Annotate (!? ± ∞ =)',
    color: context.isLightTheme
        ? context.colors.success
        : const Color(0xFF22AC38),
    onSelected: (_) {},
  ),
  NotationActionItem(
    icon: Icons.delete_outline,
    label: 'Delete',
    color: context.colors.danger,
    onSelected: (_) {},
  ),
];

class _HoldMove extends StatefulWidget {
  const _HoldMove({required this.driver, required this.sets});

  final LearnSceneDriver driver;
  final LearnTargetSets sets;

  @override
  State<_HoldMove> createState() => _HoldMoveState();
}

class _HoldMoveState extends State<_HoldMove> {
  final LearnTargets _targets = LearnTargets();
  late final LearnFollow _rise = LearnFollow(
    widget.driver.t,
    LearnHoldMoveScene.rise,
  );

  /// The board above the notation, on the move the notation marks.
  final ValueNotifier<LearnBoardFrame> _board = ValueNotifier(
    LearnBoardFrame.opera(26),
  );

  @override
  void dispose() {
    _rise.dispose();
    _board.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return LearnTargetsHost(
      sets: widget.sets,
      targets: _targets,
      child: Stack(
        children: [
          // The board page's column: the foot of the board, then the
          // notation panel under it, its recessed surface down to the foot
          // of the screen and the moves at its top.
          Positioned.fill(
            child: LayoutBuilder(
              builder: (context, constraints) {
                final size = learnBoardSize(constraints.maxWidth);
                return Column(
                  children: [
                    SizedBox(
                      // The board's lower ranks: the stage's top edge
                      // crops the board as the screen above would.
                      height: size * 0.42,
                      child: ClipRect(
                        child: OverflowBox(
                          alignment: Alignment.bottomCenter,
                          minHeight: size,
                          maxHeight: size,
                          child: Center(
                            child: RepaintBoundary(
                              child: LearnBoard(size: size, frame: _board),
                            ),
                          ),
                        ),
                      ),
                    ),
                    SizedBox(height: 8.h),
                    Expanded(
                      child: RepaintBoundary(
                        child: NotationPanelSurface(
                          // The panel scrolls in the app; here it rests at its top.
                          child: SingleChildScrollView(
                            physics: const NeverScrollableScrollPhysics(),
                            child: Consumer(
                              builder: (context, ref, _) {
                                final settings =
                                    ref
                                        .watch(boardSettingsProviderNew)
                                        .valueOrNull ??
                                    const BoardSettingsNew();
                                return NotationMovesBody(
                                  rows: [
                                    NotationMoveRun(
                                      children: [
                                        for (final token
                                            in LearnHoldMoveScene.tokens)
                                          NotationMoveChip(
                                            key:
                                                token.pointerId ==
                                                    LearnHoldMoveScene.held
                                                ? _targets['chip']
                                                : null,
                                            token: token,
                                            currentPly:
                                                LearnHoldMoveScene.currentPly,
                                            isCurrent:
                                                token.pointerId ==
                                                LearnHoldMoveScene.current,
                                            nags:
                                                token.node?.move.nags ??
                                                const <int>[],
                                            useFigurine: settings.useFigurine,
                                            pieceAssets: settings.pieceAssets,
                                          ),
                                      ],
                                    ),
                                  ],
                                );
                              },
                            ),
                          ),
                        ),
                      ),
                    ),
                  ],
                );
              },
            ),
          ),
          Positioned(
            left: 0,
            right: 0,
            bottom: 0,
            child: LearnBoardMoveMenu(
              rise: _rise,
              travel: widget.driver.canvas.height,
              title: LearnHoldMoveScene.heldText,
              actions: learnMainlineMoveActions(context),
            ),
          ),
        ],
      ),
    );
  }
}
