import 'dart:async';
import 'dart:io';

import 'package:chessever2/providers/auth_state_provider.dart';
import 'package:chessever2/repository/gamebase/gamebase_repository.dart';
import 'package:chessever2/screens/my_prep/models/prep_models.dart';
import 'package:chessever2/screens/my_prep/prep_access.dart';
import 'package:chessever2/screens/my_prep/prep_actions.dart';
import 'package:chessever2/screens/my_prep/prep_source_actions.dart';
import 'package:chessever2/screens/my_prep/providers/prep_known_accounts_provider.dart';
import 'package:chessever2/screens/my_prep/providers/prep_providers.dart';
import 'package:chessever2/screens/my_prep/services/prep_repository.dart';
import 'package:chessever2/screens/my_prep/widgets/prep_dialogs.dart';
import 'package:chessever2/screens/my_prep/widgets/prep_import_dialog.dart';
import 'package:chessever2/screens/my_space/models/space_shortcut.dart';
import 'package:chessever2/screens/my_space/providers/space_auto_provider.dart';
import 'package:chessever2/screens/my_space/providers/space_shortcuts_provider.dart';
import 'package:chessever2/theme/app_theme.dart';
import 'package:chessever2/utils/responsive_helper.dart';
import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';

class _Repository extends PrepRepository {
  _Repository()
    : super(
        GamebaseRepository(
          Dio(),
          baseUrl: 'https://example.test',
          apiKey: 'test',
        ),
      );

  final synced = <String>[];
  bool failDownload = false;
  Completer<void>? importStarted;
  Completer<void>? importReleased;
  Completer<void>? deleteStarted;
  Completer<void>? deleteReleased;

  @override
  Future<File> gamesFile(PrepAccount account) async {
    if (account.source == PrepSource.manual && importReleased != null) {
      if (!(importStarted?.isCompleted ?? true)) importStarted!.complete();
      await importReleased!.future;
    }
    return super.gamesFile(account);
  }

  @override
  Future<void> deleteGames(PrepAccount account) async {
    if (deleteReleased != null) {
      if (!(deleteStarted?.isCompleted ?? true)) deleteStarted!.complete();
      await deleteReleased!.future;
    }
    await super.deleteGames(account);
  }

  @override
  Future<PrepAccount> refreshDetails(PrepAccount account) async => account;

  @override
  Future<PrepAccount> sync(
    PrepAccount account, {
    bool forceRefresh = false,
    bool frequent = false,
    PrepProgress? onProgress,
    CancelToken? cancelToken,
    bool reinstall = false,
    PrepStreamResume? resume,
    void Function(PrepStreamCommit commit)? onBatch,
  }) async {
    synced.add(account.key);
    if (failDownload) throw const PrepException('Offline');
    return account;
  }
}

/// Only initialization is replaced. Adds, dedupe and removals use the real
/// shortcut store in guest/local mode; no Supabase writes are made.
class _Store extends SpaceShortcutsNotifier {
  late Completer<List<SpaceShortcut>> ready;
  final attempts = <SpaceShortcut>[];
  bool failAdd = false;

  @override
  Future<List<SpaceShortcut>> build() => ready.future;

  @override
  Future<bool> add(SpaceShortcut draft) {
    attempts.add(draft);
    if (failAdd) throw StateError('Test shortcut failure');
    return super.add(draft);
  }
}

class _Hidden extends SpaceHiddenAutoKeys {
  @override
  Set<String> build() => {};

  @override
  void hide(String key) => state = {...state, key};

  @override
  void unhide(String key) => state = {...state}..remove(key);
}

class _Routes extends NavigatorObserver {
  late Route<dynamic> last;

  @override
  void didPush(Route<dynamic> route, Route<dynamic>? previousRoute) =>
      last = route;
}

