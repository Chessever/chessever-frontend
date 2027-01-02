// Tests for GameRepository.getGameByAnyId
//
// Strategy: extend GameRepository (so the real routing logic runs untouched)
// and override only getGameById / getGameByLichessId to record calls and
// return stub data.  No actual Supabase queries are made.
//
// BaseRepository's field initialiser (Supabase.instance.client) requires the
// Supabase singleton to exist, so we call Supabase.initialize() once in
// setUpAll with placeholder credentials.  The overridden methods never touch
// the client, so the fake URL/key have no effect on test behaviour.

import 'package:chessever2/repository/supabase/game/game_repository.dart';
import 'package:chessever2/repository/supabase/game/games.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

// ---------------------------------------------------------------------------
// Tracking fake
// ---------------------------------------------------------------------------

/// Subclass of the real [GameRepository] that intercepts the two leaf methods
/// so we can assert which one [getGameByAnyId] chose to delegate to.
class _TrackingGameRepository extends GameRepository {
  String? calledGetByIdWith;
  String? calledFindByIdWith;
  String? calledGetByLichessIdWith;

  /// games.id values that exist. A short id outside this set misses on
  /// games.id and falls back to lichess_id.
  final Map<String, String> rowsById = {};

  void reset() {
    calledGetByIdWith = null;
    calledFindByIdWith = null;
    calledGetByLichessIdWith = null;
  }

  @override
  Future<Games?> findGameById(String id) async {
    calledFindByIdWith = id;
    final lichessId = rowsById[id];
    return lichessId == null ? null : _stubGame(id);
  }

  @override
  Future<Games> getGameById(String id) async {
    calledGetByIdWith = id;
    return _stubGame(id);
  }

  @override
  Future<Games> getGameByLichessId(String lichessId) async {
    calledGetByLichessIdWith = lichessId;
    return _stubGame(lichessId);
  }
}

// ---------------------------------------------------------------------------
// Helper
// ---------------------------------------------------------------------------

Games _stubGame(String id) => Games(
  id: id,
  roundId: 'round-1',
  roundSlug: 'round-1',
  tourId: 'tour-1',
  tourSlug: 'tour-slug',
  players: [
    Player(
      name: 'White Player',
      title: 'GM',
      rating: 2700,
      fideId: 1,
      fed: 'USA',
      clock: 0,
      team: '',
    ),
    Player(
      name: 'Black Player',
      title: 'IM',
      rating: 2650,
      fideId: 2,
      fed: 'RUS',
      clock: 0,
      team: '',
    ),
  ],
);

// ---------------------------------------------------------------------------
// Tests
// ---------------------------------------------------------------------------

void main() {
  tearDownAll(() => Supabase.instance.dispose());
  setUpAll(() async {
    // Required for platform-channel calls made during Supabase.initialize().
    TestWidgetsFlutterBinding.ensureInitialized();

    // supabase_flutter calls SharedPreferences.getInstance() during init to
    // restore a previous auth session.  Provide an empty in-memory store so
    // the platform channel is satisfied without touching the device.
    SharedPreferences.setMockInitialValues({});

    // One-time setup: satisfy BaseRepository's `Supabase.instance.client`
    // field initialiser.  Calling initialize() a second time is a no-op in
    // supabase_flutter, so this is safe when the suite runs alongside others.
    await Supabase.initialize(
      url: 'https://placeholder.supabase.co',
      publishableKey: 'placeholder-publishable-key',
    );
  });

  late _TrackingGameRepository repo;
  setUp(() => repo = _TrackingGameRepository());

  // -------------------------------------------------------------------------
  group('getGameByAnyId — UUID routing', () {
    test('lowercase UUID routes to getGameById', () async {
      const id = 'fe6351a5-6354-4c16-b7f6-9124e5d9a9ef';
      await repo.getGameByAnyId(id);

      expect(repo.calledGetByIdWith, equals(id));
      expect(repo.calledGetByLichessIdWith, isNull);
    });
  });

  group('getGameByAnyId — namespaced canonical ID routing', () {
    test('direct-broadcast ID queries games.id', () async {
      const id = 'chess.com:14987654321';
      await repo.getGameByAnyId(id);

      expect(repo.calledGetByIdWith, equals(id));
      expect(repo.calledGetByLichessIdWith, isNull);
    });
  });

  // -------------------------------------------------------------------------
  group('getGameByAnyId — short-ID (Lichess) routing', () {
    test(
      '8-char id that is no games.id falls back to getGameByLichessId',
      () async {
        const id = '4uVwSr9q';
        await repo.getGameByAnyId(id);

        expect(repo.calledFindByIdWith, equals(id));
        expect(repo.calledGetByLichessIdWith, equals(id));
        expect(repo.calledGetByIdWith, isNull);
      },
    );

    // Production: games.id XBnzfSW7 has lichess_id q83KAyaw, and no game has
    // lichess_id XBnzfSW7. Share links and game_started/game_finished pushes
    // carry games.id, so the lichess-only lookup sent every tap to Home.
    test(
      '8-char games.id that differs from lichess_id resolves by id',
      () async {
        repo.rowsById['XBnzfSW7'] = 'q83KAyaw';
        final game = await repo.getGameByAnyId('XBnzfSW7');

        expect(game.id, 'XBnzfSW7');
        expect(repo.calledFindByIdWith, 'XBnzfSW7');
        expect(
          repo.calledGetByLichessIdWith,
          isNull,
          reason: 'a games.id hit never reads lichess_id',
        );
      },
    );
  });
}
