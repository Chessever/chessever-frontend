import 'dart:async';

import 'package:chessever2/providers/event_video_provider.dart';
import 'package:chessever2/providers/local_game_videos_provider.dart';
import 'package:chessever2/screens/chessboard/video/video_metadata_cache.dart';
import 'package:chessever2/screens/chessboard/video/video_repository.dart';
import 'package:chessever2/screens/chessboard/video/video_session.dart';
import 'package:chessever2/screens/chessboard/video/video_stream.dart';
import 'package:chessever2/screens/tour_detail/games_tour/providers/tournament_stream_provider.dart';
import 'package:chessever2/screens/tour_detail/provider/tour_detail_mode_provider.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'event_video_test.dart' show FakeVideoRepository, fixtureVideos;

class ControlledVideoRepository implements EventVideoRepository {
  final requests = <EventVideoKey>[];
  final responses = <Completer<ResolvedEventVideos>>[];
  bool closed = false;

  @override
  Future<ResolvedEventVideos> fetch({
    required String tourId,
    required String roundId,
  }) {
    requests.add(EventVideoKey(tourId: tourId, roundId: roundId));
    final response = Completer<ResolvedEventVideos>();
    responses.add(response);
    return response.future;
  }

  void complete(int index, [ResolvedEventVideos? value]) =>
      responses[index].complete(value ?? ResolvedEventVideos(fixtureVideos()));

  @override
  void close() => closed = true;
}

const _r1 = EventVideoKey(tourId: 'open', roundId: 'r1');
const _r2 = EventVideoKey(tourId: 'open', roundId: 'r2');
const _women = EventVideoKey(tourId: 'women', roundId: 'w1');

/// An event page's Games tab on one round, with every round's streams known.
/// Rounds in [empty] have none.
class _GamesTab {
  _GamesTab._(this.container);

  static Future<_GamesTab> open({Set<String> empty = const {}}) async {
    TestWidgetsFlutterBinding.ensureInitialized();
    SharedPreferences.setMockInitialValues({});
    final repository = FakeVideoRepository(fixtureVideos());
    final cache = EventVideoMetadataCache(repository);
    for (final key in [_r1, _r2, _women]) {
      repository.streams = empty.contains(key.roundId) ? [] : fixtureVideos();
      await cache.fetch(tourId: key.tourId, roundId: key.roundId);
    }
    final container = ProviderContainer(
      overrides: [
        eventVideoMetadataProvider.overrideWith((ref) => cache),
        tournamentStreamScopeProvider.overrideWith((ref) => ref.watch(_scope)),
      ],
    );
    addTearDown(container.dispose);
    final tab = _GamesTab._(container)..shows(_r1);
    container
      ..listen(tournamentStreamProvider('page'), (_, _) {})
      ..listen(tournamentStreamActionProvider('page'), (_, _) {});
    return tab;
  }

  static final _scope = StateProvider<TournamentStreamScope?>((ref) => null);
  final ProviderContainer container;

  void shows(EventVideoKey round, {bool picked = false}) =>
      container.read(_scope.notifier).state = TournamentStreamScope(
        place: (
          combined: false,
          tourId: round.tourId,
          roundId: picked ? round.roundId : null,
        ),
        rounds: [round],
      );

  TournamentStreamNotifier get stream =>
      container.read(tournamentStreamProvider('page').notifier);
  Future<EventVideoKey?> get playing async {
    await container.pump();
    return container.read(tournamentStreamProvider('page'));
  }

  TournamentStreamAction? get button =>
      container.read(tournamentStreamActionProvider('page'));
}

