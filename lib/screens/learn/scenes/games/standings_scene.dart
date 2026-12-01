import 'package:chessever2/screens/learn/scenes/games/games_targets.dart';
import 'package:chessever2/screens/learn/stage/learn_stage.dart';
import 'package:chessever2/screens/player_profile/widgets/performance_stats_row.dart';
import 'package:chessever2/screens/standings/player_standing_model.dart';
import 'package:chessever2/screens/standings/providers/player_ratings_provider.dart';
import 'package:chessever2/screens/standings/score_card_screen.dart';
import 'package:chessever2/screens/standings/widget/scoreboard_card_widget.dart';
import 'package:chessever2/screens/tour_detail/games_tour/models/games_tour_model.dart';
import 'package:chessever2/screens/tour_detail/player_tour/player_tour_screen.dart';
import 'package:chessever2/theme/app_colors.dart';
import 'package:chessever2/utils/broadcast_custom_scoring.dart';
import 'package:chessever2/utils/png_asset.dart';
import 'package:chessever2/utils/responsive_helper.dart';
import 'package:chessever2/utils/svg_asset.dart';
import 'package:chessever2/widgets/player_initials_avatar.dart';
import 'package:chessever2/widgets/svg_widget.dart';
import 'package:flutter/material.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';

/// Standings: the real rows of Hastings 1895's table, its top seven with
/// their final scores. The hand taps the winner, Harry Pillsbury, and his scorecard
/// slides in as the pushed page does: the scorecard's own header, rating
/// boxes and score, and his first four rounds as the real scorecard rows.
/// The hand taps back and the table returns.
///
/// Ratings are the Edo historical estimates for the event (edochess.ca); no
/// rating change is shown, since none was ever published.
class LearnStandingsScene extends LearnLiveScene {
  LearnStandingsScene();

  /// (name, federation, Edo rating, final score), as the table ranks them.
  static const List<(String, String, int, String)> table = [
    ('Pillsbury, Harry', 'USA', 2608, '16.5 / 21'),
    ('Chigorin, Mikhail', 'RUS', 2645, '16 / 21'),
    ('Lasker, Emanuel', 'GER', 2711, '15.5 / 21'),
    ('Tarrasch, Siegbert', 'GER', 2653, '14 / 21'),
    ('Steinitz, William', 'USA', 2614, '13 / 21'),
    ('Schiffers, Emanuel', 'RUS', 2531, '12 / 21'),
    // Level with Teichmann on 11.5; the table lists him first.
    ('von Bardeleben, Curt', 'GER', 2537, '11.5 / 21'),
  ];

  /// Pillsbury's rounds 1 to 4: (opponent, federation, Edo rating, played
  /// white, result).
  static const List<(String, String, int, bool, GameStatus)> rounds = [
    ('Chigorin, Mikhail', 'RUS', 2645, false, GameStatus.whiteWins),
    ('Tarrasch, Siegbert', 'GER', 2653, true, GameStatus.whiteWins),
    ('Marco, Georg', 'AUT', 2497, true, GameStatus.draw),
    // FIDE files English players under ENG, which the app flags.
    ('Pollock, William', 'ENG', 2367, true, GameStatus.whiteWins),
  ];

  @override
  late final List<Override> overrides = [
    allRatingsProvider.overrideWith(
      (ref, request) => const AllRatingsResult(standard: 2608),
    ),
  ];

  @override
  double canvasHeight(double width) => width * 1.22;

  @override
  Alignment get focus => Alignment.topCenter;

  @override
  double get stillAt => 0.56;

  /// The scorecard's page over the table: in after the tap, out after back.
  static double shown(double t) =>
      learnSpan(t, 0.2, 0.36, curve: Curves.easeOutCubic) *
      (1 - learnSpan(t, 0.8, 0.92, curve: Curves.easeInOutCubic));

  /// The app bar's height, as the scorecard's [SliverAppBar] has it.
  static const double barHeight = kToolbarHeight;

  final GamesTargetSets _sets = GamesTargetSets();

  @override
  Widget build(BuildContext context, LearnSceneDriver driver) =>
      GamesTargetsHost(
        sets: _sets,
        builder: (context, targets) =>
            _StandingsStage(driver: driver, targets: targets),
      );

  @override
  LearnHand hand(double t, LearnFinder find) {
    final size = find.canvas;
    if (size.isEmpty) return LearnHand.none;
    final first = _sets.rect(find, 'row');
    if (first == null) return LearnHand.none;
    // The first row: its middle, on the name.
    final row = Offset(first.left + first.width * 0.45, first.center.dy);
    // The scorecard's back chevron, in the bar's leading slot (the page is
    // in place by then).
    const back = Offset(barHeight / 2, barHeight / 2);
    final touch =
        LearnHands.tap(t, row, press: 0.14, leave: 0.24) ??
        LearnHands.tap(t, back, press: 0.76, leave: 0.84);
    return LearnHand([?touch]);
  }
}

class _StandingsStage extends StatefulWidget {
  const _StandingsStage({required this.driver, required this.targets});

  final LearnSceneDriver driver;
  final GamesTargets targets;

  @override
  State<_StandingsStage> createState() => _StandingsStageState();
}

class _StandingsStageState extends State<_StandingsStage> {
  late final LearnFollow _shown = LearnFollow(
    widget.driver.t,
    LearnStandingsScene.shown,
  );

