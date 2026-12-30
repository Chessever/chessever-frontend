import 'dart:async';
import 'dart:math' as math;

import 'package:chessever2/repository/lichess/cloud_eval/cloud_eval.dart';
import 'package:chessever2/screens/chessboard/widgets/evaluation_bar_widget.dart';
import 'package:chessever2/screens/chessboard/widgets/player_first_row_detail_widget.dart'
    show PlayerView;
import 'package:chessever2/screens/onboarding/widgets/picture_board.dart';
import 'package:chessever2/screens/onboarding/widgets/scene_step.dart';
import 'package:chessever2/theme/app_colors.dart';
import 'package:chessever2/theme/app_theme.dart';
import 'package:chessever2/widgets/federation_flag.dart';
import 'package:chessever2/widgets/paywall/premium_showcase.dart';
import 'package:dartchess/dartchess.dart';
import 'package:flutter/material.dart';

typedef _Player = ({String federation, String name, int rating});

/// A position, the move that led to it, the clocks and the evaluation, as
/// Lichess's broadcast records them.
typedef _Moment = ({
  String fen,
  String move,
  String white,
  String black,
  int cp,
});

/// Game 12 of the 2026 World Championship, from Black's 29th move to the one
/// that won it.
const _Player _white = (federation: 'IND', name: 'Gukesh D', rating: 2710);
const _Player _black = (federation: 'UZB', name: 'Sindarov, J.', rating: 2782);
const List<_Moment> _moments = [
  (
    fen: '1k2r3/1pp1rp2/p1bpq1p1/7p/2PB1bPP/1PPB1P2/P1K2Q2/6RR w - - 5 30',
    move: 'g8e8',
    white: '16:59',
    black: '46:59',
    cp: -204,
  ),
  (
    fen: '1k2r3/1pp1rp2/p1bpq1p1/7P/2PB1b1P/1PPB1P2/P1K2Q2/6RR b - - 0 30',
    move: 'g4h5',
    white: '14:19',
    black: '46:59',
    cp: -188,
  ),
  (
    fen: '1k2r3/1pp1rp2/p1bpq3/7p/2PB1b1P/1PPB1P2/P1K2Q2/6RR w - - 0 31',
    move: 'g6h5',
    white: '14:19',
    black: '46:41',
    cp: -184,
  ),
  (
    fen: '1k2r3/1pp1rpR1/p1bpq3/7p/2PB1b1P/1PPB1P2/P1K2Q2/7R b - - 1 31',
    move: 'g1g7',
    white: '13:45',
    black: '46:41',
    cp: -388,
  ),
  (
    fen: '1k2r3/1ppbrpR1/p2pq3/7p/2PB1b1P/1PPB1P2/P1K2Q2/7R w - - 2 32',
    move: 'c6d7',
    white: '13:45',
    black: '36:52',
    cp: -337,
  ),
  (
    fen: '1k2r3/1ppbrpR1/p2pq3/7p/2PB1b1P/1PPB1P2/P1K3Q1/7R b - - 3 32',
    move: 'f2g2',
    white: '07:55',
    black: '36:52',
    cp: -775,
  ),
  (
    fen: '1k2r3/1p1brpR1/p2pq3/2p4p/2PB1b1P/1PPB1P2/P1K3Q1/7R w - - 0 33',
    move: 'c7c5',
    white: '07:55',
    black: '36:08',
    cp: -746,
  ),
  (
    fen: '1k2r3/1p1brpR1/p2pq3/2p4p/2P2b1P/1PPB1P2/P1K2BQ1/7R b - - 1 33',
    move: 'd4f2',
    white: '07:45',
    black: '36:08',
    cp: -902,
  ),
  (
    fen: '1k2r3/1p1brpR1/p2p4/2p4p/2P2b1P/1PPB1P2/P1K1qBQ1/7R w - - 2 34',
    move: 'e6e2',
    white: '07:45',
    black: '31:24',
    cp: -887,
  ),
];

/// The height of a player's row.
const _row = 32.0;

/// Welcome's picture: a game as the phone shows it, with its own board, score
/// bar and clocks. It plays its last moves once and rests on the final
/// position; that one is there from the start when the reader wants less
/// motion.
class WelcomeGame extends StatefulWidget {
  const WelcomeGame({
    super.key,
    required this.room,
    this.margin = 0,
    this.fillsNarrowRoom = false,
  });

  final Size room;

  /// See [SceneGame.margin].
  final double margin;

  /// See [SceneGame.fillsNarrowRoom].
  final bool fillsNarrowRoom;

  @override
  State<WelcomeGame> createState() => _WelcomeGameState();
}

class _WelcomeGameState extends State<WelcomeGame> {
  static const _pace = Duration(milliseconds: 1400);

  int _at = 0;
  Timer? _timer;

