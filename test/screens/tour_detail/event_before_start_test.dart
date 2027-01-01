import 'package:chessever2/repository/favorites/models/favorite_event.dart';
import 'package:chessever2/repository/supabase/game/games.dart';
import 'package:chessever2/repository/supabase/tour/tour.dart';
import 'package:chessever2/screens/group_event/model/about_tour_model.dart';
import 'package:chessever2/screens/group_event/model/tour_detail_view_model.dart';
import 'package:chessever2/screens/tour_detail/about/event_days.dart';
import 'package:chessever2/screens/tour_detail/about/event_page_provider.dart';
import 'package:chessever2/screens/tour_detail/before_start/event_star_reminder.dart';
import 'package:chessever2/screens/tour_detail/before_start/event_before_start_provider.dart';
import 'package:chessever2/screens/tour_detail/before_start/event_schedule.dart';
import 'package:chessever2/screens/tour_detail/combined/combined_category.dart';
import 'package:chessever2/screens/tour_detail/combined/combined_games_provider.dart';
import 'package:chessever2/screens/tour_detail/games_tour/models/games_app_bar_view_model.dart';
import 'package:chessever2/screens/tour_detail/games_tour/models/games_tour_model.dart';
import 'package:chessever2/screens/tour_detail/games_tour/providers/games_list_view_mode_provider.dart';
import 'package:chessever2/screens/tour_detail/games_tour/providers/games_tour_flattened_layout.dart';
import 'package:chessever2/screens/tour_detail/games_tour/providers/games_tour_provider.dart';
import 'package:chessever2/screens/tour_detail/games_tour/providers/knockout_tournament_state_provider.dart';
import 'package:chessever2/screens/tour_detail/provider/tour_detail_screen_provider.dart';
import 'package:chessever2/utils/event_time_control.dart';
import 'package:chessever2/utils/favorite_alerts.dart';
import 'package:chessever2/utils/responsive_helper.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';

import '../../support/world_rapid_blitz_2026.dart';

const _eventId = 'fide_world_rapid_blitz_championships_2026';

FavoriteEvent _star([Map<String, dynamic> metadata = const {}]) =>
    FavoriteEvent(
      id: 'star',
      userId: 'user',
      eventId: _eventId,
      eventName: kWorldRapidBlitzName,
      metadata: metadata,
      createdAt: DateTime(2026),
      updatedAt: DateTime(2026),
    );

GamesTourModel _game() {
  PlayerCard player(String name) => PlayerCard(
    name: name,
    federation: 'NOR',
    title: 'GM',
    rating: 2750,
    countryCode: 'NOR',
    team: null,
  );
  return GamesTourModel(
    gameId: 'game',
    whitePlayer: player('White'),
    blackPlayer: player('Black'),
    whiteTimeDisplay: '--:--',
    blackTimeDisplay: '--:--',
    whiteClockCentiseconds: 0,
    blackClockCentiseconds: 0,
    gameStatus: GameStatus.ongoing,
    roundId: 'rapid-open-1-30 Round 1',
    tourId: 'rapid-open-1-30',
    lastMoveTime: DateTime.now().toUtc(),
  );
}

const _storageChannels = [
  MethodChannel('com.tekartik.sqflite'),
  MethodChannel('plugins.flutter.io/path_provider'),
];

/// The event's games as they come in: its latest round, then all of them.
class _Rounds extends GamesTourNotifier {
  _Rounds(Ref ref, String tourId) : super(ref: ref, tourId: tourId);

