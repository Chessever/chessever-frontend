import 'package:chessever2/providers/auth_state_provider.dart';
import 'package:chessever2/providers/game_video_sources_provider.dart';
import 'package:chessever2/repository/authentication/model/app_user.dart';
import 'package:chessever2/repository/gamebase/gamebase_repository.dart';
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
  tearDown(() => addAnalysisVideoEnabled = false);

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

  test(
    "the reader's own video in review leads, ahead of bigger channels",
    () async {
      final session = EventVideoSession(
        repository: FakeVideoRepository(fixtureVideos()),
      );
      addTearDown(session.dispose);
      session.openGame(gameId: 'g1', tourId: 'tour', roundId: 'round');
      await Future<void>.delayed(Duration.zero);
      session.setCompleted(true);
      session.setAnalysisStreams(
        EventVideoStream.readList([
          analysis('analysis-big', 'Big Channel', audience: 3000000),
          analysis('analysis-mine', 'Me', pending: true, video: 'bcdefghijkl'),
        ]),
      );
      final analyses = session.streams.where((s) => s.isAnalysis).toList();
      expect(analyses.map((s) => s.id), ['analysis-mine', 'analysis-big']);
    },
  );

  group('Attach analysis video', () {
    const finished = (gameId: 'g1', pgn: '1. e4 e5 1-0');
    const live = (gameId: 'g1', pgn: null);

    Future<bool> offered(
      ({String gameId, String? pgn}) key, {
      AppUser? user,
      GameVideoRights rights = noGameVideoRights,
    }) async {
      final container = ProviderContainer(
        overrides: [
          currentUserProvider.overrideWithValue(user),
          gameVideoViewerRightsProvider.overrideWith((ref) async => rights),
        ],
      );
      addTearDown(container.dispose);
      return container.read(gameVideoAttachRightProvider(key).future);
    }

    final member = AppUser(id: 'member', createdAt: DateTime(2026));
    const canSubmit = (
      superadmin: false,
      ownsCollections: false,
      canAttach: false,
      canSubmit: true,
      verifiedEmail: true,
    );

    test('is offered on a finished game to signed-out readers, who sign in '
        'from it', () async {
      expect(await offered(finished), isTrue);
      expect(await offered(live), isFalse);
    });

    test('is offered to every member on a finished game', () async {
      expect(await offered(finished, user: member, rights: canSubmit), isTrue);
      expect(await offered(live, user: member, rights: canSubmit), isFalse);
    });

    test('is offered to nobody while the feature is off', () async {
      addAnalysisVideoEnabled = false;
      expect(await offered(finished), isFalse);
      expect(await offered(finished, user: member, rights: canSubmit), isFalse);
    });

    test('an older Gamebase without canSubmit keeps the old rule', () async {
      expect(await offered(finished, user: member), isFalse);
    });
  });
}
