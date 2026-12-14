import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:chessever2/repository/gamebase/gamebase_repository.dart';
import 'package:chessever2/screens/my_prep/models/prep_models.dart';
import 'package:chessever2/screens/my_prep/prep_source_actions.dart';
import 'package:chessever2/screens/my_prep/providers/prep_providers.dart';
import 'package:chessever2/screens/my_prep/services/prep_index.dart';
import 'package:chessever2/screens/my_prep/services/prep_repository.dart';
import 'package:chessever2/screens/my_prep/widgets/prep_options_dialog.dart';
import 'package:chessever2/services/game_tree/game_tree_service.dart';
import 'package:chessever2/theme/app_theme.dart';
import 'package:chessever2/utils/responsive_helper.dart';
import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:http/testing.dart';

const _account = PrepAccount(
  source: PrepSource.lichess,
  username: 'SavedHandle',
  lastSyncAtMs: 1,
  syncedScope: 'old scope',
  gameCount: 12,
  preferences: PrepDownloadPreferences(timeControls: {PrepTimeControl.blitz}),
  failedAttempts: 3,
  retryAtMs: 2,
);
const _profile = PrepProfile(
  id: 'delete-download-test',
  kind: PrepKind.opponent,
  name: 'Saved player',
  createdAtMs: 1,
  accounts: [_account],
);

Future<void> _open(
  WidgetTester tester, {
  bool firstDownload = false,
  Future<bool> Function()? onDeleteDownload,
}) async {
  await tester.pumpWidget(
    ProviderScope(
      child: MaterialApp(
        theme: AppTheme.darkTheme,
        home: Consumer(
          builder: (context, ref, _) {
            ResponsiveHelper.init(context);
            return Scaffold(
              body: TextButton(
                onPressed: firstDownload
                    ? () => showPrepDownloadOptionsDialog(
                        context,
                        account: const PrepAccount(
                          source: PrepSource.lichess,
                          username: 'NewHandle',
                        ),
                        download: true,
                      )
                    : onDeleteDownload != null
                    ? () => showPrepDownloadOptionsDialog(
                        context,
                        account: _account,
                        onDeleteDownload: onDeleteDownload,
                      )
                    : () => prepEditDownloadOptions(
                        context,
                        ref,
                        _profile,
                        _account,
                      ),
                child: const Text('Open editor'),
              ),
            );
          },
        ),
      ),
    ),
  );
  await tester.tap(find.text('Open editor'));
  await tester.pumpAndSettle();
}

class _BlockedSyncRepository extends PrepRepository {
  _BlockedSyncRepository()
    : super(
        GamebaseRepository(Dio()),
        client: MockClient((_) async => throw StateError('Unexpected HTTP')),
      );

  int downloads = 0;
  final started = Completer<CancelToken>();
  final finish = Completer<void>();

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
    downloads++;
    if (!started.isCompleted) {
      started.complete(cancelToken!);
      await finish.future;
    }
    // Simulate a late commit that had already started writing when canceled.
    await (await gamesFile(account)).writeAsString('late PGN');
    return account.copyWith(lastSyncAtMs: 5, gameCount: 1);
  }
}

