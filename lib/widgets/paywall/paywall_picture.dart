import 'dart:math' as math;

import 'package:chessever2/screens/onboarding/notification_permission_step.dart'
    show NotificationStepPlayer;
import 'package:chessever2/screens/onboarding/widgets/onboarding_lineup.dart';
import 'package:chessever2/screens/onboarding/widgets/picture_board.dart';
import 'package:chessever2/screens/onboarding/widgets/scene_step.dart';
import 'package:chessever2/screens/onboarding/widgets/welcome_game.dart';
import 'package:chessever2/widgets/flag_cloth.dart';
import 'package:dartchess/dartchess.dart' show NormalMove;
import 'package:flutter/material.dart';

/// What a paywall shows over its scene.
enum PaywallSubject {
  /// The scene, or the flag, alone.
  none,

  /// The reader's own favorites.
  lineup,

  /// A game that plays its last moves.
  replay,

  /// One position with its evaluation.
  board,

  /// Several games, kept together.
  stack,

  /// A pawn that has just become a queen.
  promotion,
}

typedef _Position = ({String fen, String move, int cp});

/// Real positions: Carlsen - Mamedyarov and Abdusattorov - Aronian, both from
/// round 7 of the 2026 Total Chess World Championship Tour pilot, and the end
/// of game 12 of the 2026 World Championship.
const _Position _first = (
  fen: '3r2k1/6bp/p3p1p1/5q2/3n1B2/Pr5P/1P2BPP1/1R1QR1K1 w - - 1 25',
  move: 'c5f5',
  cp: 144,
);
const _Position _second = (
  fen: 'r1b2r1k/pp4p1/2ppn2p/4p1q1/1PB5/P1PPN2P/R4PP1/3QR2K w - - 2 19',
  move: 'f5f8',
  cp: -33,
);
const _Position _third = (
  fen: '1k2r3/1p1brpR1/p2p4/2p4p/2P2b1P/1PPB1P2/P1K1qBQ1/7R w - - 2 34',
  move: 'e6e2',
  cp: -454,
);

/// Made up for the welcome: e8=Q+, with the rest still to play.
const _Position _promotion = (
  fen: '4Q1k1/5pp1/7p/8/8/6P1/5P1P/6K1 b - - 0 40',
  move: 'e7e8q',
  cp: 950,
);

/// A paywall's picture, drawn into the room its words leave.
class PaywallPicture extends StatelessWidget {
  const PaywallPicture(
    this.subject, {
    super.key,
    required this.room,
    this.players = const [],
  });

  /// A board stands between "Restore" and the close button, not under them.
  static const _beside = 46.0;
  static const _margin = 82.0;

  final PaywallSubject subject;
  final Size room;
  final List<NotificationStepPlayer> players;

  @override
  Widget build(BuildContext context) => switch (subject) {
    PaywallSubject.none => const SizedBox.shrink(),
    PaywallSubject.lineup => OnboardingLineup(players: players, room: room),
    PaywallSubject.replay => _tall(
      (room) => WelcomeGame(room: room, margin: _margin),
    ),
    PaywallSubject.board => _tall(
      (room) => SceneGame(
        room: room,
        margin: _margin,
        fen: _first.fen,
        move: _first.move,
        cp: _first.cp,
      ),
    ),
    PaywallSubject.stack => _stack(),
    PaywallSubject.promotion => SceneGame(
      room: room,
      fen: _promotion.fen,
      move: _promotion.move,
      cp: _promotion.cp,
    ),
  };

  Widget _tall(Widget Function(Size room) picture) {
    if (room.height < 80) return const SizedBox.shrink();
    return Stack(
      clipBehavior: Clip.none,
      children: [
        Positioned(
          left: 0,
          right: 0,
          top: -_beside,
          bottom: 0,
          child: picture(Size(room.width, room.height + _beside)),
        ),
      ],
    );
  }

  Widget _stack() {
    final size = math.min(math.min(room.width * .44, 320.0), room.height - 34);
    if (size < 100) return const SizedBox.shrink();
    Widget card(
      _Position at, {
      double turn = 0,
      double dx = 0,
      double dy = 0,
    }) => Transform.translate(
      offset: Offset(size * dx, size * dy),
      child: Transform.rotate(
        angle: turn,
        child: SceneCard(
          padding: const EdgeInsets.all(8),
          child: ClipRRect(
            borderRadius: BorderRadius.circular(5),
            child: PictureBoard(
              size: size,
              fen: at.fen,
              move: NormalMove.fromUci(at.move),
            ),
          ),
        ),
      ),
    );
    return ExcludeSemantics(
      child: Stack(
        alignment: Alignment.center,
        children: [
          card(_second, turn: -.13, dx: -.44, dy: .04),
          card(_first, turn: .13, dx: .44, dy: .04),
          card(_third),
        ],
      ),
    );
  }
}

/// A country's flag as the top of a paywall, fading into [ground].
class PaywallFlag extends StatelessWidget {
  const PaywallFlag(
    this.country, {
    super.key,
    required this.ground,
    this.veiled = false,
  });

  final String country;
  final Color ground;

  /// Darkened all over, for words that lie on the flag itself: larger text, or
  /// a phone on its side.
  final bool veiled;

  @override
  Widget build(BuildContext context) => ExcludeSemantics(
    child: ColoredBox(
      color: ground,
      child: Align(
        alignment: Alignment.topCenter,
        child: FractionallySizedBox(
          heightFactor: .5,
          widthFactor: 1,
          child: Stack(
            fit: StackFit.expand,
            children: [
              FlagCloth(country, depth: 1.25),
              if (veiled) ColoredBox(color: ground.withValues(alpha: .72)),
              // The clock and "Restore" stay readable on any flag, and so do
              // the words under it.
              DecoratedBox(
                decoration: BoxDecoration(
                  gradient: LinearGradient(
                    begin: Alignment.topCenter,
                    end: Alignment.bottomCenter,
                    stops: const [0, .22, .4, .52, .86, 1],
                    colors: [
                      const Color(0xC7000000),
                      const Color(0x85000000),
                      const Color(0x00000000),
                      ground.withValues(alpha: 0),
                      ground.withValues(alpha: .94),
                      ground,
                    ],
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    ),
  );
}
