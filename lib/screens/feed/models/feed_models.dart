import 'package:chessever2/screens/chessboard/classification_fx/move_class.dart';
import 'package:chessever2/screens/for_you/discovery/models/report_game_type.dart';
import 'package:chessever2/screens/tour_detail/games_tour/models/games_tour_model.dart';
import 'package:flutter/foundation.dart';

/// Why a ply matters in Feed. Ordered roughly by how loud Feed reacts.
enum FeedMomentType {
  checkmate,
  brilliant,
  blunder,
  sacrifice,
  missedWin,
  mistake,
  promotion,
  check,
  capture,
  castle,
  inaccuracy,
  gameEnd,
}

@immutable
class FeedMoment {
  const FeedMoment({
    required this.type,
    required this.label,
    this.severity = 1,
  });

  final FeedMomentType type;

  /// Short on-board caption, e.g. "Brilliant", "Blunder", "Sacrifice".
  final String label;

  /// 1 (subtle) .. 3 (headline). Drives sound loudness and whether playback
  /// briefly lingers on the ply so the viewer can see it.
  final int severity;

  bool get isHeadline => severity >= 3;
}

/// One position in a Feed clip. Index 0 is the start position (no move).
@immutable
class FeedPly {
  const FeedPly({
    required this.fen,
    this.san,
    this.uci,
    this.cp,
    this.mate,
    this.moment,
    this.moveClass,
    this.clock,
  });

  final String fen;

  /// Move that produced [fen]; null for the start position.
  final String? san;
  final String? uci;

  /// White-POV centipawns after the move, when known.
  final int? cp;
  final int? mate;
  final FeedMoment? moment;

  /// What the PGN itself called this move: a ChessEver report verdict
  /// (`$240`–`$247`) or a standard glyph NAG (`$1`–`$6`). Null when the PGN
  /// says nothing about it.
  final MoveClass? moveClass;

  /// The mover's clock after the move, from the PGN's `[%clk]`, formatted as
  /// the board screen shows it. Null when the move carries no clock. Never
  /// cached: a cached page reads it back off its own PGN.
  final String? clock;

  FeedPly withClock(String? clock) => clock == this.clock
      ? this
      : FeedPly(
          fen: fen,
          san: san,
          uci: uci,
          cp: cp,
          mate: mate,
          moment: moment,
          moveClass: moveClass,
          clock: clock,
        );

  /// The move's class for sound, badge and landing: the PGN's own verdict,
  /// else the judgement Feed read off the eval swing (same lichess table the
  /// board uses for broadcast games). Null for an ordinary move.
  MoveClass? get effectiveClass => moveClass ?? feedMomentClass(moment);
}

/// The move class a Feed moment stands for, when it is a verdict on the move.
/// Board events (check, capture, castle, mate, a sacrifice read off material)
/// are not verdicts and keep the board's ordinary sounds.
MoveClass? feedMomentClass(FeedMoment? moment) => switch (moment?.type) {
  FeedMomentType.brilliant => MoveClass.brilliant,
  FeedMomentType.blunder => MoveClass.blunder,
  FeedMomentType.mistake => MoveClass.mistake,
  FeedMomentType.inaccuracy => MoveClass.inaccuracy,
  FeedMomentType.missedWin => MoveClass.missedWin,
  _ => null,
};

/// What earns a game its one mark in the post header, beside the event and
/// the opening. Generic captions ("Brilliant finish", "Top board") are not
/// signals: the board says those itself.
enum FeedSignalKind {
  /// A player the viewer follows is at the board ([FeedSignal.name]).
  favorite,

  /// The winner is on a live winning run ([FeedSignal.name],
  /// [FeedSignal.count] wins).
  streak,

  /// A Gamebase miniature.
  miniature,

  /// One of today's most liked games ([FeedSignal.count] distinct likes).
  liked,
}

@immutable
class FeedSignal {
  const FeedSignal(this.kind, {this.name, this.count});

  final FeedSignalKind kind;

  /// The followed player or the streak holder, as the app displays names
  /// ("Fabiano Caruana").
  final String? name;

  /// Wins in the streak.
  final int? count;

  @override
  bool operator ==(Object other) =>
      other is FeedSignal &&
      other.kind == kind &&
      other.name == name &&
      other.count == count;

