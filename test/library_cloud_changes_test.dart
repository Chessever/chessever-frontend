import 'dart:async';
import 'dart:convert';

import 'package:chessever2/providers/engine_settings_provider.dart';
import 'package:chessever2/repository/gamebase/gamebase_repository.dart';
import 'package:chessever2/repository/library/library_repository.dart';
import 'package:chessever2/repository/library/models/saved_analysis.dart';
import 'package:chessever2/repository/library/saved_game_edits.dart';
import 'package:chessever2/repository/lichess/cloud_eval/cloud_eval.dart';
import 'package:chessever2/repository/sqlite/app_database.dart';
import 'package:chessever2/repository/supabase/game/game_repository.dart';
import 'package:chessever2/repository/supabase/game/game_stream_repository.dart';
import 'package:chessever2/screens/chessboard/analysis/chess_game.dart';
import 'package:chessever2/screens/chessboard/provider/chess_board_screen_provider_new.dart';
import 'package:chessever2/screens/chessboard/provider/current_eval_provider.dart';
import 'package:chessever2/screens/chessboard/view_model/chess_board_state_new.dart';
import 'package:chessever2/screens/gamebase/models/models.dart';
import 'package:chessever2/screens/library/providers/library_auth_provider.dart';
import 'package:chessever2/screens/library/providers/library_cloud_changes_provider.dart';
import 'package:chessever2/screens/library/utils/load_saved_analysis.dart';
import 'package:chessever2/utils/unsaved_columns.dart';
import 'package:dartchess/dartchess.dart' show NormalMove;
import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

const _pgn = '[White "A"]\n[Black "B"]\n\n1. e4 e5 2. Nf3 Nc6 3. Bb5 a6 *';

/// The saved game as the server holds it. A PATCH changes the columns it
/// carries and no others.
class _Server {
  bool offline = false;

  /// Deleted on another device, or not this account's.
  bool gone = false;
  int writes = 0;
  final row = <String, dynamic>{
    'id': 'saved',
    'user_id': 'reader',
    'folder_id': 'openings',
    'title': 'A vs B',
    'chess_game': jsonDecode(
      jsonEncode(ChessGame.fromPgn('game', _pgn).toJson()),
    ),
    'analysis_state': {
      'move_pointer': [0],
      'is_board_flipped': false,
    },
    'variation_comments': <String, dynamic>{},
    'move_nags': <String, dynamic>{},
    'last_viewed_position': 0,
    'tags': ['Endgame'],
    'notes': 'A note',
    'is_favorite': true,
    'created_at': '2026-01-01T00:00:00Z',
    'updated_at': '2026-01-01T00:00:00.000Z',
  };

  SavedAnalysis get saved => SavedAnalysis.fromSupabase(
    jsonDecode(jsonEncode(row)) as Map<String, dynamic>,
  );

  Future<http.Response> answer(http.Request request) async {
    if (offline) throw http.ClientException('Failed host lookup');
    final single = '${request.headers['Accept']}'.contains('pgrst.object');
    http.Response json(List<Object?> rows) => http.Response(
      jsonEncode(single && rows.isNotEmpty ? rows.first : rows),
      200,
      headers: {'content-type': 'application/json'},
      request: request,
    );
    if (request.method == 'PATCH') {
      writes++;
      final version = request.url.queryParameters['updated_at'];
      if (version != null && version != 'eq.${row['updated_at']}') {
        return json(const []);
      }
      if (!gone) {
        row.addAll(jsonDecode(request.body) as Map<String, dynamic>);
        // The server's own clock, whatever the phone sends.
        row['updated_at'] = DateTime.utc(2026, 1, 1, 0, writes)
            .toIso8601String();
      }
    }
    return json([if (!gone) row]);
  }
}

