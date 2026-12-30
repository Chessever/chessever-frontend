import 'dart:math' as math;

import 'package:chessever2/screens/chessboard/widgets/chess_board_from_fen_new.dart'
    show GameCardChessboard;
import 'package:chessever2/screens/favorites/story/favorite_player_cards.dart'
    show storyMove;
import 'package:chessever2/screens/favorites/story/favorite_story.dart'
    show storyPlace;
import 'package:chessever2/screens/favorites/story/story_text.dart';
import 'package:chessever2/screens/standings/performance/performance_look.dart';
import 'package:chessever2/screens/standings/performance/performance_path.dart';
import 'package:chessever2/screens/standings/performance/performance_story.dart';
import 'package:chessever2/screens/tour_detail/games_tour/models/games_tour_model.dart';
import 'package:chessever2/theme/app_theme.dart';
import 'package:chessever2/utils/png_asset.dart';
import 'package:dartchess/dartchess.dart' show Side;
import 'package:flutter/material.dart';

/// The picture the share button sends: the card itself, made for a feed. One
/// for each tab, and one for a single game. Always dark and always 4 by 5,
/// the tallest shape Instagram and X show whole.
class PerformancePicture extends StatelessWidget {
  const PerformancePicture({
    super.key,
    required this.story,
    required this.tab,
    required this.eventTitle,
    required this.photo,
    required this.initials,
    this.game,
    this.ratingName,
  });

  static const width = 360.0;
  static const height = 450.0;

  final PerformanceStory story;
  final PerformanceTab tab;
  final String eventTitle;

  /// Already decoded, or null.
  final ImageProvider? photo;
  final String initials;

  /// The game to show, for [PerformanceTab.games].
  final PerformanceGame? game;

  /// "Rapid"; null when several time controls are added up.
  final String? ratingName;

  static const _quiet = Color(0xFFA1A1A6);
  static const _edge = 20.0;
  static const _room = width - _edge * 2;

  @override
  Widget build(BuildContext context) {
    return Theme(
      data: AppTheme.darkTheme,
      child: MediaQuery(
        data: const MediaQueryData(
          size: Size(width, height),
          devicePixelRatio: 3,
          disableAnimations: true,
        ),
        child: Directionality(
          textDirection: TextDirection.ltr,
          child: Material(
            color: const Color(0xFF0C0C0E),
            child: SizedBox(
              width: width,
              height: height,
              child: DefaultTextStyle(
                style: _text(13, FontWeight.w500, Colors.white),
                child: Builder(builder: _body),
              ),
            ),
          ),
        ),
      ),
    );
  }

  static TextStyle _text(double size, FontWeight weight, Color color) =>
      TextStyle(
        fontFamily: 'InterDisplay',
        fontSize: size,
        fontWeight: weight,
        color: color,
        height: 1.2,
        fontFeatures: const [FontFeature.tabularFigures()],
      );
  static TextStyle _bold(double size, [Color color = Colors.white]) =>
      _text(size, FontWeight.w700, color);
  static TextStyle _medium(double size, [Color color = Colors.white]) =>
      _text(size, FontWeight.w500, color);

  Widget _body(BuildContext context) {
    final tone = story.tone;
    final shown = tab == PerformanceTab.games ? game : null;
    return Stack(
      children: [
        if (tone != PerformanceTone.none)
          Positioned(
            left: 0,
            right: 0,
            top: 0,
            height: 210,
            child: DecoratedBox(
              decoration: BoxDecoration(
                gradient: LinearGradient(
                  begin: Alignment.topCenter,
                  end: Alignment.bottomCenter,
                  colors: [
                    tone.ink(context).withValues(alpha: .24),
                    tone.ink(context).withValues(alpha: 0),
                  ],
                ),
              ),
            ),
          ),
        if (shown != null)
          ..._game(context, shown)
        else ...[
          _top(context),
          ...switch (tab) {
            PerformanceTab.place => _path(context),
            PerformanceTab.stage => _stages(context),
            PerformanceTab.performance => _level(context),
            _ => _list(context),
          },
        ],
      ],
    );
  }

