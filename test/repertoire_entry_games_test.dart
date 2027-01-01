import 'dart:async';
import 'dart:convert';

import 'package:chessever2/providers/board_settings_provider_new.dart';
import 'package:chessever2/providers/engine_settings_provider.dart';
import 'package:chessever2/repository/authentication/auth_repository.dart';
import 'package:chessever2/repository/authentication/model/app_user.dart';
import 'package:chessever2/repository/authentication/model/auth_state.dart';
import 'package:chessever2/repository/gamebase/gamebase_repository.dart';
import 'package:chessever2/repository/local_storage/local_storage_repository.dart';
import 'package:chessever2/repository/supabase/game/game_repository.dart';
import 'package:chessever2/repository/supabase/game/games.dart';
import 'package:chessever2/revenue_cat_service/subscribe_state.dart';
import 'package:chessever2/screens/my_space/models/space_shortcut.dart';
import 'package:chessever2/screens/my_space/my_repertoire_screen.dart';
import 'package:chessever2/screens/my_space/providers/my_repertoire_provider.dart';
import 'package:chessever2/screens/my_space/providers/repertoire_match.dart';
import 'package:chessever2/screens/my_space/providers/repertoire_positions_provider.dart';
import 'package:chessever2/screens/my_space/providers/repertoire_premium_gate.dart';
import 'package:chessever2/screens/my_space/providers/space_shortcuts_provider.dart';
import 'package:chessever2/screens/tour_detail/games_tour/providers/event_no_spoilers_provider.dart';
import 'package:chessever2/screens/tour_detail/games_tour/providers/own_event_pin.dart';
import 'package:chessever2/services/rewarded_premium/rewarded_access_provider.dart';
import 'package:chessever2/theme/app_theme.dart';
import 'package:chessever2/utils/date_time_provider.dart';
import 'package:chessever2/utils/responsive_helper.dart';
import 'package:chessever2/widgets/game_filter/game_filter_model.dart';
import 'package:chessever2/widgets/search/opening_search_suggestion.dart';
import 'package:chessever2/widgets/segmented_switcher.dart';
import 'package:dartchess/dartchess.dart' show Chess;
import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter/semantics.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

/// Repertoire's Games segment on the cloud feed: one saved opening or
/// position opens its own games, the segment itself the whole repertoire's
/// (positions alone included), a removed entry comes back from its snack,
/// and a server without the position feed leaves a position on Gamebase's
/// list.

const _kingPawn = 'rnbqkbnr/pppppppp/8/8/4P3/8/PPPP1PPP/RNBQKBNR b KQkq - 0 1';

class _Reader extends AuthController {
  _Reader(this.account);
  final String account;

  @override
  Future<AppAuthState> build() async => AppAuthState.authenticated(
    AppUser(id: account, displayName: 'Reader', createdAt: DateTime(2026)),
  );
}

/// Games as cards, one to a row: the layout whose cards carry their own
/// place in the list the board opens with.
class _Settings extends BoardSettingsNotifierNew {
  @override
  Future<BoardSettingsNew> build() async =>
      const BoardSettingsNew(gamesListViewModeIndex: 0);
}

class _NoShortcuts extends SpaceShortcutsNotifier {
  @override
  Future<List<SpaceShortcut>> build() async => const [];
}

class _EngineSettings extends EngineSettingsNotifierNew {
  @override
  Future<EngineSettings> build() async => const EngineSettings();
}

class _NoSpoilers extends EventNoSpoilersController {
  _NoSpoilers({required super.ref, required super.tourId});

  @override
  Future<void> load() async {
    state = const EventNoSpoilersState(isLoading: false);
  }
}

class _FreeSubscription extends SubscriptionNotifier {
  _FreeSubscription() {
    state = SubscriptionState(isLoading: false);
  }
}

/// The cloud feed: records what each read was matched by, and answers one
/// day with a finished and a live game once [games] is on.
class _Feed implements GameRepository {
  final matches = <RepertoireMatch>[];
  final filters = <GameFilter>[];
  bool games = false;
  final today = DateTime.now().toUtc();

  /// Answers as a server without the position RPCs does: by ECO code alone
  /// ([GameRepository.repertoireRpcsMissing]).
  bool ecoOnly = false;

