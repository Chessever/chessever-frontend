import 'package:chessever2/providers/game_video_sources_provider.dart';
import 'package:chessever2/providers/local_game_videos_provider.dart';
import 'package:chessever2/screens/chessboard/video/video_session.dart';
import 'package:chessever2/screens/tour_detail/games_tour/models/games_tour_model.dart';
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

  test('a video added here leads the row, newest first, even live', () async {
    final session = EventVideoSession(
      repository: FakeVideoRepository(fixtureVideos()),
    );
    addTearDown(session.dispose);
    session.openGame(gameId: 'g1', tourId: 'tour', roundId: 'round');
    await Future<void>.delayed(Duration.zero);
    // A live game: its broadcasts lead every other video.
    expect(session.preferAnalysis, isFalse);
    final older = LocalGameVideo(
      videoId: 'defghijklmn',
      url: 'https://www.youtube.com/watch?v=defghijklmn',
      authorName: 'Small Channel',
      addedAt: DateTime.utc(2026, 12, 4, 9),
    );
    final newer = LocalGameVideo(
      videoId: 'bcdefghijkl',
      url: 'https://www.youtube.com/watch?v=bcdefghijkl',
      authorName: 'Chess Coach',
      addedAt: DateTime.utc(2026, 12, 4, 10),
    );
    session.setAnalysisStreams(
      EventVideoStream.readList(
        withLocalGameVideos(
          [analysis('analysis-big', 'Big Channel', audience: 3000000)],
          [newer, older],
        ),
      ),
    );
    expect(session.streams.take(2).map((s) => s.id), [
      'local-bcdefghijkl',
      'local-defghijklmn',
    ]);
    expect(session.streams.length, greaterThan(3));
    expect(session.streams.last.id, 'analysis-big');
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
      videoId: 'bcdefghijkl',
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

    test('a private game is keyed by its players and moves alone', () {
      const pgn = '[White "Me"]\n[Black "Friend"]\n\n1. e4 e5 2. Nf3 Nc6 *';
      final key = privateGameVideoKey(pgn)!;
      expect(key, startsWith('pgn:'));
      // Notes, variations, NAGs and the result change nothing.
      expect(
        privateGameVideoKey(
          '[White "Me"]\n[Black "Friend"]\n[Event "Prep"]\n\n'
          '1. e4 {my idea} e5 \$1 (1... c5 2. Nf3) 2. Nf3 Nc6 1-0',
        ),
        key,
      );
      // Other moves or other players are another game.
      expect(privateGameVideoKey(pgn.replaceFirst('Nc6', 'Nf6')), isNot(key));
      expect(
        privateGameVideoKey(pgn.replaceFirst('Friend', 'Other')),
        isNot(key),
      );
      expect(privateGameVideoKey('[White "Me"]\n\n*'), isNull);
    });

    test('a Twitch stream plays on the board and stays on the device', () {
      final stream = LocalGameVideo(
        videoId: 'twitch-gmhikaru',
        url: 'https://www.twitch.tv/gmhikaru',
        authorName: 'gmhikaru',
        addedAt: DateTime.utc(2026, 12, 4, 10),
      );
      final read = EventVideoStream.readList([stream.toStream()]).single;
      expect(read.id, 'local-twitch-gmhikaru');
      expect(read.source.platform, VideoPlatform.twitch);
      expect(read.displayName, 'gmhikaru');
      expect(stream.reviewable, isFalse);
      expect(added.reviewable, isTrue);
      final back = LocalGameVideo.tryParse(stream.toJson())!;
      expect(back.videoId, 'twitch-gmhikaru');
      // The same channel from Gamebase is shown once, as the one added here.
      expect(
        withLocalGameVideos(
          [
            {
              'id': 'round-twitch',
              'label': 'Official',
              'provider': 'twitch',
              'url': 'https://twitch.tv/GMHikaru',
            },
          ],
          [stream],
        ).map((s) => s['id']),
        ['local-twitch-gmhikaru'],
      );
    });

    test('survive a round trip through storage', () {
      final back = LocalGameVideo.tryParse(added.toJson())!;
      expect(back.videoId, added.videoId);
      expect(back.url, added.url);
      expect(back.authorName, added.authorName);
      expect(back.addedAt, added.addedAt);
      expect(LocalGameVideo.tryParse({'url': 'https://example.com'}), isNull);
    });
  });

  group('which games send their videos to ChessEver', () {
    GamesTourModel game(GameSource source, {String id = 'g1'}) =>
        GamesTourModel(
          gameId: id,
          source: source,
          whitePlayer: PlayerCard(
            name: 'White',
            federation: '',
            title: '',
            rating: 0,
            countryCode: '',
            team: null,
          ),
          blackPlayer: PlayerCard(
            name: 'Black',
            federation: '',
            title: '',
            rating: 0,
            countryCode: '',
            team: null,
          ),
          whiteTimeDisplay: '--:--',
          blackTimeDisplay: '--:--',
          whiteClockCentiseconds: 0,
          blackClockCentiseconds: 0,
          gameStatus: GameStatus.whiteWins,
          roundId: 'round-1',
          tourId: 'tour-1',
        );

    test('only games ChessEver provides', () {
      expect(gameVideoSendsForReview(game(GameSource.supabase)), isTrue);
      expect(gameVideoSendsForReview(game(GameSource.gamebase)), isTrue);
      expect(gameVideoSendsForReview(game(GameSource.twic)), isTrue);
      // A line explored on the opening explorer, Prep downloads and imported
      // PGN, Library and saved copies, collections: private, device only.
      expect(
        gameVideoSendsForReview(game(GameSource.openingExplorer)),
        isFalse,
      );
      expect(gameVideoSendsForReview(game(GameSource.boardEditor)), isFalse);
      expect(gameVideoSendsForReview(game(GameSource.savedAnalysis)), isFalse);
      expect(gameVideoSendsForReview(game(GameSource.localAnalysis)), isFalse);
      expect(
        gameVideoSendsForReview(game(GameSource.supabase, id: '')),
        isFalse,
      );
    });

    test('a collection game is public whatever its access', () {
      const pgn = '[White "Carlsen"]\n[Black "Anand"]\n\n1. e4 e5 1-0';
      // Collection games read like an imported PGN; only the marker differs.
      final imported = game(
        GameSource.boardEditor,
        id: 'card-1',
      ).copyWith(pgn: pgn);
      final collection = imported.copyWith(isCollectionGame: true);
      expect(gameVideoSendsForReview(imported), isFalse);
      expect(gameVideoSendsForReview(collection), isTrue);
      expect(gameVideoRemoteLookup(imported), (gameId: '', pgn: null));
      expect(gameVideoRemoteLookup(collection), (gameId: 'card-1', pgn: pgn));
      expect(localGameVideoKeyFor(collection), 'card-1');
      expect(localGameVideoKeyFor(imported), startsWith('pgn:'));
    });

    test('a private game asks Gamebase nothing when the board opens', () {
      final private = game(
        GameSource.boardEditor,
      ).copyWith(pgn: '[White "Me"]\n[Black "Friend"]\n\n1. e4 e5 *');
      expect(gameVideoRemoteLookup(private), (gameId: '', pgn: null));
      // A saved copy of a ChessEver game asks by that game's public id only.
      final saved = game(GameSource.savedAnalysis).copyWith(
        sourceGameId: 'broadcast-1',
        pgn: '[White "Me"]\n\n1. e4 {my notes} *',
      );
      expect(gameVideoRemoteLookup(saved), (gameId: 'broadcast-1', pgn: null));
      // A live broadcast game: its id; a finished one: id and PGN.
      final live = game(
        GameSource.supabase,
      ).copyWith(gameStatus: GameStatus.ongoing, pgn: '1. e4 *');
      expect(gameVideoRemoteLookup(live), (gameId: 'g1', pgn: null));
      final finished = game(GameSource.supabase).copyWith(pgn: '1. e4 1-0');
      expect(gameVideoRemoteLookup(finished), (gameId: 'g1', pgn: '1. e4 1-0'));
    });

    test('every game can take a video, kept by id or by moves', () {
      expect(localGameVideoKeyFor(game(GameSource.supabase)), 'g1');
      final private = game(
        GameSource.boardEditor,
      ).copyWith(pgn: '[White "Me"]\n[Black "Friend"]\n\n1. e4 e5 *');
      expect(localGameVideoKeyFor(private), startsWith('pgn:'));
      expect(gameVideoAddOfferedFor(private), isTrue);
      expect(gameVideoAddOfferedFor(game(GameSource.supabase)), isTrue);
    });
  });

  test('a link is found in share text and without its scheme', () {
    expect(
      videoLinkIn('Watch this https://youtu.be/bcdefghijkl !')?.id,
      'bcdefghijkl',
    );
    expect(videoLinkIn('youtube.com/watch?v=cdefghijklm')?.id, 'cdefghijklm');
    expect(videoLinkIn('www.youtube.com/live/defghijklmn')?.id, 'defghijklmn');
    expect(videoLinkIn('Gukesh recap'), isNull);
    expect(videoLinkIn('see https://youtu.be/bcdefghijkl.')?.id, 'bcdefghijkl');
    expect(videoLinkIn('http://youtu.be/bcdefghijkl')?.id, 'bcdefghijkl');
    expect(videoLinkIn('fakeyoutube.com/watch?v=bcdefghijkl'), isNull);
    // A Twitch or Kick channel's live stream, its channel as the id.
    final twitch = videoLinkIn(
      'Live now: https://www.twitch.tv/GMHikaru?ref=x',
    )!;
    expect(twitch.platform, VideoPlatform.twitch);
    expect(twitch.id, 'gmhikaru');
    expect(localVideoIdOf(twitch), 'twitch-gmhikaru');
    final kick = videoLinkIn('kick.com/chess-stream')!;
    expect(kick.platform, VideoPlatform.kick);
    expect(localVideoIdOf(kick), 'kick-chess-stream');
    expect(videoLinkIn('twitch.tv/videos/123456'), isNull);
    expect(videoLinkIn('faketwitch.tv/gmhikaru'), isNull);
  });
}