void main() {
  test(
    'the event stream is off until asked for and ends with the tab',
    () async {
      final tab = await _GamesTab.open();
      expect(await tab.playing, isNull);
      expect(tab.button, TournamentStreamAction.watch);
      tab.stream.open();
      expect(await tab.playing, _r1);
      expect(tab.button, TournamentStreamAction.hide);
      tab.stream.close();
      expect(await tab.playing, isNull);

      tab.stream.open();
      final mode = tab.container.read(selectedTourModeProvider.notifier);
      mode.state = TournamentDetailScreenMode.standings;
      expect(await tab.playing, isNull);
      tab.stream.open();
      expect(await tab.playing, isNull, reason: 'only the Games tab plays it');
      mode.state = TournamentDetailScreenMode.games;
      expect(
        await tab.playing,
        isNull,
        reason: 'it never comes back by itself',
      );
    },
  );

  test('the event stream follows the reader, not the schedule', () async {
    final tab = await _GamesTab.open(empty: {'r2'});
    tab.stream.open();
    // The next round's pairings land on top: what plays is still there.
    tab.shows(_r2);
    expect(await tab.playing, _r1);
    // Another section, with its own stream.
    tab.shows(_women);
    expect(await tab.playing, _women);
    // A round without one.
    tab.shows(_r2, picked: true);
    expect(await tab.playing, isNull);
    expect(tab.button, TournamentStreamAction.add);
  });

  test('a round without streams takes one from the reader', () async {
    final tab = await _GamesTab.open(empty: {'r1'});
    expect(tab.button, TournamentStreamAction.add);
    tab.stream.open();
    expect(await tab.playing, isNull);
    await tab.container
        .read(localGameVideosProvider.notifier)
        .add(
          tournamentStreamVideosKey(_r1),
          LocalGameVideo(
            videoId: 'abcdefghijk',
            url: 'https://www.youtube.com/watch?v=abcdefghijk',
            authorName: 'Channel',
            addedAt: DateTime(2026),
          ),
        );
    tab.stream.open();
    expect(await tab.playing, _r1);
  });

  test('another round moves on from a stream it does not have', () async {
    final repository = FakeVideoRepository(fixtureVideos());
    final session = EventVideoSession(repository: repository);
    addTearDown(session.dispose);
    session.openGame(gameId: 'event', tourId: 'open', roundId: 'r1');
    await Future<void>.delayed(Duration.zero);
    session.select('english-main');
    session.reportPlayback(true, session.playerRevision);
    session.leaveUnlistedStream();
    expect(session.selected!.id, 'english-main');
    repository.streams = fixtureVideos()
        .where((stream) => stream.id != 'english-main')
        .toList();
    session.openGame(gameId: 'event', tourId: 'open', roundId: 'r2');
    await Future<void>.delayed(Duration.zero);
    session.leaveUnlistedStream();
    expect(session.selected!.id, isNot('english-main'));
    expect(session.playRequested, isTrue);
  });

  test(
    'cached web-only streams never expose the mobile video action',
    () async {
      final repository = FakeVideoRepository(
        EventVideoStream.readList([
          {
            'id': 'web-stream',
            'label': 'Web only',
            'url': 'https://youtu.be/abcdefghijk',
            'platforms': ['web'],
          },
        ]),
      );
      final cache = EventVideoMetadataCache(repository);
      addTearDown(cache.dispose);
      await cache.fetch(tourId: 'tour', roundId: 'round');
      final session = EventVideoSession(repository: cache);
      addTearDown(session.dispose);
      session.openGame(gameId: 'game', tourId: 'tour', roundId: 'round');
      expect(session.hasVideo, isFalse);
      await Future<void>.delayed(Duration.zero);
      expect(session.hasVideo, isFalse);
    },
  );

  test('live-round and board requests share one in-flight response', () async {
    final repository = ControlledVideoRepository();
    final cache = EventVideoMetadataCache(repository);
    addTearDown(cache.dispose);
    cache.setLiveRounds(['r1', 'r1']);
    final board = cache.fetch(tourId: 'tour', roundId: 'r1');
    expect(repository.requests, [const EventVideoKey(roundId: 'r1')]);
    repository.complete(0);
    await board;
    expect(
      cache.peek(const EventVideoKey(tourId: 'tour', roundId: 'r1'))!.streams,
      isNotEmpty,
    );
    await cache.fetch(tourId: 'tour', roundId: 'r1');
    expect(repository.requests, hasLength(1));
  });

  test(
    'round results never bleed into sibling rounds or tour fallback',
    () async {
      final repository = FakeVideoRepository(fixtureVideos());
      final cache = EventVideoMetadataCache(repository);
      addTearDown(cache.dispose);
      await cache.fetch(tourId: 'tour', roundId: '');
      expect(
        cache.peek(const EventVideoKey(tourId: 'tour', roundId: 'r1')),
        isNull,
      );
      repository.streams = [];
      await cache.fetch(tourId: 'tour', roundId: 'r1');
      expect(
        cache.peek(const EventVideoKey(tourId: 'tour'))!.streams,
        isNotEmpty,
      );
      expect(
        cache.peek(const EventVideoKey(tourId: 'tour', roundId: 'r1'))!.streams,
        isEmpty,
      );
      expect(
        cache.peek(const EventVideoKey(tourId: 'tour', roundId: 'r2')),
        isNull,
      );
      await cache.fetch(tourId: 'tour', roundId: 'r1');
      expect(
        repository.requests,
        2,
        reason: 'An empty response is also cached',
      );
    },
  );

  test(
    'a reopened board uses cached streams synchronously and does not own the cache',
    () async {
      final repository = ControlledVideoRepository();
      final cache = EventVideoMetadataCache(repository);
      addTearDown(cache.dispose);
      final preload = cache.fetch(tourId: 'tour', roundId: 'r1');
      repository.complete(0);
      await preload;

      for (var i = 0; i < 2; i++) {
        final session = EventVideoSession(repository: cache, visible: false);
        session.openGame(gameId: 'g$i', tourId: 'tour', roundId: 'r1');
        // Deliberately do not yield to a microtask or pump a second frame.
        expect(session.hasVideo, isTrue);
        expect(session.visible, isFalse);
        expect(session.selected!.id, 'english-main');
        session.dispose();
        expect(repository.closed, isFalse);
      }
      expect(repository.requests, hasLength(1));
    },
  );

  test(
    'stale streams paint immediately while one background refresh runs',
    () async {
      var now = DateTime(2026);
      final repository = ControlledVideoRepository();
      final cache = EventVideoMetadataCache(repository, now: () => now);
      addTearDown(cache.dispose);
      final preload = cache.fetch(tourId: 'tour', roundId: 'r1');
      repository.complete(0);
      await preload;
      now = now.add(const Duration(seconds: 31));
      final session = EventVideoSession(repository: cache);
      addTearDown(session.dispose);
      session.openGame(gameId: 'g', tourId: 'tour', roundId: 'r1');
      expect(session.hasVideo, isTrue);
      expect(repository.requests, hasLength(2));
      repository.complete(1);
      await session.refresh();
    },
  );

  test(
    'transient failures retain URLs, permanent failures clear shared availability',
    () async {
      var now = DateTime(2026);
      final repository = FakeVideoRepository(fixtureVideos());
      final cache = EventVideoMetadataCache(repository, now: () => now);
      addTearDown(cache.dispose);
      await cache.fetch(tourId: 'tour', roundId: 'r1');
      final session = EventVideoSession(repository: cache);
      addTearDown(session.dispose);
      session.openGame(gameId: 'g', tourId: 'tour', roundId: 'r1');
      await Future<void>.delayed(Duration.zero);
      now = now.add(const Duration(seconds: 31));
      repository.error = const VideoMetadataException(false);
      await expectLater(
        cache.fetch(tourId: 'tour', roundId: 'r1'),
        throwsA(isA<VideoMetadataException>()),
      );
      expect(session.hasVideo, isTrue);
      expect(
        cache.peek(const EventVideoKey(roundId: 'r1'))!.streams,
        isNotEmpty,
      );
      now = now.add(const Duration(seconds: 31));
      repository.error = const VideoMetadataException(true);
      await expectLater(
        cache.fetch(tourId: 'tour', roundId: 'r1'),
        throwsA(isA<VideoMetadataException>()),
      );
      expect(session.hasVideo, isFalse);
      expect(cache.peek(const EventVideoKey(roundId: 'r1'))!.streams, isEmpty);
    },
  );

  test('limits concurrent requests and prioritizes visible rounds', () async {
    final repository = ControlledVideoRepository();
    final cache = EventVideoMetadataCache(repository, maxConcurrentRequests: 2);
    addTearDown(cache.dispose);
    cache.setLiveRounds(['r1', 'r2', 'r3', 'r4', 'r5']);
    final visible = cache.fetch(tourId: 'tour', roundId: 'r5');
    expect(repository.requests, hasLength(2));
    repository.complete(0);
    await Future<void>.delayed(Duration.zero);
    expect(repository.requests.last.roundId, 'r5');
    repository.complete(2);
    await visible;
    expect(repository.requests, hasLength(4));
  });

  test(
    'foreground refresh uses active scopes; released scopes remain cached',
    () async {
      var now = DateTime(2026);
      final repository = FakeVideoRepository(fixtureVideos());
      final cache = EventVideoMetadataCache(repository, now: () => now);
      addTearDown(cache.dispose);
      final release = cache.retain(
        const EventVideoKey(tourId: 'tour', roundId: 'r1'),
      );
      await cache.fetch(tourId: 'tour', roundId: 'r1');
      cache.setForeground(false);
      now = now.add(const Duration(seconds: 31));
      cache.refreshWatched();
      expect(repository.requests, 1);
      cache.setForeground(true);
      await Future<void>.delayed(Duration.zero);
      expect(repository.requests, 2);
      release();
      now = now.add(const Duration(seconds: 31));
      cache.refreshWatched();
      expect(repository.requests, 2);
      expect(cache.peek(const EventVideoKey(roundId: 'r1')), isNotNull);
    },
  );

  test('idle cache is bounded without evicting a mounted scope', () async {
    final repository = FakeVideoRepository(fixtureVideos());
    final cache = EventVideoMetadataCache(repository, maxEntries: 2);
    addTearDown(cache.dispose);
    final release = cache.retain(
      const EventVideoKey(tourId: 'tour', roundId: 'r1'),
    );
    addTearDown(release);
    await cache.fetch(tourId: 'tour', roundId: 'r1');
    await cache.fetch(tourId: 'tour', roundId: 'r2');
    await cache.fetch(tourId: 'tour', roundId: 'r3');
    expect(cache.peek(const EventVideoKey(roundId: 'r1')), isNotNull);
    expect(cache.peek(const EventVideoKey(roundId: 'r2')), isNull);
    expect(cache.peek(const EventVideoKey(roundId: 'r3')), isNotNull);
  });
}
