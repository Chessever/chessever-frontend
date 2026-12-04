import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import '../repository/gamebase/gamebase_repository.dart';
import '../screens/tour_detail/games_tour/models/games_tour_model.dart';
import 'local_game_videos_provider.dart';
import 'auth_state_provider.dart';

/// Changing account clears the old account's private video sources immediately.
final gameVideoSourcesProvider = FutureProvider.autoDispose
    .family<List<Map<String, dynamic>>, ({String gameId, String? pgn})>((
      ref,
      key,
    ) async {
      if (key.gameId.isEmpty && (key.pgn == null || key.pgn!.isEmpty)) {
        return const [];
      }
      ref.watch(currentUserProvider);
      return ref
          .read(gamebaseRepositoryProvider)
          .getGameAnalysisVideos(
            gameId: key.gameId,
            pgn: key.pgn,
            bearer: Supabase.instance.client.auth.currentSession?.accessToken,
          );
    });

/// One check per signed-in account: whether the reader may send a video for
/// review, and whether they are staff or a collection owner.
final gameVideoViewerRightsProvider = FutureProvider<GameVideoRights>((
  ref,
) async {
  final user = ref.watch(currentUserProvider);
  if (user == null || user.isAnonymous) return noGameVideoRights;
  return ref.read(gamebaseRepositoryProvider).getGameVideoRights();
});

/// Readers adding videos to games ("Add Analysis" before the stream flags,
/// the board menu's "Attach analysis video"). Tests may turn it off.
bool addAnalysisVideoEnabled = true;

/// Whether to offer adding a video to this game: every game, live or
/// finished, that has a ChessEver id or a PGN, for every reader. The video
/// is on the game on the reader's device at once and sent to ChessEver for
/// review (signed-out readers sign in from the entry); any account may send
/// one (Gamebase 1.21.0+). Answered from the game alone, so the entry never
/// waits for the network.
bool gameVideoAddOffered(({String gameId, String? pgn}) key) =>
    addAnalysisVideoEnabled &&
    (key.gameId.isNotEmpty || (key.pgn?.isNotEmpty ?? false));

/// Whether to offer adding a video to [game]: every game the reader can
/// keep it on ([localGameVideoKeyFor]), live or finished, ChessEver's or
/// their own.
bool gameVideoAddOfferedFor(GamesTourModel game) =>
    addAnalysisVideoEnabled && localGameVideoKeyFor(game).isNotEmpty;

final gameVideoAttachRightProvider = FutureProvider.autoDispose
    .family<bool, ({String gameId, String? pgn})>((ref, key) async {
      return gameVideoAddOffered(key);
    });
