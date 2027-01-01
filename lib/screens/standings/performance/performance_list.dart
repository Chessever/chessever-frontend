import 'package:chessever2/screens/standings/performance/performance_look.dart';
import 'package:chessever2/screens/standings/performance/performance_story.dart';
import 'package:chessever2/screens/standings/providers/player_ratings_provider.dart';
import 'package:chessever2/theme/app_colors.dart';
import 'package:chessever2/utils/app_typography.dart';
import 'package:chessever2/utils/png_asset.dart';
import 'package:chessever2/utils/online_ratings.dart';
import 'package:chessever2/utils/responsive_helper.dart';
import 'package:chessever2/utils/text_scale.dart';
import 'package:chessever2/widgets/time_control_glyph.dart';
import 'package:flutter/material.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';

/// The three FIDE ratings on one line, the event's own one said in words.
///
/// An event of several time controls uses the line as a filter: a tap shows
/// the games and the numbers of that one alone.
class PerformanceRatings extends ConsumerWidget {
  const PerformanceRatings({
    super.key,
    required this.request,
    required this.eventPool,
    required this.pools,
    required this.selected,
    required this.onSelect,
    this.onTap,
    this.expectFilter = false,
    this.online,
  });

  static const names = [
    ('standard', 'Classical', PngAsset.classicalIcon),
    ('rapid', 'Rapid', PngAsset.rapidIcon),
    ('blitz', 'Blitz', PngAsset.blitzIcon),
  ];

  final AllRatingsRequest request;

  /// The one time control of the event, when it has only one.
  final String? eventPool;

  /// What can be filtered; empty when there is nothing to filter.
  final Set<String> pools;
  final String? selected;
  final ValueChanged<String> onSelect;

  /// Where there is nothing to filter, the ratings open the profile.
  final VoidCallback? onTap;

  /// Reserves filter padding and caption height on Combined events before all
  /// time-control catalogs finish loading so the row does not jump.
  final bool expectFilter;

