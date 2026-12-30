import 'dart:math' as math;
import 'dart:ui' show ImageFilter;

import 'package:chessever2/screens/for_you/discovery/versus/versus_models.dart';
import 'package:chessever2/screens/for_you/discovery/versus/versus_provider.dart';
import 'package:chessever2/screens/for_you/discovery/versus/versus_split.dart';
import 'package:chessever2/screens/for_you/discovery/versus/versus_words.dart';
import 'package:chessever2/screens/for_you/discovery/widgets/discovery_common.dart';
import 'package:chessever2/screens/head_to_head/head_to_head_event.dart';
import 'package:chessever2/screens/head_to_head/player_ground.dart';
import 'package:chessever2/screens/head_to_head/score_bar.dart';
import 'package:chessever2/screens/head_to_head/shirt_color.dart';
import 'package:chessever2/screens/head_to_head/text_measure.dart';
import 'package:chessever2/screens/tour_detail/games_tour/models/games_tour_model.dart';
import 'package:chessever2/theme/app_colors.dart';
import 'package:chessever2/utils/app_typography.dart';
import 'package:chessever2/utils/haptic_feedback_service.dart';
import 'package:chessever2/utils/responsive_helper.dart';
import 'package:chessever2/utils/text_scale.dart';
import 'package:chessever2/widgets/game_filter/game_filter_model.dart';
import 'package:chessever2/widgets/main_button.dart';
import 'package:flutter/material.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';

/// The matchup: a headline that says who is ahead, and under it one card with
/// both sides on their own colours, the score bar the event's head to head
/// draws, and the split by format and colour, whose lines are the filter that
/// people use most.
class VersusMatchupCard extends ConsumerStatefulWidget {
  const VersusMatchupCard({
    super.key,
    required this.a,
    required this.b,
    required this.result,
    required this.score,
    this.games = const [],
    this.locked = false,
    this.onUnlock,
    required this.narrowing,
    required this.onFilter,
    required this.onClearNarrowing,
    required this.loading,
    required this.onPick,
    this.onHintDone,
  });

  final VersusSide? a;
  final VersusSide? b;
  final VersusResult? result;

  /// [result]'s score as the search and filters narrow it.
  final VersusScore? score;

  /// The games behind [score] that are loaded, newest first.
  final List<GamesTourModel> games;

  /// A full pair without Premium: the sides stay tappable, the score is
  /// neither said nor shown.
  final bool locked;

  /// Asks for Premium while [locked].
  final VoidCallback? onUnlock;

  /// What narrows [score], and what changes the choices the card offers: the
  /// time control, the colour, online games and Chess960.
  final VersusNarrowing narrowing;
  final ValueChanged<GameFilter> onFilter;
  final VoidCallback? onClearNarrowing;
  final bool loading;
  final ValueChanged<int> onPick;

  /// Set while a first-time reader is shown that a photo changes its player;
  /// called when the showing is over.
  final VoidCallback? onHintDone;

  @override
  ConsumerState<VersusMatchupCard> createState() => _VersusMatchupCardState();
}

class _VersusMatchupCardState extends ConsumerState<VersusMatchupCard> {
  /// What stands behind each side: the colour of the player's shirt.
  (Color, Color) _grounds(VersusSide? a, VersusSide? b) {
    Color ground(VersusSide? side) => side == null
        ? context.colors.surfaceRecessed
        : watchGround(ref, versusCard(side));
    final left = ground(a);
    final right = ground(b);
    return a == null || b == null ? (left, right) : apart(left, right);
  }

  /// Two who never met have nothing to narrow, whatever is still on from the
  /// matchup before.
  VersusNarrowing get _narrowing => switch (widget.result) {
    final result? when result.score.total.games == 0 && result.games.isEmpty =>
      VersusNarrowing(filter: GameFilter()),
    _ => widget.narrowing,
  };

  GameFilter get _filter => _narrowing.filter;

