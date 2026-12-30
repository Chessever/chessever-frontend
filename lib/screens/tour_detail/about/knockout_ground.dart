import 'dart:math' as math;

import 'package:chessever2/screens/head_to_head/head_to_head_event.dart'
    show pointsText;
import 'package:chessever2/screens/tour_detail/about/event_pieces.dart';
import 'package:chessever2/screens/tour_detail/about/knockout_story.dart';
import 'package:chessever2/screens/tour_detail/bracket/models/knockout_bracket.dart';
import 'package:chessever2/screens/tour_detail/games_tour/models/games_tour_model.dart';
import 'package:chessever2/theme/app_colors.dart';
import 'package:flutter/material.dart';

/// The last one standing: a piece of ground for every player still in. Two
/// players in a match share one piece, and the border between them stands
/// where their score does; the winner takes all of it.
class KnockoutGround extends StatelessWidget {
  const KnockoutGround({
    super.key,
    required this.story,
    required this.at,
    required this.nameOf,
    required this.isLoved,
    required this.onDuel,
  });

  final KnockoutStory story;

  /// How many stages are over; between two of them their games are played.
  final double at;
  final String Function(BracketParticipant player) nameOf;
  final bool Function(PlayerCard player) isLoved;
  final ValueChanged<KnockoutDuel> onDuel;

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, box) {
      final scene = _Scene(this, context, box.biggest)..draw();
      return Stack(children: [...scene.pieces, ...scene.marks]);
    },
  );
}

class _Scene {
  _Scene(this.view, this.context, this.size);

  final KnockoutGround view;
  final BuildContext context;
  final Size size;
  final pieces = <Widget>[];
  final marks = <Widget>[];

  KnockoutStory get story => view.story;
  late final int stage = view.at.floor().clamp(0, story.levels);
  late final double way = view.at - stage;
  late final int _longest = stage >= story.levels
      ? 1
      : story.stages[stage].fold(
          1,
          (most, slot) => math.max(most, slot.duel?.results.length ?? 0),
        );

  /// At rest a new result moves the border; on the way through a stage the
  /// page moves it itself.
  late final Duration _drift =
      way == 0 && !MediaQuery.disableAnimationsOf(context)
      ? const Duration(milliseconds: 480)
      : Duration.zero;

  void draw() => _node(story.levels, 0, Offset.zero & size);

  bool _sideways(Rect cell, int level) =>
      level == story.levels || cell.width > cell.height * .92;

  /// Piece [index] of the ground once [level] stages are over, or what it is
  /// still cut into.
  void _node(int level, int index, Rect cell) {
    if (level <= stage) {
      final player = story.holder(level, index);
      if (player == null) return _empty(cell);
      return _piece(
        player,
        cell,
        note: _noteOf(player, level),
        won: story.wonBy(player, level - 1),
      );
    }
    if (level == stage + 1) {
      final slot = story.stages[stage][index];
      if (slot.free case final player?) {
        return _piece(player, cell, note: _noteOf(player, stage));
      }
      final duel = slot.duel;
      final winner = duel?.winner;
      if (duel != null && winner != null && way > 0) {
        return _playing(duel, cell, level);
      }
      if (duel != null && stage == story.done) {
        if (winner != null) {
          return _piece(
            winner,
            cell,
            note: 'beat ${view.nameOf(duel.loser!)} ${_score(duel, winner)}',
            won: duel,
          );
        }
        if (duel.started) {
          return _pair(
            duel,
            cell,
            level,
            share: _share(duel, duel.results.length.toDouble()),
            text: duel.results.isEmpty
                ? ''
                : '${pointsText(duel.match.participant1Score)} – '
                      '${pointsText(duel.match.participant2Score)}',
          );
        }
        if (duel.a.name != 'TBD' && duel.b.name != 'TBD') {
          return _pair(duel, cell, level, share: .5, text: 'v', quiet: true);
        }
      }
    }
    final (a, b) = _cut(cell, level, .5);
    _node(level - 1, index * 2, a);
    _node(level - 1, index * 2 + 1, b);
  }

  (Rect, Rect) _cut(Rect cell, int level, double share) =>
      _sideways(cell, level)
      ? (
          Rect.fromLTWH(cell.left, cell.top, cell.width * share, cell.height),
          Rect.fromLTRB(
            cell.left + cell.width * share,
            cell.top,
            cell.right,
            cell.bottom,
          ),
        )
      : (
          Rect.fromLTWH(cell.left, cell.top, cell.width, cell.height * share),
          Rect.fromLTRB(
            cell.left,
            cell.top + cell.height * share,
            cell.right,
            cell.bottom,
          ),
        );