Future<(ProviderContainer, PrepProfile)> _store(PrepRepository repo) async {
  final scratch = Platform.environment['TMPDIR'];
  final root = (scratch == null ? Directory.systemTemp : Directory(scratch))
      .createTempSync('prep_delete_download_');
  final messenger =
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
  const channel = MethodChannel('plugins.flutter.io/path_provider');
  messenger.setMockMethodCallHandler(channel, (_) async => root.path);
  final container = ProviderContainer(
    overrides: [prepRepositoryProvider.overrideWithValue(repo)],
  );
  final loaded = Completer<void>();
  final sub = container.listen(prepProfilesProvider, (_, next) {
    if (!next.isLoading && !loaded.isCompleted) loaded.complete();
  }, fireImmediately: true);
  final store = container.read(prepProfilesProvider.notifier);
  addTearDown(() async {
    await store.debugDrainWrites();
    sub.close();
    container.dispose();
    repo.dispose();
    messenger.setMockMethodCallHandler(channel, null);
    root.deleteSync(recursive: true);
  });
  await loaded.future;
  final profile = store.create(
    kind: PrepKind.opponent,
    name: _profile.name,
    accounts: [
      _account,
      const PrepAccount(source: PrepSource.chesscom, username: 'Other'),
    ],
  );
  return (container, profile);
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  testWidgets('saved archive deletion asks before closing the scope editor', (
    tester,
  ) async {
    await _open(tester);
    final delete = find.text('Delete download');
    expect(delete, findsOneWidget);
    await tester.ensureVisible(delete);
    await tester.tap(delete);
    await tester.pumpAndSettle();
    expect(find.text('Delete download?'), findsOneWidget);
    final cancel = find.text('Cancel').hitTestable();
    expect(cancel, findsOneWidget);
    await tester.tap(cancel);
    await tester.pumpAndSettle();
    expect(find.text('Delete download?'), findsNothing);
    expect(find.text('Download options'), findsOneWidget);
  });

  testWidgets('direct first-download entry stays non-destructive', (
    tester,
  ) async {
    await _open(tester, firstDownload: true);
    expect(find.text('Download games'), findsOneWidget);
    expect(find.text('Delete download'), findsNothing);
  });

  testWidgets('confirmed deletion can fail and retry without saving scope', (
    tester,
  ) async {
    var calls = 0;
    await _open(
      tester,
      onDeleteDownload: () async {
        if (++calls == 1) throw const FileSystemException('Blocked');
        return true;
      },
    );
    final delete = find.text('Delete download');
    Future<void> confirm() async {
      await tester.ensureVisible(delete);
      await tester.pumpAndSettle();
      await tester.tap(delete.hitTestable());
      await tester.pumpAndSettle();
      expect(find.text('Delete download?'), findsOneWidget);
      await tester.tap(delete.hitTestable());
      await tester.pumpAndSettle();
    }

    await confirm();
    expect(calls, 1);
    expect(
      find.text('Could not delete the download. Try again.'),
      findsOneWidget,
    );
    expect(find.text('Download options'), findsOneWidget);
    await confirm();
    expect(calls, 2);
    expect(find.text('Download options'), findsNothing);
  });

  test(
    'deletion drains a late sync, retains ownership, and prevents background refetch',
    () async {
      final repo = _BlockedSyncRepository();
      final (container, profile) = await _store(repo);
      final store = container.read(prepProfilesProvider.notifier);
      final sync = container.read(prepSyncProvider.notifier);
      final archive = await repo.gamesFile(_account)
        ..writeAsStringSync('saved PGN');
      final other = await repo.gamesFile(profile.accounts.last)
        ..writeAsStringSync('other PGN');
      final indexes = [
        for (final scope in [profile.id, PrepIndex.accountScope(profile.id, _account)])
          File(await GameTreeService.databasePath(scope))
            ..writeAsStringSync('index'),
      ];
      final otherIndex = File(
        await GameTreeService.databasePath(
          PrepIndex.accountScope(profile.id, profile.accounts.last),
        ),
      )..writeAsStringSync('other index');

      final running = sync.syncAccount(profile.id, _account, force: true);
      final token = await repo.started.future;
      final deletion = store.deleteDownload(profile.id, _account);
      expect(token.isCancelled, isTrue);
      expect(archive.readAsStringSync(), 'saved PGN');
      expect(
        await sync.syncAccount(profile.id, _account, force: true),
        isNotNull,
      );
      expect(await store.deleteDownload(profile.id, _account), isFalse);
      expect(store.owning(_account.source, _account.username)?.id, profile.id);
      repo.finish.complete();
      await running;
      expect(await deletion, isTrue);

      expect(archive.existsSync(), isFalse);
      expect(indexes.every((file) => !file.existsSync()), isTrue);
      expect(other.readAsStringSync(), 'other PGN');
      expect(otherIndex.readAsStringSync(), 'other index');
      final live = store.byId(profile.id)!.accounts.first;
      expect(live.key, _account.key);
      expect(live.preferences, _account.preferences);
      expect(live.lastSyncAtMs, isNull);
      expect(live.syncedScope, isNull);
      expect(live.gameCount, 0);
      expect(live.downloadDeleted, isTrue);
      expect(live.failedAttempts, 0);
      expect(live.retryAtMs, isNull);
      expect(store.owning(_account.source, _account.username)?.id, profile.id);
      sync.refreshStale([profile, store.byId(profile.id)!]);
      expect(
        await sync.syncAccount(profile.id, _account, background: true),
        isNull,
      );
      // Cloud restore can queue a first download before deletion but fetch
      // the latest attached object only when its queue entry executes.
      expect(await sync.syncAccount(profile.id, live), isNull);
      expect(await sync.syncAccount(profile.id, _account, force: true), isNull);
      expect(repo.downloads, 1);
      expect(archive.existsSync(), isFalse);
      await store.debugDrainWrites();
      final saved = File(
        '${(await PrepRepository.prepDirectory()).path}/profiles.json',
      );
      final json =
          jsonDecode(await saved.readAsString()) as Map<String, dynamic>;
      final persisted = PrepProfile.fromJson(
        (json['profiles'] as List).single as Map<String, dynamic>,
      );
      expect(persisted!.accounts.first.toJson(), live.toJson());
      expect(await sync.syncAccount(profile.id, live, force: true), isNull);
      expect(repo.downloads, 2);
      expect(archive.readAsStringSync(), 'late PGN');
      expect(store.byId(profile.id)!.accounts.first.downloadDeleted, isFalse);
    },
  );

  test('a whole-profile refresh leaves a deleted download deleted', () async {
    final repo = _BlockedSyncRepository()..finish.complete();
    final (container, profile) = await _store(repo);
    final store = container.read(prepProfilesProvider.notifier);
    final sync = container.read(prepSyncProvider.notifier);
    final archive = await repo.gamesFile(_account)
      ..writeAsStringSync('saved PGN');
    expect(await store.deleteDownload(profile.id, _account), isTrue);

    // Pull to refresh and the menu's Refresh games ask for every source.
    await sync.syncProfile(profile.id, force: true);
    expect(archive.existsSync(), isFalse);
    expect(store.byId(profile.id)!.accounts.first.downloadDeleted, isTrue);
    // Only the other source was fetched.
    expect(repo.downloads, 1);
  });

  test(
    'a failed index cleanup keeps the saved archive and download state',
    () async {
      final repo = _BlockedSyncRepository();
      final (container, profile) = await _store(repo);
      final store = container.read(prepProfilesProvider.notifier);
      final archive = await repo.gamesFile(_account)
        ..writeAsStringSync('saved PGN');
      final blockedIndex = Directory(
        await GameTreeService.databasePath(profile.id),
      )..createSync();
      expect(await store.deleteDownload('other profile', _account), isFalse);
      await expectLater(
        store.deleteDownload(profile.id, _account),
        throwsA(isA<FileSystemException>()),
      );
      expect(archive.readAsStringSync(), 'saved PGN');
      expect(
        store.byId(profile.id)!.accounts.first.toJson(),
        _account.toJson(),
      );
      blockedIndex.deleteSync();
      expect(await store.deleteDownload(profile.id, _account), isTrue);
    },
  );
}