  /// Whether more narrows the score than the choices the card itself offers:
  /// a search, or something else in the filter sheet.
  bool get _narrowed => !VersusNarrowing(
    filter: _filter.copyWith(
      timeControl: GameTimeControlFilter.all,
      color: GameColorFilter.all,
      online: GameOnlineFilter.all,
    ),
    query: _narrowing.query,
  ).isNone;

  /// The games counted for every choice on the card, by what else narrows
  /// them. One walk through the games fills an entry; a tap on a choice, a
  /// photo that arrives or the hint adds none.
  final _facets = <GameFilter, VersusFacets>{};
  String _facetsQuery = '';

  /// Their past as the line over the bar tells it, for the score it is of.
  ({VersusScore score, List<GamesTourModel> games, HeadToHeadHistory history})?
  _told;

  @override
  void didUpdateWidget(VersusMatchupCard old) {
    super.didUpdateWidget(old);
    if (!identical(old.result, widget.result) ||
        old.a != widget.a ||
        old.b != widget.b) {
      _facets.clear();
      _told = null;
    }
  }

  /// Their score with [filter] in place of the one that is on.
  VersusScore _scoreWith(GameFilter filter) {
    final (a, b, result) = (widget.a, widget.b, widget.result);
    if (a == null || b == null || result == null) return VersusScore.empty;
    final query = _narrowing.query;
    if (query != _facetsQuery || _facets.length > 8) {
      _facets.clear();
      _facetsQuery = query;
    }
    final rest = filter.copyWith(
      timeControl: GameTimeControlFilter.all,
      color: GameColorFilter.all,
      online: GameOnlineFilter.all,
      addChess960: false,
    );
    final facets = _facets[rest] ??= result.facets(
      VersusPair(a, b),
      VersusNarrowing(filter: rest, query: query),
    );
    return facets.scoreOf(VersusNarrowing(filter: filter, query: query));
  }

  HeadToHeadHistory _history(VersusPair pair, VersusScore score) {
    final games = widget.games;
    if (_told case final told?
        when identical(told.score, score) && identical(told.games, games)) {
      return told.history;
    }
    final all = HeadToHeadHistory.of(
      pair,
      score: score,
      games: games,
      event: const [],
      shown: const [],
    );
    // The split by format has its own place under the bar.
    final history = HeadToHeadHistory(
      before: all.before,
      added: all.added,
      since: all.since,
      last: all.last,
    );
    _told = (score: score, games: games, history: history);
    return history;
  }

  /// "classical", or null for every time control.
  String? get _format => _filter.timeControl == GameTimeControlFilter.all
      ? null
      : _filter.timeControl.displayText.toLowerCase();

  /// Online (true), over the board (false), or null for both.
  bool? get _online => switch (_filter.online) {
    GameOnlineFilter.all => null,
    GameOnlineFilter.online => true,
    GameOnlineFilter.otb => false,
  };

  /// The left side with White (true), with Black (false), or null for both.
  bool? get _aWhite => switch (_filter.color) {
    GameColorFilter.all => null,
    GameColorFilter.white => true,
    GameColorFilter.black => false,
  };

  /// The finished Chess960 games [VersusMatchupCard.score] leaves out.
  int get _leftOut => _narrowing.chess960 || _narrowed || _format != null
      ? 0
      : _scoreWith(_filter.copyWith(addChess960: true)).chess960.games;

  /// The two have met, and only in Chess960.
  bool get _onlyChess960 =>
      widget.score?.total.games == 0 &&
      _leftOut > 0 &&
      _scoreWith(_filter.copyWith(color: GameColorFilter.all)).total.games == 0;