  /// The player's chess.com rating through a chess.com event: the only one
  /// that says anything there.
  final OnlineRatingRun? online;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    if (online case final run?) return _OnlineRating(run: run, onTap: onTap);
    final ratings = ref.watch(allRatingsProvider(request));
    final colors = context.colors;
    final filter = pools.isNotEmpty;
    final reserveCaption = filter || expectFilter;
    return CappedTextScale(
      maxScale: 1.15,
      child: Builder(
        builder: (context) => Padding(
          padding: EdgeInsets.symmetric(
            horizontal: performanceGutter,
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              SizedBox(
                height: context.textExtent(48.sp),
                child: Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    for (final (pool, word, icon) in names)
                      () {
                        final on = filter
                            ? selected == pool
                            : eventPool == pool;
                        final can = !filter || pools.contains(pool);
                        final value = ratings.valueOrNull?.getRating(pool);
                        final ink = on || (filter && can && selected == null)
                            ? colors.textPrimary
                            : colors.textSecondary;
                        return Semantics(
                          button: can,
                          selected: on,
                          label: '$word ${value ?? 'no rating'}',
                          excludeSemantics: true,
                          child: GestureDetector(
                            behavior: HitTestBehavior.opaque,
                            onTap: filter
                                ? (can ? () => onSelect(pool) : null)
                                : onTap,
                            child: Container(
                              height: filter ? 36.sp : double.infinity,
                              padding: EdgeInsets.symmetric(
                                horizontal: filter ? 10.sp : 0,
                              ),
                              decoration: !filter || !can
                                  ? null
                                  : BoxDecoration(
                                      color: on
                                          ? colors.surfaceElevated
                                          : colors.surface,
                                      borderRadius: BorderRadius.circular(
                                        18.br,
                                      ),
                                      border: Border.all(
                                        color: on
                                            ? colors.accentText
                                            : Colors.transparent,
                                        width: 1.4,
                                      ),
                                    ),
                              child: Row(
                                children: [
                                  TimeControlGlyph(icon, size: 18.sp),
                                  SizedBox(width: 7.sp),
                                  if (on)
                                    Text(
                                      '$word ',
                                      style: AppTypography.textMdMedium
                                          .copyWith(fontSize: 16.f, color: ink),
                                    ),
                                  if (ratings.isLoading && !ratings.hasValue)
                                    Container(
                                      width: 38.sp,
                                      height: 13.sp,
                                      decoration: BoxDecoration(
                                        color: colors.skeleton,
                                        borderRadius: BorderRadius.circular(4),
                                      ),
                                    )
                                  else
                                    Text(
                                      value == null ? '–' : '$value',
                                      style: AppTypography.textMdBold.copyWith(
                                        fontSize: 16.f,
                                        color: ink,
                                      ),
                                    ),
                                ],
                              ),
                            ),
                          ),
                        );
                      }(),
                  ],
                ),
              ),
              if (reserveCaption)
                Padding(
                  padding: EdgeInsets.fromLTRB(4.sp, 4.sp, 4.sp, 12.sp),
                  child: Text(
                    filter
                        ? (selected == null
                              ? '≈ is an estimate over all games. Tap one to see it alone.'
                              : 'Tap it again to see all games.')
                        : ' ',
                    style: AppTypography.textXsMedium.copyWith(
                      fontSize: 13.f,
                      height: 1.3,
                      color: filter ? colors.textSecondary : Colors.transparent,
                    ),
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }
}

/// "Chess.com 3199 → 3209", in the place of the three FIDE ratings.
class _OnlineRating extends StatelessWidget {
  const _OnlineRating({required this.run, required this.onTap});

  final OnlineRatingRun run;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final moved = run.now != run.start;
    return CappedTextScale(
      maxScale: 1.15,
      child: Builder(
        builder: (context) => Semantics(
          button: onTap != null,
          label:
              'Chess.com rating ${run.start}'
              '${moved ? ', now ${run.now}' : ''}',
          excludeSemantics: true,
          child: GestureDetector(
            behavior: HitTestBehavior.opaque,
            onTap: onTap,
            child: Padding(
              padding: EdgeInsets.symmetric(horizontal: performanceGutter),
              child: SizedBox(
                height: context.textExtent(48.sp),
                child: Row(
                  children: [
                    TimeControlGlyph(PngAsset.blitzIcon, size: 18.sp),
                    SizedBox(width: 7.sp),
                    Text(
                      'Chess.com ',
                      style: AppTypography.textMdMedium.copyWith(
                        fontSize: 16.f,
                        color: colors.textPrimary,
                      ),
                    ),
                    Text(
                      moved ? '${run.start} → ${run.now}' : '${run.start}',
                      style: AppTypography.textMdBold.copyWith(
                        fontSize: 16.f,
                        color: colors.textPrimary,
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

final _nameFormsWhitespaceRegex = RegExp(r'\s+');

/// The ways to say a name that is too long for its row, longest first:
/// "Shogdzhiev, Roman", "Shogdzhiev, R.", "Shogdzhiev".
List<String> performanceNameForms(PerformanceGame game) {
  if (game.pairName case final pair?) return [pair];
  final name = game.opponent.name.trim();
  final comma = name.indexOf(',');
  if (comma <= 0) return [name, game.surname];
  final last = name.substring(0, comma).trim();
  final first = name.substring(comma + 1).trim();
  if (first.isEmpty) return [last];
  final short = [
    for (final part in first.split(_nameFormsWhitespaceRegex))
      part.length > 2 ? '${part[0]}.' : part,
  ].join(' ');
  return ['$last, $first', '$last, $short', last];
}

/// One game of the list: the round, the opponent, what it did to the rating
/// and the result.
class PerformanceGameRow extends StatelessWidget {
  const PerformanceGameRow({
    super.key,
    required this.game,
    required this.number,
    required this.actions,
    this.first = false,
    this.last = false,
  });

  final PerformanceGame game;
  final String number;
  final PerformanceActions actions;

  /// The ends of a group are rounded; between two rows runs a line.
  final bool first;
  final bool last;

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final change = game.ratingChange;
    final whole = change?.round() ?? 0;
    final style = AppTypography.textMdBold.copyWith(
      fontSize: 16.f,
      color: colors.textPrimary,
    );
    final radius = Radius.circular(14.br);
    final title = game.opponent.title;
    return CappedTextScale(
      maxScale: 1.2,
      child: Builder(
        builder: (context) => Material(
          color: colors.surface,
          borderRadius: BorderRadius.vertical(
            top: first ? radius : Radius.zero,
            bottom: last ? radius : Radius.zero,
          ),
          clipBehavior: first || last ? Clip.antiAlias : Clip.none,
          child: InkWell(
            onTap: () => actions.openGame(game),
            child: Container(
              height: context.textExtent(46.sp),
              padding: EdgeInsets.only(left: 6.sp, right: 10.sp),
              foregroundDecoration: last
                  ? null
                  : BoxDecoration(
                      border: Border(
                        bottom: BorderSide(color: colors.divider, width: .7),
                      ),
                    ),
              child: Row(
                children: [
                  SizedBox(
                    width: 28.sp,
                    child: FittedBox(
                      fit: BoxFit.scaleDown,
                      child: Text(
                        number,
                        style: AppTypography.textSmMedium.copyWith(
                          fontSize: 14.f,
                          color: colors.textSecondary,
                        ),
                      ),
                    ),
                  ),
                  SizedBox(width: 3.sp),
                  PerformanceFlag(game.opponent.countryCode, height: 14.sp),
                  SizedBox(width: 8.sp),
                  Expanded(
                    child: Semantics(
                      button: true,
                      child: GestureDetector(
                        behavior: HitTestBehavior.opaque,
                        onTap: () => actions.openOpponent(game.opponent),
                        child: SizedBox(
                          height: double.infinity,
                          child: Align(
                            alignment: Alignment.centerLeft,
                            child: () {
                              final forms = performanceNameForms(game);
                              return PerformanceName(
                                title: title,
                                name: forms.first,
                                candidates: forms,
                                minScale: .72,
                                style: style,
                              );
                            }(),
                          ),
                        ),
                      ),
                    ),
                  ),
                  SizedBox(width: 6.sp),
                  Text(
                    game.opponentRating > 0 ? '${game.opponentRating}' : '',
                    style: AppTypography.textSmMedium.copyWith(
                      fontSize: 15.f,
                      color: colors.textPrimary.withValues(alpha: .7),
                      fontFeatures: const [FontFeature.tabularFigures()],
                    ),
                  ),
                  SizedBox(
                    width: 34.sp,
                    child: Padding(
                      padding: EdgeInsets.only(left: 6.sp),
                      child: FittedBox(
                        fit: BoxFit.scaleDown,
                        alignment: Alignment.centerLeft,
                        child: Text(
                          change == null
                              ? ''
                              : whole == 0
                              ? '0'
                              : performanceSigned(whole.toDouble()),
                          style: AppTypography.textXsMedium.copyWith(
                            fontSize: 13.f,
                            fontFeatures: const [FontFeature.tabularFigures()],
                            color: whole == 0
                                ? colors.textSecondary
                                : whole > 0
                                ? colors.success
                                : colors.danger,
                          ),
                        ),
                      ),
                    ),
                  ),
                  SizedBox(width: 6.sp),
                  PerformanceDisc(game, size: 28.sp),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// The games as a list, in groups when the event has stages.
class PerformanceList extends StatelessWidget {
  const PerformanceList({
    super.key,
    required this.story,
    required this.actions,
    required this.stageOf,
    required this.menu,
  });

  final PerformanceStory story;
  final PerformanceActions actions;

  /// The stage a game belongs to, where several are shown together.
  final String? Function(PerformanceGame game) stageOf;

  /// Wraps a row in its long-press menu; [lifted] is the row on its own.
  final Widget Function(PerformanceGame game, Widget row, WidgetBuilder lifted)
  menu;

  @override
  Widget build(BuildContext context) {
    // A knockout goes match by match, every match with its own numbers. Games
    // that were not needed any more are left out, as in the Stage tab.
    final stages = <PerformanceGame, (String, int)>{};
    final rest = {...story.games};
    if (story.isKnockout) {
      for (final match in story.matches) {
        var number = 0;
        for (final game in match.games) {
          rest.remove(game);
          if (match.won != null && game.score == null && !game.isPlaying) {
            continue;
          }
          stages[game] = (match.stage, ++number);
        }
      }
    }
    // A group stage before the first match, or a game no match claims.
    final start = stages.keys.firstOrNull?.index ?? 0;
    final games = [
      for (final game in rest)
        if (stages.isEmpty || game.index < start) game,
      ...stages.keys,
      for (final game in rest)
        if (stages.isNotEmpty && game.index > start) game,
    ];
    final heads = List<String?>.generate(
      games.length,
      (index) => stages[games[index]]?.$1 ?? stageOf(games[index]),
      growable: false,
    );
    final groups = List<Object?>.generate(
      games.length,
      (index) => story.isKnockout
          ? (heads[index], games[index].opponent.name)
          : heads[index],
      growable: false,
    );
    return SliverList.builder(
      itemCount: games.length,
      itemBuilder: (context, index) {
        final game = games[index];
        final first = index == 0 || groups[index] != groups[index - 1];
        final last =
            index == games.length - 1 || groups[index] != groups[index + 1];
        final number =
            '${stages[game]?.$2 ?? (story.isTeams || !story.allGames ? null : game.round) ?? index + 1}';
        Widget row({bool whole = false}) => PerformanceGameRow(
          game: game,
          number: number,
          actions: actions,
          first: whole || first,
          last: whole || last,
        );
        final title = first ? heads[index] : null;
        return Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: performanceColumn),
            child: Padding(
              padding: EdgeInsets.symmetric(horizontal: performanceGutter),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  if (title != null && title.isNotEmpty)
                    Padding(
                      padding: EdgeInsets.fromLTRB(
                        4.sp,
                        index == 0 ? 2.sp : 18.sp,
                        4.sp,
                        8.sp,
                      ),
                      child: Text(
                        title,
                        style: AppTypography.textSmMedium.copyWith(
                          color: context.colors.textSecondary,
                        ),
                      ),
                    ),
                  menu(game, row(), (context) => row(whole: true)),
                ],
              ),
            ),
          ),
        );
      },
    );
  }
}
