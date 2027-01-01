import 'dart:async';
import 'dart:convert';

import 'package:chessever2/repository/api_utils/api_exceptions.dart';
import 'package:chessever2/repository/library/library_game_event.dart';
import 'package:chessever2/repository/library/library_repository.dart';
import 'package:chessever2/repository/library/models/library_folder.dart';
import 'package:chessever2/repository/library/models/saved_analysis.dart';
import 'package:chessever2/repository/liked_games/liked_games_provider.dart';
import 'package:chessever2/repository/library/saved_game_edits.dart';
import 'package:chessever2/repository/library/saved_game_order.dart';
import 'package:chessever2/repository/sqlite/app_database.dart';
import 'package:chessever2/revenue_cat_service/subscribe_state.dart';
import 'package:chessever2/screens/chessboard/analysis/chess_game.dart';
import 'package:chessever2/screens/chessboard/provider/chess_board_screen_provider_new.dart';
import 'package:chessever2/screens/chessboard/view_model/chess_board_state_new.dart';
import 'package:chessever2/screens/chessboard/widgets/save_analysis_sheet.dart';
import 'package:chessever2/screens/library/pgn_import_preview_screen.dart';
import 'package:chessever2/screens/library/providers/library_folders_provider.dart';
import 'package:chessever2/screens/library/widgets/add_to_folder_sheet.dart';
import 'package:chessever2/screens/library/widgets/bulk_add_to_folder_sheet.dart';
import 'package:chessever2/screens/library/widgets/import_pgn_to_folder_sheet.dart';
import 'package:chessever2/screens/library/widgets/move_game_to_database_sheet.dart';
import 'package:chessever2/utils/pgn_date.dart';
import 'package:chessever2/utils/responsive_helper.dart';
import 'package:chessever2/widgets/app_snack.dart';
import 'package:chessever2/widgets/game_filter/filter_popup_components.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:http/testing.dart';
import 'package:sentry_flutter/sentry_flutter.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

final _database = LibraryFolder(
  id: 'database-1',
  userId: 'user-1',
  name: 'Opening preparation',
  color: '#0FB4E5',
  icon: 'database',
  orderIndex: 0,
  createdAt: DateTime(2026),
  updatedAt: DateTime(2026),
);

final _games = [
  ChessGame.fromPgn('import-1', '''
[Event "Imported collection"]
[White "White One"]
[Black "Black One"]
[Result "1-0"]

1. e4 e5 1-0
'''),
  ChessGame.fromPgn('import-2', '''
[Event "Imported collection"]
[White "White Two"]
[Black "Black Two"]
[Result "0-1"]

1. d4 d5 0-1
'''),
];

class _LibraryRepository extends LibraryRepository {
  int folderReads = 0;
  Future<List<LibraryFolder>> Function()? fetchFolders;
  final saved = <SavedAnalysis>[];

  @override
  Future<List<LibraryFolder>> getFolders() async {
    folderReads++;
    return fetchFolders == null ? [_database] : await fetchFolders!();
  }

  @override
  Future<SavedGameFileOrder> startFileOrder() async =>
      SavedGameFileOrder(DateTime.utc(2026));

  @override
  Future<void> createSavedAnalysesBulk(List<SavedAnalysis> analyses) async {
    saved.addAll(analyses);
  }
}

/// A slow line to the server that can go dead between two writes.
class _FlakyLibrary extends _LibraryRepository {
  bool offline = false;

  /// Writes that still get through; null for all of them.
  int? writesLeft;

  void _write() {
    if (writesLeft == 0) throw NetworkException('No internet connection');
    if (writesLeft != null) writesLeft = writesLeft! - 1;
  }

  @override
  Future<int> getTotalAnalysisCountForCurrentUser() async {
    await Future<void>.delayed(const Duration(milliseconds: 400));
    if (offline) throw NetworkException('No internet connection');
    return saved.length;
  }

  @override
  Future<ResolvedLibraryGameEvent?> resolveCanonicalGameEvent({
    String? sourceGameId,
    String? sourceTournamentId,
  }) async => null;

  @override
  Future<Set<String>> getExistingSourceGameIdsInFolder({
    required String folderId,
    required List<String> sourceGameIds,
  }) async => {
    for (final row in saved)
      if (row.folderId == folderId) ?row.sourceGameId,
  };

  final created = <LibraryFolder>[];

  @override
  Future<LibraryFolder> createFolder({
    required String name,
    String? color,
    String? icon,
    int? orderIndex,
    String? parentId,
    String nodeType = LibraryFolder.nodeTypeFolder,
  }) async {
    _write();
    final folder = _database.copyWith(
      id: 'created-${created.length}',
      name: name,
      parentId: parentId,
      nodeType: nodeType,
    );
    created.add(folder);
    return folder;
  }