  @override
  Widget build(BuildContext context) {
    final a = widget.a;
    final b = widget.b;
    final total = widget.locked || widget.loading ? null : widget.score?.total;
    final (left, right) = _grounds(a, b);
    final names = a == null || b == null ? null : versusNames(a, b);
    final narrowed = _narrowed;

    // Nothing to say yet, or not to be said, reads "Carlsen v Caruana": while
    // loading, locked, or with no game where one may be missing.
    final silent =
        total?.games == 0 &&
        (narrowed ||
            // A first game still being played.
            widget.games.isNotEmpty);
    final headline = names == null
        ? _pickLine(a, b)
        : total != null && _onlyChess960
        ? versusOnlyChess960(online: _online)
        : versusHeadline(
            names.$1,
            names.$2,
            silent ? null : total,
            format: _format,
            online: _online,
            aWhite: _aWhite,
            some: narrowed,
          );

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Padding(
          // The Clear action brings its own 44 points of height.
          padding: narrowed
              ? EdgeInsets.symmetric(horizontal: 4.w)
              : EdgeInsets.fromLTRB(4.w, 2.h, 4.w, 10.h),
          child: Row(
            children: [
              Expanded(
                child: Semantics(
                  header: true,
                  // As tall for a line that had to shrink, so the card does
                  // not move from one choice to the next.
                  child: Container(
                    alignment: AlignmentDirectional.centerStart,
                    constraints: BoxConstraints(
                      minHeight: context.textScaler.scale(22.f) * 28 / 22,
                    ),
                    child: SnugText(
                      headline,
                      key: const ValueKey('versus_headline'),
                      least: .5,
                      style: AppTypography.textXlBold.copyWith(
                        fontSize: 22.f,
                        // Spacing does not shrink with the text.
                        letterSpacing: 0,
                        height: 28 / 22,
                        color: context.colors.textPrimary,
                      ),
                    ),
                  ),
                ),
              ),
              if (narrowed && !widget.locked)
                DiscoveryAction(
                  key: const ValueKey('versus_clear_narrowing'),
                  label: 'Clear',
                  semanticsLabel: 'Clear search and filters',
                  onTap: widget.onClearNarrowing,
                ),
            ],
          ),
        ),
        Container(
          key: const ValueKey('versus_score_card'),
          clipBehavior: Clip.antiAlias,
          decoration: BoxDecoration(
            color: context.colors.surface,
            borderRadius: BorderRadius.circular(16),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              _sides(a, b, left, right, names),
              if (a != null && b != null && names != null)
                ..._score(a, b, left, right, names),
            ],
          ),
        ),
      ],
    );
  }

  String _pickLine(VersusSide? a, VersusSide? b) =>
      a == null && b == null ? 'Choose two players' : 'Choose one more player';

  Widget _sides(
    VersusSide? a,
    VersusSide? b,
    Color left,
    Color right,
    (String, String)? names,
  ) => LayoutBuilder(
    builder: (context, box) {
      // Nearly the whole 4:5 portrait on a phone; on a wide screen no more
      // than a third of it, so the games stay in sight.
      final height = math.min(
        box.maxWidth / 2 * 1.18,
        math.max(212.0, MediaQuery.sizeOf(context).height * 0.32),
      );
      Widget half(int slot, VersusSide? side, Color ground) => Expanded(
        child: _Half(
          key: ValueKey(slot == 0 ? 'versus_slot_a' : 'versus_slot_b'),
          side: side,
          name: side == null
              ? ''
              : names == null
              ? versusName(side)
              : slot == 0
              ? names.$1
              : names.$2,
          ground: ground,
          height: height,
          left: slot == 0,
          onTap: () => widget.onPick(slot),
        ),
      );
      return SizedBox(
        height: height,
        child: Stack(
          fit: StackFit.expand,
          children: [
            Row(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                half(0, a, left),
                SizedBox(
                  width: 2,
                  child: ColoredBox(color: context.colors.surface),
                ),
                half(1, b, right),
              ],
            ),
            if (widget.onHintDone case final done? when a != null && b != null)
              Positioned.fill(
                child: RepaintBoundary(child: _ChangeHint(onDone: done)),
              ),
            if (a == null || b == null)
              const Center(child: IgnorePointer(child: _Seam())),
          ],
        ),
      );
    },
  );

  List<Widget> _score(
    VersusSide a,
    VersusSide b,
    Color left,
    Color right,
    (String, String) names,
  ) {
    final result = widget.result;
    final score = widget.score;
    ScoreBar bar(
      HeadToHeadHistory? history, {
      String? top,
      bool rated = true,
    }) => ScoreBar(
      history: history,
      aGround: left,
      bGround: right,
      aName: names.$1,
      bName: names.$2,
      aRating: rated ? a.rating ?? 0 : 0,
      bRating: rated ? b.rating ?? 0 : 0,
      compact: true,
      top: top,
    );

    if (widget.locked) {
      return [
        // Always the same made-up score under the glass: neither the figures
        // nor the length of the bar can give the real one away.
        ClipRect(
          child: VersusLockBlur(
            locked: true,
            framed: true,
            child: CappedTextScale(
              child: bar(
                const HeadToHeadHistory(
                  before: VersusTally(aWins: 20, draws: 20, bWins: 20),
                  added: VersusTally(),
                ),
              ),
            ),
          ),
        ),
        _unlock(),
      ];
    }
    if (widget.loading) {
      return [
        Stack(
          alignment: Alignment.center,
          children: [
            CappedTextScale(child: bar(null)),
            SizedBox.square(
              dimension: 20,
              child: CircularProgressIndicator(
                strokeWidth: 2,
                color: context.colors.textSecondary,
              ),
            ),
          ],
        ),
      ];
    }
    if (result == null || score == null) return const [];

    final total = score.total;
    final narrowed = _narrowed;
    final groups = _groups(names.$1);
    final choices = _choices();
    final under = [
      if (groups.any((rows) => rows.any((row) => row.tally.games > 0)))
        Padding(
          padding: const EdgeInsets.fromLTRB(6, 0, 6, 4),
          child: VersusSplit(groups: groups),
        ),
      ?choices,
    ];
    final every =
        (_narrowing.chess960
                ? result.score.total
                : result.score.total.without(result.score.chess960))
            .games;
    if (total.games == 0) {
      // They have met, and what is chosen leaves none of it: the bar keeps
      // its height, so the lines under the finger stay where they are.
      if (every > 0 &&
          !_narrowing.isNone &&
          (narrowed || widget.games.isEmpty)) {
        return [
          CappedTextScale(
            child: bar(
              const HeadToHeadHistory(
                before: VersusTally(),
                added: VersusTally(),
              ),
              top: '0 of their $every games',
              rated: false,
            ),
          ),
          if (under.isEmpty) const SizedBox(height: 6) else ...under,
        ];
      }
      if (narrowed) return const [];
      // What is chosen has left nothing: only the way back.
      if (_onlyChess960 || widget.games.isEmpty && under.isNotEmpty) {
        return [const SizedBox(height: 4), ...under];
      }
      if (!_narrowing.isNone && widget.games.isEmpty) return const [];
    }
    final history = _history(VersusPair(a, b), score);
    final expected = expectedScore(a.rating ?? 0, b.rating ?? 0) != null;
    final top = narrowed
        ? '${total.games} of their $every games'
        : total.games > 0
        ? versusMetText(
            history,
            format: _format,
            online: _online,
            some: _aWhite != null,
          )
        : widget.games.isNotEmpty
        ? 'Their first '
              '${versusGamesOf(1, format: _format, online: _online)} '
              'is not over yet'
        : expected
        ? 'What the ratings expect:'
        : 'No games on ChessEver yet';
    return [
      CappedTextScale(child: bar(history, top: top)),
      if (under.isEmpty) const SizedBox(height: 6) else ...under,
    ];
  }

  static const _pools = {
    'standard': GameTimeControlFilter.classical,
    'rapid': GameTimeControlFilter.rapid,
    'blitz': GameTimeControlFilter.blitz,
  };

  /// The lines under the bar: by time control, and by the colour [a] had.
  /// Each group reads as if nothing of its own were chosen, so the others
  /// stay to be tapped. A kind they never played has no line; one that the
  /// rest of the choices has emptied stays, out of reach, and nothing moves.
  List<List<VersusSplitRow>> _groups(String a) {
    const anyTime = GameTimeControlFilter.all;
    const anyColor = GameColorFilter.all;
    final all = _scoreWith(
      _filter.copyWith(
        timeControl: anyTime,
        color: anyColor,
        online: GameOnlineFilter.all,
      ),
    );
    final byTime = _scoreWith(_filter.copyWith(timeControl: anyTime)).byPool;
    final byColor = _scoreWith(_filter.copyWith(color: anyColor));

    final colors = [
      (GameColorFilter.white, true, all.aAsWhite, byColor.aAsWhite),
      (GameColorFilter.black, false, all.aAsBlack, byColor.aAsBlack),
    ];
    // All their games being of one kind leaves nothing to choose.
    final bothColors = colors.every((color) => color.$3.games > 0);
    VoidCallback? choose(bool on, bool any, GameFilter next) =>
        on || any ? () => widget.onFilter(next) : null;

    return [
      [
        for (final MapEntry(key: pool, value: time) in _pools.entries)
          if ((time == _filter.timeControl, byTime[pool]) case (
            final on,
            final tally,
          ) when on || all.byPool.containsKey(pool))
            VersusSplitRow(
              id: time.name,
              label: time.displayText,
              tally: tally ?? const VersusTally(),
              every: all.byPool[pool],
              pool: pool,
              on: on,
              onTap: choose(
                on,
                all.byPool.length > 1 && tally != null,
                _filter.copyWith(timeControl: on ? anyTime : time),
              ),
            ),
        if (byTime['freestyle'] case final tally?)
          VersusSplitRow(
            id: 'chess960',
            label: 'Chess960',
            tally: tally,
            every: all.byPool['freestyle'],
          ),
      ],
      [
        for (final (color, white, played, tally) in colors)
          if (color == _filter.color case final on when on || played.games > 0)
            VersusSplitRow(
              id: color.name,
              label: '$a as ${color.displayText}',
              tally: tally,
              every: played,
              white: white,
              on: on,
              onTap: choose(
                on,
                bothColors && tally.games > 0,
                _filter.copyWith(color: on ? anyColor : color),
              ),
            ),
      ],
    ];
  }

  /// Whether they have met online at all.
  bool get _playedOnline =>
      _scoreWith(
        GameFilter(online: GameOnlineFilter.online, addChess960: true),
      ).total.games >
      0;

  /// What the score holds: leaves out their online games or their Chess960
  /// games, or adds them again. Null when there is nothing to choose.
  Widget? _choices() {
    final none = widget.score?.total.games == 0;
    final add = none ? 'Show' : 'Add';
    int games(GameOnlineFilter online) =>
        _scoreWith(_filter.copyWith(online: online)).total.games;
    final online = games(GameOnlineFilter.online);
    final board = games(GameOnlineFilter.otb);
    void choose(GameFilter filter) {
      HapticFeedbackService.selection();
      widget.onFilter(filter);
    }

    final leftOut = _leftOut;
    final choices = [
      if (switch (_filter.online) {
            GameOnlineFilter.all when online > 0 && board > 0 => (
              'Leave out online',
              GameOnlineFilter.otb,
            ),
            GameOnlineFilter.otb when online > 0 => (
              '$add $online ${versusGamesOf(online, online: true)}',
              GameOnlineFilter.all,
            ),
            // None in classical, say; still the way back to them.
            GameOnlineFilter.otb when _playedOnline => (
              'Add online games',
              GameOnlineFilter.all,
            ),
            GameOnlineFilter.online when board > 0 => (
              '$add $board ${versusGamesOf(board, online: false)}',
              GameOnlineFilter.all,
            ),
            _ => null,
          }
          case (final label, final next)?)
        DiscoveryAction(
          key: const ValueKey('versus_online'),
          label: label,
          onTap: () => choose(_filter.copyWith(online: next)),
        ),
      if (leftOut > 0 ||
          _filter.addChess960 &&
              _scoreWith(
                    _filter.copyWith(timeControl: GameTimeControlFilter.all),
                  ).chess960.games >
                  0)
        DiscoveryAction(
          key: const ValueKey('versus_chess960'),
          label: leftOut == 0
              ? 'Leave out Chess960'
              : '$add $leftOut Chess960 '
                    '${leftOut == 1 ? 'game' : 'games'}',
          onTap: () =>
              choose(_filter.copyWith(addChess960: !_filter.addChess960)),
        ),
    ];
    // Side by side where both fit.
    return choices.isEmpty
        ? null
        : Center(
            child: Wrap(
              alignment: WrapAlignment.center,
              spacing: 24.w,
              children: choices,
            ),
          );
  }

  Widget _unlock() => Padding(
    padding: EdgeInsets.all(12.w),
    child: FilledButton(
      style: mainButtonStyle(context),
      onPressed: widget.onUnlock,
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          const Flexible(child: Text('Unlock Head to Head')),
          SizedBox(width: DiscoveryPadlock.gap + 2),
          DiscoveryPadlock(
            width: 10,
            height: 12,
            color: context.colors.inkOnAccent,
          ),
        ],
      ),
    ),
  );
}