  @override
  void dispose() {
    _shown.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final table = ListView(
      physics: const NeverScrollableScrollPhysics(),
      padding: EdgeInsets.only(top: 8.sp),
      children: [
        for (final (i, (name, fed, rating, score))
            in LearnStandingsScene.table.indexed)
          StandingsPlayerRow(
            key: i == 0 ? widget.targets['row'] : null,
            player: PlayerStandingModel(
              countryCode: fed,
              name: name,
              score: rating,
              scoreChange: 0,
              hasRatingDiff: false,
              matchScore: score,
              overallRank: i + 1,
            ),
            favorites: const [],
          ),
      ],
    );

    return ColoredBox(
      color: context.colors.background,
      child: Stack(
        fit: StackFit.expand,
        children: [
          // The table drifts a little left under the page, as a pushed
          // route's parallax does.
          AnimatedBuilder(
            animation: _shown,
            builder: (context, child) => FractionalTranslation(
              translation: Offset(-0.3 * _shown.value, 0),
              child: child,
            ),
            child: RepaintBoundary(child: table),
          ),
          AnimatedBuilder(
            animation: _shown,
            builder: (context, child) {
              final shown = _shown.value;
              if (shown <= 0) return const SizedBox.shrink();
              return FractionalTranslation(
                translation: Offset(1 - shown, 0),
                child: child,
              );
            },
            child: const RepaintBoundary(child: _ScorecardPage()),
          ),
        ],
      ),
    );
  }
}

/// The scorecard's page for Pillsbury, assembled from the scorecard's own
/// pieces in its own order.
class _ScorecardPage extends StatelessWidget {
  const _ScorecardPage();

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final pad = ResponsiveHelper.adaptive(phone: 20.sp, tablet: 24.sp);
    final (name, fed, _, _) = LearnStandingsScene.table.first;
    final rounds = LearnStandingsScene.rounds;
    return ColoredBox(
      color: colors.background,
      // A larger text size makes the page longer than the stage: it runs on
      // below, as the real page scrolls.
      child: SingleChildScrollView(
        physics: const NeverScrollableScrollPhysics(),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            // The bar as the scorecard's SliverAppBar lays it out: the
            // back chevron in the leading slot, the title 16 after it, and
            // the favourite heart with 8 after it.
            SizedBox(
              height: LearnStandingsScene.barHeight,
              child: Row(
                children: [
                  SizedBox(
                    width: LearnStandingsScene.barHeight,
                    child: Icon(
                      Icons.arrow_back_ios_new_outlined,
                      color: colors.textPrimary,
                      size: 22.ic,
                    ),
                  ),
                  const SizedBox(width: NavigationToolbar.kMiddleSpacing),
                  Expanded(
                    child: ScorecardPlayerHeader(
                      countryCode: 'US',
                      rawCountryCode: fed,
                      title: null,
                      name: name,
                    ),
                  ),
                  Container(
                    width: 48.w,
                    padding: EdgeInsets.all(8.sp),
                    child: SvgWidget(
                      SvgAsset.favouriteIcon2,
                      semanticsLabel: 'Favorite Icon',
                      height: 20.h,
                      width: 20.w,
                    ),
                  ),
                  SizedBox(width: 8.w),
                ],
              ),
            ),
            Padding(
              padding: EdgeInsets.symmetric(horizontal: pad),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  SizedBox(height: 10.h),
                  Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      PlayerInitialsAvatar(
                        initials: 'PH',
                        size: 90.w,
                        borderRadius: 12.br,
                      ),
                      SizedBox(width: 10.w),
                      Expanded(
                        child: IntrinsicHeight(
                          child: Row(
                            children: [
                              for (final (i, (label, type, asset)) in const [
                                (
                                  'Classical',
                                  'standard',
                                  PngAsset.classicalIcon,
                                ),
                                ('Rapid', 'rapid', PngAsset.rapidIcon),
                                ('Blitz', 'blitz', PngAsset.blitzIcon),
                              ].indexed) ...[
                                if (i > 0) SizedBox(width: 6.w),
                                Expanded(
                                  child: ScorecardRatingDisplay(
                                    label: label,
                                    playerName: name,
                                    timeControlType: type,
                                    assetPath: asset,
                                    eventFormat: type == 'standard',
                                  ),
                                ),
                              ],
                            ],
                          ),
                        ),
                      ),
                    ],
                  ),
                  SizedBox(height: 12.h),
                  // His event score. Performance and rating change stay
                  // empty ('-'): no rating list of the time rated these
                  // games, and the Edo figures are estimates made since.
                  PerformanceStatsRow(score: 16.5, totalGames: 21),
                  SizedBox(height: 12.h),
                ],
              ),
            ),
            for (final (i, (opponent, ofed, rating, white, status))
                in rounds.indexed)
              Padding(
                padding: EdgeInsets.symmetric(horizontal: pad),
                child: ScoreboardCardWidget(
                  roundLabel: 'Round ${i + 1}',
                  countryCode: ofed,
                  name: opponent,
                  score: rating,
                  matchScore: standardResultLabelForSide(
                    status,
                    isWhite: white,
                  ),
                  isWhite: white,
                  index: i,
                  isFirst: i == 0,
                  isLast: i == rounds.length - 1,
                  onTap: () {},
                ),
              ),
          ],
        ),
      ),
    );
  }
}