  @override
  Future<List<LibraryFolder>> getFolders() async => [
    ...await super.getFolders(),
    ...created,
  ];

  @override
  Future<List<SavedAnalysis>> getSavedAnalysesBySourceGame({
    required String sourceGameId,
  }) async => [];

  @override
  Future<SavedAnalysis> createSavedAnalysis(
    SavedAnalysis analysis, {
    DateTime? savedAt,
  }) async {
    await Future<void>.delayed(const Duration(milliseconds: 300));
    _write();
    final row = analysis.copyWith(id: 'row-${saved.length}');
    saved.add(row);
    return row;
  }

  /// The database of every game that was moved.
  final moves = <String>[];

  @override
  Future<void> moveAnalysisToFolder(String analysisId, String folderId) async {
    _write();
    moves.add(folderId);
  }

  @override
  Future<void> createSavedAnalysesBulk(List<SavedAnalysis> analyses) async {
    _write();
    saved.addAll(analyses);
  }
}

class _Subscription extends StateNotifier<SubscriptionState>
    implements SubscriptionNotifier {
  _Subscription({required bool paid})
    : super(SubscriptionState(isSubscribed: paid));

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

Future<void> _openImportSheet(
  WidgetTester tester, {
  required _LibraryRepository repository,
  required LibraryFolderStreamFactory streamFactory,
  bool bulk = false,
}) async {
  tester.view.physicalSize = const Size(393, 852);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.resetPhysicalSize);
  addTearDown(tester.view.resetDevicePixelRatio);

  await tester.pumpWidget(
    ProviderScope(
      overrides: [
        libraryRepositoryProvider.overrideWithValue(repository),
        libraryFolderAuthenticatedUserIdProvider.overrideWithValue('user-1'),
        libraryFolderStreamFactoryProvider.overrideWithValue(streamFactory),
        subscriptionProvider.overrideWith((ref) => _Subscription(paid: true)),
      ],
      child: MaterialApp(
        builder: (context, child) {
          ResponsiveHelper.init(context);
          return child!;
        },
        home: Builder(
          builder:
              (context) => Scaffold(
                body: TextButton(
                  onPressed: () {
                    if (bulk) {
                      showBulkAddToFolderSheet(
                        context: context,
                        games:
                            buildPgnImportBoardNavigation(
                              visibleGames: _games,
                              selectedIndex: 0,
                            ).games,
                        sourceLabel: 'shared.pgn',
                      );
                      return;
                    }
                    Navigator.of(context).push(
                      MaterialPageRoute<void>(
                        builder:
                            (_) => PgnImportPreviewScreen(
                              games: _games,
                              sourceLabel: 'shared.pgn',
                            ),
                      ),
                    );
                  },
                  child: const Text('Open PGN'),
                ),
              ),
        ),
      ),
    ),
  );
  await tester.pumpAndSettle();
  await tester.tap(find.text('Open PGN'));
  await tester.pumpAndSettle();
  if (!bulk) await tester.tap(find.byTooltip('Save to folder'));
  await tester.pump();
  await tester.pump(const Duration(seconds: 1));
  expect(
    find.text(bulk ? 'Add to My Library' : 'Import to My Library'),
    findsOneWidget,
  );
}

class _Board extends StateNotifier<AsyncValue<ChessBoardStateNew>>
    implements ChessBoardScreenNotifierNew {
  _Board(ChessBoardStateNew initial) : super(AsyncData(initial));

  @override
  SavedAnalysisData? get savedAnalysisData => null;

  @override
  dynamic noSuchMethod(Invocation invocation) => null;
}

/// A phone's disk with nothing on it.
class _EmptyDisk extends Fake implements AppDatabase {
  @override
  Future<String?> getString(String key) async => null;
  @override
  Future<void> remove(String key) async {}
}

class _NoLikes extends LikedGamesNotifier {
  @override
  Future<List<SavedAnalysis>> build() async => const [];

  @override
  Future<void> refresh() async {}
}

Future<void> _signIn() => Supabase.instance.client.auth.recoverSession(
  jsonEncode(
    Session(
      accessToken: 'test-access-token',
      refreshToken: 'test-refresh-token',
      tokenType: 'bearer',
      expiresIn: 3600,
      user: const User(
        id: 'user-1',
        appMetadata: {},
        userMetadata: {},
        aud: 'authenticated',
        createdAt: '2026-09-08T00:00:00Z',
      ),
    ).toJson(),
  ),
);