/// "vs" on the seam, until both sides are picked.
class _Seam extends StatelessWidget {
  const _Seam();

  @override
  Widget build(BuildContext context) => Container(
    width: 40,
    height: 40,
    alignment: Alignment.center,
    decoration: BoxDecoration(
      color: context.colors.background,
      shape: BoxShape.circle,
    ),
    child: Text(
      'vs',
      style: discoveryType(
        context,
        DiscoveryType.body,
        color: context.colors.textSecondary,
      ),
    ),
  );
}

/// One side as half of the card: the player on their own colour,
/// who it is, and the arrow that changes it.
class _Half extends StatefulWidget {
  const _Half({
    super.key,
    required this.side,
    required this.name,
    required this.ground,
    required this.height,
    required this.left,
    required this.onTap,
  });

  final VersusSide? side;
  final String name;
  final Color ground;
  final double height;
  final bool left;
  final VoidCallback onTap;

  @override
  State<_Half> createState() => _HalfState();
}

class _HalfState extends State<_Half> {
  final _measured = TextMeasure();

  String get name => widget.name;
  double get height => widget.height;
  bool get left => widget.left;
  VoidCallback get onTap => widget.onTap;

  @override
  void dispose() {
    _measured.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final _Half(:side, :ground) = widget;
    final half = Semantics(
      button: true,
      label: side == null ? _placeholder : 'Change ${side.label}',
      excludeSemantics: true,
      onTap: onTap,
      child: Material(
        color: side == null ? context.colors.surfaceRecessed : ground,
        // The nameplate makes a long name smaller until it fits; inherited
        // letter spacing would not get smaller with it.
        textStyle: DefaultTextStyle.of(
          context,
        ).style.copyWith(letterSpacing: 0),
        child: Stack(
          fit: StackFit.expand,
          children: [
            if (side == null)
              _empty(context)
            else ...[
              PlayerGround(
                player: versusCard(side),
                ground: ground,
                photoHeight: height,
              ),
              Positioned(
                left: 12.w,
                right: 12.w,
                bottom: 10.h,
                child: CappedTextScale(child: _plate(side)),
              ),
            ],
            // Over the picture, so a tap shows on it.
            Material(
              type: MaterialType.transparency,
              child: InkWell(onTap: onTap),
            ),
          ],
        ),
      ),
    );
    if (side == null) return half;
    return Stack(
      fit: StackFit.expand,
      children: [
        half,
        Positioned(
          top: 0,
          left: left ? 0 : null,
          right: left ? null : 0,
          child: PlayerHeart(player: versusCard(side)),
        ),
      ],
    );
  }