PrepAccount _account(PrepSource source, [String name = 'ClubPlayer']) =>
    PrepAccount(
      source: source,
      username: source == PrepSource.chessever ? '12345' : name,
      externalId: source == PrepSource.chessever ? '12345' : null,
      displayName: 'Club Player',
      // Avoid unrelated background rating lookups in action tests.
      ratings: const {'rapid': 2000},
    );

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late Directory directory;
  late _Repository repo;
  late _Store store;
  late ProviderContainer container;
  late GlobalKey<NavigatorState> navigator;
  late _Routes routes;
  late BuildContext host;
  late WidgetRef hostRef;
  PrepProfile? target;
  Future<void>? action;

  Future<void> loaded() async {
    final done = Completer<void>();
    final subscription = container.listen(prepProfilesProvider, (_, state) {
      if (!state.isLoading && !done.isCompleted) done.complete();
    }, fireImmediately: true);
    await done.future;
    subscription.close();
  }

  setUp(() {
    directory = Directory.systemTemp.createTempSync('prep_auto_shortcut_');
    repo = _Repository();
    store = _Store();
    navigator = GlobalKey<NavigatorState>();
    routes = _Routes();
    target = null;
    action = null;
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(
          const MethodChannel('plugins.flutter.io/path_provider'),
          (_) async => directory.path,
        );
    container = ProviderContainer(
      overrides: [
        currentUserProvider.overrideWithValue(null),
        prepRepositoryProvider.overrideWithValue(repo),
        prepUnlimitedProvider.overrideWithValue(true),
        prepKnownAccountsProvider.overrideWith((_) async => const {}),
        spaceShortcutsProvider.overrideWith(() => store),
        spaceHiddenAutoKeysProvider.overrideWith(_Hidden.new),
      ],
    );
  });

  tearDown(() async {
    await container.read(prepProfilesProvider.notifier).debugDrainWrites();
    container.dispose();
    repo.dispose();
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(
          const MethodChannel('plugins.flutter.io/path_provider'),
          null,
        );
    if (directory.existsSync()) directory.deleteSync(recursive: true);
  });

  Future<void> pump(WidgetTester tester, {bool storeReady = true}) async {
    await tester.runAsync(loaded);
    await tester.runAsync(() async {
      store.ready = Completer<List<SpaceShortcut>>();
    });
    if (storeReady) {
      store.ready.complete([]);
      await tester.runAsync(
        () => container.read(spaceShortcutsProvider.future),
      );
    }
    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        child: MaterialApp(
          navigatorKey: navigator,
          navigatorObservers: [routes],
          theme: AppTheme.darkTheme,
          home: Consumer(
            builder: (context, ref, _) {
              ResponsiveHelper.init(context);
              host = context;
              hostRef = ref;
              return Scaffold(
                body: Column(
                  children: [
                    TextButton(
                      onPressed: () => action = prepAddMine(context, ref),
                      child: const Text('Mine'),
                    ),
                    TextButton(
                      onPressed: () => action = prepAddOpponent(context, ref),
                      child: const Text('Opponent'),
                    ),
                    TextButton(
                      onPressed: () =>
                          action = prepAddAccountTo(context, ref, target!),
                      child: const Text('Attach'),
                    ),
                    TextButton(
                      onPressed: () => action = prepChangeAccount(
                        context,
                        ref,
                        target!,
                        target!.accounts.first,
                      ),
                      child: const Text('Change'),
                    ),
                  ],
                ),
              );
            },
          ),
        ),
      ),
    );
    await tester.pump();
  }

  /// Exercise the real action around its picker boundary. The picker result is
  /// synthetic (validated/scoped accounts), not a live provider lookup. Existing
  /// my_prep_profile_flow_test exercises the actual picker and scope pages.
  Future<void> add(
    WidgetTester tester,
    String button,
    List<PrepAccount>? accounts,
  ) async {
    await tester.runAsync(() => tester.tap(find.text(button)));
    await tester.pumpAndSettle();
    await tester.runAsync(() async {
      navigator.currentState!.pop(
        accounts == null ? null : PrepAddResult.named(accounts),
      );
      await action;
    });
    // Complete the closing route, not the snack's entire four-second lifetime.
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 500));
    await tester.runAsync(() async {
      await action;
      await container.read(prepProfilesProvider.notifier).debugDrainWrites();
    });
    await tester.pump();
  }

  Future<PrepProfile> create(
    WidgetTester tester, {
    PrepKind kind = PrepKind.opponent,
    String name = 'Combined',
    required List<PrepAccount> accounts,
  }) async => (await tester.runAsync(() async {
    final profiles = container.read(prepProfilesProvider.notifier);
    final profile = profiles.create(kind: kind, name: name, accounts: accounts);
    await profiles.debugDrainWrites();
    return profile;
  }))!;

  Future<PrepImportDialog> openImport(
    WidgetTester tester, {
    PrepKind kind = PrepKind.opponent,
  }) async {
    await tester.runAsync(() async {
      action = prepImportSource(host, hostRef, target, kind: kind);
      await Future<void>.delayed(Duration.zero);
    });
    await tester.pumpAndSettle();
    return tester.widget<PrepImportDialog>(find.byType(PrepImportDialog));
  }

  Future<void> closeImport(WidgetTester tester) async {
    navigator.currentState!.pop();
    await tester.pumpAndSettle();
    await tester.runAsync(() async {
      await action;
      await container.read(prepProfilesProvider.notifier).debugDrainWrites();
    });
  }

  const importedGames = '''
[Event "First"]
[White "Club Player"]
[Black "First Opponent"]
[Result "*"]

1. e4 e5 *

[Event "Second"]
[White "Club Player"]
[Black "Second Opponent"]
[Result "*"]

1. d4 d5 *
''';

  testWidgets('shortcut failure cannot roll back successfully imported games', (
    tester,
  ) async {
    await pump(tester);
    store.failAdd = true;
    final dialog = await openImport(tester);
    await tester.runAsync(() async {
      final reading = await dialog.onImport([
        (label: 'Games.pgn', pgn: importedGames),
      ]);
      expect(reading.resolved, isTrue);
      await Future<void>.delayed(Duration.zero);
    });
    await closeImport(tester);
    final profile = container.read(prepProfilesProvider).requireValue.single;
    final file = (await tester.runAsync(
      () => repo.gamesFile(profile.accounts.single),
    ))!;
    expect(profile.gameCount, 2);
    expect(file.readAsStringSync(), contains('Club Player'));
    expect(store.attempts, hasLength(1));
    expect(container.read(spaceShortcutsProvider).requireValue, isEmpty);
    expect(tester.takeException(), isNull);
  });

  testWidgets('failed mixed attachment is atomic and does not create a pin', (
    tester,
  ) async {
    await pump(tester);
    final account = _account(PrepSource.lichess);
    final profiles = container.read(prepProfilesProvider.notifier);
    target = await create(
      tester,
      kind: PrepKind.opponent,
      name: 'Combined',
      accounts: [account],
    );
    await add(tester, 'Attach', [_account(PrepSource.chesscom), account]);
    expect(profiles.byId(target!.id)!.accounts.single.key, account.key);
    expect(store.attempts, isEmpty);
    expect(repo.synced, isEmpty);
  });
}
