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
import 'package:chessever2/screens/chessboard/widgets/chess_board_from_fen_new.dart';
import 'package:chessever2/screens/collections/opening_event_card.dart';
import 'package:chessever2/screens/group_event/smart_event/smart_aggregate_event_provider.dart'
    show smartAggregateEventRepositoryProvider;
import 'package:chessever2/screens/group_event/smart_event/smart_event_screen.dart'
    show repertoireFeedQuery;
import 'package:chessever2/screens/my_space/models/space_shortcut.dart';
import 'package:chessever2/screens/my_space/my_repertoire_screen.dart';
import 'package:chessever2/screens/library/widgets/library_game_card.dart';
import 'package:chessever2/screens/my_space/providers/my_repertoire_provider.dart';
import 'package:chessever2/screens/my_space/providers/repertoire_feed_refresher.dart';
import 'package:chessever2/screens/my_space/providers/repertoire_match.dart';
import 'package:chessever2/screens/my_space/providers/repertoire_positions_provider.dart';
import 'package:chessever2/screens/my_space/providers/repertoire_premium_gate.dart';
import 'package:chessever2/screens/my_space/providers/space_shortcuts_provider.dart';
import 'package:chessever2/screens/tour_detail/games_tour/providers/event_no_spoilers_provider.dart';
import 'package:chessever2/screens/tour_detail/games_tour/widgets/game_card_wrapper/game_card_wrapper_widget.dart';
import 'package:chessever2/services/rewarded_premium/rewarded_access_provider.dart';
import 'package:chessever2/theme/app_theme.dart';
import 'package:chessever2/utils/date_time_provider.dart';
import 'package:chessever2/utils/responsive_helper.dart';
import 'package:chessever2/widgets/app_snack.dart';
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

/// A snack leaves on its own: frames, not a settle, while one is read.
Future<void> _frames(WidgetTester tester) async {
  for (var i = 0; i < 8; i++) {
    await tester.pump(const Duration(milliseconds: 100));
  }
}

Future<void> _remove(WidgetTester tester, Key card, String label) async {
  await tester.longPress(
    find.descendant(
      of: find.byKey(card),
      matching: find.byType(OpeningEventCard),
    ),
  );
  await tester.pump(const Duration(milliseconds: 600));
  await tester.tap(find.text(label));
  await _frames(tester);
}

/// Pulls the list holding [on] down past the refresh point and lets go. The
/// refresh then runs; the caller pumps on.
Future<void> _pull(WidgetTester tester, Finder on) async {
  await tester.fling(on, const Offset(0, 500), 1000);
  await tester.pump();
  // The list settles back and the indicator snaps to its refresh place.
  await tester.pump(const Duration(seconds: 1));
  await tester.pump(const Duration(seconds: 1));
}

const _offline =
    'No internet connection. Please check your network and try again.';