  /// The day's games in place of the finished and the live one, as a
  /// refresh reads them too.
  List<Games>? day;

  /// Every read fails with this while it is set: offline, say.
  Object? failure;

  /// Every read waits for this while it is set: the reads are on the wire.
  Completer<void>? hold;

  /// The day before [today], holding these games, read after it.
  List<Games>? older;
  late final olderDay = today.subtract(const Duration(days: 1));

  /// How many more reads of [older]'s day fail.
  int olderFailures = 0;

  /// Each probe of a Repertoire feed's newest day: true for its Live read.
  final probes = <bool>[];

  Games finished(String id, int rating, {DateTime? on}) =>
      _game(id, live: false, rating: rating, on: on);

  Future<void> _wire() async {
    await hold?.future;
    if (failure case final error?) throw error;
  }

  Games _game(String id, {required bool live, int? rating, DateTime? on}) =>
      Games(
        id: id,
        roundId: 'fixture-round',
        roundSlug: 'fixture-round',
        tourId: 'fixture-tour',
        tourSlug: 'fixture-tour',
        name: id,
        eco: 'B97',
        timeControl: 'classical',
        gameDay: on ?? today,
        lastMoveTime: on ?? today,
        fen: Chess.initial.fen,
        lastMove: 'e2e4',
        status: live ? '*' : '1-0',
        lastClockWhite: 500,
        lastClockBlack: 500,
        players: [
          for (final side in ['White', 'Black'])
            Player(
              name: '$id $side',
              title: 'GM',
              rating: rating ?? (live ? 2520 : 2650),
              fideId: 0,
              fed: '',
              clock: 500,
              team: '',
            ),
        ],
      );

  @override
  Future<DateTime?> getCurrentSmartEventDay({
    bool liveOnly = false,
    bool completedOnly = false,
    int? minGameAverageElo,
    int? maxGameAverageElo,
    List<String>? eventTimeControls,
    DateTime? before,
    String? searchQuery,
    GameFilter? extraFilter,
    RepertoireMatch? repertoire,
  }) async {
    await hold?.future;
    if (repertoire != null) probes.add(liveOnly);
    if (failure case final error?) throw error;
    if (extraFilter != null) filters.add(extraFilter);
    if (repertoire != null) matches.add(repertoire);
    if (ecoOnly && repertoire != null) {
      GameRepository.debugRejectRepertoireRpcs();
      if (repertoire.fallbackEcoCodes.isEmpty) return null;
    } else if (repertoire != null &&
        GameRepository.repertoireRpcsMissing &&
        !GameRepository.repertoireRpcsHeldBack) {
      // A server with the RPCs: a read that reaches them is answered.
      GameRepository.debugAnswerRepertoireRpcs();
    }
    if (before == null) return games ? today : null;
    return older != null && !liveOnly && before.isAfter(olderDay)
        ? olderDay
        : null;
  }

  @override
  Future<CurrentSmartEventDayPage> getCurrentSmartEventGamesOnDay({
    required DateTime day,
    bool liveOnly = false,
    bool completedOnly = false,
    int? minGameAverageElo,
    int? maxGameAverageElo,
    List<String>? eventTimeControls,
    String? searchQuery,
    GameFilter? extraFilter,
    bool deferNextDayLookup = false,
    RepertoireMatch? repertoire,
  }) async {
    await _wire();
    if (day.isBefore(today)) {
      if (olderFailures > 0) {
        olderFailures--;
        throw StateError('fixture: the older day did not load');
      }
      return CurrentSmartEventDayPage(
        day: day,
        games: older ?? const [],
        nextDay: null,
      );
    }
    final more = older != null && !liveOnly;
    return CurrentSmartEventDayPage(
      day: day,
      games: [
        ...?(liveOnly ? const <Games>[] : this.day),
        if (this.day == null) ...[
          if (!liveOnly) _game('finished', live: false),
          _game('live', live: true),
        ],
      ],
      nextDay: more ? day : null,
      nextDayIsBoundary: more,
    );
  }

