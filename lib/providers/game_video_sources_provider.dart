import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import '../repository/gamebase/gamebase_repository.dart';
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

/// Readers adding analysis videos ("Add Analysis" under the board, the
/// board menu's "Attach analysis video") is off for now (2026-12-04): with
/// no YouTube search the flow is not ready. Videos ChessEver attaches
/// (Hermes, staff) still show as before. Tests turn it on.
bool addAnalysisVideoEnabled = false;

/// Whether to offer "Attach analysis video" for this game. A game is offered
/// once it has a finished PGN (live broadcasts pass none: their streams come
/// first). Every reader is offered it: signed-out readers sign in from the
/// entry, and any account may send a video for review (Gamebase 1.21.0+).
/// Against an older Gamebase, which only lets staff and collection owners
/// submit, the old rule applies.
final gameVideoAttachRightProvider = FutureProvider.autoDispose
    .family<bool, ({String gameId, String? pgn})>((ref, key) async {
      if (!addAnalysisVideoEnabled) return false;
      final hasGame = key.pgn != null && key.pgn!.isNotEmpty;
      final user = ref.watch(currentUserProvider);
      if (user == null || user.isAnonymous) return hasGame;
      final viewer = await ref.watch(gameVideoViewerRightsProvider.future);
      if (viewer.superadmin) return true;
      if (!hasGame) return false;
      if (viewer.canSubmit) return true;
      if (!viewer.ownsCollections) return false;
      final rights = await ref
          .read(gamebaseRepositoryProvider)
          .getGameVideoRights(gameId: key.gameId, pgn: key.pgn);
      return rights.canAttach;
    });