  static Widget _at(double top, double height, Widget child) => Positioned(
    left: _edge,
    width: _room,
    top: top,
    height: height,
    child: child,
  );

  static const _wordmark = Image(
    image: AssetImage(PngAsset.chesseverWordmark),
    height: 11,
    filterQuality: FilterQuality.medium,
  );

  Widget _top(BuildContext context) {
    final tone = story.tone;
    final headline =
        story.headline ??
        PerformanceHeadline(
          [story.fullName],
          [story.rating > 0 ? 'rated ${story.rating}' : 'in this event'],
        );
    return Stack(
      children: [
        _at(
          17,
          34,
          Row(
            children: [
              PerformanceFlag(story.federation, height: 13),
              const SizedBox(width: 9),
              Expanded(
                child: Column(
                  mainAxisAlignment: MainAxisAlignment.center,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    PerformanceName(
                      title: story.playerTitle,
                      name: story.fullName,
                      minScale: .66,
                      style: _bold(15),
                    ),
                    PerformanceEventLine(
                      eventTitle,
                      style: _medium(11.5, _quiet),
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 10),
              _wordmark,
            ],
          ),
        ),
        _at(
          60,
          68,
          Row(
            children: [
              Container(
                width: 67,
                height: 67,
                padding: EdgeInsets.all(tone == PerformanceTone.none ? 0 : 2.5),
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  color: tone == PerformanceTone.none
                      ? Colors.transparent
                      : tone.ink(context),
                ),
                child: ClipOval(
                  child: photo == null
                      ? ColoredBox(
                          color: const Color(0xFF2A2A2D),
                          child: Center(
                            child: Text(initials, style: _bold(23)),
                          ),
                        )
                      : ColoredBox(
                          color: const Color(0xFF2A2A2D),
                          child: Image(
                            image: photo!,
                            fit: BoxFit.cover,
                            alignment: const Alignment(0, -.76),
                          ),
                        ),
                ),
              ),
              const SizedBox(width: 13),
              Expanded(
                child: PerformanceHeadlineText(
                  headline: headline,
                  tone: tone.ink(context),
                  size: 23,
                  smallest: 12,
                  quiet: _quiet,
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }

  static Widget _big(double top, String number, List<String> lines) => _at(
    top,
    44,
    Row(
      children: [
        Text(number, style: _bold(38).copyWith(height: 1, letterSpacing: -1.3)),
        const SizedBox(width: 13),
        Expanded(
          child: Column(
            mainAxisAlignment: MainAxisAlignment.center,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              for (final line in lines)
                SnugText(line, style: _medium(13, _quiet)),
            ],
          ),
        ),
      ],
    ),
  );

  String get _points {
    final score = story.score;
    final of = story.scoreGames;
    if (score == null) return '';
    return of == null || story.isInPoints
        ? '${performancePoints(score)} points'
        : '${performancePoints(score)} of $of points';
  }

  // ---- one picture per tab --------------------------------------------

  List<Widget> _list(BuildContext context) {
    final games = [
      for (final game in story.games)
        if (game.score != null) game,
    ];
    final skipped = math.max(0, games.length - 40);
    final two = games.length > 16;
    // More than forty blitz games do not fit a picture: the last ones do.
    final shown = games.sublist(skipped);
    final perColumn = two
        ? (shown.length / 2).ceil()
        : math.max(1, shown.length);
    final height = math.min(two ? 23.0 : 20.5, 238 / perColumn);
    final size = math.min(13.0, height * .66);
    final from = story.tower.rating ?? story.rating;
    final name = ratingName;
    return [
      _big(
        143,
        story.tabValue(PerformanceTab.rating, estimate: story.estimate),
        [
          '${name == null ? 'Rating' : '$name rating'}'
              '${story.live ? ' so far' : ''}',
          [
            if (from > 0 && name != null) 'from $from',
            _points,
          ].where((text) => text.isNotEmpty).join(', '),
        ],
      ),
      for (final (index, game) in shown.indexed)
        Positioned(
          left: _edge + (index >= perColumn ? 168 : 0),
          width: two ? 152 : _room,
          top: 195 + (index % perColumn) * height,
          height: height,
          child: Row(
            children: [
              SizedBox(
                width: 20,
                child: Text(
                  '${game.round ?? skipped + index + 1}',
                  style: _medium(size - 1, const Color(0xFF8E8E93)),
                ),
              ),
              PerformanceFlag(game.opponent.countryCode, height: two ? 9 : 10),
              const SizedBox(width: 7),
              Expanded(
                child: PerformanceName(
                  title: two ? null : game.opponent.title,
                  name: game.surname,
                  minScale: .66,
                  style: _medium(size),
                ),
              ),
              if (!two) ...[
                if (game.opponentRating > 0)
                  Text('${game.opponentRating}', style: _medium(size, _quiet)),
                SizedBox(
                  width: 46,
                  child: Text(
                    game.ratingChange == null
                        ? ''
                        : performanceSigned(game.ratingChange!, digits: 1),
                    textAlign: TextAlign.end,
                    style: _medium(size, const Color(0xFFD5D5DA)),
                  ),
                ),
              ],
              const SizedBox(width: 10),
              PerformanceDisc(
                game,
                size: math.min(two ? 15.0 : 16.0, height - 3),
              ),
            ],
          ),
        ),
    ];
  }

  List<Widget> _path(BuildContext context) {
    final steps = story.steps;
    final entry = story.entry!;
    final tone = story.tone;
    final height = math.min(22.0, 292 / (steps.length + 1));
    final size = math.min(12.5, height * .6);
    final lane = performanceLane(
      [entry.seed, for (final step in steps) step.place],
      from: 18,
      to: 94,
      least: 20,
    );
    const top = 142.0;
    final chips = [
      for (final (index, step) in steps.indexed)
        () {
          final last = index == steps.length - 1;
          final style = _bold(last ? size + 2 : size - 1.5);
          final wide =
              performanceTextWidth(context, storyPlace(step.place), style) +
              (last ? 14 : 10);
          return (
            x: math.min(lane(step.place), 116 - wide / 2),
            y: height * (index + 1.5),
            wide: wide,
            style: style,
            last: last,
            place: step.place,
          );
        }(),
    ];
    final points = [
      Offset(lane(entry.seed), height / 2),
      for (final chip in chips) Offset(chip.x, chip.y),
    ];
    return [
      _at(
        top,
        height * (steps.length + 1),
        Stack(
          clipBehavior: Clip.none,
          children: [
            Positioned.fill(
              child: CustomPaint(
                painter: PerformancePathPainter(
                  points: points,
                  color: tone == PerformanceTone.none
                      ? Colors.white.withValues(alpha: .45)
                      : tone.ink(context),
                  stroke: 2,
                ),
              ),
            ),
            Positioned(
              left: points.first.dx - 4,
              top: points.first.dy - 4,
              child: CircleAvatar(
                radius: 4,
                backgroundColor: tone.ink(context),
              ),
            ),
            Positioned(
              left: 124,
              top: 0,
              height: height,
              child: Center(
                child: Text(
                  'Seeded ${storyPlace(entry.seed)} of '
                  '${story.event!.table.length}',
                  style: _medium(size, _quiet),
                ),
              ),
            ),
            for (final chip in chips)
              Positioned(
                left: chip.x - chip.wide / 2,
                top: chip.y - (chip.last ? height + 2 : height - 5) / 2,
                width: chip.wide,
                height: chip.last ? height + 2 : height - 5,
                child: () {
                  final own = performancePlaceColors(context, chip.place);
                  final (fill, ink) =
                      own ??
                      (chip.last
                          ? (tone.ink(context), tone.onInk(context))
                          : (const Color(0xFF2A2A2D), Colors.white));
                  return DecoratedBox(
                    decoration: ShapeDecoration(
                      color: fill,
                      shape: const StadiumBorder(),
                    ),
                    child: Center(
                      child: Text(
                        storyPlace(chip.place),
                        maxLines: 1,
                        softWrap: false,
                        style: chip.style.copyWith(color: ink, height: 1),
                      ),
                    ),
                  );
                }(),
              ),
            for (final (index, step) in steps.indexed)
              Positioned(
                left: 124,
                right: 0,
                top: height * (index + 1),
                height: height,
                child: step.game == null
                    ? Align(
                        alignment: Alignment.centerLeft,
                        child: Text(
                          step.bye ? 'Bye' : 'No game',
                          style: _medium(size, const Color(0xFF8E8E93)),
                        ),
                      )
                    : Row(
                        children: [
                          PerformanceFlag(
                            step.game!.opponent.countryCode,
                            height: 10,
                          ),
                          const SizedBox(width: 7),
                          Expanded(
                            child: PerformanceName(
                              title: step.game!.opponent.title,
                              name: step.game!.surname,
                              minScale: .66,
                              style: _medium(size),
                            ),
                          ),
                          const SizedBox(width: 6),
                          if (step.game!.opponentRating > 0)
                            Text(
                              '${step.game!.opponentRating}',
                              style: _medium(size, _quiet),
                            ),
                          const SizedBox(width: 9),
                          PerformanceDisc(
                            step.game!,
                            size: math.min(16, height - 4),
                          ),
                        ],
                      ),
              ),
          ],
        ),
      ),
    ];
  }

  List<Widget> _level(BuildContext context) {
    final tower = story.tower;
    final gap = story.performance == null || tower.rating == null
        ? null
        : story.performance! - tower.rating!;
    PerformanceGame? best;
    for (final game in story.games) {
      if (game.counts &&
          game.score == 1 &&
          game.opponentRating > (best?.opponentRating ?? 0)) {
        best = game;
      }
    }
    Widget bar(String name, String value, double share, Color color) => Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          children: [
            Expanded(child: Text(name, style: _medium(14, _quiet))),
            Text(value, style: _bold(14)),
          ],
        ),
        const SizedBox(height: 6),
        ClipRRect(
          borderRadius: BorderRadius.circular(3),
          child: SizedBox(
            height: 12,
            child: ColoredBox(
              color: const Color(0xFF252527),
              child: Align(
                alignment: Alignment.centerLeft,
                child: FractionallySizedBox(
                  widthFactor: math.min(1, math.max(0, share)),
                  heightFactor: 1,
                  child: ColoredBox(color: color),
                ),
              ),
            ),
          ),
        ),
        const SizedBox(height: 17),
      ],
    );
    return [
      _big(
        150,
        story.tabValue(PerformanceTab.performance, estimate: story.estimate),
        [
          'Performance',
          if (gap != null)
            gap == 0
                ? 'equal to the rating'
                : '${gap.abs()} ${gap < 0 ? 'below' : 'above'} the rating',
        ],
      ),
      _at(
        224,
        120,
        Column(
          children: [
            bar(
              'Scored',
              '${performancePoints(tower.scored)} of ${tower.games}',
              tower.scored / math.max(1, tower.games),
              Colors.white,
            ),
            bar(
              'Expected from the ratings',
              tower.expected.toStringAsFixed(1),
              tower.expected / math.max(1, tower.games),
              const Color(0xFF6D6D73),
            ),
          ],
        ),
      ),
      if (best != null)
        _at(
          352,
          60,
          Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text('Best win', style: _medium(13, _quiet)),
              const SizedBox(height: 7),
              Row(
                children: [
                  PerformanceFlag(best.opponent.countryCode, height: 14),
                  const SizedBox(width: 7),
                  Expanded(
                    child: PerformanceName(
                      title: best.opponent.title,
                      name: best.surname,
                      style: _bold(18),
                    ),
                  ),
                  Text('${best.opponentRating}', style: _medium(15, _quiet)),
                ],
              ),
            ],
          ),
        ),
    ];
  }

  List<Widget> _stages(BuildContext context) {
    final played = [
      for (final match in story.matches)
        if (match.finished > 0) match,
    ];
    // The last matches are the news; two of them fill the picture.
    final shown = played.length > 2
        ? played.sublist(played.length - 2)
        : played;
    final won = story.matches.where((m) => m.won == true).length;
    return [
      _big(150, story.tabValue(PerformanceTab.stage), [
        '$won ${won == 1 ? 'match' : 'matches'} won',
        _points,
      ]),
      for (final (index, match) in shown.indexed)
        _at(
          226 + index * 96,
          90,
          Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              SizedBox(
                height: 30,
                child: Row(
                  children: [
                    PerformanceFlag(match.opponent.countryCode, height: 14),
                    const SizedBox(width: 7),
                    Expanded(
                      child: PerformanceName(
                        title: match.opponent.title,
                        name: match.games.first.surname,
                        rating: match.opponentRating,
                        minScale: .62,
                        style: _bold(18),
                      ),
                    ),
                    const SizedBox(width: 8),
                    Text(
                      '${performancePoints(match.mine)}–'
                      '${performancePoints(match.theirs)}',
                      style: _bold(18),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 5),
              // Three rows fit only when the circles are smaller.
              Wrap(
                spacing: match.finished > 28 ? 4 : 5,
                runSpacing: match.finished > 28 ? 4 : 5,
                children: [
                  for (final game in match.games.take(36))
                    if (game.score != null)
                      PerformanceDisc(
                        game,
                        size: match.finished > 28
                            ? 15
                            : match.finished > 24
                            ? 18
                            : 21,
                      ),
                ],
              ),
            ],
          ),
        ),
    ];
  }

  List<Widget> _game(BuildContext context, PerformanceGame game) {
    const board = 268.0;
    const left = (width - board) / 2;
    final tone = story.tone;
    final mine = game.isWhite ? game.game.whitePlayer : game.game.blackPlayer;
    Widget player(
      double top,
      PlayerCard card,
      String name,
      int rating,
      double score,
    ) => Positioned(
      left: left,
      width: board,
      top: top,
      height: 26,
      child: Row(
        children: [
          PerformanceFlag(card.countryCode, height: 12),
          const SizedBox(width: 7),
          Expanded(
            child: PerformanceName(
              title: card.title,
              name: name,
              rating: rating,
              minScale: .74,
              style: _bold(13.5),
            ),
          ),
          const SizedBox(width: 8),
          Text(score == .5 ? '½' : performancePoints(score), style: _bold(15)),
        ],
      ),
    );
    final them = StoryPlayerName.of(game.opponent);
    return [
      _at(
        17,
        34,
        Row(
          children: [
            Expanded(
              child: Column(
                mainAxisAlignment: MainAxisAlignment.center,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  PerformanceEventLine(eventTitle, style: _bold(13.5)),
                  Text(game.title, style: _medium(11.5, _quiet)),
                ],
              ),
            ),
            const SizedBox(width: 10),
            _wordmark,
          ],
        ),
      ),
      _at(
        60,
        36,
        Center(
          child: SnugText(
            PerformanceStory.says(game),
            minScale: .56,
            style: _bold(21, tone.ink(context)),
          ),
        ),
      ),
      player(
        105,
        game.opponent,
        them,
        game.opponentRating,
        game.opponentScore!,
      ),
      Positioned(
        left: left,
        top: 133,
        width: board,
        height: board,
        child: ClipRRect(
          borderRadius: BorderRadius.circular(3),
          child: GameCardChessboard(
            fen: game.game.fen,
            lastMove: storyMove(game.game.lastMove),
            boardSize: board,
            orientation: game.isWhite ? Side.white : Side.black,
            gameStatus: game.game.effectiveGameStatus,
            showCoordinates: false,
            animateEnding: false,
            grounded: false,
          ),
        ),
      ),
      player(404, mine, story.fullName, game.myRating, game.score!),
    ];
  }
}

/// "Rameshbabu Praggnanandhaa" the way people say it.
abstract final class StoryPlayerName {
  static String of(PlayerCard card) {
    final comma = card.name.indexOf(',');
    if (comma <= 0) return card.name;
    return '${card.name.substring(comma + 1).trim()} '
            '${card.name.substring(0, comma)}'
        .trim();
  }
}
