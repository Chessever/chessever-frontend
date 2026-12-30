import 'package:chessever2/screens/learn/scenes/games/games_targets.dart';
import 'package:chessever2/screens/learn/stage/learn_stage.dart';
import 'package:chessever2/screens/standings/performance/performance_event.dart';
import 'package:chessever2/screens/standings/performance/performance_list.dart';
import 'package:chessever2/screens/standings/performance/performance_look.dart';
import 'package:chessever2/screens/standings/performance/performance_story.dart';
import 'package:chessever2/screens/standings/performance/performance_top.dart';
import 'package:chessever2/screens/standings/player_standing_model.dart';
import 'package:chessever2/screens/standings/providers/player_ratings_provider.dart';
import 'package:chessever2/screens/standings/providers/player_utils_provider.dart'
    show formatPlayerDisplayName;
import 'package:chessever2/screens/tour_detail/games_tour/models/games_tour_model.dart';
import 'package:chessever2/screens/tour_detail/player_tour/player_tour_screen.dart';
import 'package:chessever2/theme/app_colors.dart';
import 'package:chessever2/utils/broadcast_custom_scoring.dart';
import 'package:chessever2/utils/responsive_helper.dart';
import 'package:chessever2/utils/svg_asset.dart';
import 'package:chessever2/widgets/svg_widget.dart';
import 'package:flutter/material.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';

/// Standings: the real rows of Hastings 1895's table, its top seven with
/// their final scores. The hand taps the winner, Harry Pillsbury, and his scorecard
/// slides in as the pushed page does: the card's own header, headline, tabs
/// and ratings, and his first four rounds as the real rows.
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

  /// The app bar's height and its leading slot, as the card's [SliverAppBar]
  /// has them.
  static const double barHeight = 48;
  static const double leadingWidth = kToolbarHeight;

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
    const back = Offset(leadingWidth / 2, barHeight / 2);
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

/// The performance card for Pillsbury, assembled from the card's own pieces
/// in its own order.
class _ScorecardPage extends StatelessWidget {
  const _ScorecardPage();

  static const _event = 'Hastings 1895';

  static final _story = () {
    final (name, fed, rating, _) = LearnStandingsScene.table.first;
    PlayerCard card(String name, String fed, int rating) => PlayerCard(
      name: name,
      federation: fed,
      title: '',
      rating: rating,
      countryCode: fed,
      team: null,
    );
    return PerformanceStory(
      player: name,
      playerTitle: null,
      federation: fed,
      games: [
        for (final (i, (opponent, ofed, orating, white, status))
            in LearnStandingsScene.rounds.indexed)
          PerformanceGame(
            index: i,
            game: GamesTourModel(
              gameId: 'learn-hastings-${i + 1}',
              whitePlayer: white
                  ? card(name, fed, rating)
                  : card(opponent, ofed, orating),
              blackPlayer: white
                  ? card(opponent, ofed, orating)
                  : card(name, fed, rating),
              whiteTimeDisplay: '',
              blackTimeDisplay: '',
              whiteClockCentiseconds: 0,
              blackClockCentiseconds: 0,
              gameStatus: status,
              roundId: 'round-${i + 1}',
              tourId: 'learn-hastings',
            ),
            isWhite: white,
            label: standardResultLabelForSide(status, isWhite: white) ?? '-',
            score: standardResultValueForSide(status, isWhite: white),
            unplayed: false,
            myRating: rating,
            opponentRating: orating,
            round: i + 1,
          ),
      ],
      event: PerformanceEvent(
        kind: PerformanceEventKind.places,
        name: _event,
        finished: true,
        table: [
          PerformanceEntry(
            key: name,
            name: name,
            rating: rating,
            place: 1,
            seed: 1,
            points: 16.5,
            surplus: 0,
            placeAfter: const [],
            pointsAfter: const [],
          ),
        ],
      ),
      // His event score. The rating change stays empty: no rating list of
      // the time rated these games, and the Edo figures are estimates made
      // since.
      score: 16.5,
      scoreGames: 21,
      performance: null,
      ratingDiff: null,
      rating: rating,
    );
  }();

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final (name, fed, _, _) = LearnStandingsScene.table.first;
    final tone = _story.tone;
    final tabs = PerformanceTabsHeader(
      tabs: const [
        PerformanceTab.rating,
        PerformanceTab.place,
        PerformanceTab.games,
      ],
      tone: tone,
      of: (_) => _story,
      tab: PerformanceTab.rating,
      onSelect: (_) {},
      extent: PerformanceTabsHeader.extentFor(context),
      under: colors.background,
    );
    final actions = PerformanceActions(
      openGame: (_) {},
      openOpponent: (_) {},
      shareGame: (_) {},
    );
    return ColoredBox(
      color: colors.background,
      // A larger text size makes the page longer than the stage: it runs on
      // below, as the real page scrolls.
      child: SingleChildScrollView(
        physics: const NeverScrollableScrollPhysics(),
        child: DecoratedBox(
          decoration: BoxDecoration(
            gradient: LinearGradient(
              begin: Alignment.topCenter,
              end: Alignment.bottomCenter,
              stops: const [0, .8],
              colors: [
                tone.ink(context).withValues(alpha: .22),
                tone.ink(context).withValues(alpha: 0),
              ],
            ),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              // The bar as the card's SliverAppBar lays it out: the back
              // chevron in the leading slot, then the name over the event,
              // the share button and the heart.
              SizedBox(
                height: LearnStandingsScene.barHeight,
                child: Row(
                  children: [
                    SizedBox(
                      width: LearnStandingsScene.leadingWidth,
                      child: Icon(
                        Icons.arrow_back_ios_new_outlined,
                        color: colors.textPrimary,
                        size: 22.ic,
                      ),
                    ),
                    Expanded(
                      child: PerformanceBarTitle(
                        federation: fed,
                        title: null,
                        name: formatPlayerDisplayName(name),
                        event: _event,
                      ),
                    ),
                    SizedBox(
                      width: 48.w,
                      child: Icon(
                        Icons.ios_share_rounded,
                        size: 21.ic,
                        color: colors.textPrimary,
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
              PerformanceHero(
                story: _story,
                // Chigorin, the runner-up, had 16.
                headline: const PerformanceHeadline(
                  ['Won $_event,'],
                  ['half a point ahead of Chigorin'],
                ),
                initials: 'PH',
                loading: false,
              ),
              SizedBox(
                height: tabs.extent,
                child: tabs.build(context, 0, false),
              ),
              PerformanceRatings(
                request: AllRatingsRequest(playerName: name),
                eventPool: 'standard',
                pools: const {},
                selected: null,
                onSelect: (_) {},
              ),
              for (final (i, game) in _story.games.indexed)
                Padding(
                  padding: EdgeInsets.symmetric(horizontal: 16.sp),
                  child: PerformanceGameRow(
                    game: game,
                    number: '${game.round}',
                    actions: actions,
                    first: i == 0,
                    last: i == _story.games.length - 1,
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }
}
