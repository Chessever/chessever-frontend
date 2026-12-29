import 'dart:async';

import 'package:chessever2/repository/supabase/player_trophies/player_trophies.dart';
import 'package:chessever2/repository/supabase/player_trophies/player_trophies_repository.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';

/// Published trophies for one FIDE ID, kept briefly so swiping between profile
/// tabs does not refetch the shelf every time.
final playerTrophiesProvider = FutureProvider.autoDispose
    .family<PlayerTrophyShelf, int>((ref, fideId) async {
      final link = ref.keepAlive();
      final timer = Timer(const Duration(minutes: 2), link.close);
      ref.onDispose(timer.cancel);
      if (fideId <= 0) return PlayerTrophyShelf.empty(fideId);
      try {
        return await ref
            .read(playerTrophiesRepositoryProvider)
            .getPlayerTrophies(fideId);
      } catch (_) {
        // Drop the short cache on failure so reopening the profile retries.
        timer.cancel();
        link.close();
        rethrow;
      }
    });