class _Disk implements AppDatabase {
  final values = <String, String>{};
  @override
  Future<String?> getString(String key) async => values[key];
  @override
  Future<void> setString(String key, String value) async => values[key] = value;
  @override
  Future<void> remove(String key) async => values.remove(key);
  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _Games implements GameRepository {
  @override
  Future<String?> getGamePgn(String gameId) async => _pgn;
  @override
  dynamic noSuchMethod(Invocation invocation) => null;
}

class _Gamebase extends GamebaseRepository {
  _Gamebase() : super(Dio(), baseUrl: 'http://localhost', apiKey: 'test');
  @override
  Future<GamebaseGameWithPgn?> getGameWithPgn(String id) async => null;
}

class _NoStream implements GameStreamRepository {
  @override
  dynamic noSuchMethod(Invocation invocation) => switch (invocation
      .memberName) {
    #subscribeToGameUpdates => const Stream<Map<String, dynamic>?>.empty(),
    _ => const Stream<String?>.empty(),
  };
}

class _Settings extends AsyncNotifier<EngineSettings>
    implements EngineSettingsNotifierNew {
  @override
  Future<EngineSettings> build() async => const EngineSettings();
  @override
  dynamic noSuchMethod(Invocation invocation) => null;
}

/// The saved game open on the board of one device.
class _Device {
  _Device(SavedAnalysis opened, {_Disk? disk})
    : edits = SavedGameEdits(() => _theDisk(disk)) {
    _params = ChessBoardProviderParams(
      game: convertSavedAnalysisToGame(opened),
      index: 0,
      savedAnalysisData: createSavedAnalysisData(opened),
    );
    _container = ProviderContainer(
      overrides: [
        engineSettingsProviderNew.overrideWith(_Settings.new),
        gameRepositoryProvider.overrideWithValue(_Games()),
        gamebaseRepositoryProvider.overrideWithValue(_Gamebase()),
        gameStreamRepositoryProvider.overrideWithValue(_NoStream()),
        savedGameEditsProvider.overrideWithValue(edits),
        cascadeEvalProviderForBoard.overrideWith(
          (ref, params) async =>
              CloudEval(fen: params.fen, knodes: 0, depth: 0, pvs: const []),
        ),
      ],
    );
    _container.read(currentlyVisiblePageIndexProvider.notifier).state = 99;
    _container.listen(chessBoardScreenProviderNew(_params), (_, _) {});
  }

  static _Disk _theDisk(_Disk? disk) => disk ?? _Disk();

  final SavedGameEdits edits;
  late final ChessBoardProviderParams _params;
  late final ProviderContainer _container;

  ChessBoardScreenNotifierNew get board =>
      _container.read(chessBoardScreenProviderNew(_params).notifier);

  ChessBoardStateNew get state =>
      _container.read(chessBoardScreenProviderNew(_params)).requireValue;