  static const _placeholder = 'Add player';

  static TextStyle get _nameStyle => AppTypography.textLgBold.copyWith(
    height: 22 / 18,
    color: Colors.white,
    letterSpacing: 0,
  );

  /// Who it is, with the arrow on the inner side of the name, so both names
  /// keep their outer edge.
  Widget _plate(VersusSide side) {
    // The whole half changes the side; this says so.
    const arrow = Icon(
      Icons.expand_more_rounded,
      size: 18,
      color: Color(0xB3FFFFFF),
    );
    return LayoutBuilder(
      builder: (context, box) {
        // Beside the name itself: the rating under it can be the wider line.
        final size = _measured.line(
          name,
          DefaultTextStyle.of(context).style.merge(_nameStyle),
          direction: TextDirection.ltr,
          scaler: context.textScaler,
        );
        final room = box.maxWidth - 22;
        final beside = math.min(size.width, room) + 2;
        return Stack(
          children: [
            Padding(
              padding: EdgeInsets.only(
                left: left ? 0 : 22,
                right: left ? 22 : 0,
              ),
              child: SizedBox(
                width: room,
                child: PlayerNameplate(
                  player: versusCard(side),
                  name: name,
                  right: !left,
                ),
              ),
            ),
            Positioned(
              top: 3,
              left: left ? beside : null,
              right: left ? null : beside,
              child: arrow,
            ),
          ],
        );
      },
    );
  }