  @override
  Future<List<RepertoireRowStamp>> getRepertoireDayStamps({
    required DateTime day,
    required RepertoireMatch repertoire,
    bool liveOnly = false,
    bool completedOnly = false,
    int? minGameAverageElo,
    List<String>? eventTimeControls,
    String? searchQuery,
    GameFilter? extraFilter,
  }) async {
    await _wire();
    return [
      if (!liveOnly)
        for (final game in this.day ?? const <Games>[])
          RepertoireRowStamp.ofGame(game),
    ];
  }

  @override
  Future<RepertoireGamesById> getRepertoireGamesByIds({
    required DateTime day,
    required Iterable<String> ids,
    bool liveOnly = false,
    bool completedOnly = false,
    int? minGameAverageElo,
    int? maxGameAverageElo,
    List<String>? eventTimeControls,
    String? searchQuery,
    GameFilter? extraFilter,
  }) async {
    await _wire();
    final wanted = ids.toSet();
    return RepertoireGamesById(
      games: [
        for (final game in this.day ?? const <Games>[])
          if (wanted.contains(game.id)) game,
      ],
      rejected: const {},
    );
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

/// Gamebase's games of a position, two pages of one finished game each. The
/// first page also holds a row with no result, which the archive never has.
class _Archive {
  _Archive() {
    dio.interceptors.add(
      InterceptorsWrapper(
        onRequest: (request, handler) async {
          requests.add(request);
          final page = request.queryParameters['pageNumber'] as int;
          if (page == 0 && firstPageGate != null) await firstPageGate!.future;
          if (failures.remove(page)) {
            return handler.reject(
              DioException(
                requestOptions: request,
                type: DioExceptionType.connectionError,
              ),
            );
          }
          handler.resolve(
            Response(
              requestOptions: request,
              statusCode: 200,
              data: {
                'status': 'success',
                'data': [
                  if (!empty)
                    {
                      'id': 'archive-$page',
                      'white': page == 0 ? 'First Page' : 'Second Page',
                      'black': 'Opponent',
                      'result': 'D',
                      'date': '2026-12-05T00:00:00.000Z',
                    },
                  if (!empty && page == 0)
                    {'id': 'archive-open', 'white': 'No Result', 'result': '*'},
                ],
                'metadata': {
                  'pageNumber': page,
                  'pageSize': 20,
                  'hasMore': !empty && page == 0,
                },
              },
            ),
          );
        },
      ),
    );
  }

  final dio = Dio();
  final requests = <RequestOptions>[];
  Completer<void>? firstPageGate;

  /// Pages whose next read fails, once each.
  final failures = <int>{};
  bool empty = false;

  GamebaseRepository get repository => GamebaseRepository(
    dio,
    baseUrl: 'https://fixture.invalid',
    apiKey: 'fixture-only',
  );
}

class _ServerWithoutFeed extends GameRepository {
  _ServerWithoutFeed(this.client);
  final SupabaseClient client;

  @override
  SupabaseClient get supabase => client;
}

/// Leaves the session as it is after a server answered "no such function"
/// to a Repertoire read: the real repository asked once, against a server
/// that knows neither RPC.
Future<void> _meetServerWithoutFeed(WidgetTester tester) async {
  await tester.runAsync(() async {
    await Supabase.initialize(
      url: 'https://placeholder.supabase.co',
      publishableKey: 'placeholder',
    );
    final client = SupabaseClient(
      'https://example.test',
      'placeholder',
      httpClient: MockClient(
        (request) async => http.Response(
          jsonEncode({'code': 'PGRST202', 'message': 'fixture'}),
          404,
          request: request,
          headers: {'content-type': 'application/json'},
        ),
      ),
    );
    try {
      await _ServerWithoutFeed(client).getCurrentSmartEventDay(
        repertoire: RepertoireMatch(positionKeys: const ['fixture w - -']),
      );
    } finally {
      await client.dispose();
      await Supabase.instance.dispose();
    }
  });
}

class _Scene {
  _Scene(this.account, {required this.premium});

  final String account;
  final bool premium;
  final feed = _Feed();
  final archive = _Archive();
  final asked = <(String, bool)>[];
  int alertWrites = 0;

  /// What the paywall answers: true stands for an ad watched or a
  /// subscription bought, and gives access as either does.
  bool grant = false;
  late final _access = StateProvider<bool>((_) => premium);

  late final ProviderContainer scope = ProviderContainer(
    overrides: [
      authStateProvider.overrideWith(() => _Reader(account)),
      subscriptionProvider.overrideWith((_) => _FreeSubscription()),
      premiumAccessProvider.overrideWith((ref) => ref.watch(_access)),
      // No disk here to keep pins on.
      handPinnedGamesProvider.overrideWith((ref, _) async => const []),
      repertoirePremiumPromptProvider.overrideWithValue((
        _,
        feature, {
        required rewarded,
      }) async {
        asked.add((feature, rewarded));
        if (grant) scope.read(_access.notifier).state = true;
        return grant;
      }),
      repertoireAlertWriterProvider.overrideWithValue((_, _, _) async {
        alertWrites++;
      }),
      gameRepositoryProvider.overrideWithValue(feed),
      gamebaseRepositoryProvider.overrideWithValue(archive.repository),
      dateTimeProvider.overrideWith((_) => Stream.value(feed.today)),
      boardSettingsProviderNew.overrideWith(_Settings.new),
      engineSettingsProviderNew.overrideWith(_EngineSettings.new),
      spaceShortcutsProvider.overrideWith(_NoShortcuts.new),
      eventNoSpoilersProvider.overrideWith(
        (ref, tourId) => _NoSpoilers(ref: ref, tourId: tourId),
      ),
    ],
  );

  MyRepertoireNotifier get openings =>
      scope.read(myRepertoireProvider(account).notifier);
  RepertoirePositionsNotifier get positions =>
      scope.read(repertoirePositionsProvider(account).notifier);
  RepertoireState get repertoire => scope.read(myRepertoireProvider(account));
  List<RepertoirePosition> get saved =>
      scope.read(repertoirePositionsProvider(account));

  Future<RepertoireOpening> addOpening(String code) async {
    expect(
      await openings.save(
        OpeningSearchSelection.forFilter(GameEcoFilter.forCode(code)),
        premium: false,
      ),
      RepertoireSave.saved,
    );
    return repertoire.openings.last;
  }

  Future<RepertoirePosition> addPosition() async {
    expect(
      await positions.save(
        RepertoirePosition(
          fen: _kingPawn,
          title: 'King pawn',
          moves: const ['e4'],
        ),
        premium: false,
      ),
      PositionSave.saved,
    );
    return saved.last;
  }

  /// What is saved under this account goes with the test.
  Future<void> clear() async {
    for (final item in repertoire.openings) {
      await openings.remove(item.id);
    }
    for (final item in saved) {
      await positions.remove(item.id);
    }
    scope.dispose();
    archive.dio.close();
  }

  Future<void> show(WidgetTester tester) async {
    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: scope,
        child: MaterialApp(
          theme: AppTheme.darkTheme,
          home: Builder(
            builder: (context) {
              ResponsiveHelper.init(context);
              return const MyRepertoireScreen();
            },
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
  }

  /// Opens the repertoire as a repertoire push tap does, naming the entry
  /// its standout game matched.
  Future<void> showPushed(
    WidgetTester tester, {
    String? positionKey,
    String? ecoCode,
  }) async {
    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: scope,
        child: MaterialApp(
          theme: AppTheme.darkTheme,
          home: Builder(
            builder: (context) {
              ResponsiveHelper.init(context);
              return MyRepertoireScreen(
                positionKey: positionKey,
                ecoCode: ecoCode,
              );
            },
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
  }
}

Future<void> _segment(WidgetTester tester, String name) async {
  await tester.tap(
    find.descendant(
      of: find.byType(SegmentedSwitcher),
      matching: find.text(name),
    ),
  );
  await tester.pumpAndSettle();
}

const _strip = ValueKey('repertoire_entry_strip');
const _olderGames = ValueKey('repertoire_older_games');

const _archiveList = ValueKey('repertoire_entry_archive');

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUpAll(() async {
    SharedPreferences.setMockInitialValues({});
    await SharedPreferencesService.instance.initialize();
  });

  setUp(GameRepository.debugResetRepertoireRpcs);
  tearDown(GameRepository.debugResetRepertoireRpcs);

  group('a free reader previews an opening feed', () {
    List<Games> thirty(_Scene scene) => [
      for (var i = 0; i < 30; i++) scene.feed.finished('g$i', 2700 - i),
    ];

    Finder feedList() => find.byWidgetPredicate(
      (widget) =>
          widget is Scrollable &&
          widget.axisDirection == AxisDirection.down &&
          widget.restorationId == null,
    );

    const unlockRow = ValueKey('repertoire_unlock_row');

    Future<_Scene> openPetrov(
      WidgetTester tester, {
      required bool premium,
    }) async {
      tester.view.physicalSize = const Size(786, 1704);
      tester.view.devicePixelRatio = 2;
      addTearDown(tester.view.reset);
      final scene = _Scene(
        premium ? 'repertoire-preview-premium' : 'repertoire-preview-free',
        premium: premium,
      );
      addTearDown(scene.clear);
      final petrov = await scene.addOpening('C42');
      scene.feed
        ..games = true
        ..day = thirty(scene);
      await scene.show(tester);
      await _segment(tester, 'Saved');
      await tester.tap(find.byKey(ValueKey(petrov.id)));
      await tester.pumpAndSettle();
      return scene;
    }

    testWidgets('it opens unasked; a game asks with the ad; the list stops '
        'at its unlock row and pushing past it asks once', (tester) async {
      final scene = await openPetrov(tester, premium: false);

      // The opening's page and its games, with nothing asked.
      expect(scene.asked, isEmpty);
      expect(find.byKey(_strip), findsOneWidget);
      expect(find.byKey(const ValueKey('smart_g0')), findsOneWidget);

      // A game asks first, the ad beside the subscription. Declined, the
      // page stays.
      await tester.tap(find.byKey(const ValueKey('smart_g0')));
      await tester.pumpAndSettle();
      expect(scene.asked, [(kRepertoireGameTapFeature, true)]);
      expect(find.byKey(_strip), findsOneWidget);
      // The day counts every game it holds, those past the preview too.
      expect(find.textContaining('30 games'), findsOneWidget);

      // The first twenty games, then the unlock row; the rest stay out.
      final list = feedList();
      await tester.scrollUntilVisible(
        find.byKey(unlockRow),
        300,
        scrollable: list,
      );
      expect(
        find.byKey(
          ValueKey('smart_g${kRepertoireFreePreviewGames - 1}'),
          skipOffstage: false,
        ),
        findsOneWidget,
      );
      expect(
        find.byKey(
          ValueKey('smart_g$kRepertoireFreePreviewGames'),
          skipOffstage: false,
        ),
        findsNothing,
      );

      // Reaching the end and pushing on past it, over many scroll frames
      // and a second drag: asked once.
      int scrollAsks() => scene.asked
          .where((ask) => ask == (kRepertoireScrollFeature, true))
          .length;
      await tester.drag(list, const Offset(0, -3000));
      await tester.pumpAndSettle();
      await tester.drag(list, const Offset(0, -300));
      await tester.pumpAndSettle();
      expect(scrollAsks(), 1);

      // Back up the list and down to its end again: asked again, once.
      await tester.drag(list, const Offset(0, 1200));
      await tester.pumpAndSettle();
      await tester.drag(list, const Offset(0, -3000));
      await tester.pumpAndSettle();
      expect(scrollAsks(), 2);
      expect(scene.asked, hasLength(3));

      // The row's own button asks too.
      await tester.tap(find.byKey(const ValueKey('repertoire_unlock_games')));
      await tester.pumpAndSettle();
      expect(scene.asked.last, (kRepertoireUnlockRowFeature, true));
      expect(
        find.byKey(
          ValueKey('smart_g$kRepertoireFreePreviewGames'),
          skipOffstage: false,
        ),
        findsNothing,
      );
      // The scroll's idle timer runs out before the page goes.
      await tester.pump(const Duration(milliseconds: 300));
      expect(tester.takeException(), isNull);
    });
  });

  // Trello #1529: "Added position to repertoire. The game opening was free."
  // Until this fix a saved position's games, the whole repertoire's feed of
  // positions alone, Gamebase's list for a position and its older games all
  // opened a game with no paywall.
  group('a free reader asks before any Repertoire game opens', () {
    Future<(_Scene, RepertoirePosition)> positionsOnly(
      WidgetTester tester,
      String account, {
      bool premium = false,
    }) async {
      tester.view.physicalSize = const Size(786, 1704);
      tester.view.devicePixelRatio = 2;
      addTearDown(tester.view.reset);
      final scene = _Scene(account, premium: premium);
      addTearDown(scene.clear);
      final position = await scene.addPosition();
      scene.feed.games = true;
      await scene.show(tester);
      return (scene, position);
    }

    testWidgets('a game in the feed of saved positions asks first', (
      tester,
    ) async {
      final (scene, _) = await positionsOnly(tester, 'repertoire-1529-union');
      // The feed is still there to read, unasked.
      expect(scene.asked, isEmpty);
      expect(find.byKey(const ValueKey('smart_finished')), findsOneWidget);

      await tester.tap(find.byKey(const ValueKey('smart_finished')));
      await tester.pumpAndSettle();
      expect(scene.asked, [(kRepertoireGameTapFeature, true)]);
      // Declined: no board, the feed stays.
      expect(find.byKey(const ValueKey('smart_finished')), findsOneWidget);
      await tester.pump(const Duration(milliseconds: 300));
      expect(tester.takeException(), isNull);
    });

    testWidgets("a game on a saved position's own page asks first, and so "
        'does its way to older games', (tester) async {
      final (scene, position) = await positionsOnly(
        tester,
        'repertoire-1529-entry',
      );
      await _segment(tester, 'Saved');
      await tester.tap(find.byKey(ValueKey(position.id)));
      await tester.pumpAndSettle();
      expect(find.byKey(_strip), findsOneWidget);
      expect(scene.asked, isEmpty);

      await tester.tap(find.byKey(const ValueKey('smart_finished')));
      await tester.pumpAndSettle();
      expect(scene.asked, [(kRepertoireGameTapFeature, true)]);
      expect(find.byKey(_strip), findsOneWidget);

      // "Older games" opens Gamebase's every game: it asks first, and
      // declined, no sheet comes up.
      final older = find.descendant(
        of: find.byKey(_olderGames),
        matching: find.textContaining('All games', findRichText: true),
      );
      await tester.scrollUntilVisible(older, 200);
      await tester.tap(older);
      await tester.pumpAndSettle();
      expect(scene.asked.last, (kRepertoireOlderGamesFeature, true));
      expect(find.byType(BottomSheet), findsNothing);
      await tester.pump(const Duration(milliseconds: 300));
      expect(tester.takeException(), isNull);
    });

    testWidgets('Premium opens a saved position game unasked', (tester) async {
      final (scene, _) = await positionsOnly(
        tester,
        'repertoire-1529-premium',
        premium: true,
      );
      // With access nothing is held back: no unlock row, nothing asked.
      expect(
        find.byKey(
          const ValueKey('repertoire_unlock_row'),
          skipOffstage: false,
        ),
        findsNothing,
      );
      expect(find.byKey(const ValueKey('smart_finished')), findsOneWidget);
      expect(scene.asked, isEmpty);
      expect(tester.takeException(), isNull);
    });

    testWidgets("Gamebase's list for a saved position asks before a game "
        'opens: a tap, and the menu', (tester) async {
      await _meetServerWithoutFeed(tester);
      final scene = _Scene('repertoire-1529-archive', premium: false);
      addTearDown(scene.clear);
      final position = await scene.addPosition();
      await scene.show(tester);
      await tester.tap(find.byKey(ValueKey(position.id)));
      await tester.pumpAndSettle();
      expect(find.byKey(_archiveList), findsOneWidget);
      expect(scene.asked, isEmpty);

      await tester.tap(find.text('First Page'));
      await tester.pumpAndSettle();
      expect(scene.asked, [(kRepertoireGameTapFeature, true)]);

      await tester.longPress(find.text('First Page'));
      await tester.pump(const Duration(milliseconds: 600));
      await tester.tap(find.text('Open game'));
      await tester.pumpAndSettle();
      expect(scene.asked, [
        (kRepertoireGameTapFeature, true),
        (kRepertoireGameTapFeature, true),
      ]);
      expect(tester.takeException(), isNull);
    });
  });
}
