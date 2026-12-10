import 'package:chessever2/screens/my_prep/models/prep_models.dart';
import 'package:chessever2/screens/my_prep/providers/prep_providers.dart';
import 'package:chessever2/screens/my_prep/widgets/prep_common.dart';
import 'package:chessever2/screens/player_profile/widgets/player_profile_sources.dart';
import 'package:chessever2/theme/app_theme.dart';
import 'package:chessever2/utils/responsive_helper.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';

/// A player profile's Games tab when the selected source is not on this
/// device yet (owner report, 2026-12-10, GM Gukesh D on the iPhone Duo: a
/// lone "Download" pill at the top-left over an empty screen).
///
/// Now one centred block for every source and state: the source's bare
/// mark, what downloading gives, the state line, and one full-width
/// primary action. A running download shows Prep's own progress line and
/// bar in the same place, and every failure has its way back.

class _FakePrepSync extends PrepSyncController {
  _FakePrepSync(Ref ref, Map<String, PrepSyncStatus> initial) : super(ref) {
    state = initial;
  }

  PrepAccount? cancelled;
  (String, PrepAccount, bool)? syncCall;

  @override
  void cancel(PrepAccount account) {
    cancelled = account;
    state = {...state}..remove(account.key);
  }

  @override
  Future<String?> syncAccount(
    String profileId,
    PrepAccount account, {
    bool force = false,
    bool reinstall = false,
    bool background = false,
  }) async {
    syncCall = (profileId, account, force);
    return null;
  }
}

const _profileId = 'gukesh-prep';
const _placeholder = ValueKey('player_pool_placeholder');
const _download = ValueKey('player_pool_download');

const _chessever = PrepAccount(
  source: PrepSource.chessever,
  username: 'Gukesh D',
  displayName: 'Gukesh D',
  fideId: '46616543',
  externalId: '46616543',
  preferences: PrepDownloadPreferences(range: PrepDateRange.all),
);
const _lichess = PrepAccount(source: PrepSource.lichess, username: 'gmgukesh');
const _chesscom = PrepAccount(source: PrepSource.chesscom, username: 'GukeshD');

PrepProfile _profileWith(PrepAccount account) => PrepProfile(
  id: _profileId,
  kind: PrepKind.opponent,
  name: 'Gukesh D',
  createdAtMs: 1,
  fideIdentity: '46616543',
  accounts: [account],
);

PlayerPrepPool _saved(PrepAccount account) => PlayerPrepPool(
  id: account.key,
  account: account,
  profile: _profileWith(account),
);

Future<_FakePrepSync> _pump(
  WidgetTester tester, {
  required PlayerPrepPool pool,
  Map<String, PrepSyncStatus> status = const {},
  int? knownGameCount,
  bool readingGames = false,
  bool readFailed = false,
  VoidCallback? onRetryRead,
  bool row = false,
  Size size = const Size(393, 852),
}) async {
  tester.view.physicalSize = size;
  tester.view.devicePixelRatio = 1;
  addTearDown(() {
    tester.view.resetPhysicalSize();
    tester.view.resetDevicePixelRatio();
  });
  late _FakePrepSync sync;
  final container = ProviderContainer(
    overrides: [
      prepSyncProvider.overrideWith((ref) => sync = _FakePrepSync(ref, status)),
    ],
  );
  addTearDown(container.dispose);
  await tester.pumpWidget(
    UncontrolledProviderScope(
      container: container,
      child: MaterialApp(
        theme: AppTheme.darkTheme,
        home: Builder(
          builder: (context) {
            ResponsiveHelper.init(context);
            return MediaQuery(
              data: MediaQuery.of(context).copyWith(disableAnimations: true),
              child: Scaffold(
                body: row
                    // The About tab's gutter around the source row.
                    ? Padding(
                        padding: const EdgeInsets.symmetric(horizontal: 20),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            PlayerPoolSourceRow(
                              pool: pool,
                              playerName: 'Gukesh D',
                              fideId: 46616543,
                              knownGameCount: knownGameCount,
                              readingGames: readingGames,
                              readFailed: readFailed,
                              onRetryRead: onRetryRead,
                            ),
                          ],
                        ),
                      )
                    : PlayerPoolGamesPlaceholder(
                        pool: pool,
                        playerName: 'Gukesh D',
                        fideId: 46616543,
                        knownGameCount: knownGameCount,
                        readingGames: readingGames,
                        readFailed: readFailed,
                        onRetryRead: onRetryRead,
                      ),
              ),
            );
          },
        ),
      ),
    ),
  );
  // A running download spins in its Stop button, so it never settles.
  if (status.isEmpty) {
    await tester.pumpAndSettle();
  } else {
    await tester.pump(const Duration(milliseconds: 400));
  }
  return sync;
}