const _strip = ValueKey('repertoire_entry_strip');
const _olderGames = ValueKey('repertoire_older_games');
const _unionOlderGames = ValueKey('repertoire_union_older_games');
const _archiveList = ValueKey('repertoire_entry_archive');
const _liveHeader = ValueKey<String>('h:live');

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUpAll(() async {
    SharedPreferences.setMockInitialValues({});
    await SharedPreferencesService.instance.initialize();
  });

  setUp(GameRepository.debugResetRepertoireRpcs);
  tearDown(GameRepository.debugResetRepertoireRpcs);

  testWidgets(
    'the fallback position list switches to boards and filters on the server',
    (tester) async {
      tester.view.physicalSize = const Size(786, 1704);
      tester.view.devicePixelRatio = 2;
      addTearDown(tester.view.reset);
      final scene = _Scene('repertoire-archive-toolbar', premium: false);
      addTearDown(scene.clear);
      final position = await scene.addPosition();
      GameRepository.debugRejectRepertoireRpcs();
      await scene.show(tester);
      await tester.tap(find.byKey(ValueKey(position.id)));
      await tester.pumpAndSettle();

      final archive = find.byKey(_archiveList);
      final boards = find.descendant(
        of: archive,
        matching: find.byType(GridChessBoardFromFENNew),
      );
      expect(archive, findsOneWidget);
      expect(boards, findsNothing);
      final layout = find.bySemanticsLabel('Change board view').hitTestable();
      expect(layout, findsOneWidget);
      await tester.tap(layout);
      await tester.pumpAndSettle();
      expect(boards, findsWidgets);
      expect(
        tester
            .widget<GridChessBoardFromFENNew>(boards.first)
            .gamesTourModel
            .fen,
        _kingPawn,
      );

      final before = scene.archive.requests.length;
      await tester.tap(find.bySemanticsLabel('Filters').hitTestable());
      await tester.pumpAndSettle();
      await tester.tap(find.text('Avg Elo'));
      await tester.tap(find.text('Blitz'));
      await tester.ensureVisible(find.text('GM'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('GM'));
      await tester.tap(find.text('Apply Filters'));
      await tester.pumpAndSettle();

      final newRequests = scene.archive.requests.skip(before).toList();
      expect(newRequests, isNotEmpty);
      expect(newRequests.first.queryParameters['pageNumber'].toString(), '0');
      expect(
        newRequests.every(
          (r) =>
              r.queryParameters['fen'] == _kingPawn &&
              r.queryParameters['timeControl'] == 'BLITZ' &&
              r.queryParameters['minRating'] == 2500 &&
              r.queryParameters['sortBy'] == 'avgElo',
        ),
        isTrue,
        reason: newRequests.map((r) => r.queryParameters).toString(),
      );
      await tester.tap(layout);
      await tester.pumpAndSettle();
      expect(
        find.descendant(
          of: archive,
          matching: find.byType(ChessBoardFromFENNew),
        ),
        findsWidgets,
      );
      await tester.tap(layout);
      await tester.pumpAndSettle();
      expect(
        find.descendant(of: archive, matching: find.byType(LibraryGameCard)),
        findsWidgets,
      );
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets('one saved entry opens its own games; Games is the whole '
      'repertoire', (tester) async {
    tester.view.physicalSize = const Size(786, 1704);
    tester.view.devicePixelRatio = 2;
    addTearDown(tester.view.reset);
    final scene = _Scene('repertoire-entry-scope', premium: true);
    addTearDown(scene.clear);
    final sicilian = await scene.addOpening('B97');
    final petrov = await scene.addOpening('C42');
    final position = await scene.addPosition();
    scene.feed.games = true;
    await scene.show(tester);

    // With access, the page opens on the whole repertoire's games: both
    // openings and the position in one question.
    final whole = RepertoireMatch.union([
      sicilian.match,
      petrov.match,
      position.match,
    ]);
    expect(whole.positionKeys, hasLength(1));
    expect(whole.ecoCodes, ['B97', 'C42']);
    expect(scene.feed.matches.toSet(), {whole});
    expect(find.byKey(_strip), findsNothing);

    // Live first reorders the list the board is opened with, so each card
    // still points at its own game.
    await tester.tap(find.byKey(const ValueKey('repertoire_live_first')));
    await tester.pumpAndSettle();
    for (final id in ['live', 'finished']) {
      final card = tester.widget<GameCardWrapperWidget>(
        find.byKey(ValueKey('smart_$id')),
      );
      expect(card.gamesData.gamesTourModels[card.gameIndex].gameId, id);
      expect(card.initialFenCandidatesByGameId['live'], contains(_kingPawn));
      expect(
        card.initialFenCandidatesByGameId['finished'],
        contains(_kingPawn),
      );
    }
    expect(
      tester
          .widget<GameCardWrapperWidget>(
            find.byKey(const ValueKey('smart_live')),
          )
          .gameIndex,
      0,
    );

    // The Petrov's card: its games alone, asked by its own code.
    await _segment(tester, 'Saved');
    scene.feed.matches.clear();
    await tester.tap(find.byKey(ValueKey(petrov.id)));
    await tester.pumpAndSettle();
    expect(find.byKey(_strip), findsOneWidget);
    expect(scene.feed.matches, isNotEmpty);
    expect(scene.feed.matches.toSet(), {petrov.match});
    expect(petrov.match.ecoCodes, ['C42']);
    expect(petrov.match.positionKeys, isEmpty);
    expect(find.byKey(const ValueKey('smart_finished')), findsOneWidget);
    // An opening followed by its code has no position to look further by.
    expect(find.byKey(_olderGames), findsNothing);

    // Back returns to Saved; Games still holds the union feed.
    scene.feed.matches.clear();
    expect(find.byTooltip('Remove saved entry'), findsOneWidget);
    await tester.pageBack();
    await tester.pumpAndSettle();
    expect(find.byKey(_strip), findsNothing);
    expect(find.byKey(ValueKey(petrov.id)), findsOneWidget);
    await _segment(tester, 'Games');
    expect(find.byKey(const ValueKey('smart_finished')), findsOneWidget);
    expect(scene.feed.matches, everyElement(whole));

    // The position's card: asked by its key alone, with the way into its
    // older games after the last day.
    await _segment(tester, 'Saved');
    await tester.tap(find.byKey(ValueKey(position.id)));
    await tester.pumpAndSettle();
    expect(scene.feed.matches.toSet(), {position.match});
    expect(position.match.ecoCodes, isEmpty);
    expect(position.match.positionKeys, [repertoirePositionKey(_kingPawn)]);
    expect(find.byKey(_olderGames), findsOneWidget);
    expect(find.byKey(_archiveList), findsNothing);
    expect(scene.archive.requests, isEmpty);
    expect(scene.asked, isEmpty);
    expect(tester.takeException(), isNull);
  });

  testWidgets('a repertoire of positions alone has its Games feed, free', (
    tester,
  ) async {
    final scene = _Scene('repertoire-positions-only', premium: false);
    addTearDown(scene.clear);
    final position = await scene.addPosition();
    scene.feed.games = true;
    await scene.show(tester);

    // No opening saved: nothing here is Premium, so Games opens unasked.
    expect(scene.asked, isEmpty);
    expect(scene.feed.matches, isNotEmpty);
    expect(scene.feed.matches.toSet(), {position.match});
    expect(
      scene.feed.filters.where((filter) => !filter.eco.isAll),
      isEmpty,
      reason: 'the match is the question, never an ECO filter',
    );
    expect(find.byKey(const ValueKey('smart_finished')), findsOneWidget);
    // The feed's own controls are there; the star waits for an opening,
    // its place held.
    expect(find.byTooltip('Filters').hitTestable(), findsOneWidget);
    expect(find.byKey(_strip), findsNothing);
    expect(tester.takeException(), isNull);
  });

  testWidgets('a removed opening or position comes back from its snack', (
    tester,
  ) async {
    final scene = _Scene('repertoire-undo', premium: false);
    addTearDown(scene.clear);
    final opening = await scene.addOpening('B97');
    final position = await scene.addPosition();
    expect(await scene.openings.setStar(RepertoireStarChoice.quiet), isTrue);
    await scene.show(tester);
    expect(find.text('Openings'), findsOneWidget);

    await _remove(tester, ValueKey(opening.id), 'Remove opening');
    expect(scene.repertoire.openings, isEmpty);
    // A saved position keeps the repertoire starrable, so the star stays.
    expect(scene.repertoire.star, RepertoireStarChoice.quiet);
    expect(find.text('Opening removed'), findsOneWidget);
    await tester.tap(find.text('Undo'));
    await tester.pumpAndSettle();
    expect(scene.repertoire.openings.single.id, opening.id);
    expect(scene.repertoire.star, RepertoireStarChoice.quiet);
    expect(find.byKey(ValueKey(opening.id)), findsOneWidget);

    await _remove(tester, ValueKey(position.id), 'Remove position');
    expect(scene.saved, isEmpty);
    expect(find.text('Positions'), findsNothing);
    expect(find.text('Position removed'), findsOneWidget);
    await tester.tap(find.text('Undo'));
    await tester.pumpAndSettle();
    expect(scene.saved.single.id, position.id);
    expect(find.byKey(ValueKey(position.id)), findsOneWidget);
    expect(scene.asked, isEmpty);
    expect(scene.alertWrites, 0);
    expect(tester.takeException(), isNull);
  });

  testWidgets('a repertoire push opens the entry its game matched', (
    tester,
  ) async {
    final scene = _Scene('repertoire-push-entry', premium: false);
    addTearDown(scene.clear);
    final position = await scene.addPosition();
    await scene.showPushed(tester, positionKey: position.id);
    expect(find.byKey(_strip), findsOneWidget);
    expect(find.text('King pawn'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('a server without the position feed leaves a position on '
      "Gamebase's list", (tester) async {
    await _meetServerWithoutFeed(tester);
    expect(GameRepository.repertoireRpcsMissing, isTrue);

    final scene = _Scene('repertoire-no-feed', premium: false);
    addTearDown(scene.clear);
    await scene.addOpening('B97');
    final position = await scene.addPosition();
    scene.archive.failures.add(1);
    await scene.show(tester);

    await tester.tap(find.byKey(ValueKey(position.id)));
    await tester.pumpAndSettle();
    // Its games come from Gamebase, by the saved position, newest first.
    expect(find.byKey(_strip), findsOneWidget);
    expect(find.byKey(_archiveList), findsOneWidget);
    expect(find.text('All games'), findsOneWidget);
    expect(find.byKey(_olderGames), findsNothing);
    final first = scene.archive.requests.first;
    expect(first.path, endsWith('/api/game-position/fen/games'));
    expect(first.queryParameters['fen'], _kingPawn);
    expect(first.queryParameters.containsKey('onDate'), isFalse);
    expect(find.text('First Page'), findsOneWidget);
    expect(find.text('No Result'), findsNothing);
    expect(
      scene.feed.matches.where((match) => match == position.match),
      isEmpty,
      reason: 'the cloud feed is not asked for a position it cannot answer',
    );
    expect(find.byTooltip('Filters').hitTestable(), findsOneWidget);

    // The next page failed: the rows stay, and the last row asks again.
    expect(find.text('Second Page'), findsNothing);
    expect(find.text('Retry'), findsOneWidget);
    await tester.tap(find.text('Retry'));
    await tester.pumpAndSettle();
    expect(find.text('Second Page'), findsOneWidget);
    expect(find.text('First Page'), findsOneWidget);
    expect(find.text('Retry'), findsNothing);

    // A game card holds into the menu every game card has.
    await tester.longPress(find.text('First Page'));
    await tester.pump(const Duration(milliseconds: 600));
    expect(find.text('Open game'), findsOneWidget);
    await tester.tapAt(const Offset(4, 4));
    await tester.pumpAndSettle();

    // Leaving it, a free reader with an opening saved is back on the list:
    // the whole repertoire's games are Premium, and closing never asks.
    await tester.pageBack();
    await tester.pumpAndSettle();
    expect(find.byKey(_strip), findsNothing);
    expect(find.text('Openings'), findsOneWidget);
    expect(scene.asked, isEmpty);

    // The first read failing is an error with a way to ask again; a
    // position nobody has played says so.
    scene.archive
      ..empty = true
      ..failures.add(0);
    await tester.tap(find.byKey(ValueKey(position.id)));
    await tester.pumpAndSettle();
    expect(
      find.byKey(const ValueKey('repertoire_archive_error')),
      findsOneWidget,
    );
    await tester.tap(find.text('Retry'));
    await tester.pumpAndSettle();
    expect(
      find.text('No games have reached this position yet.'),
      findsOneWidget,
    );
    expect(tester.takeException(), isNull);
  });

  testWidgets('positions alone, on a server without the feed, open on the '
      'list', (tester) async {
    await _meetServerWithoutFeed(tester);
    final scene = _Scene('repertoire-positions-no-feed', premium: false);
    addTearDown(scene.clear);
    final position = await scene.addPosition();
    await scene.show(tester);

    // Nothing can be listed for the whole repertoire: the page opens on the
    // list, where each position has its games, and asks the feed nothing.
    expect(find.byKey(ValueKey(position.id)).hitTestable(), findsOneWidget);
    expect(find.text('Open a position to see its games.'), findsNothing);
    expect(scene.feed.matches, isEmpty);
    await tester.tap(find.byKey(ValueKey(position.id)));
    await tester.pumpAndSettle();
    expect(find.byKey(_archiveList), findsOneWidget);
    expect(find.text('First Page'), findsOneWidget);
    await tester.pageBack();
    await tester.pumpAndSettle();
    expect(find.byKey(ValueKey(position.id)).hitTestable(), findsOneWidget);
    expect(scene.asked, isEmpty);
    expect(tester.takeException(), isNull);
  });

  testWidgets('positions alone move to the list when the first read is '
      'answered by ECO code alone', (tester) async {
    final scene = _Scene('repertoire-positions-eco-only', premium: false);
    addTearDown(scene.clear);
    final position = await scene.addPosition();
    scene.feed
      ..games = true
      ..ecoOnly = true;
    await scene.show(tester);

    // Not known before the read: the page opened on Games, then moved.
    expect(scene.feed.matches.toSet(), {position.match});
    expect(GameRepository.repertoireRpcsMissing, isTrue);
    expect(find.byKey(ValueKey(position.id)).hitTestable(), findsOneWidget);
    expect(
      find.text('Open a position to see its games.').hitTestable(),
      findsNothing,
    );

    // The reader's own pick of Games stays where they put it.
    await _segment(tester, 'Games');
    expect(
      find.text('Open a position to see its games.').hitTestable(),
      findsOneWidget,
    );
    expect(tester.takeException(), isNull);
  });

  testWidgets('openings keep Games when the server answers by ECO code', (
    tester,
  ) async {
    final scene = _Scene('repertoire-openings-eco-only', premium: true);
    addTearDown(scene.clear);
    await scene.addOpening('B97');
    await scene.addPosition();
    scene.feed
      ..games = true
      ..ecoOnly = true;
    await scene.show(tester);

    // Their codes still list games: the page stays on them.
    expect(GameRepository.repertoireRpcsMissing, isTrue);
    expect(find.byKey(const ValueKey('smart_finished')), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('a game merged in above the viewport does not move what the '
      'reader is looking at', (tester) async {
    tester.view.physicalSize = const Size(786, 1704);
    tester.view.devicePixelRatio = 2;
    addTearDown(tester.view.reset);
    final scene = _Scene('repertoire-scroll-anchor', premium: true);
    addTearDown(scene.clear);
    final opening = await scene.addOpening('B97');
    scene.feed
      ..games = true
      ..day = [
        for (var i = 0; i < 30; i++) scene.feed.finished('g$i', 2700 - i),
      ];
    await scene.show(tester);
    expect(find.byKey(const ValueKey('smart_g0')), findsOneWidget);

    final list = find.byWidgetPredicate(
      (widget) =>
          widget is Scrollable &&
          widget.axisDirection == AxisDirection.down &&
          widget.restorationId == null,
    );
    final feed = scene.scope.read(
      smartAggregateEventRepositoryProvider(
        repertoireFeedQuery(
          filter: scene.repertoire.filters,
          match: RepertoireMatch.union([opening.match]),
        ),
      ).notifier,
    );
    Future<void> merge(String id, int rating) async {
      scene.feed.day = [scene.feed.finished(id, rating), ...scene.feed.day!];
      final pass = await feed.refresh();
      expect(pass.failed, isFalse);
      await tester.pump();
    }

    // Scrolled down to the tenth game or so.
    await tester.drag(list.last, const Offset(0, -1200));
    await tester.pumpAndSettle();
    final watched = [
      for (var i = 0; i < 30; i++)
        if (find
            .byKey(ValueKey('smart_g$i'))
            .hitTestable()
            .evaluate()
            .isNotEmpty)
          'smart_g$i',
    ];
    expect(watched, isNotEmpty);
    expect(watched, isNot(contains('smart_g0')));
    final before = {
      for (final key in watched)
        key: tester.getTopLeft(find.byKey(ValueKey(key))),
    };

    // A stronger game arrives at the top of today: above the viewport.
    await merge('first', 2800);
    for (final key in watched) {
      expect(
        tester.getTopLeft(find.byKey(ValueKey(key))).dy,
        moreOrLessEquals(before[key]!.dy, epsilon: 0.5),
        reason: '$key stays where the reader saw it',
      );
    }
    await tester.pumpAndSettle();
    for (final key in watched) {
      expect(
        tester.getTopLeft(find.byKey(ValueKey(key))).dy,
        moreOrLessEquals(before[key]!.dy, epsilon: 0.5),
      );
    }

    // At the top of the list nothing is held: the next one arrives in view.
    await tester.drag(list.last, const Offset(0, 6000));
    await tester.pumpAndSettle();
    expect(
      find.byKey(const ValueKey('smart_first')).hitTestable(),
      findsOneWidget,
    );
    final top = tester.getTopLeft(find.byKey(const ValueKey('smart_first')));
    await merge('newest', 2900);
    await tester.pumpAndSettle();
    expect(
      find.byKey(const ValueKey('smart_newest')).hitTestable(),
      findsOneWidget,
    );
    expect(
      tester.getTopLeft(find.byKey(const ValueKey('smart_newest'))).dy,
      moreOrLessEquals(top.dy, epsilon: 0.5),
    );
    expect(tester.takeException(), isNull);
  });

  testWidgets('a pull that fails keeps the list and its Live games, and says '
      'why once', (tester) async {
    tester.view.physicalSize = const Size(786, 1704);
    tester.view.devicePixelRatio = 2;
    addTearDown(tester.view.reset);
    final scene = _Scene('repertoire-pull-fails', premium: true);
    addTearDown(scene.clear);
    await scene.addOpening('B97');
    scene.feed.games = true;
    await scene.show(tester);
    await tester.tap(find.byKey(const ValueKey('repertoire_live_first')));
    await tester.pumpAndSettle();
    expect(find.byKey(_liveHeader), findsOneWidget);

    // A server answered by ECO code alone a moment ago; now the reads are
    // offline, and on the wire for a while first.
    GameRepository.debugRejectRepertoireRpcs();
    expect(GameRepository.repertoireRpcsHeldBack, isTrue);
    final asked = scene.feed.probes.length;
    scene.feed
      ..failure = http.ClientException('fixture offline')
      ..hold = Completer<void>();
    await _pull(tester, find.byKey(const ValueKey('smart_live')));

    // The pull asks for the position read again at once, and while its
    // reads are out the list and its Live group stay where they were.
    expect(GameRepository.repertoireRpcsHeldBack, isFalse);
    for (final key in [_liveHeader, const ValueKey('smart_live')]) {
      expect(find.byKey(key), findsOneWidget);
    }
    expect(find.byKey(const ValueKey('smart_finished')), findsOneWidget);
    expect(find.byKey(const ValueKey('smart_games_loading')), findsNothing);

    scene.feed.hold!.complete();
    scene.feed.hold = null;
    await _frames(tester);

    // The list and the Live group as they were, and one danger snack in the
    // app's own words.
    expect(find.byKey(_liveHeader), findsOneWidget);
    expect(find.byKey(const ValueKey('smart_live')), findsOneWidget);
    expect(find.byKey(const ValueKey('smart_finished')), findsOneWidget);
    expect(find.byKey(const ValueKey('smart_games_error')), findsNothing);
    expect(find.text(_offline), findsOneWidget);
    expect(
      tester.widget<AppSnackCapsule>(find.byType(AppSnackCapsule)).tone,
      AppSnackTone.danger,
    );
    // The list and its Live section were both asked.
    expect(scene.feed.probes.skip(asked), containsAll([false, true]));

    // Online again, the next pull lands.
    scene.feed.failure = null;
    scene.feed.day = [scene.feed.finished('fresh', 2790)];
    await _pull(tester, find.byKey(const ValueKey('smart_live')));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('smart_fresh')), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('a refresh that asks for a reload reads the list and its Live '
      'games again', (tester) async {
    final scene = _Scene('repertoire-reload-tick', premium: true);
    addTearDown(scene.clear);
    await scene.addOpening('B97');
    scene.feed.games = true;
    await scene.show(tester);
    expect(find.byKey(const ValueKey('smart_finished')), findsOneWidget);
    // An opening alone reaches back through its code: no way to positions.
    expect(find.byKey(_unionOlderGames), findsNothing);

    // The server moved to the ECO-only read since the feed loaded: the next
    // tick cannot merge, and reloads both reads.
    final asked = scene.feed.probes.length;
    GameRepository.debugRejectRepertoireRpcs();
    await tester.pump(
      RepertoireFeedRefresher.quietInterval + const Duration(seconds: 1),
    );
    await tester.pumpAndSettle();
    expect(scene.feed.probes.skip(asked), containsAll([false, true]));
    expect(find.byKey(const ValueKey('smart_finished')), findsOneWidget);
    expect(find.byKey(const ValueKey('smart_games_error')), findsNothing);
    expect(tester.takeException(), isNull);
  });

  testWidgets('a first load that fails says why; an older day that fails '
      'offers its retry', (tester) async {
    tester.view.physicalSize = const Size(786, 1704);
    tester.view.devicePixelRatio = 2;
    addTearDown(tester.view.reset);
    final scene = _Scene('repertoire-load-errors', premium: true);
    addTearDown(scene.clear);
    await scene.addOpening('B97');
    scene.feed
      ..games = true
      ..failure = http.ClientException('fixture offline')
      ..older = [scene.feed.finished('older', 2600, on: scene.feed.olderDay)]
      ..olderFailures = 1;
    await scene.show(tester);

    final error = find.byKey(const ValueKey('smart_games_error'));
    expect(error, findsOneWidget);
    expect(find.text(_offline), findsOneWidget);
    scene.feed.failure = null;
    await tester.tap(find.descendant(of: error, matching: find.text('Retry')));
    await tester.pumpAndSettle();
    expect(error, findsNothing);
    expect(find.byKey(const ValueKey('smart_finished')), findsOneWidget);

    // Its older day failed once: the loaded day stays, and the list's last
    // row says so with a way to ask again. Nothing asked again behind it.
    final retry = find.byKey(const ValueKey('smart_event_page_retry'));
    await tester.scrollUntilVisible(
      retry,
      300,
      scrollable: find
          .byWidgetPredicate(
            (widget) =>
                widget is Scrollable &&
                widget.axisDirection == AxisDirection.down,
          )
          .last,
    );
    expect(retry, findsOneWidget);
    expect(find.text('Couldn’t load older games.'), findsOneWidget);
    expect(find.byKey(const ValueKey('smart_older')), findsNothing);
    await tester.tap(find.descendant(of: retry, matching: find.text('Retry')));
    await tester.pumpAndSettle();
    expect(retry, findsNothing);
    expect(find.byKey(const ValueKey('smart_older')), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets("a pull on a position's Gamebase list asks the position feed "
      'again, and goes back to it once answered', (tester) async {
    final scene = _Scene('repertoire-archive-pull', premium: false);
    addTearDown(scene.clear);
    await scene.addOpening('B97');
    final position = await scene.addPosition();
    // A server answered by ECO code alone a moment ago.
    GameRepository.debugRejectRepertoireRpcs();
    await scene.show(tester);
    await tester.tap(find.byKey(ValueKey(position.id)));
    await tester.pumpAndSettle();
    expect(find.byKey(_archiveList), findsOneWidget);
    expect(scene.feed.matches.where((m) => m == position.match), isEmpty);

    // The server has the RPCs now. The pull asks them at once, though the
    // hold has ten minutes to run; answered, the position has its feed.
    await _pull(tester, find.text('First Page'));
    await tester.pumpAndSettle();
    expect(scene.feed.matches, contains(position.match));
    expect(GameRepository.repertoireRpcsMissing, isFalse);
    expect(find.byKey(_archiveList), findsNothing);
    expect(find.byKey(const ValueKey('repertoire_entry_feed')), findsOneWidget);
    expect(find.byKey(_strip), findsOneWidget);
    expect(scene.asked, isEmpty);
    expect(tester.takeException(), isNull);
  });

  testWidgets('positions alone, answered by ECO code, hide the feed controls '
      'and keep their line whatever filters are saved', (tester) async {
    final scene = _Scene('repertoire-positions-unread-filters', premium: false);
    addTearDown(scene.clear);
    await scene.addPosition();
    expect(
      await scene.openings.setFilters(
        GameFilter(timeControl: GameTimeControlFilter.blitz),
      ),
      isTrue,
    );
    scene.feed
      ..games = true
      ..ecoOnly = true;
    await scene.show(tester);
    await _segment(tester, 'Games');

    // Nothing here can be listed or narrowed: no layout or filters to
    // change, and the line says where the games are, never "no matches".
    expect(
      find.text('Open a position to see its games.').hitTestable(),
      findsOneWidget,
    );
    expect(find.text('No matching games'), findsNothing);
    expect(find.byTooltip('Filters').hitTestable(), findsNothing);
    expect(find.byKey(_unionOlderGames), findsNothing);
    expect(tester.takeException(), isNull);
  });

  testWidgets('under the whole repertoire, saved positions lead on to their '
      'older games', (tester) async {
    final scene = _Scene('repertoire-union-older', premium: false);
    addTearDown(scene.clear);
    final position = await scene.addPosition();
    await scene.show(tester);

    // No recent game: the line, then the way on to each position's own page.
    expect(
      find.text('No recent games in your repertoire yet.').hitTestable(),
      findsOneWidget,
    );
    // The action's label carries its arrow inline ([DiscoveryAction]).
    final action = find.descendant(
      of: find.byKey(_unionOlderGames),
      matching: find.textContaining('Your positions', findRichText: true),
    );
    expect(action.hitTestable(), findsOneWidget);
    await tester.tap(action);
    await tester.pumpAndSettle();
    expect(find.byKey(ValueKey(position.id)).hitTestable(), findsOneWidget);
    expect(scene.asked, isEmpty);
    expect(tester.takeException(), isNull);
  });

  testWidgets('on a tablet the Add button stands on the Live first '
      "capsule's edge", (tester) async {
    tester.view.physicalSize = const Size(2732, 2048);
    tester.view.devicePixelRatio = 2;
    addTearDown(tester.view.reset);
    final scene = _Scene('repertoire-tablet-corner', premium: true);
    addTearDown(scene.clear);
    await scene.addOpening('B97');
    scene.feed.games = true;
    await scene.show(tester);

    final capsule = tester.getRect(
      find.byKey(const ValueKey('repertoire_live_first')),
    );
    await _segment(tester, 'Saved');
    final add = tester.getRect(find.byKey(const ValueKey('repertoire_add')));
    // Both inside the centred column, on its end edge and its bottom.
    final column = ResponsiveHelper.contentMaxWidth;
    expect(column, lessThan(1366));
    expect(capsule.right, lessThan(1366 - (1366 - column) / 2));
    expect(add.right, moreOrLessEquals(capsule.right, epsilon: 0.5));
    expect(add.bottom, moreOrLessEquals(capsule.bottom, epsilon: 0.5));
    expect(tester.takeException(), isNull);
  });

  testWidgets("Gamebase's list lands its first game where the skeleton's "
      'first bone stood, at a large text size', (tester) async {
    tester.view.physicalSize = const Size(786, 1704);
    tester.view.devicePixelRatio = 2;
    addTearDown(tester.view.reset);
    tester.platformDispatcher.textScaleFactorTestValue = 2.2;
    addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
    final scene = _Scene('repertoire-archive-skeleton', premium: false);
    addTearDown(scene.clear);
    final gate = Completer<void>();
    scene.archive.firstPageGate = gate;
    final position = await scene.addPosition();
    GameRepository.debugRejectRepertoireRpcs();
    await scene.show(tester);
    await tester.tap(find.byKey(ValueKey(position.id)));
    await tester.pump();

    await tester.pump(const Duration(milliseconds: 350));
    final bone = find.descendant(
      of: find.byKey(const ValueKey('repertoire_archive_loading')),
      matching: find.byType(LibraryGameCard),
    );
    expect(bone, findsWidgets);
    final boneTop = tester.getTopLeft(bone.first).dy;
    gate.complete();
    await tester.pumpAndSettle();
    expect(find.text('First Page'), findsOneWidget);
    expect(
      tester.getTopLeft(find.byType(LibraryGameCard).first).dy,
      moreOrLessEquals(boneTop, epsilon: 0.5),
    );
  });

  group('a saved card is removed in plain sight', () {
    Finder cardOf(String id) => find.descendant(
      of: find.byKey(ValueKey(id)),
      matching: find.byType(OpeningEventCard),
    );

    Future<void> undo(WidgetTester tester, String message) async {
      expect(find.text(message), findsOneWidget);
      await tester.tap(find.text('Undo'));
      await tester.pumpAndSettle();
    }

    testWidgets('its ⋮ opens the long-press menu, and Remove offers Undo', (
      tester,
    ) async {
      final scene = _Scene('repertoire-more', premium: false);
      addTearDown(scene.clear);
      final opening = await scene.addOpening('B97');
      final position = await scene.addPosition();
      await scene.show(tester);
      expect(find.text('Openings'), findsOneWidget);

      final more = find.byKey(ValueKey('repertoire_more_${opening.id}'));
      expect(more, findsOneWidget);
      expect(
        find.byTooltip('Actions for ${opening.selection.hierarchyLabel}'),
        findsOneWidget,
      );
      // A bare glyph on the platform's minimum target, inside the card.
      expect(tester.getSize(more), const Size(44, 44));
      expect(
        find.descendant(of: cardOf(opening.id), matching: more),
        findsOneWidget,
      );

      await tester.tap(more);
      await tester.pump(const Duration(milliseconds: 600));
      expect(find.text('See games'), findsOneWidget);
      await tester.tap(find.text('Remove opening'));
      await _frames(tester);
      expect(scene.repertoire.openings, isEmpty);
      await undo(tester, 'Opening removed');
      expect(scene.repertoire.openings.single.id, opening.id);

      // Positions wear the same ⋮.
      await tester.tap(find.byKey(ValueKey('repertoire_more_${position.id}')));
      await tester.pump(const Duration(milliseconds: 600));
      await tester.tap(find.text('Remove position'));
      await _frames(tester);
      expect(scene.saved, isEmpty);
      await undo(tester, 'Position removed');
      expect(scene.saved.single.id, position.id);

      // The long-press still opens the same menu.
      await tester.longPress(cardOf(opening.id));
      await tester.pump(const Duration(milliseconds: 600));
      expect(find.text('See games'), findsOneWidget);
      expect(find.text('Remove opening'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });

    testWidgets('a swipe left removes it with Undo', (tester) async {
      final scene = _Scene('repertoire-swipe', premium: false);
      addTearDown(scene.clear);
      final opening = await scene.addOpening('B97');
      await scene.addPosition();
      await scene.show(tester);

      // Short of the threshold the card springs back.
      await tester.drag(cardOf(opening.id), const Offset(-40, 0));
      await tester.pumpAndSettle();
      expect(scene.repertoire.openings, hasLength(1));

      await tester.drag(cardOf(opening.id), const Offset(-300, 0));
      await _frames(tester);
      expect(scene.repertoire.openings, isEmpty);
      await undo(tester, 'Opening removed');
      expect(scene.repertoire.openings.single.id, opening.id);
      expect(cardOf(opening.id), findsOneWidget);
      expect(tester.takeException(), isNull);
    });

    testWidgets('a swipe right on a card still turns back to Games', (
      tester,
    ) async {
      tester.view.physicalSize = const Size(786, 1704);
      tester.view.devicePixelRatio = 2;
      addTearDown(tester.view.reset);
      final scene = _Scene('repertoire-swipe-page', premium: true);
      addTearDown(scene.clear);
      final opening = await scene.addOpening('B97');
      await scene.show(tester);
      await tester.drag(find.byType(PageView), const Offset(-300, 0));
      await tester.pumpAndSettle();
      expect(find.text('Openings'), findsOneWidget);

      await tester.drag(cardOf(opening.id), const Offset(300, 0));
      await tester.pumpAndSettle();
      expect(scene.repertoire.openings, hasLength(1));
      expect(find.text('Openings'), findsNothing);
      expect(tester.takeException(), isNull);
    });

    testWidgets('a screen reader finds Remove from repertoire on the card', (
      tester,
    ) async {
      final semantics = tester.ensureSemantics();
      final scene = _Scene('repertoire-semantics', premium: false);
      addTearDown(scene.clear);
      final opening = await scene.addOpening('B97');
      await scene.addPosition();
      await scene.show(tester);

      final id = CustomSemanticsAction.getIdentifier(
        const CustomSemanticsAction(label: 'Remove from repertoire'),
      );
      final node = tester.getSemantics(cardOf(opening.id));
      expect(node.getSemanticsData().customSemanticsActionIds, contains(id));
      expect(node.getSemanticsData().hasAction(SemanticsAction.tap), isTrue);

      node.owner!.performAction(node.id, SemanticsAction.customAction, id);
      await _frames(tester);
      expect(scene.repertoire.openings, isEmpty);
      await undo(tester, 'Opening removed');
      expect(scene.repertoire.openings.single.id, opening.id);
      semantics.dispose();
    });
  });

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
      expect(find.textContaining('• 30 games'), findsOneWidget);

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

    testWidgets('an ad watched from the unlock row shows every game', (
      tester,
    ) async {
      final scene = await openPetrov(tester, premium: false);
      final list = feedList();
      await tester.scrollUntilVisible(
        find.byKey(unlockRow),
        300,
        scrollable: list,
      );
      scene
        ..asked.clear()
        ..grant = true;
      await tester.tap(find.byKey(const ValueKey('repertoire_unlock_games')));
      await tester.pumpAndSettle();
      expect(scene.asked, [(kRepertoireUnlockRowFeature, true)]);
      expect(find.byKey(unlockRow, skipOffstage: false), findsNothing);
      await tester.scrollUntilVisible(
        find.byKey(const ValueKey('smart_g29')),
        300,
        scrollable: list,
      );
      expect(find.byKey(const ValueKey('smart_g29')), findsOneWidget);
      // The scroll's idle timer runs out before the page goes.
      await tester.pump(const Duration(milliseconds: 300));
      expect(tester.takeException(), isNull);
    });

    testWidgets('Premium sees every game and is never asked', (tester) async {
      final scene = await openPetrov(tester, premium: true);
      final list = feedList();
      await tester.scrollUntilVisible(
        find.byKey(const ValueKey('smart_g29')),
        300,
        scrollable: list,
      );
      await tester.drag(list, const Offset(0, -3000));
      await tester.pumpAndSettle();
      expect(find.byKey(unlockRow, skipOffstage: false), findsNothing);
      expect(scene.asked, isEmpty);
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