/// Home, with a page on it that opens a save sheet: closing one screen too
/// many shows.
Future<void> _openPageThatSaves(
  WidgetTester tester, {
  required LibraryRepository repository,
  required bool paid,
  required Future<void> Function(BuildContext context) save,
  List<LibraryFolder>? folders,
  List<Override> overrides = const [],
}) async {
  tester.view.physicalSize = const Size(393, 852);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  await _signIn();
  await tester.pumpWidget(
    ProviderScope(
      overrides: [
        libraryRepositoryProvider.overrideWithValue(repository),
        libraryFolderAuthenticatedUserIdProvider.overrideWithValue('user-1'),
        libraryFolderStreamFactoryProvider.overrideWithValue(
          () => Stream.value(folders ?? [_database]),
        ),
        subscribedBooksProvider.overrideWith((ref) async => []),
        subscriptionProvider.overrideWith((ref) => _Subscription(paid: paid)),
        ...overrides,
      ],
      child: MaterialApp(
        builder: (context, child) {
          ResponsiveHelper.init(context);
          return child!;
        },
        initialRoute: '/page',
        routes: {
          '/': (_) => const Scaffold(body: Text('Home')),
          '/page': (_) => Builder(
            builder: (context) => Scaffold(
              body: TextButton(
                onPressed: () => unawaited(save(context)),
                child: const Text('Save'),
              ),
            ),
          ),
        },
      ),
    ),
  );
  await tester.pumpAndSettle();
}

/// Two taps, as fast as a thumb goes.
Future<void> _tapTwice(WidgetTester tester, Finder target) async {
  final spot = tester.getCenter(target);
  await tester.tapAt(spot);
  await tester.pump(const Duration(milliseconds: 120));
  await tester.tapAt(spot);
  await tester.pump(const Duration(seconds: 1));
  await tester.pumpAndSettle();
}

