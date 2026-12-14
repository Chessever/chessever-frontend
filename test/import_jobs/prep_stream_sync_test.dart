import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:chessever2/repository/gamebase/gamebase_repository.dart';
import 'package:chessever2/screens/my_prep/models/prep_models.dart';
import 'package:chessever2/screens/my_prep/services/prep_repository.dart';
import 'package:dio/dio.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

String _game(int i) =>
    '[Event "Rated blitz game"]\n'
    '[Site "https://lichess.org/g${i.toString().padLeft(7, '0')}"]\n'
    '[White "Hikaru"]\n[Black "Opp$i"]\n[Result "1-0"]\n'
    '[TimeControl "180+0"]\n\n1. e4 e5 2. Nf3 1-0';

String _pgn(int from, int to) =>
    [for (var i = from; i < to; i++) _game(i)].join('\n\n');

class _Gamebase extends Fake implements GamebaseRepository {
  _Gamebase(this.body, {this.etag = 'v1', this.cutAfterBytes});

  String body;
  String etag;

  /// The connection drops after this many bytes of the body.
  int? cutAfterBytes;

  @override
  Future<GamebasePlayerPgnStream?> openExternalPlayerGamesPgn({
    required GamebaseExternalPlayerSource source,
    required String username,
    bool refresh = false,
    int? sinceMs,
    int? dateFromMs,
    int? untilMs,
    Set<String> timeControls = const {},
    String? cadence,
    CancelToken? cancelToken,
  }) async {
    final bytes = utf8.encode(body);
    final cut = cutAfterBytes;
    Stream<List<int>> chunks() async* {
      // Uneven chunks, so games and characters straddle their edges.
      var at = 0;
      var size = 7919;
      while (at < bytes.length) {
        final end = (at + size).clamp(0, bytes.length);
        if (cut != null && end > cut) {
          yield bytes.sublist(at, cut);
          await Future<void>.delayed(const Duration(milliseconds: 5));
          throw DioException.connectionError(
            requestOptions: RequestOptions(),
            reason: 'cut',
          );
        }
        yield bytes.sublist(at, end);
        at = end;
        size = size == 7919 ? 104729 : 7919;
        await Future<void>.delayed(Duration.zero);
      }
    }

    return GamebasePlayerPgnStream(
      body: chunks(),
      gameCount: 2500,
      etag: etag,
      filterVersion: '1',
    );
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late Directory directory;

  setUp(() {
    directory = Directory.systemTemp.createTempSync('prep_stream_');
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(
          const MethodChannel('plugins.flutter.io/path_provider'),
          (_) async => directory.path,
        );
  });

  tearDown(() {
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(
          const MethodChannel('plugins.flutter.io/path_provider'),
          null,
        );
    directory.deleteSync(recursive: true);
  });

  const account = PrepAccount(source: PrepSource.lichess, username: 'Hikaru');

  int storedGames(String path) => RegExp(
    r'^\[Site "https://lichess.org/g\d+"\]',
    multiLine: true,
  ).allMatches(File(path).readAsStringSync()).length;

  Set<String> storedKeys(String path) => {
    for (final m in RegExp(
      r'^\[Site "([^"]+)"\]',
      multiLine: true,
    ).allMatches(File(path).readAsStringSync()))
      m.group(1)!,
  };

  test(
    'a body lands batch by batch, each committed before it is reported',
    () async {
      final repo = PrepRepository(_Gamebase(_pgn(0, 2500)));
      final path = (await repo.gamesFile(account)).path;
      final commits = <PrepStreamCommit>[];
      final synced = await repo.sync(
        account,
        onBatch: (c) {
          if (!c.last) {
            // The file already holds what the batch says.
            expect(storedGames(path), c.committed);
          }
          commits.add(c);
        },
      );
      expect(synced.gameCount, 2500);
      expect(storedGames(path), 2500);
      expect(commits.where((c) => !c.last), isNotEmpty);
      expect(commits.first.mode, PrepStreamCommit.direct);
      expect(commits.last.last, isTrue);
      expect(commits.last.consumed, 2500);
      expect(PrepCommittedLengths.of(path), isNull);
    },
  );

  test('cut off mid-body, it resumes by count against the same snapshot '
      'and stores every game once', () async {
    final gamebase = _Gamebase(_pgn(0, 2500), cutAfterBytes: 300000);
    final repo = PrepRepository(gamebase);
    final path = (await repo.gamesFile(account)).path;
    PrepStreamCommit? lastBatch;
    await expectLater(
      repo.sync(account, onBatch: (c) => lastBatch = c),
      throwsA(isA<PrepException>()),
    );
    expect(lastBatch, isNotNull);
    final kept = storedGames(path);
    expect(kept, lastBatch!.committed, reason: 'committed batches stay');
    expect(kept, greaterThan(0));

    gamebase.cutAfterBytes = null;
    final resumed = await repo.sync(
      account,
      resume: PrepStreamResume(
        mode: lastBatch!.mode,
        etag: lastBatch!.etag,
        consumed: lastBatch!.consumed,
      ),
    );
    expect(resumed.gameCount, 2500);
    expect(storedGames(path), 2500);
    expect(storedKeys(path), hasLength(2500));
  });

  test('a snapshot that moved on is read again, and dedupe drops what '
      'was saved', () async {
    final gamebase = _Gamebase(_pgn(0, 2500), cutAfterBytes: 300000);
    final repo = PrepRepository(gamebase);
    final path = (await repo.gamesFile(account)).path;
    PrepStreamCommit? lastBatch;
    await expectLater(
      repo.sync(account, onBatch: (c) => lastBatch = c),
      throwsA(isA<PrepException>()),
    );
    gamebase
      ..cutAfterBytes = null
      ..etag = 'v2'
      ..body = _pgn(0, 2600);
    final resumed = await repo.sync(
      account,
      resume: PrepStreamResume(
        mode: lastBatch!.mode,
        etag: lastBatch!.etag,
        consumed: lastBatch!.consumed,
      ),
    );
    expect(resumed.gameCount, 2600);
    expect(storedKeys(path), hasLength(2600));
    expect(storedGames(path), 2600);
  });

  test('a changed selection is staged: the old games stay until the new '
      'snapshot is complete', () async {
    final gamebase = _Gamebase(_pgn(0, 2500));
    final repo = PrepRepository(gamebase);
    final path = (await repo.gamesFile(account)).path;
    File(path)
      ..createSync(recursive: true)
      ..writeAsStringSync(_pgn(5000, 5010));
    final old = account.copyWith(
      lastSyncAtMs: 1,
      syncedScope: 'another selection',
      gameCount: 10,
    );
    var sawOldGames = false;
    final synced = await repo.sync(
      old,
      onBatch: (c) {
        expect(c.mode, PrepStreamCommit.staged);
        if (!c.last) sawOldGames = storedGames(path) == 10;
      },
    );
    expect(sawOldGames, isTrue);
    expect(synced.gameCount, 2500);
    expect(storedGames(path), 2500);
    expect(File('$path.next.pgn').existsSync(), isFalse);
  });
}