  void close() => _container.dispose();
}

Future<void> _signIn(String id) =>
    Supabase.instance.client.auth.recoverSession(
      jsonEncode(
        Session(
          accessToken: 'token',
          tokenType: 'bearer',
          expiresIn: 3600,
          user: User(
            id: id,
            appMetadata: const {},
            userMetadata: const {},
            aud: 'authenticated',
            createdAt: '2026-01-01T00:00:00Z',
          ),
        ).toJson(),
      ),
    );

/// Longer than the pause before a board saves.
Future<void> _untilSaved(WidgetTester tester) async {
  await tester.pump(const Duration(seconds: 4));
  await tester.pump(const Duration(seconds: 4));
}

void main() {
  group('a saved game on the board', () {
    late _Server server;
    setUp(() async {
      SharedPreferences.setMockInitialValues({});
      server = _Server();
      await Supabase.initialize(
        url: 'https://fixture.invalid',
        publishableKey: 'fixture-publishable-key',
        authOptions: const FlutterAuthClientOptions(autoRefreshToken: false),
        httpClient: MockClient((request) => server.answer(request)),
      );
      await _signIn('reader');
    });
    tearDown(() => Supabase.instance.dispose());

    test('a game without names opens as White against Black', () {
      final game = convertSavedAnalysisToGame(
        server.saved.copyWith(
          chessGame: ChessGame.fromPgn('game', '1. e4 e5 2. Nf3 *'),
        ),
      );
      expect(game.whitePlayer.name, 'White');
      expect(game.blackPlayer.name, 'Black');
    });

    test('unsent edits stay with their account', () async {
      final disk = _Disk();
      final edits = SavedGameEdits(() => disk);
      final repository = LibraryRepository();
      server.offline = true;
      await expectLater(
        edits.save(
          repository,
          userId: 'reader',
          id: 'saved',
          columns: {
            'variation_comments': {'0': 'Mine'},
          },
        ),
        throwsA(anything),
      );
      server.offline = false;

      await _signIn('somebody-else');
      await SavedGameEdits(() => disk).sendWaiting(repository);
      final theirs = server.saved.copyWith(userId: 'somebody-else');
      final [shown] = await edits.overAll([theirs], opened: 0);
      expect(server.writes, 0);
      expect(shown.variationComments, isEmpty);

      await _signIn('reader');
      await SavedGameEdits(() => disk).sendWaiting(repository);
      expect(server.row['variation_comments'], {'0': 'Mine'});
    });

    group('the same game open on two phones', () {
      const mine = 'reader';
      late LibraryRepository repository;
      late SavedGameEdits one;
      late SavedGameEdits two;
      setUp(() async {
        repository = LibraryRepository();
        final (diskOne, diskTwo) = (_Disk(), _Disk());
        one = SavedGameEdits(() => diskOne);
        two = SavedGameEdits(() => diskTwo);
        await one.over(server.saved);
        await two.over(server.saved);
      });

      Future<void> save(
        SavedGameEdits phone,
        String moves, {
        Map<String, String>? comments,
      }) => phone.save(
        repository,
        userId: mine,
        id: 'saved',
        columns: {
          'chess_game': plainJson(
            ChessGame.fromPgn(
              'game',
              '[White "A"]\n[Black "B"]\n\n$moves *',
            ).toJson(),
          ),
          'variation_comments': ?comments,
        },
      );

      /// The game on the account: `e4 e5 (c5) Nf3 {a comment}`.
      String account() {
        final row = server.saved;
        String write(ChessLine line, List<int> path) => [
          for (final (i, move) in line.indexed) ...[
            move.san,
            if (row.variationComments[[...path, i].join('-')] case final text?)
              '{$text}',
            for (final (v, branch) in (move.variations ?? const []).indexed)
              '(${write(branch, [...path, i, v])})',
          ],
        ].join(' ');
        return write(row.chessGame.mainline, const []);
      }

      const game = '1. e4 e5 2. Nf3 Nc6 3. Bb5 a6';

      test('keeps the lines of both, and goes on keeping them', () async {
        await save(one, '1. e4 e5 2. Nf3 Nc6 3. Bb5 (3. d4) 3... a6');
        await save(two, '1. e4 e5 2. Nf3 Nc6 3. Bb5 (3. Bc4 Bc5) 3... a6');
        expect(account(), 'e4 e5 Nf3 Nc6 (Bc4 Bc5) (d4) Bb5 a6');

        // Neither board shows the other's line, and saves again.
        await save(one, '1. e4 e5 2. Nf3 Nc6 3. Bb5 (3. d4 exd4) 3... a6');
        await save(two, '1. e4 e5 2. Nf3 Nc6 3. Bb5 (3. Bc4 Nf6) 3... a6');
        expect(
          account(),
          'e4 e5 Nf3 Nc6 (Bc4 Nf6) (d4 exd4) Bb5 a6',
        );
        // A line removed on the phone that made it stays removed.
        await save(two, game);
        expect(account(), 'e4 e5 Nf3 Nc6 (d4 exd4) Bb5 a6');
      });

      test('keeps moves both added at the end', () async {
        await save(one, '$game 4. Ba4 Nf6');
        await save(two, '$game 4. Bxc6 dxc6');
        expect(account(), 'e4 e5 Nf3 Nc6 Bb5 a6 (Ba4 Nf6) Bxc6 dxc6');
      });

      test('keeps each comment on its own move', () async {
        await save(
          one,
          '1. e4 e5 2. Nf3 Nc6 3. Bb5 (3. d4) 3... a6',
          comments: {'3-0-0': 'Scotch', '4': 'Spanish'},
        );
        await save(
          two,
          '1. e4 (1. d4 d5) 1... e5 2. Nf3 Nc6 3. Bb5 (3. Bc4) 3... a6',
          comments: {'3-0-0': 'Italian', '0-0-1': 'Closed'},
        );
        expect(
          account(),
          'e4 (d4 d5 {Closed}) e5 Nf3 Nc6 (Bc4 {Italian}) (d4 {Scotch}) '
          'Bb5 {Spanish} a6',
        );
      });

      test('keeps a line made offline beside one made elsewhere', () async {
        server.offline = true;
        await expectLater(
          save(one, '1. e4 e5 2. Nf3 Nc6 3. Bb5 (3. d4) 3... a6'),
          throwsA(anything),
        );
        server.offline = false;
        await save(two, '1. e4 e5 2. Nf3 Nc6 3. Bb5 (3. Bc4) 3... a6');
        final shown = await one.over(server.saved);
        expect(shown.chessGame.mainline[3].variations, hasLength(2));
        await one.sendWaiting(repository);
        expect(account(), 'e4 e5 Nf3 Nc6 (d4) (Bc4) Bb5 a6');
      });

      test('a whole save keeps the other phone\'s line too', () async {
        await save(one, '1. e4 e5 2. Nf3 Nc6 3. Bb5 (3. d4) 3... a6');
        final opened = _Server().saved;
        await repository.updateSavedAnalysis(
          await two.joined(
            repository,
            opened.copyWith(variationComments: {'0': 'Best by test'}),
          ),
        );
        expect(account(), 'e4 {Best by test} e5 Nf3 Nc6 (d4) Bb5 a6');
      });
    });

    group('what is removed on a board stays removed', () {
      const withLine = '[White "A"]\n[Black "B"]\n\n'
          '1. e4 e5 2. Nf3 Nc6 3. Bb5 (3. d4) 3... a6 *';
      late LibraryRepository repository;
      late SavedGameEdits phone;
      setUp(() {
        repository = LibraryRepository();
        final disk = _Disk();
        phone = SavedGameEdits(() => disk);
        server.row
          ..['chess_game'] = plainJson(
            ChessGame.fromPgn('game', withLine).toJson(),
          )
          ..['variation_comments'] = {'0': 'Old', '2': 'Kept'};
      });

      Future<void> remove({SavedAnalysisData? opened}) => phone.save(
        repository,
        userId: 'reader',
        id: 'saved',
        columns: {
          'chess_game': plainJson(ChessGame.fromPgn('game', _pgn).toJson()),
          'variation_comments': {'2': 'Kept'},
        },
        opened: opened,
      );

      void expectRemoved({Map<String, String> comments = const {}}) {
        final row = server.saved;
        expect(
          row.chessGame.mainline.map((move) => move.variations ?? const []),
          everyElement(isEmpty),
        );
        expect(row.variationComments, {'2': 'Kept', ...comments});
      }

      test('on a game swiped to', () async {
        await remove(opened: createSavedAnalysisData(server.saved));
        expectRemoved();
      });

      test('on a game just saved from the board', () async {
        await phone.saved(server.saved);
        await remove();
        expectRemoved();
      });

      test('offline, and sent at the next start', () async {
        final disk = _Disk();
        phone = SavedGameEdits(() => disk);
        final opened = createSavedAnalysisData(server.saved);
        server.offline = true;
        await expectLater(remove(opened: opened), throwsA(anything));
        server.offline = false;
        await SavedGameEdits(() => disk).sendWaiting(repository);
        expectRemoved();
      });

      test('but an old copy removes nothing another phone added', () async {
        // The list still has the game as it was before the other phone.
        final old = createSavedAnalysisData(server.saved);
        server.row['variation_comments'] = {
          '0': 'Old',
          '2': 'Kept',
          '4': 'Theirs',
        };
        // This phone has seen the newer one, and shows the older again.
        await phone.over(server.saved);
        await remove(opened: old);
        expectRemoved(comments: {'4': 'Theirs'});
      });
    });

    test('an edit of a game that is gone is not sent for ever', () async {
      final disk = _Disk();
      final edits = SavedGameEdits(() => disk);
      final repository = LibraryRepository();
      server.gone = true;
      await expectLater(
        edits.save(
          repository,
          userId: 'reader',
          id: 'saved',
          columns: {
            'variation_comments': {'0': 'Too late'},
          },
        ),
        throwsA(isA<UnsavedRowGone>()),
      );
      expect(edits.waits('reader', 'saved'), isFalse);
      await edits.sendWaiting(repository);
      expect(server.writes, 1);
      expect(disk.values.values, ['[]'], reason: 'nothing left to send');
    });

    testWidgets('writes back only what changed on this board', (tester) async {
      server.row['variation_comments'] = {'0': 'Old'};
      final tablet = _Device(server.saved);
      await tester.pump(const Duration(seconds: 1));

      // Meanwhile, on the phone.
      server.row.addAll({
        'folder_id': 'endgames',
        'title': 'My best game',
        'tags': ['Brilliancy'],
        'variation_comments': {'0': 'Old', '1': 'From the phone'},
      });
      tablet.board.updateVariationComment(variationId: '0', comment: '');
      tablet.board.toggleMoveNag(pointerId: '0', nag: 1);
      await _untilSaved(tester);

      expect(server.row['move_nags'], {
        '0': [1],
      });
      expect(server.row['folder_id'], 'endgames');
      expect(server.row['title'], 'My best game');
      expect(server.row['tags'], ['Brilliancy']);
      expect(server.row['variation_comments'], {'1': 'From the phone'});
      expect(server.row['notes'], 'A note');
      expect(server.row['is_favorite'], isTrue);
      tablet.close();
      await tester.pump(const Duration(minutes: 1));
    });

    testWidgets('a move played after the players were renamed keeps the names', (
      tester,
    ) async {
      final phone = _Device(server.saved);
      await tester.pump(const Duration(seconds: 1));

      // What the save sheet does with the reader's Game Details.
      const details = {'White': 'Ivanova, Maria', 'Event': 'Club Championship'};
      final game = server.saved.chessGame;
      final renamed = server.saved.copyWith(
        chessGame: game.copyWith(metadata: {...game.metadata, ...details}),
      );
      await LibraryRepository().updateSavedAnalysis(renamed);
      await phone.edits.saved(renamed);
      phone.board.attachSavedAnalysisId(
        analysisId: 'saved',
        title: 'A vs B',
        details: details,
      );
      expect(phone.state.game.whitePlayer.name, 'Ivanova, Maria');

      phone.board.onAnalysisMove(NormalMove.fromUci('c7c5'));
      await _untilSaved(tester);

      final saved = server.saved.chessGame;
      expect(jsonEncode(saved.toJson()), contains('c7c5'));
      expect(saved.metadata['White'], 'Ivanova, Maria');
      expect(saved.metadata['Event'], 'Club Championship');
      expect(saved.metadata['Black'], 'B');
      phone.close();
      await tester.pump(const Duration(minutes: 1));
    });

    testWidgets('keeps a comment written offline until it is sent', (
      tester,
    ) async {
      final disk = _Disk();
      final phone = _Device(server.saved, disk: disk);
      await tester.pump(const Duration(seconds: 1));
      server.offline = true;
      phone.board.updateVariationComment(
        variationId: '0',
        comment: 'Written on a plane',
      );
      phone.board.toggleMoveNag(pointerId: '0', nag: 1);
      await _untilSaved(tester);
      // Second thoughts, still on the plane: the mark must not come back.
      phone.board.toggleMoveNag(pointerId: '0', nag: 1);
      await _untilSaved(tester);
      phone.close();
      await tester.pump(const Duration(minutes: 1));
      expect(server.row['variation_comments'], isEmpty);

      // The app was closed. Still offline, the game shows the comment.
      final nextRun = SavedGameEdits(() => disk);
      final [shown] = await nextRun.overAll([server.saved], opened: 0);
      expect(shown.variationComments, {'0': 'Written on a plane'});

      server.offline = false;
      await nextRun.sendWaiting(LibraryRepository());
      expect(server.row['variation_comments'], {'0': 'Written on a plane'});
      expect(server.row['move_nags'], isEmpty);
      expect(disk.values.values, ['[]'], reason: 'nothing left to send');
    });

    testWidgets('keeps a long comment whole', (tester) async {
      final phone = _Device(server.saved);
      await tester.pump(const Duration(seconds: 1));
      // As many characters as the comment field takes, an emoji being one.
      final comment = '♟️' * kVariationCommentMaxChars;
      phone.board.updateVariationComment(variationId: '0', comment: comment);
      expect(phone.state.variationComments['0'], comment);
      phone.close();
      await tester.pump(const Duration(minutes: 1));
    });
  });

  testWidgets('two clients coalesce a bulk import into one refresh each', (
    tester,
  ) async {
    final changes = StreamController<void>.broadcast();
    final accounts = <String>[];
    ProviderContainer client() => ProviderContainer(
      overrides: [
        libraryFolderAuthenticatedUserIdProvider.overrideWithValue('account-a'),
        libraryCloudChangeStreamFactoryProvider.overrideWithValue((userId) {
          accounts.add(userId);
          return changes.stream;
        }),
      ],
    );
    final phone = client();
    final desktop = client();
    phone.listen(libraryCloudRevisionProvider, (_, __) {});
    desktop.listen(libraryCloudRevisionProvider, (_, __) {});
    await tester.pump(Duration.zero);
    expect(accounts, ['account-a', 'account-a']);
    expect(phone.read(libraryCloudRevisionProvider).revision, 0);

    for (var i = 0; i < 500; i++) {
      changes.add(null);
    }
    await tester.pump(Duration.zero);
    await tester.pump(const Duration(milliseconds: 500));
    expect(phone.read(libraryCloudRevisionProvider).revision, 1);
    expect(desktop.read(libraryCloudRevisionProvider).revision, 1);

    changes.addError(StateError('temporary notification failure'));
    await tester.pump(const Duration(seconds: 1));
    expect(phone.read(libraryCloudRevisionProvider).revision, 1);
    expect(desktop.read(libraryCloudRevisionProvider).revision, 1);
    phone.dispose();
    desktop.dispose();
    await tester.pump(Duration.zero);
    await changes.close();
  });

  testWidgets('account changes cancel pending events and old subscriptions', (
    tester,
  ) async {
    final account = StateProvider<String?>((ref) => 'account-a');
    var active = 0;
    StreamController<void> source() => StreamController<void>.broadcast(
      onListen: () => active++,
      onCancel: () => active--,
    );
    final first = source();
    final second = source();
    final container = ProviderContainer(
      overrides: [
        libraryFolderAuthenticatedUserIdProvider.overrideWith(
          (ref) => ref.watch(account),
        ),
        libraryCloudChangeStreamFactoryProvider.overrideWithValue(
          (userId) => userId == 'account-a' ? first.stream : second.stream,
        ),
      ],
    );
    container.listen(libraryCloudRevisionProvider, (_, __) {});
    await tester.pump(Duration.zero);
    first.add(null);
    await tester.pump(Duration.zero);
    container.read(account.notifier).state = 'account-b';
    await tester.pump(Duration.zero);
    await tester.pump(const Duration(seconds: 1));
    expect(active, 1);
    expect(container.read(libraryCloudRevisionProvider), (
      userId: 'account-b',
      revision: 0,
    ));
    first.add(null);
    await tester.pump(const Duration(seconds: 1));
    expect(container.read(libraryCloudRevisionProvider).revision, 0);

    second.add(null);
    await tester.pump(Duration.zero);
    await tester.pump(const Duration(milliseconds: 500));
    expect(container.read(libraryCloudRevisionProvider).revision, 1);
    container.read(account.notifier).state = null;
    await tester.pump(Duration.zero);
    await tester.pump(const Duration(minutes: 1));
    expect(active, 0);
    expect(container.read(libraryCloudRevisionProvider), (
      userId: null,
      revision: 0,
    ));
    container.dispose();
    await first.close();
    await second.close();
  });

  testWidgets('missed changes are caught up and disposal stops refreshes', (
    tester,
  ) async {
    final changes = StreamController<void>.broadcast();
    final container = ProviderContainer(
      overrides: [
        libraryFolderAuthenticatedUserIdProvider.overrideWithValue('account-a'),
        libraryCloudChangeStreamFactoryProvider.overrideWithValue(
          (_) => changes.stream,
        ),
      ],
    );
    final revisions = <int>[];
    final listener = container.listen(
      libraryCloudRevisionProvider,
      (_, next) => revisions.add(next.revision),
      fireImmediately: true,
    );
    await tester.pump(Duration.zero);
    await tester.pump(const Duration(seconds: 30));
    await tester.pump(const Duration(milliseconds: 500));
    expect(revisions.last, 1);
    listener.close();
    await tester.pump(Duration.zero);
    final previous = List<int>.of(revisions);
    await tester.pump(const Duration(minutes: 1));
    expect(revisions, previous);
    container.dispose();
    await tester.pump(Duration.zero);
    expect(changes.hasListener, isFalse);
    await changes.close();
  });
}
