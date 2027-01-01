import 'package:chessever2/screens/favorites/story/favorite_story.dart'
    show StoryPlayer, storyPlace;
import 'package:chessever2/screens/favorites/story/story_text.dart'
    show SnugText;
import 'package:chessever2/screens/standings/performance/performance_look.dart';
import 'package:chessever2/screens/standings/performance/performance_story.dart'
    show performancePoints;
import 'package:chessever2/screens/standings/steps/standings_steps.dart';
import 'package:chessever2/theme/app_colors.dart';
import 'package:chessever2/utils/app_typography.dart';
import 'package:chessever2/widgets/federation_flag.dart';
import 'package:flutter/material.dart';

/// The hearts on the podium's bright blocks.
const standingsHeartOnColor = Color(0xFFC01622);

/// The measures of a podium, for places 1, 2 and 3.
@immutable
class StandingsPodiumSize {
  const StandingsPodiumSize({
    required this.photos,
    required this.blocks,
    required this.score,
    required this.scores,
    required this.name,
    required this.names,
    required this.top,
    required this.edge,
  });

  final List<double> photos;
  final List<double> blocks;

  /// Type sizes: first place, then the two beside it.
  final double score;
  final double scores;
  final double name;
  final double names;

  /// Above the score.
  final double top;

  /// From the screen's edge to second place's score.
  final double edge;

  double get height => photos.first + blocks.first;
}

/// Opens the menu of [row], which rises from [context] under the copy of it
/// that [lifted] makes.
typedef StandingsRowMenu =
    void Function(
      BuildContext context,
      StandingsStepRow row,
      WidgetBuilder lifted,
    );

/// The first three with their photos, second to the left of first. It fills
/// its width, and its foot is the first step of what stands under it.
class StandingsPodium extends StatelessWidget {
  const StandingsPodium({
    super.key,
    required this.rows,
    required this.size,
    required this.photo,
    this.isFavorite,
    this.showTiebreaks = false,
    this.onTap,
    this.onLongPress,
  });

  /// At least three; the first three stand on it.
  final List<StandingsStepRow> rows;
  final StandingsPodiumSize size;
  final Widget Function(StandingsStepRow row, double height) photo;
  final bool Function(StandingsStepRow row)? isFavorite;
  final bool showTiebreaks;
  final void Function(BuildContext context, StandingsStepRow row)? onTap;
  final StandingsRowMenu? onLongPress;

  static const _gap = 3.0;

  @override
  Widget build(BuildContext context) => SizedBox(
    height: size.height,
    child: Row(
      crossAxisAlignment: CrossAxisAlignment.end,
      children: [
        Expanded(flex: 100, child: _place(1)),
        const SizedBox(width: _gap),
        Expanded(flex: 118, child: _place(0)),
        const SizedBox(width: _gap),
        Expanded(flex: 100, child: _place(2)),
      ],
    ),
  );

  Widget _place(int index) => Builder(
    builder: (context) {
      final row = rows[index];
      final block = _block(context, index);
      if (onTap == null) return block;
      return Semantics(
        button: true,
        label: standingsRowLabel(row, favorite: isFavorite?.call(row) ?? false),
        excludeSemantics: true,
        onTap: () => onTap!(context, row),
        child: GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTap: () => onTap!(context, row),
          onLongPress: onLongPress == null
              ? null
              : () => onLongPress!(
                  context,
                  row,
                  (context) => ClipRRect(
                    borderRadius: BorderRadius.circular(14),
                    child: _block(context, index),
                  ),
                ),
          child: block,
        ),
      );
    },
  );

  Widget _block(BuildContext context, int index) {
    final row = rows[index];
    // Two who share first place are both gold.
    final (fill, ink) =
        performancePlaceColors(context, row.place) ??
        performancePlaceColors(context, index + 1)!;
    final first = index == 0;
    final favorite = isFavorite?.call(row) ?? false;
    const corner = Radius.circular(14);
    final bold = AppTypography.textXlBold.copyWith(
      color: ink,
      height: 1.1,
      letterSpacing: 0,
      fontFeatures: const [FontFeature.tabularFigures()],
    );
    final score = row.points == null ? '–' : performancePoints(row.points!);
    final settled = showTiebreaks ? row.tiebreak : null;
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        ClipRRect(
          borderRadius: BorderRadius.only(
            topLeft: index == 1 ? Radius.zero : corner,
            topRight: index == 2 ? Radius.zero : corner,
          ),
          child: SizedBox(
            height: size.photos[index],
            child: photo(row, size.photos[index]),
          ),
        ),
        Container(
          height: size.blocks[index],
          color: fill,
          padding: EdgeInsets.fromLTRB(
            index == 1 ? size.edge : size.edge * .75,
            size.top,
            size.edge * .6,
            0,
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                crossAxisAlignment: CrossAxisAlignment.baseline,
                textBaseline: TextBaseline.alphabetic,
                children: [
                  Expanded(
                    child: Text(
                      score,
                      maxLines: 1,
                      softWrap: false,
                      style: bold.copyWith(
                        fontSize: first ? size.score : size.scores,
                        letterSpacing: -.7,
                      ),
                    ),
                  ),
                  if (settled != null)
                    Text(
                      settled,
                      maxLines: 1,
                      softWrap: false,
                      style: bold.copyWith(
                        fontSize: size.names * .92,
                        fontWeight: FontWeight.w600,
                        color: ink.withValues(alpha: .72),
                      ),
                    ),
                ],
              ),
              SizedBox(height: first ? 1.5 : 0),
              Row(
                children: [
                  if (FederationFlag.hasVisibleFlag(
                    row.player.countryCode,
                  )) ...[
                    PerformanceFlag(
                      row.player.countryCode,
                      height: (first ? size.name : size.names) * .88,
                    ),
                    const SizedBox(width: 6),
                  ],
                  Flexible(
                    child: SnugText(
                      row.name,
                      minScale: .66,
                      style: bold.copyWith(
                        fontSize: first ? size.name : size.names,
                        height: 1.3,
                      ),
                    ),
                  ),
                  if (favorite) ...[
                    const SizedBox(width: 5),
                    Icon(
                      Icons.favorite_rounded,
                      size: (first ? size.name : size.names) * .92,
                      color: standingsHeartOnColor,
                    ),
                  ],
                ],
              ),
            ],
          ),
        ),
      ],
    );
  }
}

/// What a screen reader says of one player of the table.
String standingsRowLabel(StandingsStepRow row, {required bool favorite}) => [
  storyPlace(row.place),
  if ((row.player.title ?? '').isNotEmpty) row.player.title!,
  StoryPlayer(
    fideId: row.player.fideId,
    name: row.player.name,
    federation: row.player.countryCode,
  ).fullName,
  if (row.points != null)
    '${performancePoints(row.points!)} '
        '${row.points == 1 ? 'point' : 'points'}',
  if (favorite) 'favorite',
].join(', ');

/// A quiet ground with the player's flag, where there is no photo.
class StandingsPhotoFlag extends StatelessWidget {
  const StandingsPhotoFlag(this.federation, {super.key, required this.height});

  final String federation;

  /// Of the flag.
  final double height;

  @override
  Widget build(BuildContext context) => ColoredBox(
    color: context.isLightTheme
        ? context.colors.surfaceRecessed
        : const Color(0xFF2A2A2C),
    child: Center(child: PerformanceFlag(federation, height: height)),
  );
}
