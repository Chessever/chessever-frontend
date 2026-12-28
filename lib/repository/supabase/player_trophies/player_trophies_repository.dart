import 'package:chessever2/repository/supabase/base_repository.dart';
import 'package:chessever2/repository/supabase/player_trophies/player_trophies.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';

final playerTrophiesRepositoryProvider =
    AutoDisposeProvider<PlayerTrophiesRepository>((ref) {
      return PlayerTrophiesRepository();
    });

class PlayerTrophiesRepository extends BaseRepository {
  Future<PlayerTrophyShelf> getPlayerTrophies(int fideId) {
    return handleApiCall(() async {
      final response = await supabase.rpc(
        'player_trophies',
        params: {'p_fide_id': fideId},
      );
      return PlayerTrophyShelf.fromJson(response, fideIdFallback: fideId);
    });
  }
}