void main() {
  setUpAll(() async {
    TestWidgetsFlutterBinding.ensureInitialized();
    SharedPreferences.setMockInitialValues({});
    final fonts =
        FontLoader('InterDisplay')
          ..addFont(rootBundle.load('assets/fonts/Inter-Regular.otf'))
          ..addFont(rootBundle.load('assets/fonts/Inter-Medium.otf'))
          ..addFont(rootBundle.load('assets/fonts/Inter-Bold.otf'));
    await fonts.load();
    await Supabase.initialize(
      url: 'https://placeholder.supabase.co',
      publishableKey: 'placeholder-publishable-key',
      authOptions: const FlutterAuthClientOptions(autoRefreshToken: false),
      httpClient: MockClient((request) async {
        throw StateError('Unexpected network request: ${request.url.path}');
      }),
    );
  });

  tearDownAll(() => Supabase.instance.dispose());

  testWidgets('Realtime failure does not hide loaded import destinations', (
    tester,
  ) async {
    final updates = StreamController<List<LibraryFolder>>();
    addTearDown(updates.close);
    await _openImportSheet(
      tester,
      repository: _LibraryRepository(),
      streamFactory: () => updates.stream,
    );
    updates.add([_database]);
    await tester.pumpAndSettle();
    await tester.tap(find.text(_database.name));
    await tester.pumpAndSettle();
    expect(find.text('Import (1)'), findsOneWidget);

    updates.addError(
      const RealtimeSubscribeException(RealtimeSubscribeStatus.channelError),
    );
    await tester.pumpAndSettle();

    expect(find.text('Couldn’t load your databases'), findsNothing);
    expect(find.text(_database.name), findsOneWidget);
    expect(find.text('Import (1)'), findsOneWidget);
    expect(
      tester
          .widget<PgnImportPreviewScreen>(
            find.byType(PgnImportPreviewScreen, skipOffstage: false),
          )
          .games,
      same(_games),
    );
  });

  testWidgets('Realtime failure before first data uses an HTTP folder read', (
    tester,
  ) async {
    final repository = _LibraryRepository();
    await _openImportSheet(
      tester,
      repository: repository,
      streamFactory:
          () => Stream.error(
            const RealtimeSubscribeException(RealtimeSubscribeStatus.timedOut),
          ),
    );
    await tester.pumpAndSettle();

    expect(find.text('Couldn’t load your databases'), findsNothing);
    expect(find.text(_database.name), findsOneWidget);
    expect(repository.folderReads, 1);
  });

  testWidgets('Retry recovers a failed HTTP fallback without losing the PGN', (
    tester,
  ) async {
    final repository =
        _LibraryRepository()
          ..fetchFolders = () async => throw StateError('HTTP read failed');
    var subscriptions = 0;
    await _openImportSheet(
      tester,
      repository: repository,
      streamFactory: () {
        subscriptions++;
        return Stream.error(
          const RealtimeSubscribeException(RealtimeSubscribeStatus.timedOut),
        );
      },
    );
    await tester.pumpAndSettle();
    expect(find.text('Couldn’t load your databases'), findsOneWidget);
    expect(find.text('No folders yet. Create one below.'), findsNothing);

    repository.fetchFolders = null;
    await tester.tap(find.text('Retry'));
    await tester.pumpAndSettle();

    expect(find.text('Couldn’t load your databases'), findsNothing);
    expect(find.text(_database.name), findsOneWidget);
    expect(subscriptions, 2);
    expect(repository.folderReads, 2);
    expect(
      tester
          .widget<PgnImportPreviewScreen>(
            find.byType(PgnImportPreviewScreen, skipOffstage: false),
          )
          .games,
      same(_games),
    );
  });

  testWidgets('a stalled HTTP fallback ends in Retry instead of spinning', (
    tester,
  ) async {
    final stalled = Completer<List<LibraryFolder>>();
    final repository =
        _LibraryRepository()..fetchFolders = () => stalled.future;
    await _openImportSheet(
      tester,
      repository: repository,
      streamFactory:
          () => Stream.error(
            const RealtimeSubscribeException(RealtimeSubscribeStatus.timedOut),
          ),
    );
    await tester.pump(const Duration(seconds: 10));
    await tester.pumpAndSettle();
    expect(find.text('Retry'), findsOneWidget);
    expect(find.byType(CircularProgressIndicator), findsNothing);

    stalled.complete([_database]);
    await tester.pumpAndSettle();
    expect(find.text('Retry'), findsOneWidget);
  });

  testWidgets('the bulk save picker can retry the same folder loading error', (
    tester,
  ) async {
    var fail = true;
    await _openImportSheet(
      tester,
      repository: _LibraryRepository(),
      bulk: true,
      streamFactory:
          () =>
              fail
                  ? Stream.error(
                    StateError('Folder read failed'),
                    StackTrace.empty,
                  )
                  : Stream.value([_database]),
    );
    await tester.pumpAndSettle();
    expect(find.text('Retry'), findsOneWidget);

    fail = false;
    await tester.tap(find.text('Retry'));
    await tester.pumpAndSettle();
    expect(find.text(_database.name), findsOneWidget);
    expect(find.text('Couldn’t load your databases'), findsNothing);
    expect(find.text('Error loading folders'), findsNothing);
  });

  testWidgets('the bulk save picker offers databases, not the folder they are '
      'in', (tester) async {
    final folder = _database.copyWith(
      id: 'folder-1',
      name: 'My Folder',
      nodeType: LibraryFolder.nodeTypeFolder,
    );
    await _openImportSheet(
      tester,
      repository: _LibraryRepository(),
      bulk: true,
      streamFactory: () => Stream.value([
        folder,
        _database.copyWith(parentId: folder.id),
      ]),
    );
    await tester.pumpAndSettle();

    // A tick here left the Add button grey, without a word.
    await tester.tap(find.text('My Folder'));
    await tester.pumpAndSettle();
    expect(find.byIcon(Icons.check_circle_rounded), findsNothing);

    await tester.tap(find.text(_database.name));
    await tester.pumpAndSettle();
    expect(find.text('Add (1)'), findsOneWidget);
  });

  testWidgets('live recovery wins over an older in-flight HTTP snapshot', (
    tester,
  ) async {
    final snapshot = Completer<List<LibraryFolder>>();
    final repository =
        _LibraryRepository()..fetchFolders = () => snapshot.future;
    final updates = StreamController<List<LibraryFolder>>();
    addTearDown(updates.close);
    await _openImportSheet(
      tester,
      repository: repository,
      streamFactory: () => updates.stream,
    );
    for (var i = 0; i < 3; i++) {
      updates.addError(
        const RealtimeSubscribeException(RealtimeSubscribeStatus.channelError),
      );
    }
    await tester.pump();
    expect(repository.folderReads, 1);

    final renamed = _database.copyWith(name: 'Updated preparation');
    updates.add([renamed]);
    await tester.pumpAndSettle();
    expect(find.text(renamed.name), findsOneWidget);

    snapshot.complete([_database]);
    await tester.pumpAndSettle();
    expect(find.text(renamed.name), findsOneWidget);
    expect(find.text(_database.name), findsNothing);

    updates.add([]);
    await tester.pumpAndSettle();
    expect(find.text(renamed.name), findsNothing);
    expect(find.text('No folders yet. Create one below.'), findsOneWidget);
  });

  test(
    'an old account’s pending snapshot cannot populate the new account',
    () async {
      final userIdProvider = StateProvider<String>((ref) => 'user-1');
      final snapshot = Completer<List<LibraryFolder>>();
      final repository =
          _LibraryRepository()..fetchFolders = () => snapshot.future;
      final updates = StreamController<List<LibraryFolder>>.broadcast();
      addTearDown(updates.close);
      final container = ProviderContainer(
        overrides: [
          libraryRepositoryProvider.overrideWithValue(repository),
          libraryFolderAuthenticatedUserIdProvider.overrideWith(
            (ref) => ref.watch(userIdProvider),
          ),
          libraryFolderStreamFactoryProvider.overrideWithValue(
            () => updates.stream,
          ),
        ],
      );
      addTearDown(container.dispose);
      final emitted = <List<LibraryFolder>>[];
      container.listen(
        libraryFoldersStreamProvider,
        (_, next) => next.whenData(emitted.add),
        fireImmediately: true,
      );
      updates.addError(
        const RealtimeSubscribeException(RealtimeSubscribeStatus.channelError),
      );
      await Future<void>.delayed(Duration.zero);
      expect(repository.folderReads, 1);

      container.read(userIdProvider.notifier).state = 'user-2';
      await container.pump();
      final other = _database.copyWith(id: 'database-2', userId: 'user-2');
      updates.add([other]);
      await container.read(libraryFoldersStreamProvider.future);
      snapshot.complete([_database]);
      await Future<void>.delayed(Duration.zero);

      expect(emitted, [
        [other],
      ]);
      expect(container.read(libraryFoldersStreamProvider).requireValue, [
        other,
      ]);
    },
  );

  test(
    'non-Realtime errors remain visible and receive scoped Sentry context',
    () async {
      final events = <SentryEvent>[];
      await Sentry.init((options) {
        options.dsn = 'https://public@example.invalid/1';
        options.sendClientReports = false;
        options.beforeSend = (event, hint) {
          events.add(event);
          return null; // Inspect locally; never send test events to Sentry.
        };
      });
      addTearDown(Sentry.close);
      final repository = _LibraryRepository();
      final updates = StreamController<List<LibraryFolder>>();
      addTearDown(updates.close);
      final container = ProviderContainer(
        overrides: [
          libraryRepositoryProvider.overrideWithValue(repository),
          libraryFolderAuthenticatedUserIdProvider.overrideWithValue('user-1'),
          libraryFolderStreamFactoryProvider.overrideWithValue(
            () => updates.stream,
          ),
        ],
      );
      addTearDown(container.dispose);
      container.listen(libraryFoldersStreamProvider, (_, __) {});
      final error = StateError('Invalid folder response');
      final result = container.read(libraryFoldersStreamProvider.future);
      updates.addError(error, StackTrace.current);
      await expectLater(result, throwsA(same(error)));
      for (var i = 0; i < 20 && events.isEmpty; i++) {
        await Future<void>.delayed(Duration.zero);
      }

      expect(repository.folderReads, 0);
      expect(events, hasLength(1));
      expect(events.single.user?.id, 'user-1');
      expect(events.single.tags?['area'], 'library_destinations');
      expect(events.single.tags?['stage'], 'stream');
      updates.addError(error, StackTrace.current);
      await Future<void>.delayed(Duration.zero);
      expect(events, hasLength(1));

      updates.add([_database]);
      await Future<void>.delayed(Duration.zero);
      updates.addError(StateError('A later failure'), StackTrace.current);
      for (var i = 0; i < 20 && events.length < 2; i++) {
        await Future<void>.delayed(Duration.zero);
      }
      expect(events, hasLength(2));
    },
  );

  testWidgets('a refused folder subscription still saves the parsed games', (
    tester,
  ) async {
    await _signIn();
    final repository = _LibraryRepository();
    await _openImportSheet(
      tester,
      repository: repository,
      streamFactory:
          () => Stream.error(
            // CHESSEVER-1WJ reports refused user_folders subscriptions on
            // phones. Importing must still work when HTTP succeeds.
            RealtimeSubscribeException(
              RealtimeSubscribeStatus.channelError,
              Exception(
                'Unable to subscribe to changes with given parameters. '
                'Please check Realtime is enabled for the given connect '
                'parameters: [event: *, schema: public, table: user_folders, '
                'filters: [{"user_id", "eq", "user-1", false}], select: nil]',
              ),
            ),
          ),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.text(_database.name));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Import (1)'));
    await tester.pumpAndSettle();

    expect(repository.saved, hasLength(2));
    expect(
      repository.saved.map((row) => row.folderId),
      everyElement(_database.id),
    );
    expect(repository.saved.map((row) => row.chessGame), orderedEquals(_games));
    expect(find.byType(PgnImportPreviewScreen), findsNothing);
    expect(find.text('Open PGN'), findsOneWidget);
  });

  final board = buildPgnImportBoardNavigation(
    visibleGames: _games,
    selectedIndex: 0,
  ).games;
  final second = _database.copyWith(id: 'database-2', name: 'Endgames');

  for (final bulk in [false, true]) {
    testWidgets('two quick taps save ${bulk ? 'a selection' : 'a game'} once '
        'and close only the sheet', (tester) async {
      final repository = _FlakyLibrary();
      await _openPageThatSaves(
        tester,
        repository: repository,
        paid: false,
        save: (context) => bulk
            ? showBulkAddToFolderSheet(context: context, games: board)
            : showAddToFolderSheet(context: context, game: board.first),
      );
      await _tapTwice(tester, find.text('Save'));
      expect(find.text('New Database'), findsOneWidget, reason: 'one sheet');

      await tester.tap(find.text(_database.name).last);
      await tester.pumpAndSettle();
      await _tapTwice(tester, find.text('Add (1)'));

      expect(repository.saved, hasLength(bulk ? board.length : 1));
      expect(find.text('Save'), findsOneWidget, reason: 'the page stays open');
    });
  }

  for (final games in [board.take(1).toList(), board]) {
    testWidgets('saving ${games.length} of a selection is counted in words that '
        'fit', (tester) async {
      await _openPageThatSaves(
        tester,
        repository: _FlakyLibrary(),
        paid: false,
        save: (context) =>
            showBulkAddToFolderSheet(context: context, games: games),
      );
      await tester.tap(find.text('Save'));
      await tester.pumpAndSettle();
      await tester.tap(find.text(_database.name).last);
      await tester.pumpAndSettle();
      await tester.tap(find.text('Add (1)'));
      await tester.pump(const Duration(milliseconds: 500));
      await tester.pump(const Duration(milliseconds: 500));
      final count = games.length == 1 ? '1 entry' : '${games.length} entries';
      expect(find.text('Added $count to your folders'), findsOneWidget);
      await tester.pumpAndSettle(const Duration(seconds: 1));
    });
  }

  testWidgets('a filter window on a small phone with larger text shows its '
      'button whole', (tester) async {
    tester.view.physicalSize = const Size(360, 740);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      MaterialApp(
        builder: (context, child) {
          ResponsiveHelper.init(context);
          return MediaQuery.withClampedTextScaling(
            minScaleFactor: 1.15,
            child: child!,
          );
        },
        home: Builder(
          builder: (context) => Center(
            child: FilterPopupFrame(
              sections: const [],
              onReset: () {},
              onApply: () {},
            ),
          ),
        ),
      ),
    );
    final label = tester.renderObject<RenderParagraph>(
      find.text('Apply Filters'),
    );
    expect(label.didExceedMaxLines, isFalse);
  });

  testWidgets('a message for a page that is gone is said on the next one', (
    tester,
  ) async {
    late ScaffoldMessengerState messenger;
    await tester.pumpWidget(
      MaterialApp(
        scaffoldMessengerKey: appMessengerKey,
        builder: (context, child) {
          ResponsiveHelper.init(context);
          return child!;
        },
        home: const Scaffold(body: Text('Today')),
      ),
    );
    final navigator = tester.state<NavigatorState>(find.byType(Navigator));
    unawaited(
      navigator.push(
        MaterialPageRoute<void>(
          builder: (_) => ScaffoldMessenger(
            child: Builder(
              builder: (context) {
                messenger = ScaffoldMessenger.of(context);
                return const Scaffold(body: Text('Events'));
              },
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    navigator.pop();
    await tester.pumpAndSettle();

    showAppSnackOn(messenger, '12 PGNs copied');
    await tester.pump(const Duration(milliseconds: 500));
    expect(find.text('12 PGNs copied'), findsOneWidget);
    await tester.pumpAndSettle(const Duration(seconds: 1));
  });

  testWidgets('without a connection both save buttons say so', (tester) async {
    final repository = _FlakyLibrary()..offline = true;
    await _openPageThatSaves(
      tester,
      repository: repository,
      paid: false,
      save: (context) =>
          showAddToFolderSheet(context: context, game: board.first),
    );
    // In sight, not under the sheet.
    final message = find.byType(AppSnackCapsule).hitTestable();
    await tester.tap(find.text('Save'));
    await tester.pump(const Duration(milliseconds: 500));
    await tester.pump(const Duration(milliseconds: 500));
    expect(message, findsOneWidget, reason: 'on the page');
    expect(tester.takeException(), isNull);
    await tester.pumpAndSettle(const Duration(seconds: 1));

    // Again, with the line lost once the sheet is open.
    repository.offline = false;
    await tester.tap(find.text('Save'));
    await tester.pump(const Duration(seconds: 1));
    await tester.pumpAndSettle();
    await tester.tap(find.text(_database.name).last);
    await tester.pumpAndSettle();
    repository.offline = true;
    await tester.tap(find.text('Add (1)'));
    await tester.pump(const Duration(milliseconds: 500));
    await tester.pump(const Duration(milliseconds: 500));
    expect(message, findsOneWidget, reason: 'over the sheet');
    expect(tester.takeException(), isNull);
    await tester.pumpAndSettle(const Duration(seconds: 1));
    expect(message, findsNothing, reason: 'it leaves by itself');
  });

  testWidgets('a save cut off halfway goes on where it stopped', (
    tester,
  ) async {
    final repository = _FlakyLibrary()..writesLeft = 1;
    await _openPageThatSaves(
      tester,
      repository: repository,
      paid: true,
      folders: [_database, second],
      save: (context) =>
          showAddToFolderSheet(context: context, game: board.first),
    );
    await tester.tap(find.text('Save'));
    await tester.pumpAndSettle();
    await tester.tap(find.text(_database.name).last);
    await tester.tap(find.text(second.name).last);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Add (2)'));
    await tester.pumpAndSettle();
    expect(repository.saved, hasLength(1));

    repository.writesLeft = null;
    await tester.tap(find.text('Add (2)'));
    await tester.pumpAndSettle();
    expect(repository.saved.map((row) => row.folderId), [
      _database.id,
      second.id,
    ]);
  });

  testWidgets('an import cut off halfway does not import games twice', (
    tester,
  ) async {
    final repository = _FlakyLibrary()..writesLeft = 1;
    final games = [
      for (var i = 0; i < 300; i++)
        ChessGame.fromPgn('import-$i', '[White "White $i"]\n\n1. e4 e5 *'),
    ];
    await _openPageThatSaves(
      tester,
      repository: repository,
      paid: true,
      folders: [_database, second],
      save: (context) =>
          showImportPgnToFolderSheet(context: context, games: games),
    );
    await tester.tap(find.text('Save'));
    await tester.pumpAndSettle();
    await tester.tap(find.text(_database.name));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Import (1)'));
    await tester.pumpAndSettle();
    expect(repository.saved, hasLength(250));

    repository.writesLeft = null;
    // Into another database first: the rest of this one still waits.
    await tester.tap(find.text(_database.name));
    await tester.tap(find.text(second.name));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Import (1)'));
    await tester.pumpAndSettle(const Duration(seconds: 1));
    expect(repository.saved, hasLength(550));
    await tester.tap(find.text('Save'));
    await tester.pumpAndSettle();
    await tester.tap(find.text(_database.name));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Import (1)'));
    await tester.pumpAndSettle();
    final first = [
      for (final row in repository.saved)
        if (row.folderId == _database.id) row,
    ];
    expect(first.map((row) => row.chessGame), orderedEquals(games));
    // The database lists the newest first.
    final listed = [...first]
      ..sort((a, b) => b.createdAt.compareTo(a.createdAt));
    expect(
      listed.map((row) => row.chessGame),
      orderedEquals(games),
      reason: 'in the order of the file',
    );
    expect({for (final row in listed) row.createdAt}, hasLength(games.length));
  });

  testWidgets('a move can be undone, and says so when that fails', (
    tester,
  ) async {
    final repository = _FlakyLibrary()..writesLeft = 1;
    final other = _database.copyWith(id: 'database-2', name: 'Endgames');
    var listed = 0;
    // Not until all is still: by then the snack has left.
    Future<void> settle() async {
      for (var i = 0; i < 10; i++) {
        await tester.pump(const Duration(milliseconds: 100));
      }
    }

    await _openPageThatSaves(
      tester,
      repository: repository,
      paid: true,
      folders: [_database, other],
      overrides: [
        folderAnalysisCountProvider.overrideWith((ref, id) async => 1),
      ],
      save: (context) => showMoveGameToDatabaseSheet(
        context: context,
        analysis: SavedAnalysis(
          id: 'row-1',
          userId: 'user-1',
          folderId: _database.id,
          title: 'White One vs Black One',
          chessGame: _games.first,
          analysisState: const {},
          variationComments: const {},
          moveNags: const {},
          lastViewedPosition: 0,
          tags: const [],
          isFavorite: false,
          createdAt: DateTime(2026),
          updatedAt: DateTime(2026),
        ),
        onMoved: () => listed++,
      ),
    );
    await tester.tap(find.text('Save'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Endgames'));
    await settle();
    expect(repository.moves, ['database-2']);
    expect(listed, 1);

    // The line is dead when Undo is tapped, and back for the second try.
    await tester.tap(find.text('Undo'));
    await settle();
    expect(find.text('Try again'), findsOneWidget);
    repository.writesLeft = null;
    await tester.tap(find.text('Try again'));
    await settle();
    expect(repository.moves, ['database-2', 'database-1']);
    expect(listed, 2, reason: 'the list shows the game again');
    await tester.pumpAndSettle(const Duration(seconds: 10));
  });

  group('the board\'s Save sheet', () {
    // Analysis cleared, so the save does not look for a stored report.
    final open = ChessBoardStateNew(game: board.first);
    ChessBoardStateNew stateOf({String? date, String? round}) => open.copyWith(
      analysisState: open.analysisState.copyWith(
        game: _games.first.copyWith(
          analysisCleared: true,
          metadata: {..._games.first.metadata, 'Date': ?date, 'Round': ?round},
        ),
      ),
    );
    final params = ChessBoardProviderParams(game: board.first, index: 0);
    Future<void> openSheet(
      WidgetTester tester,
      _FlakyLibrary repository, {
      required bool paid,
      String? date,
      String? round,
    }) async {
      final state = stateOf(date: date, round: round);
      await _openPageThatSaves(
        tester,
        repository: repository,
        paid: paid,
        save: (context) => showSaveAnalysisSheet(
          context: context,
          state: state,
          params: params,
        ),
        overrides: [
          chessBoardScreenProviderNew(
            params,
          ).overrideWith((ref) => _Board(state)),
          likedGamesProvider.overrideWith(_NoLikes.new),
          savedGameEditsProvider.overrideWithValue(
            SavedGameEdits(_EmptyDisk.new),
          ),
          likedGamePendingTagsProvider(
            board.first.likeId,
          ).overrideWith((ref) => const <String>[]),
          folderAnalysisCountProvider.overrideWith((ref, id) async => 1),
        ],
      );
      await tester.tap(find.text('Save'));
      await tester.pumpAndSettle();
    }

    final saveButton = find.widgetWithText(FilledButton, 'Save Analysis');

    testWidgets('saves once for two quick taps', (tester) async {
      final repository = _FlakyLibrary();
      await openSheet(tester, repository, paid: false);
      await tester.tap(find.text(_database.name));
      await tester.pumpAndSettle();
      await _tapTwice(tester, saveButton);

      expect(repository.saved, hasLength(1));
      expect(find.text('Save'), findsOneWidget, reason: 'the page stays open');
    });

    testWidgets('keeps the day of a game', (tester) async {
      for (final date in const [
        // The explorer, the board editor and an empty board wrote it so.
        '2027-01-31',
        // What the sheet then stored.
        '2027-01-31.??.??',
        '2027.01.31',
      ]) {
        final repository = _FlakyLibrary();
        await openSheet(tester, repository, paid: false, date: date);
        await tester.tap(find.text(_database.name));
        await tester.pumpAndSettle();
        await tester.tap(saveButton);
        await tester.pumpAndSettle();
        expect(
          repository.saved.single.chessGame.metadata['Date'],
          '2027.01.31',
          reason: date,
        );
      }
      expect(pgnDateParts('2027.??.??'), (year: '2027', month: '', day: ''));
      expect(parsePgnDate('2027.02.31'), isNull);
      expect(parsePgnDate('????.??.??'), isNull);
    });

    testWidgets('does not store the app\'s own name for no round', (
      tester,
    ) async {
      final repository = _FlakyLibrary();
      await openSheet(tester, repository, paid: false, round: 'board_editor');
      await tester.tap(find.text(_database.name));
      await tester.pumpAndSettle();
      await tester.tap(saveButton);
      await tester.pumpAndSettle();
      expect(repository.saved.single.chessGame.metadata['Round'], '?');
      expect(isInternalGameLabel('opening_explorer'), isTrue);
      expect(isInternalGameLabel('round-1'), isFalse);
      expect(isInternalGameLabel('aOIR4BIM'), isFalse);
    });

    testWidgets('Cancel closes it also when the page under it is gone', (
      tester,
    ) async {
      await openSheet(tester, _FlakyLibrary(), paid: false);
      // As an alert or a link does that clears the pages under it.
      final navigator = Navigator.of(
        tester.element(find.text('Cancel')),
        rootNavigator: true,
      );
      var sheet = ModalRoute.of(tester.element(find.text('Cancel')))!;
      while (sheet.navigator != navigator) {
        sheet = ModalRoute.of(sheet.navigator!.context)!;
      }
      navigator.removeRouteBelow(sheet);
      await tester.pumpAndSettle();
      expect(find.text('Save', skipOffstage: false), findsNothing);
      await tester.tap(find.text('Cancel'));
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
      expect(find.text('Cancel'), findsNothing);
      expect(find.text('Home'), findsOneWidget);
    });

    testWidgets('makes one new database when the first try is cut off', (
      tester,
    ) async {
      final repository = _FlakyLibrary()
        ..created.add(
          _database.copyWith(id: 'folder', nodeType: 'folder', name: 'Mine'),
        )
        ..writesLeft = 1;
      await openSheet(tester, repository, paid: true);
      await tester.tap(find.text('New Database'));
      await tester.pumpAndSettle();
      await tester.enterText(find.byType(TextField), 'Najdorf');
      await tester.pumpAndSettle();
      await tester.tap(saveButton);
      await tester.pumpAndSettle();
      expect(repository.saved, isEmpty);

      repository.writesLeft = null;
      await tester.tap(saveButton);
      await tester.pumpAndSettle();
      expect(
        repository.created.where((folder) => folder.name == 'Najdorf'),
        hasLength(1),
      );
      expect(repository.saved, hasLength(1));
    });
  });
}