  Widget _empty(BuildContext context) {
    final colors = context.colors;
    // An empty portrait, waiting: the shape of what goes here, and a plus.
    return Stack(
      fit: StackFit.expand,
      children: [
        OverflowBox(
          maxWidth: double.infinity,
          maxHeight: double.infinity,
          alignment: const Alignment(0, .1),
          child: Icon(
            Icons.person_rounded,
            size: 220.w,
            color: colors.textPrimary.withValues(alpha: 0.06),
          ),
        ),
        Column(
          mainAxisAlignment: MainAxisAlignment.end,
          children: [
            Container(
              width: 44,
              height: 44,
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                color: colors.brand,
              ),
              child: Icon(
                Icons.add_rounded,
                size: 28,
                color: colors.inkOnAccent,
              ),
            ),
            SizedBox(height: 10.h),
            Padding(
              padding: EdgeInsets.symmetric(horizontal: 8.w),
              child: FittedBox(
                fit: BoxFit.scaleDown,
                child: Text(
                  'Tap to add player',
                  maxLines: 1,
                  style: discoveryType(context, DiscoveryType.title),
                ),
              ),
            ),
            SizedBox(height: 18.h),
          ],
        ),
      ],
    );
  }
}

/// Played once, to somebody new: a finger comes in, taps the opponent's photo
/// twice, and a line says what that does. It lets every touch through.
class _ChangeHint extends StatefulWidget {
  const _ChangeHint({required this.onDone});