  /// Another page or sheet is over this one (the tracking question, on a fresh
  /// iPhone): the game waits rather than play unseen.
  bool _covered = false;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _covered = ModalRoute.isCurrentOf(context) == false;
    if (MediaQuery.disableAnimationsOf(context)) {
      _timer?.cancel();
      _at = _moments.length - 1;
    } else {
      _timer ??= Timer.periodic(_pace, (timer) {
        if (_covered) return;
        setState(() => _at++);
        if (_at == _moments.length - 1) timer.cancel();
      });
    }
  }

  @override
  void dispose() {
    _timer?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final moment = _moments[_at];
    final whiteToMove = moment.fen.split(' ')[1] == 'w';
    return SceneGame(
      room: widget.room,
      margin: widget.margin,
      fillsNarrowRoom: widget.fillsNarrowRoom,
      fen: moment.fen,
      move: moment.move,
      cp: moment.cp,
      above: _PlayerRow(_black, moment.black, toMove: !whiteToMove),
      below: _PlayerRow(_white, moment.white, toMove: whiteToMove),
    );
  }
}

/// A position on the phone's own board, with its score bar and, where there is
/// room for them, the two players.
class SceneGame extends StatelessWidget {
  const SceneGame({
    super.key,
    required this.room,
    required this.fen,
    required this.move,
    required this.cp,
    this.margin = 0,
    this.fillsNarrowRoom = false,
    this.above,
    this.below,
  });

  static const _bar = 13.0;
  static const _sides = 12.0;

  final Size room;
  final String fen;
  final String move;
  final int cp;

  /// Kept free at both sides, for controls that stand beside the picture.
  final double margin;

  /// Onboarding's sizes: wider in a narrow room, and still there in a small
  /// one. The paywall and the Premium welcome keep the smaller board.
  final bool fillsNarrowRoom;
  final Widget? above;
  final Widget? below;

  @override
  Widget build(BuildContext context) {
    final widthShare =
        fillsNarrowRoom && room.width / math.max(1.0, room.height) < 1.35
        ? .82
        : .58;
    final widest = math.min(
      math.min(room.width * widthShare, 400.0),
      room.width - margin * 2 - _bar - _sides * 2,
    );
    // A small phone shows the board without its players, or the scene alone.
    var size = math.min(widest, room.height - _row * 2 - 18);
    final players =
        above != null && below != null && size >= (fillsNarrowRoom ? 165 : 190);
    if (!players) size = math.min(widest, room.height - _sides * 2 - 12);
    if (size < (fillsNarrowRoom ? 88 : 110)) return const SizedBox.shrink();
    return ExcludeSemantics(
      child: Center(
        child: MediaQuery.withNoTextScaling(
          child: SceneCard(
            padding: EdgeInsets.symmetric(
              horizontal: _sides,
              vertical: players ? 0 : _sides,
            ),
            child: SizedBox(
              width: size + _bar,
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  if (players) above!,
                  ClipRRect(
                    borderRadius: BorderRadius.circular(5),
                    child: Row(
                      children: [
                        // The scene is dark in both themes, and so is the bar.
                        Theme(
                          data: AppTheme.darkTheme,
                          child: EvaluationBarWidgetForGames(
                            width: _bar,
                            height: size,
                            fen: fen,
                            playerView: PlayerView.gridView,
                            recordedEval: CloudEval(
                              fen: fen,
                              knodes: 0,
                              depth: 0,
                              pvs: [Pv(moves: '', cp: cp)],
                            ),
                          ),
                        ),
                        PictureBoard(
                          size: size,
                          fen: fen,
                          move: NormalMove.fromUci(move),
                        ),
                      ],
                    ),
                  ),
                  if (players) below!,
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _PlayerRow extends StatelessWidget {
  const _PlayerRow(this.player, this.clock, {required this.toMove});

  final _Player player;
  final String clock;
  final bool toMove;

  @override
  Widget build(BuildContext context) {
    const colors = AppColors.dark;
    TextStyle ink(Color color, {FontWeight weight = FontWeight.w600}) =>
        PremiumInk.text(13.5, height: 1.2, weight: weight, color: color);
    return SizedBox(
      height: _row,
      child: Row(
        children: [
          FederationFlag(
            federation: player.federation,
            width: 19,
            height: 13,
            borderRadius: BorderRadius.circular(2),
          ),
          const SizedBox(width: 6),
          Expanded(
            child: Text.rich(
              TextSpan(
                children: [
                  TextSpan(text: 'GM ', style: ink(colors.titleAccent)),
                  TextSpan(text: player.name),
                  TextSpan(
                    text: ' ${player.rating}',
                    style: ink(
                      colors.textPrimaryMuted,
                      weight: FontWeight.w400,
                    ),
                  ),
                ],
              ),
              maxLines: 1,
              softWrap: false,
              overflow: TextOverflow.fade,
              style: ink(colors.textPrimary),
            ),
          ),
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 5, vertical: 2),
            decoration: BoxDecoration(
              color: toMove ? colors.accentText.withValues(alpha: .14) : null,
              borderRadius: BorderRadius.circular(4),
              border: Border.all(
                color: toMove
                    ? colors.accentText.withValues(alpha: .55)
                    : Colors.transparent,
                width: .8,
              ),
            ),
            child: Text(
              clock,
              style: ink(
                toMove ? colors.textPrimary : colors.textPrimaryMuted,
              ).copyWith(fontFeatures: const [FontFeature.tabularFigures()]),
            ),
          ),
        ],
      ),
    );
  }
}
