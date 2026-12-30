import 'dart:async';

import 'package:chessever2/providers/favorite_players_provider.dart';
import 'package:chessever2/providers/notification_permission_provider.dart';
import 'package:chessever2/providers/notification_preferences_provider.dart';
import 'package:chessever2/repository/favorites/models/favorite_player.dart';
import 'package:chessever2/screens/settings/widgets/notification_rows.dart';
import 'package:chessever2/screens/settings/widgets/settings_primitives.dart';
import 'package:chessever2/theme/app_colors.dart';
import 'package:chessever2/utils/app_typography.dart';
import 'package:chessever2/utils/favorite_alerts.dart';
import 'package:chessever2/utils/responsive_helper.dart';
import 'package:chessever2/widgets/alert_dialog/alert_modal.dart';
import 'package:chessever2/widgets/app_snack.dart';
import 'package:chessever2/widgets/star_notifications.dart';
import 'package:flutter/material.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';

/// A followed player's bell, with the choices of Settings > Notifications
/// for this one player.
class PlayerBell extends ConsumerWidget {
  const PlayerBell({super.key, required this.favorite, required this.name});

  final FavoritePlayer favorite;

  /// "Carlsen".
  final String name;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final prefs = ref.watch(notificationPreferencesProvider).valueOrNull;
    // Without the account's choice the bell cannot say what it does.
    if (prefs == null) return const SizedBox.shrink();
    final state = _BellState.of(ref, favorite, prefs);
    return NotifBell(
      name: name,
      on: state.on,
      loud: state.alerts.everyGame,
      onTap: () => unawaited(
        showAlertModal<void>(
          context: context,
          child: _PlayerAlertsPopup(favorite: favorite, name: name),
        ),
      ),
    );
  }
}

/// What one player sends right now, and why not when it is nothing.
class _BellState {
  const _BellState({
    required this.alerts,
    required this.base,
    required this.rings,
    required this.phoneOff,
    required this.playersOff,
    required this.offersEveryGame,
  });

  factory _BellState.of(
    WidgetRef ref,
    FavoritePlayer favorite,
    NotificationPreferences prefs,
  ) {
    final everyGame =
        kOffersEveryGame && (favorite.fideId?.isNotEmpty ?? false);
    final alerts = PlayerAlerts.ownOf(favorite.metadata) ?? prefs.playerAlerts;
    return _BellState(
      base: prefs.playerAlerts,
      alerts: everyGame ? alerts : alerts.copyWith(everyGame: false),
      rings: favorite.metadata[kFavoriteAlertChoiceKey] != false,
      phoneOff: ref.watch(notificationPermissionProvider).valueOrNull == false,
      playersOff: !prefs.favoritePlayerAlerts,
      offersEveryGame: everyGame,
    );
  }

  final PlayerAlerts alerts;
  final PlayerAlerts base;
  final bool rings;

  /// The phone lets nothing through.
  final bool phoneOff;

  /// Alerts are off for every favorite player.
  final bool playersOff;
  final bool offersEveryGame;

  bool get blocked => phoneOff || playersOff;
  bool get on => rings && !alerts.isQuiet && !blocked;
}

class _PlayerAlertsPopup extends ConsumerWidget {
  const _PlayerAlertsPopup({required this.favorite, required this.name});

  final FavoritePlayer favorite;
  final String name;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    // The newest record: each choice is saved whole.
    final player =
        ref
            .watch(favoritePlayersProviderNew)
            .valueOrNull
            ?.where((p) => p.id == favorite.id)
            .firstOrNull ??
        favorite;
    final prefs = ref.watch(notificationPreferencesProvider).valueOrNull;
    if (prefs == null) return const SizedBox.shrink();
    final state = _BellState.of(ref, player, prefs);

    Future<void> save(String key, Object? value, Future<void> write) async {
      try {
        await settingChanged(key, value, write);
      } catch (_) {
        if (context.mounted) {
          showAppSnack(
            context,
            'Could not save. Try again.',
            tone: AppSnackTone.danger,
          );
        }
      }
    }

    Future<void> store(Map<String, dynamic> change) => ref
        .read(favoritePlayersProviderNew.notifier)
        .updateMetadata(player.id, change);

    // A choice the account already makes is not stored again, so the player
    // keeps following it. Choosing anything turns the bell on.
    void choose(PlayerAlerts next) => unawaited(
      save(
        'player_alerts',
        null,
        store({
          kFavoriteAlertsKey:
              next.sameAs(state.base, everyGame: state.offersEveryGame)
              ? null
              : next.toJson(),
          kFavoriteAlertChoiceKey: true,
        }),
      ),
    );

    void turnOn() {
      if (state.phoneOff) {
        unawaited(
          save(
            'notifications_master',
            null,
            ref
                .read(notificationPermissionProvider.notifier)
                .handleMasterToggle(),
          ),
        );
      } else if (state.playersOff) {
        unawaited(
          save(
            'favorite_player_alerts',
            true,
            ref
                .read(notificationPreferencesProvider.notifier)
                .setFavoritePlayerAlerts(true),
          ),
        );
      } else if (state.alerts.isQuiet) {
        choose(state.base.isQuiet ? const PlayerAlerts() : state.base);
      } else {
        unawaited(save('player_bell', true, store({kFavoriteAlertChoiceKey: true})));
      }
    }

    final why = state.phoneOff
        ? 'Notifications are off on this phone.'
        : state.playersOff
        ? 'Game alerts are off for all your players.'
        : 'You get nothing about $name.';
    return SmoothConfirmCard(
      title: 'Notifications for $name',
      content: AnimatedSize(
        duration: MediaQuery.disableAnimationsOf(context)
            ? Duration.zero
            : const Duration(milliseconds: 200),
        curve: Curves.easeOutCubic,
        alignment: Alignment.topCenter,
        child: state.on
            ? NotifChoices(
                inset: false,
                groups: playerAlertGroups(
                  state.alerts,
                  name: name,
                  offersEveryGame: state.offersEveryGame,
                  onChoose: choose,
                ),
              )
            : Padding(
                padding: EdgeInsets.symmetric(vertical: 8.sp),
                child: Text(
                  why,
                  textAlign: TextAlign.center,
                  style: AppTypography.textSmRegular.copyWith(
                    color: context.colors.textSecondary,
                  ),
                ),
              ),
      ),
      confirmText: state.on ? 'Done' : 'Turn on',
      cancelText: state.on ? 'Turn off' : 'Not now',
      onConfirm: state.on ? () => Navigator.pop(context) : turnOn,
      onCancel: () {
        if (state.on) {
          unawaited(
            save('player_bell', false, store({kFavoriteAlertChoiceKey: false})),
          );
        }
        Navigator.pop(context);
      },
    );
  }
}