  final VoidCallback onDone;

  @override
  State<_ChangeHint> createState() => _ChangeHintState();
}

class _ChangeHintState extends State<_ChangeHint>
    with SingleTickerProviderStateMixin {
  late final AnimationController _play = AnimationController(
    vsync: this,
    // Its length is reading time, also where the phone asks for less motion.
    animationBehavior: AnimationBehavior.preserve,
    duration: const Duration(milliseconds: 4600),
  );

  @override
  void initState() {
    super.initState();
    _play.forward().whenComplete(() {
      if (mounted) widget.onDone();
    });
  }

  @override
  void dispose() {
    _play.dispose();
    super.dispose();
  }

  static double _part(double t, double from, double to, [Curve? curve]) =>
      (curve ?? Curves.linear).transform(
        ((t - from) / (to - from)).clamp(0.0, 1.0),
      );

  /// When the finger touches the photo.
  static const _taps = [.24, .56];

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final still = MediaQuery.disableAnimationsOf(context);
    final words = Semantics(
      liveRegion: true,
      child: DecoratedBox(
        key: const ValueKey('versus_change_hint'),
        decoration: BoxDecoration(
          color: colors.brand,
          borderRadius: BorderRadius.circular(20),
          boxShadow: const [
            BoxShadow(
              color: Color(0x73000000),
              blurRadius: 16,
              offset: Offset(0, 4),
            ),
          ],
        ),
        child: Padding(
          padding: EdgeInsets.symmetric(horizontal: 14.w, vertical: 7.h),
          child: Text(
            'Tap to change player',
            maxLines: 1,
            style: AppTypography.textSmBold.copyWith(
              height: 18 / 14,
              letterSpacing: 0,
              color: colors.inkOnAccent,
            ),
          ),
        ),
      ),
    );
    return IgnorePointer(
      child: LayoutBuilder(
        builder: (context, box) {
          // Where the fingertip lands: the opponent's photo, under the face.
          final at = Offset(box.maxWidth * .75, box.maxHeight * .56);
          return AnimatedBuilder(
            animation: _play,
            builder: (context, _) {
              final t = _play.value;
              final leave = 1 - _part(t, .92, 1);
              final come = still ? 1.0 : _part(t, 0, .18, Curves.easeOutCubic);
              final press = still
                  ? 0.0
                  : _taps
                        .map((tap) => 1 - ((t - tap).abs() / .045))
                        .fold(0.0, math.max);
              final said = still
                  ? 1.0
                  : _part(t, _taps.first, _taps.first + .08, Curves.easeOut);
              return Opacity(
                opacity: leave,
                child: Stack(
                  clipBehavior: Clip.none,
                  children: [
                    if (!still)
                      for (final tap in _taps)
                        if (t > tap && t < tap + .2)
                          _ripple(at, _part(t, tap, tap + .2)),
                    Positioned(
                      // The fingertip of the glyph, not its middle.
                      left: at.dx - 21 + 34 * (1 - come),
                      top: at.dy - 9 + 46 * (1 - come),
                      child: Opacity(
                        opacity: come,
                        child: Transform.scale(
                          scale: 1.08 - .2 * press,
                          alignment: const Alignment(-.12, -.6),
                          child: const Icon(
                            Icons.touch_app_rounded,
                            size: 48,
                            color: Colors.white,
                            shadows: [
                              Shadow(color: Color(0xB3000000), blurRadius: 12),
                            ],
                          ),
                        ),
                      ),
                    ),
                    Positioned(
                      right: 8.w,
                      left: 8.w,
                      top: at.dy - 62.h + 6 * (1 - said),
                      child: Align(
                        alignment: Alignment.centerRight,
                        child: Opacity(
                          opacity: said,
                          child: CappedTextScale(child: words),
                        ),
                      ),
                    ),
                  ],
                ),
              );
            },
          );
        },
      ),
    );
  }

  Widget _ripple(Offset at, double t) {
    final size = 24 + 76 * Curves.easeOutCubic.transform(t);
    return Positioned(
      left: at.dx - size / 2,
      top: at.dy - size / 2,
      width: size,
      height: size,
      child: DecoratedBox(
        decoration: BoxDecoration(
          shape: BoxShape.circle,
          color: Colors.white.withValues(alpha: .28 * (1 - t)),
          border: Border.all(
            width: 2,
            color: Colors.white.withValues(alpha: .9 * (1 - t)),
          ),
        ),
      ),
    );
  }
}

/// Premium content under a lock: blurred, out of reach of taps and screen
/// readers. Unlocked, the child as it is.
class VersusLockBlur extends StatelessWidget {
  const VersusLockBlur({
    super.key,
    required this.locked,
    required this.child,
    this.framed = false,
  });

  final bool locked;
  final Widget child;

  /// Whether [child] fills a frame: its colours then run to the edges
  /// instead of fading out before them.
  final bool framed;

  @override
  Widget build(BuildContext context) => locked
      ? ExcludeSemantics(
          child: IgnorePointer(
            child: ImageFiltered(
              imageFilter: ImageFilter.blur(
                sigmaX: 9,
                sigmaY: 9,
                tileMode: framed ? TileMode.clamp : TileMode.decal,
              ),
              child: child,
            ),
          ),
        )
      : child;
}