/// The block: mark, title, line and action, as one column.
Finder _block() => find
    .descendant(of: find.byKey(_placeholder), matching: find.byType(Column))
    .first;

void main() {
  testWidgets('not downloaded (ChessEver): the benefit, the known count, '
      'one primary action, all on the centre lines', (tester) async {
    const pool = PlayerPrepPool(id: 'chessever', account: _chessever);
    await _pump(tester, pool: pool, knownGameCount: 1284);
    expect(find.text("Download Gukesh D's ChessEver games"), findsOneWidget);
    expect(
      find.text(
        'Browse and prepare from up to 1,284 games. '
        'Choose dates and time controls next.',
      ),
      findsOneWidget,
    );
    expect(find.byType(PrepSourceMark), findsOneWidget);
    final button = find.byKey(_download);
    expect(
      find.descendant(of: button, matching: find.text('Download games')),
      findsOneWidget,
    );
    // Only the one action.
    expect(find.byType(FilledButton), findsOneWidget);
    expect(find.byType(OutlinedButton), findsNothing);
    // One composed block in the middle of the tab, not a corner pill.
    final screen = tester.view.physicalSize;
    expect(tester.getCenter(_block()).dx, closeTo(screen.width / 2, 1));
    expect(tester.getCenter(_block()).dy, closeTo(screen.height / 2, 1));
    expect(tester.getCenter(button).dx, closeTo(screen.width / 2, 1));
    expect(tester.takeException(), isNull);
  });

  testWidgets('not downloaded (Lichess, chess.com): the handle and source '
      'named, no count invented', (tester) async {
    await _pump(
      tester,
      pool: const PlayerPrepPool(id: 'lichess', account: _lichess),
      knownGameCount: 1284,
    );
    expect(find.text("Download gmgukesh's Lichess games"), findsOneWidget);
    expect(
      find.text(
        'Browse and prepare from them here. '
        'Choose dates and time controls next.',
      ),
      findsOneWidget,
    );
    expect(find.byKey(_download), findsOneWidget);

    await _pump(tester, pool: _saved(_chesscom));
    expect(find.text("Download GukeshD's Chess.com games"), findsOneWidget);
    expect(find.byKey(_download), findsOneWidget);
  });

  group('About tab source row (Berkay, 2026-12-10: Download on the '
      "handle's row, no line asking for it)", () {
    const right = 393.0 - 20;

    void expectOnRow(WidgetTester tester, Finder name, Finder action) {
      expect(
        tester.getCenter(action).dy,
        closeTo(tester.getCenter(name).dy, 1),
      );
      // On the gutter: the name at the left edge, the action at the right.
      expect(tester.getTopLeft(find.byType(PrepSourceMark)).dx, 20);
      expect(tester.getTopRight(action).dx, closeTo(right, 0.5));
    }

    testWidgets('not downloaded: the handle, its link, and Download on the '
        'same row; nothing under it', (tester) async {
      await _pump(tester, pool: _saved(_chesscom), row: true);
      final download = find.byKey(_download);
      expect(
        find.descendant(of: download, matching: find.text('Download')),
        findsOneWidget,
      );
      expect(find.byIcon(Icons.open_in_new_rounded), findsOneWidget);
      expectOnRow(tester, find.text('@GukeshD'), download);
      expect(find.textContaining('statistics'), findsNothing);
      expect(find.byType(OutlinedButton), findsNothing);
      // The row alone: no line under it.
      expect(
        tester
            .getSize(
              find.byKey(ValueKey('player_pool_source_row_${_chesscom.key}')),
            )
            .height,
        lessThanOrEqualTo(48),
      );
      expect(tester.takeException(), isNull);
    });

    testWidgets('ChessEver: the database and its known count on the row', (
      tester,
    ) async {
      await _pump(
        tester,
        pool: const PlayerPrepPool(id: 'chessever', account: _chessever),
        knownGameCount: 1746,
        row: true,
      );
      expect(find.text('ChessEver database'), findsOneWidget);
      expect(find.text('1,746 games'), findsOneWidget);
      expectOnRow(
        tester,
        find.text('ChessEver database'),
        find.byKey(_download),
      );
      expect(tester.takeException(), isNull);
    });

    testWidgets('downloading: Stop on the row, Prep progress and bar under '
        'it on the same left edge', (tester) async {
      const message =
          'Preparing games · 120 of about 1,746 · about 30 sec left';
      final sync = await _pump(
        tester,
        pool: _saved(_chesscom),
        row: true,
        status: {
          _chesscom.key: const PrepSyncStatus(message: message, fraction: .1),
        },
      );
      final stop = find.byKey(const ValueKey('player_pool_stop'));
      expectOnRow(tester, find.text('@GukeshD'), stop);
      expect(find.text(message), findsOneWidget);
      expect(tester.getTopLeft(find.text(message)).dx, 20);
      expect(find.byType(PrepDownloadBar), findsOneWidget);
      await tester.tap(find.text('Stop'));
      await tester.pump();
      expect(sync.cancelled?.key, _chesscom.key);
      expect(tester.takeException(), isNull);
    });

    testWidgets('failed: Try again on the row, the error under it', (
      tester,
    ) async {
      final account = _chesscom.copyWith(
        error: 'Could not download games. Try again.',
      );
      await _pump(tester, pool: _saved(account), row: true);
      expectOnRow(tester, find.text('@GukeshD'), find.byKey(_download));
      expect(find.text('Try again'), findsOneWidget);
      expect(find.text('Could not download games. Try again.'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });

    testWidgets('offline: Try again polls the same job, the reason under it', (
      tester,
    ) async {
      final account = _chesscom.copyWith(
        error: 'No connection. It keeps trying when you are back online.',
        pendingDownloadAtMs: 5,
      );
      final sync = await _pump(tester, pool: _saved(account), row: true);
      expect(
        find.text('No connection. It keeps trying when you are back online.'),
        findsOneWidget,
      );
      await tester.tap(find.text('Try again'));
      await tester.pump();
      expect(sync.syncCall?.$2.key, account.key);
      expect(tester.takeException(), isNull);
    });

    testWidgets('a long handle gives way before the action', (tester) async {
      const long = PrepAccount(
        source: PrepSource.chesscom,
        username: 'Javokhir_Sindarov05_with_a_very_long_handle',
      );
      await _pump(
        tester,
        pool: _saved(long),
        row: true,
        size: const Size(300, 640),
      );
      expect(tester.takeException(), isNull);
      expect(
        tester.getTopRight(find.byKey(_download)).dx,
        closeTo(300 - 20, 0.5),
      );
    });
  });

  testWidgets('narrow pane (iPhone Duo): still one centred block, the '
      'action spanning it, nothing overflowing', (tester) async {
    await _pump(
      tester,
      pool: const PlayerPrepPool(id: 'chessever', account: _chessever),
      knownGameCount: 1284,
      size: const Size(300, 640),
    );
    expect(tester.getCenter(_block()).dx, closeTo(150, 1));
    expect(tester.getCenter(_block()).dy, closeTo(320, 1));
    final button = tester.getRect(find.byKey(_download));
    final block = tester.getRect(_block());
    expect(button.left, closeTo(block.left, 0.5));
    expect(button.right, closeTo(block.right, 0.5));
    expect(tester.takeException(), isNull);
  });

  testWidgets('a short space scrolls the block instead of cutting it', (
    tester,
  ) async {
    await _pump(
      tester,
      pool: const PlayerPrepPool(id: 'chessever', account: _chessever),
      knownGameCount: 1284,
      size: const Size(640, 200),
    );
    expect(tester.takeException(), isNull);
    await tester.scrollUntilVisible(
      find.byKey(_download),
      50,
      scrollable: find.byType(Scrollable).first,
    );
    expect(find.byKey(_download).hitTestable(), findsOneWidget);
  });

  testWidgets('downloading: Prep progress line (counts, ETA) and bar where '
      'the action stood, Stop as the action', (tester) async {
    const message = 'Preparing games · 120 of about 1,284 · about 30 sec left';
    final pool = _saved(_lichess);
    final sync = await _pump(
      tester,
      pool: pool,
      status: {
        _lichess.key: const PrepSyncStatus(message: message, fraction: 0.1),
      },
    );
    expect(find.text("Downloading gmgukesh's Lichess games"), findsOneWidget);
    expect(find.text(message), findsOneWidget);
    expect(find.byType(PrepDownloadBar), findsOneWidget);
    expect(find.text('Download games'), findsNothing);
    await tester.tap(find.text('Stop download'));
    await tester.pump();
    expect(sync.cancelled?.key, _lichess.key);
    // Stopped: back to the not-downloaded block.
    await tester.pumpAndSettle();
    expect(find.byKey(_download), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('downloading with no honest fraction yet: the line, no bar', (
    tester,
  ) async {
    await _pump(
      tester,
      pool: _saved(_lichess),
      status: {_lichess.key: const PrepSyncStatus(message: 'Asking Lichess…')},
    );
    expect(find.text('Asking Lichess…'), findsOneWidget);
    expect(find.byType(PrepDownloadBar), findsNothing);
  });

  testWidgets('failed: the error in danger ink, Try again the one action', (
    tester,
  ) async {
    final account = _chesscom.copyWith(
      error: 'Could not download games. Try again.',
    );
    await _pump(tester, pool: _saved(account));
    expect(find.text('Download failed'), findsOneWidget);
    expect(find.text('Could not download games. Try again.'), findsOneWidget);
    expect(
      find.descendant(
        of: find.byKey(_download),
        matching: find.text('Try again'),
      ),
      findsOneWidget,
    );
    expect(find.text('Download games'), findsNothing);
    expect(tester.takeException(), isNull);
  });

  testWidgets('offline: No connection, that it keeps trying, and Try again '
      'polls the same job', (tester) async {
    final account = _chesscom.copyWith(
      error: 'No connection. It keeps trying when you are back online.',
      pendingDownloadAtMs: 5,
    );
    final sync = await _pump(tester, pool: _saved(account));
    expect(find.text('No connection'), findsOneWidget);
    expect(
      find.text('It keeps trying when you are back online.'),
      findsOneWidget,
    );
    await tester.tap(find.text('Try again'));
    await tester.pump();
    expect(sync.syncCall?.$1, _profileId);
    expect(sync.syncCall?.$2.key, account.key);
    expect(tester.takeException(), isNull);
  });

  testWidgets('preparing on the server: Check now resumes the same download', (
    tester,
  ) async {
    final account = _lichess.copyWith(
      pendingDownloadAtMs: 5,
      pendingForceRefresh: true,
    );
    final sync = await _pump(tester, pool: _saved(account));
    expect(find.text("Preparing gmgukesh's Lichess games"), findsOneWidget);
    await tester.tap(find.text('Check now'));
    await tester.pump();
    expect(sync.syncCall?.$1, _profileId);
    expect(sync.syncCall?.$2.key, account.key);
    expect(sync.syncCall?.$3, isTrue);
    expect(tester.takeException(), isNull);
  });

  testWidgets('downloaded with 0 games: the scope said, Refresh games', (
    tester,
  ) async {
    final account = _chessever.copyWith(
      lastSyncAtMs: 5,
      syncedScope: 'chessever:all',
    );
    await _pump(tester, pool: _saved(account), knownGameCount: 1284);
    expect(find.text('No games in this download'), findsOneWidget);
    expect(
      find.text('Games from all dates · All time controls'),
      findsOneWidget,
    );
    expect(
      find.descendant(
        of: find.byKey(_download),
        matching: find.text('Refresh games'),
      ),
      findsOneWidget,
    );
    expect(tester.takeException(), isNull);
  });

  testWidgets('PGN: said plainly, nothing to download', (tester) async {
    const account = PrepAccount(
      source: PrepSource.manual,
      username: 'gukesh.pgn',
    );
    await _pump(tester, pool: _saved(account));
    expect(find.text('No games in this PGN'), findsOneWidget);
    expect(find.byType(FilledButton), findsNothing);
    expect(tester.takeException(), isNull);
  });

  testWidgets('reading downloaded games: the line, no action', (tester) async {
    await _pump(
      tester,
      pool: _saved(_chessever.copyWith(gameCount: 3, lastSyncAtMs: 5)),
      readingGames: true,
    );
    expect(find.text('Reading downloaded games…'), findsOneWidget);
    expect(find.byType(FilledButton), findsNothing);
    expect(tester.takeException(), isNull);
  });

  testWidgets('unreadable download: Retry reads it again', (tester) async {
    var retries = 0;
    await _pump(
      tester,
      pool: _saved(_chessever.copyWith(gameCount: 3, lastSyncAtMs: 5)),
      readFailed: true,
      onRetryRead: () => retries++,
    );
    expect(find.text('Could not read downloaded games'), findsOneWidget);
    await tester.tap(find.text('Retry'));
    await tester.pump();
    expect(retries, 1);
    expect(tester.takeException(), isNull);
  });
}
