import 'package:chessever2/providers/for_you_games_provider.dart';
import 'package:chessever2/repository/local_storage/tournament/games/pin_games_local_storage.dart';
import 'package:chessever2/screens/tour_detail/games_tour/models/games_tour_model.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';

/// Pin on a card in a list of games from many events (Home, smart events,
/// Countrymen, a player's games): the pin belongs to the game's own event, and
/// the card wears it in the list too.
typedef OwnEventPin = ({
  bool offered,
  List<String> ids,
  Future<void> Function(GamesTourModel game) toggle,
});

/// Whether the app has an event to pin [game] in. A game of the game database
/// or of a file has none.
bool hasOwnEvent(GamesTourModel game) =>
    game.source == GameSource.supabase &&
    !game.isCollectionGame &&
    game.tourId.isNotEmpty;

/// The games the reader pinned by hand in one event, whichever screen they
/// did it on.
final handPinnedGamesProvider = FutureProvider.autoDispose
    .family<List<String>, String>((ref, tourId) async {
      ref.watch(pinsChangedProvider);
      final storage = ref.watch(forYouPinStorageProvider);
      final pinned = await storage.getPinnedGameIds(tourId);
      if (pinned.isEmpty) return const [];
      final taken = (await storage.getUnpinnedGameIds(tourId)).toSet();
      return [
        for (final id in pinned)
          if (!taken.contains(id)) id,
      ];
    });

OwnEventPin watchOwnEventPin(WidgetRef ref, GamesTourModel game) {
  final offered = hasOwnEvent(game);
  return (
    offered: offered,
    ids: offered
        ? ref.watch(handPinnedGamesProvider(game.tourId)).valueOrNull ??
              const []
        : const [],
    toggle: (game) => ref
        .read(forYouPinActionProvider)
        .togglePin(gameId: game.gameId, tourId: game.tourId),
  );
}