  void show(List<Games> games, {required bool whole}) {
    isCatalogComplete = whole;
    state = AsyncValue.data(games);
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUp(() {
    final messenger =
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    for (final channel in _storageChannels) {
      messenger.setMockMethodCallHandler(
        channel,
        (call) async => throw PlatformException(code: 'unavailable'),
      );
    }
  });
  tearDown(() {
    final messenger =
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    for (final channel in _storageChannels) {
      messenger.setMockMethodCallHandler(channel, null);
    }
  });

  group('in Combined', () {
    ProviderContainer container({
      required bool wholeEvent,
      CombinedRoundSections source = CombinedRoundSections.empty,
      GamesTourFlattenedLayout? layout,
    }) {
      final categories = worldRapidBlitzCategories();
      final result = ProviderContainer(
        overrides: [
          eventBeforeStartProvider.overrideWithValue(
            EventBeforeStart(
              categories: categories,
              selectedTourId: categories.first.tour.id,
              startsAt: DateTime(2026, 12, 26),
              wholeEvent: wholeEvent,
            ),
          ),
          combinedCategorySelectedProvider.overrideWithValue(true),
          combinedGamesPresentationProvider.overrideWithValue(
            CombinedGamesPresentation(
              source: source,
              gamesByRound: const {},
              layout: layout ?? GamesTourFlattenedLayout.empty,
            ),
          ),
        ],
      );
      addTearDown(result.dispose);
      result.listen(eventAwaitsGamesProvider, (_, _) {});
      return result;
    }

    test('the wait ends with the first game of any group', () {
      expect(
        container(wholeEvent: true).read(eventAwaitsGamesProvider),
        isTrue,
      );
      final round = GamesAppBarModel(
        id: 'round',
        name: 'Round 1',
        startsAt: DateTime(2026, 12, 26),
        roundStatus: RoundStatus.upcoming,
      );
      final layout = buildGamesTourFlattenedLayout(
        rounds: [round],
        gamesByRound: {
          'round': [_game()],
        },
        mode: GamesListViewMode.gamesCard,
        matchExpansionState: const {},
        roundExpansionState: const {},
        isKnockoutTournament: false,
        displayMode: GameDisplayMode.all,
      );
      expect(layout.itemCount, greaterThan(0));
      expect(
        container(
          wholeEvent: true,
          layout: layout,
        ).read(eventAwaitsGamesProvider),
        isFalse,
      );
    });

    test('a stage still to come does not hide the running ones', () {
      expect(
        container(wholeEvent: false).read(eventAwaitsGamesProvider),
        isFalse,
      );
    });

    test('nothing is said while the groups load', () {
      expect(
        container(
          wholeEvent: true,
          source: CombinedRoundSections.loading,
        ).read(eventAwaitsGamesProvider),
        isFalse,
      );
    });
  });

  test('Players becomes Standings when play begins, never by loading', () {
    final table = StateProvider((ref) => true);
    final play = StateProvider((ref) => EventPlay.loading);
    ProviderContainer open() {
      final page = ProviderContainer(
        overrides: [
          standingsAreOnlyPlayersProvider.overrideWith(
            (ref) => ref.watch(table),
          ),
          eventPlayProvider.overrideWith((ref, _) => ref.watch(play)),
        ],
      );
      addTearDown(page.dispose);
      page.listen(standingsTabSaysPlayersProvider('tour'), (_, _) {});
      return page;
    }

    bool after(ProviderContainer page, EventPlay known, bool onlyPlayers) {
      page.read(play.notifier).state = known;
      page.read(table.notifier).state = onlyPlayers;
      return page.read(standingsTabSaysPlayersProvider('tour'));
    }

    // An old copy says it has not begun; the server then says it has.
    final loading = open();
    expect(after(loading, EventPlay.unsure, true), isTrue);
    expect(after(loading, EventPlay.begun, false), isTrue);

    final waiting = open();
    expect(after(waiting, EventPlay.unsure, true), isTrue);
    expect(after(waiting, EventPlay.notBegun, true), isTrue);
    // Its hour has passed, but no game is on.
    expect(after(waiting, EventPlay.notBegun, false), isTrue);
    expect(after(waiting, EventPlay.begun, true), isTrue);
    expect(after(waiting, EventPlay.begun, false), isFalse);
    expect(after(waiting, EventPlay.begun, true), isFalse);
  });

  test('a finished event is called Standings from its first round on', () {
    Games game(int round, String white, String black) => Games(
      id: '$round $white',
      roundId: 'round-$round',
      roundSlug: 'round-$round',
      tourId: 'titled',
      tourSlug: 'titled',
      status: '1-0',
      lastMove: 'e2e4',
      players: [
        for (final name in [white, black])
          Player(
            name: name,
            title: 'GM',
            rating: 2600,
            fideId: name.hashCode,
            fed: 'NOR',
            clock: 0,
            team: '',
          ),
      ],
    );
    final last = [game(3, 'A', 'B'), game(3, 'C', 'D')];
    final all = [
      game(1, 'A', 'C'),
      game(1, 'B', 'D'),
      game(2, 'A', 'D'),
      game(2, 'B', 'C'),
      ...last,
    ];

    String? name(ProviderContainer page) =>
        page.read(standingsTabSaysPlayersProvider('titled'))
        ? 'Players'
        : 'Standings';

    for (final (whole, rounds) in [
      // Every game is there in the end, or only its later rounds.
      (all, ['Standings', 'Standings']),
      ([game(2, 'E', 'F'), ...last], ['Standings', 'Players']),
    ]) {
      final page = ProviderContainer(
        overrides: [
          tourDetailScreenProviderOverride(
            TourDetailViewModel(
              aboutTourModel: const AboutTourModel(
                id: 'titled',
                slug: 'titled',
                name: '3+0 Thursday',
                description: '',
                imageUrl: '',
                players: [],
                timeControl: '3',
                date: '',
                location: '',
                websiteUrl: '',
                standingsUrl: '',
                tourUrl: '',
                groupBroadcastId: 'group',
              ),
              liveTourIds: const [],
              tours: [
                TourModel(
                  tour: Tour.virtual(
                    id: 'titled',
                    name: '3+0 Thursday',
                    slug: 'titled',
                    dates: [DateTime.utc(2026), DateTime.utc(2026, 1, 2)],
                    players: const [],
                  ),
                  roundStatus: RoundStatus.completed,
                ),
              ],
            ),
          ),
          eventBeforeStartProvider.overrideWithValue(null),
          combinedCategorySelectedProvider.overrideWithValue(false),
          knockoutTournamentStateProvider.overrideWith(
            (ref, _) => const KnockoutTournamentState.empty(),
          ),
          gamesTourProvider.overrideWith((ref, id) => _Rounds(ref, id)),
        ],
      );
      addTearDown(page.dispose);
      page.listen(standingsTabSaysPlayersProvider('titled'), (_, _) {});
      final rows = page.read(gamesTourProvider('titled').notifier) as _Rounds;
      page.read(eventRoundStartsProvider('titled').notifier).state = {
        for (var i = 1; i <= 3; i++) 'round-$i': DateTime.utc(2026, 1, 1, i),
      };
      rows.show(last, whole: false);
      expect(name(page), rounds.first);
      rows.show(whole, whole: true);
      expect(name(page), rounds.last);
    }
  });

  test('unknown phone permission is not a refusal', () {
    final (:hold, :silent) = resolveStarAlerts(
      star: _star(),
      muted: false,
      permission: null,
      preferences: null,
      kinds: const {TimeControlBucket.blitz},
    );
    expect(hold, StarAlertsHold.none);
    expect(silent, isEmpty);
  });

  test('a star whose own alerts are all off does not claim to notify', () {
    StarAlertsHold hold(EventAlerts alerts) => resolveStarAlerts(
      // The World Rapid & Blitz follows its bell alone.
      star: _star().copyWith(
        eventId: 'ordinary',
        metadata: {kFavoriteAlertsKey: alerts.toJson()},
      ),
      muted: false,
      permission: true,
      preferences: null,
      kinds: const {TimeControlBucket.blitz},
    ).hold;
    expect(
      hold(const EventAlerts(start: false, result: false)),
      StarAlertsHold.choice,
    );
    expect(hold(const EventAlerts(start: false)), StarAlertsHold.none);
    expect(starAlertsNote(const EventAlerts()), 'When each round starts');
    expect(
      starAlertsNote(const EventAlerts(start: false)),
      'When each round ends',
    );
    expect(
      starAlertsNote(
        const EventAlerts(start: false, result: false, reminder: 5),
      ),
      '5 min before each round',
    );
  });

  testWidgets('its days and its name fit a small phone with larger text', (
    tester,
  ) async {
    final friday = DateTime(2027, 1, 8);
    List<EventScheduleDay> days(int count) => [
      for (var i = 0; i < count; i++)
        EventScheduleDay(
          date: DateTime(friday.year, friday.month, friday.day + i),
          kind: TimeControlBucket.classical,
          rounds: [
            EventScheduleRound(
              name: 'Round ${i + 1}',
              startsAt: friday.add(Duration(days: i, hours: 9)),
            ),
          ],
        ),
    ];
    for (final scale in const [1.0, 1.15, 1.3]) {
      for (final (count, height) in const [
        (3, 124.0),
        (3, 150.0),
        (9, 128.0),
      ]) {
        await tester.pumpWidget(
          MaterialApp(
            home: MediaQuery(
              data: MediaQueryData(
                size: const Size(360, 740),
                textScaler: TextScaler.linear(scale),
              ),
              child: Builder(
                builder: (context) {
                  ResponsiveHelper.init(context);
                  return Column(
                    children: [
                      for (final room in const [57.0, 90.0, 130.0])
                        SizedBox(
                          height: room,
                          child: const EventPicture(
                            url: '',
                            name:
                                'German Chess Amateur Championship 2026/2027 - '
                                'Berlin (DSAM) Gruppe G',
                            place: 'Berlin, Germany',
                          ),
                        ),
                      SizedBox(
                        height: height,
                        child: EventDays(
                          days: days(count),
                          picked: null,
                          onPick: (_) {},
                        ),
                      ),
                    ],
                  );
                },
              ),
            ),
          ),
        );
        expect(tester.takeException(), isNull, reason: '$count days, $scale');
      }
    }
  });
}