  @override
  int get hashCode => Object.hash(kind, name, count);
}

/// One game in the Feed, ready to play with no further fetch.
@immutable
class FeedItem {
  const FeedItem({
    required this.game,
    required this.plies,
    required this.reason,
    this.eventLabel,
    this.result,
    this.hasEvals = false,
    this.signal,
    this.likes = 0,
    this.reportType,
    this.likeable = true,
    this.exportable = true,
    this.shareable = true,
    this.boardGame,
    this.hideEvaluation = false,
    this.hideResult = false,
  });

  final GamesTourModel game;
  final List<FeedPly> plies;

  /// Why this game is in the feed: "Brilliant finish", "Today's miniature",
  /// "Because you follow Ding Liren". Kept for the cache and older readers;
  /// the post header shows [signal] instead.
  final String reason;
  final String? eventLabel;

  /// The one mark the post header carries, when the game earned one.
  final FeedSignal? signal;

  /// "1-0", "0-1", "½-½" or null while live.
  final String? result;

  /// True when per-ply evals are present, so the scrub bar can draw the
  /// report chart instead of a plain progress line.
  final bool hasEvals;

  /// How many people liked the game, when Feed knows (today's most liked
  /// games); 0 when it does not. The Like button shows it from 3 up.
  final int likes;

  /// Verified category from Discovery > Reports, never a rating-gap label.
  final ReportGameType? reportType;

  /// Whether the post offers Like. Always for the feed's own games; a game
  /// Watch brought from a board follows that board (no like for the board
  /// editor, a local analysis or a game from the viewer's own databases).
  final bool likeable;

  /// Whether the post offers Save. False for a game Watch brought from a
  /// board that keeps its PGN in (licensed collection content).
  final bool exportable;

  /// Whether the post offers Share (its button and its menu row). Always
  /// for the feed's own games; false for a game Watch brought from a board
  /// that offers no Share (a collection game the reader may not copy,
  /// contract sections 8 and 10).
  final bool shareable;

  /// The board's own model, for a post Watch made: the game as the board
  /// holds it, which a Like saves and the share link is built from, as the
  /// board's own Like and Share do. [game] carries the PGN Share and Save
  /// hand out (the reader's analysis, its links rebranded).
  final GamesTourModel? boardGame;

  /// A post Watch made from a board under the event's No Spoilers: what the
  /// board hides, the post hides too. No evaluation at all (no bar, number,
  /// chart or engine; the plies carry none) ...
  final bool hideEvaluation;

  /// ... and no result until the viewer reveals it on the board: no result
  /// card, no fallen king, no result in the player rows ([feedResultStatus]).
  final bool hideResult;

  int get plyCount => plies.length - 1;

  /// The ply a clip opens on: the position after the game's last book move,
  /// so Feed plays from where the players left theory instead of replaying
  /// the opening. 0 when the PGN marks no book move. Never the final
  /// position: a game that was theory to the end still plays its last move.
  int get startPly {
    for (var i = plies.length - 1; i > 0; i--) {
      if (plies[i].moveClass == MoveClass.book) {
        return i < plyCount ? i : plyCount - 1;
      }
    }
    return 0;
  }

  /// Per-move clock displays in the board screen's `moveTimes` shape: index
  /// 0 is the first move, moves without a clock hold the `-:--:--`
  /// placeholder.
  List<String> get moveClocks => [
    for (var i = 1; i < plies.length; i++) plies[i].clock ?? '-:--:--',
  ];

  FeedItem copyWith({String? reason, FeedSignal? signal}) => FeedItem(
    game: game,
    plies: plies,
    reason: reason ?? this.reason,
    eventLabel: eventLabel,
    result: result,
    hasEvals: hasEvals,
    signal: signal ?? this.signal,
    likes: likes,
    reportType: reportType,
    likeable: likeable,
    exportable: exportable,
    shareable: shareable,
    boardGame: boardGame,
    hideEvaluation: hideEvaluation,
    hideResult: hideResult,
  );

  /// Plies Feed should linger on (headline moments).
  Iterable<int> get headlineIndexes sync* {
    for (var i = 0; i < plies.length; i++) {
      if (plies[i].moment?.isHeadline ?? false) yield i;
    }
  }
}
