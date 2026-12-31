import 'dart:math' as math;

import 'package:chessever2/screens/favorites/story/favorite_story.dart'
    show storyPlace;
import 'package:chessever2/screens/favorites/story/story_text.dart'
    show SnugText;
import 'package:chessever2/screens/standings/performance/performance_look.dart';
import 'package:chessever2/screens/standings/performance/performance_story.dart'
    show PerformanceHeadline, performancePoints;
import 'package:chessever2/screens/standings/steps/standings_podium.dart';
import 'package:chessever2/screens/standings/steps/standings_share_story.dart';
import 'package:chessever2/screens/standings/steps/standings_steps.dart';
import 'package:chessever2/screens/standings/steps/standings_steps_view.dart'
    show StandingsPlaceMark;
import 'package:chessever2/theme/app_theme.dart';
import 'package:chessever2/utils/png_asset.dart';
import 'package:chessever2/widgets/federation_flag.dart';
import 'package:flutter/material.dart';

/// What a picture of the standings shows.
enum StandingsPictureKind { podium, top, country, favorites }

/// One of the pictures the share button offers. They differ in what they
/// show, never in style: always dark and always 4 by 5, the tallest shape
/// Instagram and X show whole.
class StandingsPicture extends StatelessWidget {
  const StandingsPicture({
    super.key,
    required this.kind,
    required this.story,
    required this.photos,
    this.country,
  });

  static const width = 360.0;
  static const height = 450.0;

  final StandingsPictureKind kind;
  final StandingsShareStory story;

  /// Already decoded. A player without one is shown by the flag.
  final Map<StandingsStepRow, ImageProvider> photos;

  /// For [StandingsPictureKind.country].
  final StandingsCountry? country;

  static const _ground = Color(0xFF0C0C0E);
  static const _quiet = Color(0xFFA1A1A6);
  static const _edge = 20.0;

  /// A table of twelve fits whole.
  static int topOf(StandingsSteps table) =>
      table.rows.length <= 12 ? table.rows.length : 10;

  /// The players whose photos [kind] draws.
  static List<StandingsStepRow> photosFor(
    StandingsPictureKind kind,
    StandingsShareStory story, {
    StandingsCountry? country,
  }) => switch (kind) {
    StandingsPictureKind.podium => story.table.rows.take(3).toList(),
    StandingsPictureKind.top => [?story.leader],
    StandingsPictureKind.country => country?.rows.take(9).toList() ?? const [],
    StandingsPictureKind.favorites => story.favorites.take(5).toList(),
  };

  /// Whether [kind] draws its photos larger than the app's own small file: on
  /// the podium, and for one player alone.
  static bool hasLargePhotos(
    StandingsPictureKind kind,
    StandingsShareStory story, {
    StandingsCountry? country,
  }) => switch (kind) {
    StandingsPictureKind.podium => true,
    StandingsPictureKind.top => false,
    StandingsPictureKind.country => country?.rows.length == 1,
    StandingsPictureKind.favorites => story.favorites.length == 1,
  };

