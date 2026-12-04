import 'dart:async';

import 'package:chessever2/providers/favorite_players_provider.dart';
import 'package:chessever2/repository/favorites/models/favorite_player.dart';
import 'package:chessever2/services/analytics/analytics_service.dart';
import 'package:chessever2/services/in_app_messaging/message.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';

void main() {
  test('a completed profile favorite matches the modal trigger once', () async {
    final container = ProviderContainer(
      overrides: [favoritePlayersProviderNew.overrideWith(_Favorites.new)],
    );
    addTearDown(container.dispose);
    await container.read(favoritePlayersProviderNew.future);
    final favorites = container.read(favoritePlayersProviderNew.notifier);
    final events = <({String name, Map<String, dynamic> properties})>[];
    final subscription = AnalyticsService.instance.inAppEvents.listen(
      events.add,
    );
    addTearDown(subscription.cancel);

    final saved = Completer<void>();
    final flowFinished = Completer<void>();
    final operation = favorites.toggleFavorite(
      playerName: 'Test Player',
      fideId: '1503014',
      analyticsSource: 'player_profile',
      starFlow: (save) async {
        await save(false);
        saved.complete();
        await flowFinished.future;
      },
    );
    await saved.future;
    expect(events, isEmpty);
    flowFinished.complete();
    expect(await operation, isTrue);
    await Future<void>.delayed(Duration.zero);

    final message = InAppMessage.fromJson({
      'id': 'test',
      'publication': 'test-publication',
      'kind': 'event',
      'frequency': 'publication',
      'content': {
        'trigger': {
          'name': 'Player Favorite Toggled',
          'properties': [
            {'key': 'is_favorited', 'value': true},
          ],
        },
      },
    });
    expect(events, hasLength(1));
    expect(events.single.properties['source'], 'player_profile');
    expect(events.single.properties['fide_id'], '1503014');
    expect(
      message.matches(events.single.name, events.single.properties),
      isTrue,
    );

    expect(
      await favorites.toggleFavorite(
        playerName: 'Test Player',
        fideId: '1503014',
        analyticsSource: 'player_profile',
      ),
      isFalse,
    );
    await Future<void>.delayed(Duration.zero);
    expect(events, hasLength(2));
    expect(message.matches(events.last.name, events.last.properties), isFalse);

    await expectLater(
      favorites.toggleFavorite(
        playerName: 'Test Player',
        fideId: '1503014',
        analyticsSource: 'player_profile',
        starFlow: (_) async => throw StateError('Save failed'),
      ),
      throwsStateError,
    );
    await Future<void>.delayed(Duration.zero);
    expect(events, hasLength(2));
  });
}

class _Favorites extends FavoritePlayersNotifierNew {
  @override
  Future<List<FavoritePlayer>> build() async => [];

  @override
  Future<void> addFavorite({
    String? fideId,
    required String playerName,
    String? countryCode,
    int? rating,
    String? title,
    String? gamebasePlayerId,
    String? memorialSourceIdentity,
    String? memorialRouteId,
    PlayerStarFlow? starFlow,
    bool? notificationsEnabled,
  }) async {
    Future<void> save(bool _) async {
      final now = DateTime.utc(2026, 12, 4);
      state = AsyncData([
        FavoritePlayer(
          id: 'favorite',
          userId: 'test',
          fideId: fideId,
          playerName: playerName,
          metadata: const {},
          createdAt: now,
          updatedAt: now,
        ),
      ]);
    }

    if (starFlow == null) {
      await save(false);
    } else {
      await starFlow(save);
    }
  }

  @override
  Future<void> removeFavorite(
    String playerName, {
    String? fideId,
    String? memorialSourceIdentity,
  }) async {
    state = const AsyncData([]);
  }
}
