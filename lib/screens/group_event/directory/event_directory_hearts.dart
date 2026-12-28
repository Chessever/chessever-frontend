import 'package:chessever2/providers/favorite_players_provider.dart';
import 'package:chessever2/repository/favorites/models/favorite_event.dart';
import 'package:chessever2/repository/favorites/models/favorite_player.dart';
import 'package:chessever2/repository/supabase/game/game_repository.dart';
import 'package:chessever2/screens/group_event/directory/event_directory_models.dart';
import 'package:chessever2/utils/favorite_event_ids.dart';
import 'package:flutter/foundation.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';

/// The page's group broadcast ids, unique, sorted and joined for the family
/// key.
String eventsDirectoryHeartsKey(Iterable<EventCardData> cards) {
  final ids = <String>{};
  for (final card in cards) {
    for (final id in card.groupIds) {
      if (id.isNotEmpty) ids.add(id);
    }
  }
  return (ids.toList()..sort()).join(',');
}

/// A card's followed-player count: the highest among its group broadcasts.
int eventCardHearts(EventCardData card, Map<String, int> hearts) {
  var best = 0;
  for (final id in card.groupIds) {
    final count = hearts[id] ?? 0;
    if (count > best) best = count;
  }
  return best;
}

/// When each card was starred, matched the same way the card's own star is:
/// every group id and the calendar alias, newest star wins.
DateTime? Function(EventCardData card) eventDirectoryStarredAt(
  Iterable<FavoriteEvent> favorites,
) {
  final list = favorites.toList(growable: false);
  return (card) {
    final title = card.title.trim().toLowerCase();
    final candidateIds = <String>{
      ...card.groupIds,
      calendarEventFavoriteIdFromName(card.title),
    };
    DateTime? newest;
    for (final favorite in list) {
      final matchesId = candidateIds.any(
        (id) => favoriteEventMatchesId(
          storedEventId: favorite.eventId,
          candidateId: id,
          eventName: favorite.eventName,
          metadata: favorite.metadata,
        ),
      );
      final matchesName =
          !isNonEventFavoriteId(favorite.eventId) &&
          favorite.eventName.trim().toLowerCase() == title;
      if (!matchesId && !matchesName) continue;
      if (newest == null || favorite.createdAt.isAfter(newest)) {
        newest = favorite.createdAt;
      }
    }
    return newest;
  };
}

List<int> _favoriteFideIds(Iterable<FavoritePlayer> favorites) {
  final ids = <int>{};
  for (final favorite in favorites) {
    final fideId = int.tryParse(favorite.fideId ?? '');
    if (fideId != null && fideId > 0) ids.add(fideId);
  }
  return ids.toList()..sort();
}

/// Followed-player counts for the Events page, one batch read per page of
/// group broadcast ids.
final eventsDirectoryHeartsProvider = FutureProvider.autoDispose
    .family<Map<String, int>, String>((ref, key) async {
      final eventIds = key
          .split(',')
          .map((id) => id.trim())
          .where((id) => id.isNotEmpty)
          .toSet()
          .toList(growable: false);
      if (eventIds.isEmpty) return const <String, int>{};
      // Only the followed ids matter: a refresh of the same players must not
      // ask again.
      final favoriteFideIds = ref
          .watch(
            favoritePlayersProviderNew.select(
              (players) => _favoriteFideIds(
                players.valueOrNull ?? const <FavoritePlayer>[],
              ).join(','),
            ),
          )
          .split(',')
          .map(int.tryParse)
          .nonNulls
          .toList(growable: false);
      if (favoriteFideIds.isEmpty) return const <String, int>{};
      try {
        final matches = await ref
            .read(gameRepositoryProvider)
            .getForYouFavoritePlayerFideIdsByEventIds(
              eventIds: eventIds,
              favoriteFideIds: favoriteFideIds,
            );
        return {
          for (final entry in matches.entries) entry.key: entry.value.length,
        };
      } catch (e) {
        debugPrint('[eventsDirectoryHearts] $e');
        return const <String, int>{};
      }
    });