  @override
  Widget build(BuildContext context) => Theme(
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
          color: _ground,
          child: SizedBox(
            width: width,
            height: height,
            child: DefaultTextStyle(
              style: _text(13, FontWeight.w500, Colors.white),
              child: Builder(
                builder: (context) => Stack(
                  children: switch (kind) {
                    StandingsPictureKind.podium => _podium(context),
                    StandingsPictureKind.top => _top(context),
                    StandingsPictureKind.country => _country(context),
                    StandingsPictureKind.favorites => _favorites(context),
                  },
                ),
              ),
            ),
          ),
        ),
      ),
    ),
  );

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

  static Color _tone(int place) => switch (place) {
    1 => performanceGold,
    2 => performanceSilver,
    3 => performanceBronze,
    _ => Colors.white,
  };

  static Widget _at(
    double top,
    double height,
    Widget child, {
    double edge = _edge,
  }) => Positioned(
    left: edge,
    right: edge,
    top: top,
    height: height,
    child: child,
  );

  /// The light from above in the color of the place, the event, and when.
  List<Widget> _head(int place) => [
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
              _tone(place).withValues(alpha: place > 3 ? .08 : .22),
              _tone(place).withValues(alpha: 0),
            ],
          ),
        ),
      ),
    ),
    _at(
      16,
      36,
      Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                PerformanceEventLine(story.eventName, style: _bold(14.5)),
                const SizedBox(height: 1),
                Text(story.moment, style: _medium(12, _quiet)),
              ],
            ),
          ),
          const SizedBox(width: 12),
          const Padding(
            padding: EdgeInsets.only(top: 3.5),
            child: Image(
              image: AssetImage(PngAsset.chesseverWordmark),
              height: 11,
              filterQuality: FilterQuality.medium,
            ),
          ),
        ],
      ),
    ),
  ];

  static Widget _say(
    PerformanceHeadline headline,
    int place, {
    double size = 24,
  }) => PerformanceHeadlineText(
    headline: headline,
    tone: _tone(place),
    size: size,
    smallest: 12,
    quiet: _quiet,
  );

  static Widget _foot(String text) => Positioned(
    left: _edge,
    right: _edge,
    bottom: 13,
    child: Text(text, maxLines: 1, style: _medium(12, _quiet)),
  );

  /// A round photo. Without one, the flag on a quiet circle, or nobody in
  /// particular where the flag stands beside it anyway ([small]).
  Widget _face(StandingsStepRow row, double size, {bool small = false}) =>
      SizedBox.square(
        dimension: size,
        child: ClipOval(
          child: photos[row] == null
              ? small
                    ? ColoredBox(
                        color: const Color(0xFF2A2A2C),
                        child: Icon(
                          Icons.person_rounded,
                          size: size * .62,
                          color: const Color(0xFF77777C),
                        ),
                      )
                    : StandingsPhotoFlag(
                        row.player.countryCode,
                        height: size * .34,
                      )
              : ColoredBox(
                  color: const Color(0xFF2A2A2C),
                  child: Image(
                    image: photos[row]!,
                    fit: BoxFit.cover,
                    filterQuality: FilterQuality.medium,
                    alignment: const Alignment(0, -.76),
                  ),
                ),
        ),
      );

  static List<Widget> _flag(StandingsStepRow row, double height, double gap) =>
      FederationFlag.hasVisibleFlag(row.player.countryCode)
      ? [
          PerformanceFlag(row.player.countryCode, height: height),
          SizedBox(width: gap),
        ]
      : const [];

  // ---- the podium -----------------------------------------------------

  List<Widget> _podium(BuildContext context) => [
    ..._head(1),
    _at(63, 60, _say(story.podium, 1)),
    Positioned(
      left: 0,
      right: 0,
      bottom: 0,
      child: StandingsPodium(
        rows: story.table.rows,
        size: const StandingsPodiumSize(
          photos: [192, 164, 146],
          blocks: [118, 98, 86],
          score: 46,
          scores: 34,
          name: 18,
          names: 15,
          top: 9,
          edge: 18,
        ),
        photo: (row, height) => photos[row] == null
            ? StandingsPhotoFlag(row.player.countryCode, height: 34)
            : Image(
                image: photos[row]!,
                fit: BoxFit.cover,
                filterQuality: FilterQuality.medium,
                alignment: const Alignment(0, -.8),
              ),
      ),
    ),
  ];

  // ---- the first ten, on their steps ----------------------------------

  List<Widget> _top(BuildContext context) {
    final table = story.table;
    final count = topOf(table);
    final shown = table.rows.take(count).toSet();
    final leader = story.leader;
    final steps = [
      for (final step in table.steps)
        if (step.rows.where(shown.contains).toList() case final rows
            when rows.isNotEmpty && !rows.contains(leader))
          (points: step.points, rows: rows),
    ];
    final cut = count < table.rows.length;
    final lines = steps.fold(0, (sum, step) => sum + step.rows.length);
    final room =
        (cut ? 418 : 436) - 62 - (leader == null ? 0 : 61) - steps.length * 11;
    final line = lines == 0 ? 0.0 : math.min(38.0, room / lines);
    const ink = Color(0xFF221A00);
    const quietInk = Color(0xFF5A4700);
    return [
      ..._head(1),
      Positioned(
        left: 0,
        right: 0,
        top: 62,
        child: Column(
          children: [
            if (leader != null) ...[
              Container(
                height: 58,
                color: performanceGold,
                padding: const EdgeInsets.only(left: _edge, right: 16),
                child: Row(
                  children: [
                    ConstrainedBox(
                      constraints: const BoxConstraints(minWidth: 60),
                      child: Text(
                        performancePoints(leader.points ?? 0),
                        style: _bold(
                          36,
                          ink,
                        ).copyWith(height: 1, letterSpacing: -1.1),
                      ),
                    ),
                    const SizedBox(width: 12),
                    Container(
                      padding: const EdgeInsets.all(2),
                      decoration: const BoxDecoration(
                        shape: BoxShape.circle,
                        color: ink,
                      ),
                      child: _face(leader, 40),
                    ),
                    const SizedBox(width: 12),
                    ..._flag(leader, 15, 8),
                    Expanded(
                      child: SnugText(
                        [
                          leader.player.title ?? '',
                          leader.name,
                        ].where((text) => text.isNotEmpty).join(' '),
                        minScale: .66,
                        style: _bold(18, ink),
                      ),
                    ),
                    if (leader.player.hasRating && leader.player.score > 0) ...[
                      const SizedBox(width: 8),
                      Text(
                        '${leader.player.score}',
                        style: _medium(15, quietInk),
                      ),
                    ],
                  ],
                ),
              ),
              const SizedBox(height: 3),
            ],
            for (final (index, step) in steps.indexed)
              Container(
                margin: const EdgeInsets.only(bottom: 3),
                padding: const EdgeInsets.symmetric(vertical: 4),
                color: Color.alphaBlend(
                  Colors.white.withValues(
                    alpha: math.max(.05, .16 - index * .02),
                  ),
                  _ground,
                ),
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Container(
                      width: 78,
                      height: line,
                      padding: const EdgeInsets.only(left: _edge),
                      alignment: Alignment.centerLeft,
                      child: Text(
                        step.points == null
                            ? '–'
                            : performancePoints(step.points!),
                        style: _bold(
                          math.min(23, line * .72),
                        ).copyWith(letterSpacing: -.6, height: 1.1),
                      ),
                    ),
                    Expanded(
                      child: Column(
                        children: [
                          for (final row in step.rows)
                            SizedBox(
                              height: line,
                              child: _line(row, math.min(14.5, line * .56)),
                            ),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
          ],
        ),
      ),
      if (cut) _foot('Top $count of ${table.rows.length} players'),
    ];
  }

  /// Place, flag and name on one line; [end] stands at its end.
  Widget _line(
    StandingsStepRow row,
    double size, {
    Widget? face,
    String? end,
  }) => Padding(
    padding: const EdgeInsets.only(right: _edge),
    child: Row(
      children: [
        StandingsPlaceMark(row.place, width: 32, size: math.min(12.5, size)),
        const SizedBox(width: 8),
        if (face != null) ...[face, const SizedBox(width: 9)],
        ..._flag(row, size * .92, 8),
        Expanded(
          child: PerformanceName(
            title: row.player.title,
            name: row.name,
            rating: row.player.hasRating ? row.player.score : null,
            ratingGivesWay: true,
            minScale: .66,
            style: _text(size, FontWeight.w600, Colors.white),
          ),
        ),
        if (end != null) ...[
          const SizedBox(width: 8),
          Text(end, style: _bold(size + .5)),
        ],
      ],
    ),
  );

  // ---- one country ----------------------------------------------------

  List<Widget> _country(BuildContext context) {
    final country = this.country!;
    final rows = country.rows;
    final best = rows.first;
    final count = rows.length <= 9 ? rows.length : 8;
    final cut = count < rows.length;
    final line = math.min(48.0, ((cut ? 416 : 438) - 136) / count);
    return [
      ..._head(best.place),
      _at(
        63,
        58,
        Row(
          children: [
            SizedBox(
              width: 62,
              height: 44,
              child: ClipRRect(
                borderRadius: BorderRadius.circular(6),
                child: FederationFlag.contained(
                  federation: country.federation,
                  width: 62,
                  height: 44,
                ),
              ),
            ),
            const SizedBox(width: 14),
            Expanded(child: _say(story.country(country), best.place, size: 22)),
          ],
        ),
      ),
      if (count < 4)
        ..._people(rows)
      else
        Positioned(
          left: 0,
          right: 0,
          top: 134,
          child: Column(
            children: [
              for (final row in rows.take(count))
                Container(
                  height: line,
                  padding: const EdgeInsets.only(left: _edge),
                  decoration: _rule,
                  child: _line(
                    row,
                    line > 40 ? 16 : 14.5,
                    face: line > 32
                        ? _face(row, math.min(34, line - 10), small: true)
                        : null,
                    end: row.points == null
                        ? ''
                        : performancePoints(row.points!),
                  ),
                ),
            ],
          ),
        ),
      if (cut) _foot('and ${rows.length - count} more from ${country.name}'),
    ];
  }

  static const _rule = BoxDecoration(
    border: Border(top: BorderSide(color: Color(0x1AFFFFFF))),
  );

  // ---- the reader's players -------------------------------------------

  List<Widget> _favorites(BuildContext context) {
    final rows = story.favorites;
    return [
      ..._head(rows.first.place),
      _at(63, 60, _say(story.favoritesLine, rows.first.place)),
      ..._people(rows.take(5).toList(), more: math.max(0, rows.length - 5)),
    ];
  }

  // ---- a few people, with their photos ---------------------------------

  List<Widget> _people(List<StandingsStepRow> rows, {int more = 0}) {
    if (rows.length == 1) return _alone(rows.single);
    final height = math.min(
      154.0,
      ((more > 0 ? 416 : 442) - 134) / rows.length,
    );
    return [
      Positioned(
        left: 0,
        right: 0,
        top: 134,
        child: Column(children: [for (final row in rows) _person(row, height)]),
      ),
      if (more > 0) _foot('and $more more'),
    ];
  }

  static String _points(StandingsStepRow row) => row.points == null
      ? ''
      : '${performancePoints(row.points!)} '
            '${row.points == 1 ? 'point' : 'points'}';

  /// A photo, the place, and what the player did.
  Widget _person(StandingsStepRow row, double height) {
    // Two of them have the room of three.
    final large = height > 120;
    return Container(
      height: height,
      padding: const EdgeInsets.symmetric(horizontal: _edge),
      decoration: _rule,
      child: Row(
        children: [
          _face(row, large ? 112 : math.min(66, height - 16)),
          SizedBox(width: large ? 18 : 14),
          Expanded(
            child: Column(
              mainAxisAlignment: MainAxisAlignment.center,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                if (large) ...[
                  Text(
                    [
                      storyPlace(row.place),
                      _points(row),
                    ].where((text) => text.isNotEmpty).join(', '),
                    style: _bold(
                      22,
                      _tone(row.place),
                    ).copyWith(letterSpacing: -.4),
                  ),
                  const SizedBox(height: 5),
                ],
                Row(
                  children: [
                    ..._flag(row, large ? 15 : 14, 8),
                    Flexible(
                      child: SnugText(
                        row.name,
                        minScale: .66,
                        style: _bold(large ? 20 : 17),
                      ),
                    ),
                  ],
                ),
                if (story.line(row) case final line when line.isNotEmpty) ...[
                  SizedBox(height: large ? 5 : 3),
                  SnugText(
                    line,
                    minScale: .76,
                    style: _medium(large ? 14 : 13, _quiet),
                  ),
                ],
              ],
            ),
          ),
          if (!large) ...[
            const SizedBox(width: 12),
            Column(
              mainAxisAlignment: MainAxisAlignment.center,
              crossAxisAlignment: CrossAxisAlignment.end,
              children: [
                Text(
                  storyPlace(row.place),
                  style: _bold(
                    22,
                    _tone(row.place),
                  ).copyWith(letterSpacing: -.4),
                ),
                if (row.points != null)
                  Text(_points(row), style: _medium(12.5, _quiet)),
              ],
            ),
          ],
        ],
      ),
    );
  }

  /// One player alone stands on a step of their own.
  List<Widget> _alone(StandingsStepRow row) {
    final medal = switch (row.place) {
      1 => (performanceGold, const Color(0xFF221A00)),
      2 => (performanceSilver, const Color(0xFF12181D)),
      3 => (performanceBronze, const Color(0xFF231000)),
      _ => (const Color(0xFF2E2E32), Colors.white),
    };
    final (fill, ink) = medal;
    final quiet = ink.withValues(alpha: .7);
    final line = story.line(row);
    return [
      Positioned(
        left: 86,
        width: 188,
        bottom: 104,
        height: 206,
        child: ClipRRect(
          borderRadius: const BorderRadius.vertical(top: Radius.circular(14)),
          child: photos[row] == null
              ? StandingsPhotoFlag(row.player.countryCode, height: 52)
              : Image(
                  image: photos[row]!,
                  fit: BoxFit.cover,
                  filterQuality: FilterQuality.medium,
                  alignment: const Alignment(0, -.8),
                ),
        ),
      ),
      Positioned(
        left: 0,
        right: 0,
        bottom: 0,
        height: 104,
        child: ColoredBox(
          color: fill,
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: _edge),
            child: Row(
              children: [
                Text(
                  storyPlace(row.place),
                  style: _bold(40, ink).copyWith(letterSpacing: -1),
                ),
                const SizedBox(width: 18),
                Expanded(
                  child: Column(
                    mainAxisAlignment: MainAxisAlignment.center,
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        children: [
                          ..._flag(row, 15, 8),
                          Flexible(
                            child: SnugText(
                              row.name,
                              minScale: .66,
                              style: _bold(20, ink),
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 4),
                      SnugText(
                        [
                          _points(row),
                          line,
                        ].where((text) => text.isNotEmpty).join('. '),
                        minScale: .76,
                        style: _medium(14, quiet),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    ];
  }
}