  /// A decided match on its way: the border walks with the score, then the
  /// winner takes the ground.
  void _playing(KnockoutDuel duel, Rect cell, int level) {
    final played = duel.results.length;
    final clock = way * (_longest + 1.4);
    final reached = math.min(clock, played.toDouble());
    final sweep = glide((clock - played) / 1.4);
    final won = duel.winner == duel.a ? 1.0 : 0.0;
    var a = 0.0;
    for (final points in duel.results.take(reached.floor())) {
      a += points;
    }
    _pair(
      duel,
      cell,
      level,
      share: between(_share(duel, reached), won, sweep),
      text: sweep < .15
          ? '${pointsText(a)} – ${pointsText(reached.floor() - a)}'
          : null,
      out: sweep > 0 ? duel.loser : null,
    );
  }

  /// Where the border stands after [reached] games.
  double _share(KnockoutDuel duel, double reached) {
    final leads = <double>[0];
    for (final points in duel.results) {
      leads.add(leads.last + (points - .5) * 2);
    }
    final span = leads.fold(2.0, (most, lead) => math.max(most, lead.abs()));
    final whole = reached.floor().clamp(0, leads.length - 1);
    final next = math.min(whole + 1, leads.length - 1);
    final lead = between(leads[whole], leads[next], glide(reached - whole));
    return .5 + .215 * lead / span;
  }

  void _pair(
    KnockoutDuel duel,
    Rect cell,
    int level, {
    required double share,
    String? text,
    bool quiet = false,
    BracketParticipant? out,
  }) {
    final sideways = _sideways(cell, level);
    final (a, b) = _cut(cell, level, share);
    void open() => view.onDuel(duel);
    _piece(duel.a, a, faded: out == duel.a, onTap: open);
    _piece(duel.b, b, faded: out == duel.b, onTap: open);
    if (text == null || cell.shortestSide < 40) return;
    final brand = context.colors.brand;
    if (!quiet) {
      marks.add(
        AnimatedPositioned.fromRect(
          key: ValueKey('${duel.match.key} line'),
          duration: _drift,
          curve: Curves.easeInOut,
          rect: sideways
              ? Rect.fromLTWH(b.left - 1.5, cell.top, 3, cell.height)
              : Rect.fromLTWH(cell.left, b.top - 1.5, cell.width, 3),
          child: IgnorePointer(child: ColoredBox(color: brand)),
        ),
      );
    }
    if (text.isEmpty || cell.longestSide < 70) return;
    final center = sideways
        ? Offset(b.left, cell.top + cell.height * .5)
        : Offset(cell.left + cell.width * (quiet ? .5 : .72), b.top);
    marks.add(
      AnimatedPositioned(
        key: ValueKey('${duel.match.key} score'),
        duration: _drift,
        curve: Curves.easeInOut,
        left: center.dx - 50,
        top: center.dy - 18,
        width: 100,
        height: 36,
        child: IgnorePointer(
          child: Center(
            child: FittedBox(
              fit: BoxFit.scaleDown,
              child: ScorePill(
                text,
                quiet: quiet,
                small: cell.shortestSide < 120,
              ),
            ),
          ),
        ),
      ),
    );
  }

  void _piece(
    BracketParticipant player,
    Rect cell, {
    String note = '',
    bool faded = false,
    KnockoutDuel? won,
    VoidCallback? onTap,
  }) {
    if (cell.width < 1 || cell.height < 1) return;
    final card = cardOfParticipant(player);
    final tap = onTap ?? (won == null ? null : () => view.onDuel(won));
    pieces.add(
      AnimatedPositioned.fromRect(
        key: ValueKey(player.id),
        duration: _drift,
        curve: Curves.easeInOut,
        rect: cell.deflate(math.min(.75, cell.width * .015)),
        child: Semantics(
          button: tap != null,
          label: player.name,
          excludeSemantics: true,
          child: GestureDetector(
            behavior: HitTestBehavior.opaque,
            onTap: tap,
            child: EventFace(
              player: card,
              name: view.nameOf(player),
              note: note,
              faded: faded,
              loved: view.isLoved(card),
            ),
          ),
        ),
      ),
    );
  }

  void _empty(Rect cell) => pieces.add(
    Positioned.fromRect(
      rect: cell.deflate(.75),
      child: ColoredBox(color: context.colors.surface),
    ),
  );

  /// How a player came to the piece they hold.
  String _noteOf(BracketParticipant player, int level) {
    if (way > 0) return '';
    final won = story.wonBy(player, level - 1);
    return won == null
        ? ''
        : 'beat ${view.nameOf(won.loser!)} ${_score(won, player)}';
  }

  static String _score(KnockoutDuel duel, BracketParticipant player) {
    final mine = duel.pointsOf(player);
    final other = duel.pointsOf(player == duel.a ? duel.b : duel.a);
    return '${pointsText(mine)}–${pointsText(other)}';
  }
}
