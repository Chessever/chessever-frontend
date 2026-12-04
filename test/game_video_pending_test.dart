import 'package:chessever2/providers/game_video_sources_provider.dart';
import 'package:chessever2/providers/local_game_videos_provider.dart';
import 'package:chessever2/screens/chessboard/video/video_session.dart';
import 'package:chessever2/screens/chessboard/video/video_stream.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';

import 'event_video_test.dart' show FakeVideoRepository, fixtureVideos;

Map<String, Object?> analysis(
  String id,
  String author, {
  bool? pending,
  int? audience,
  String video = 'abcdefghijk',
}) => {
  'id': id,
  'kind': 'analysis',
  'label': author,
  'authorName': author,
  'provider': 'youtube',
  'url': 'https://youtu.be/$video',
  if (pending != null) 'pending': pending,
  if (audience != null)
    'audience': {
      'channelId': 'UC5kS0l76kC0xOzMPtOmSFGw',
      'count': audience,
      'checkedOn': '2026-11-16',
    },
};

void main() {
  setUp(() => addAnalysisVideoEnabled = true);
  tearDown(() => addAnalysisVideoEnabled = true);

  test('only an analysis video can be pending', () {
    final streams = EventVideoStream.readList([
      analysis('analysis-mine', 'Me', pending: true),
      analysis('analysis-theirs', 'Coach', video: 'bcdefghijkl'),
      {
        'id': 'round-stream',
        'label': 'Official',
        'provider': 'youtube',
        'url': 'https://youtu.be/cdefghijklm',
        'pending': true,
      },
    ]);
    expect(
      {for (final s in streams) s.id: s.pending},
      {'analysis-mine': true, 'analysis-theirs': false, 'round-stream': false},
    );
  });

  test("the reader's own video ranks like every other one", () async {
    final session = EventVideoSession(
      repository: FakeVideoRepository(fixtureVideos()),
    );
    addTearDown(session.dispose);
    session.openGame(gameId: 'g1', tourId: 'tour', roundId: 'round');
    await Future<void>.delayed(Duration.zero);
    session.setCompleted(true);
    session.setAnalysisStreams(
      EventVideoStream.readList([
        analysis('analysis-mine', 'Me', pending: true, video: 'bcdefghijkl'),
        analysis('analysis-big', 'Big Channel', audience: 3000000),
      ]),
    );
    final analyses = session.streams.where((s) => s.isAnalysis).toList();
    expect(analyses.map((s) => s.id), ['analysis-big', 'analysis-mine']);
  });

  group('Add video', () {
    Future<bool> offered(({String gameId, String? pgn}) key) async {
      final container = ProviderContainer();
      addTearDown(container.dispose);
      return container.read(gameVideoAttachRightProvider(key).future);
    }

    test(
      'is offered on every game, live or finished, for every reader',
      () async {
        expect(await offered((gameId: 'g1', pgn: '1. e4 e5 1-0')), isTrue);
        // A live broadcast passes no PGN: its id is enough.
        expect(await offered((gameId: 'g1', pgn: null)), isTrue);
        // An imported game with no id is known by its PGN.
        expect(await offered((gameId: '', pgn: '1. e4 e5 *')), isTrue);
        expect(await offered((gameId: '', pgn: null)), isFalse);
      },
    );

    test('is offered to nobody while the feature is off', () async {
      addAnalysisVideoEnabled = false;
      expect(await offered((gameId: 'g1', pgn: '1. e4 e5 1-0')), isFalse);
    });
  });

  group('videos added on this device', () {
    final added = LocalGameVideo(
      youtubeId: 'bcdefghijkl',
      url: 'https://www.youtube.com/watch?v=bcdefghijkl',
      authorName: 'Chess Coach',
      addedAt: DateTime.utc(2026, 12, 4, 10),
    );

    test('read exactly like a Gamebase video', () {
      final stream = EventVideoStream.readList([added.toStream()]).single;
      final remote = EventVideoStream.readList([
        analysis('analysis-x', 'Chess Coach', video: 'cdefghijklm'),
      ]).single;
      expect(stream.isAnalysis, isTrue);
      expect(stream.pending, isFalse);
      expect(stream.displayName, 'Chess Coach');
      expect(stream.source.providerName, remote.source.providerName);
      expect(stream.flagCode, remote.flagCode);
      expect(stream.id, 'local-bcdefghijkl');
    });

    test('join Gamebase videos once, as the one added here', () {
      final merged = withLocalGameVideos(
        [
          analysis('analysis-mine', 'Me', pending: true, video: 'bcdefghijkl'),
          analysis('analysis-big', 'Big Channel', video: 'cdefghijklm'),
        ],
        [added],
      );
      expect(merged.map((s) => s['id']), ['local-bcdefghijkl', 'analysis-big']);
      expect(withLocalGameVideos(const [], null), isEmpty);
    });

    test('are kept by game id, else by PGN', () {
      expect(localGameVideoKey(gameId: 'g1', pgn: '1. e4 *'), 'g1');
      final byPgn = localGameVideoKey(gameId: '', pgn: '1. e4 *');
      expect(byPgn, startsWith('pgn:'));
      expect(localGameVideoKey(gameId: '', pgn: '1. e4 *'), byPgn);
      expect(localGameVideoKey(gameId: '', pgn: null), '');
    });

    test('survive a round trip through storage', () {
      final back = LocalGameVideo.tryParse(added.toJson())!;
      expect(back.youtubeId, added.youtubeId);
      expect(back.url, added.url);
      expect(back.authorName, added.authorName);
      expect(back.addedAt, added.addedAt);
      expect(LocalGameVideo.tryParse({'url': 'https://example.com'}), isNull);
    });
  });
}
