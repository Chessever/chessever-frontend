import 'dart:async';

import 'package:app_settings/app_settings.dart';
import 'package:chessever2/providers/event_mute_provider.dart';
import 'package:chessever2/providers/favorite_events_provider.dart';
import 'package:chessever2/providers/favorite_players_provider.dart';
import 'package:chessever2/providers/notification_permission_provider.dart';
import 'package:chessever2/providers/notification_preferences_provider.dart';
import 'package:chessever2/providers/starred_events_provider.dart';
import 'package:chessever2/repository/favorites/models/favorite_event.dart';
import 'package:chessever2/screens/library/widgets/library_context_menu.dart';
import 'package:chessever2/screens/settings/widgets/notification_rows.dart';
import 'package:chessever2/services/analytics/analytics_service.dart';
import 'package:chessever2/services/analytics/telemetry.dart';
import 'package:chessever2/services/analytics/telemetry_events.dart';
import 'package:chessever2/services/launch_prompts.dart';
import 'package:chessever2/services/push_notifications_service.dart';
import 'package:chessever2/utils/favorite_alerts.dart';
import 'package:chessever2/utils/user_error_message.dart';
import 'package:chessever2/widgets/alert_dialog/alert_modal.dart';
import 'package:chessever2/widgets/app_snack.dart';
import 'package:flutter/material.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';

/// The flag a starred collection carries in its favorites row's `metadata`
/// once its owner has answered whether it notifies. The dispatcher reads it
/// the way [starNotificationsEnabled] does.
const String kStarNotificationsKey = 'notificationsEnabled';

/// New explicit decisions for events, Smart Events and players. Older rows
/// have no decision and keep their previous behavior. Collections already
/// used [kStarNotificationsKey] and keep reading and writing that key.
const kFavoriteAlertChoiceKey = 'starAlertsOptIn';

bool starNotificationsEnabled(FavoriteEvent favorite) {
  final choice = favorite.metadata[kFavoriteAlertChoiceKey];
  if (choice is bool) return choice;
  if (favorite.eventId.startsWith('collection:') ||
      favorite.metadata['kind'] == 'collection') {
    return favorite.metadata[kStarNotificationsKey] != false;
  }
  return true;
}

enum StarNotificationSubject { event, collection, player, author, repertoire }

/// Dismissing the dialog is equivalent to Just star. [heart] when a heart
/// asked: players have a heart, events, collections and prep profiles a star.
Future<bool> askStarNotifications(
  BuildContext context, {
  required StarNotificationSubject subject,
  bool heart = false,
}) async {
  if (!context.mounted) return false;
  LaunchPrompts.shown(LaunchPrompt.starAlerts);
  final choice = await showSmoothConfirmDialog(
    context: context,
    title: 'Get notifications for this ${subject.name}?',
    confirmText: 'Notify me',
    cancelText: heart ? 'Just favorite' : 'Just star',
  );
  Telemetry.log(TelemetryEvents.starAlertChoiceResolved, {
    'subject': subject.name,
    'choice': switch (choice) {
      true => 'notify',
      false => 'just_star',
      null => 'dismissed',
    },
  });
  return choice == true;
}

/// Asked once per account, after its first "Notify me" for an event: what
/// starred events send from now on. Dismissing keeps [current].
Future<EventAlerts> askStarredEventAlerts(
  BuildContext context,
  EventAlerts current,
) async {
  var alerts = current;
  LaunchPrompts.shown(LaunchPrompt.starAlerts);
  final done = await showAlertModal<bool>(
    context: context,
    child: StatefulBuilder(
      builder: (popup, setState) => SmoothConfirmCard(
        title: 'What should starred events send you?',
        content: AnimatedSize(
          duration: MediaQuery.disableAnimationsOf(popup)
              ? Duration.zero
              : const Duration(milliseconds: 200),
          curve: Curves.easeOutCubic,
          alignment: Alignment.topCenter,
          child: NotifChoices(
            inset: false,
            groups: eventAlertGroups(
              alerts,
              // They just said yes: one of them stays on.
              onChoose: (next) {
                if (!next.isQuiet) setState(() => alerts = next);
              },
            ),
          ),
        ),
        confirmText: 'Done',
        cancelText: null,
        onConfirm: () => Navigator.pop(popup, true),
        onCancel: () => Navigator.pop(popup),
      ),
    ),
  );
  return done == true ? alerts : current;
}

/// Makes [alerts] what every starred event sends. The account first: an
/// event's own choice is only cleared for one that was saved.
Future<void> setStarredEventAlerts(
  ProviderContainer container,
  EventAlerts alerts,
) async {
  await container
      .read(notificationPreferencesProvider.notifier)
      .setEventAlerts(alerts);
  final stars = await container.read(favoriteEventsProvider.future);
  final notifier = container.read(favoriteEventsProvider.notifier);
  await Future.wait([
    for (final star in stars)
      if (isEventStar(star) && star.metadata[kFavoriteAlertsKey] != null)
        notifier.updateMetadata(star.eventId, {kFavoriteAlertsKey: null}),
  ]);
}

/// The star stays as it was: the reader who tapped it is told.
void sayStarNotSaved(ScaffoldMessengerState? messenger, Object error) {
  if (messenger == null) return;
  showAppSnackOn(
    messenger,
    userFacingError(
      error,
      fallback: 'Could not change the star. Please try again.',
    ),
    tone: AppSnackTone.danger,
  );
}

/// [notify] answers the alerts question for a control that already asked it
/// ("Star and remind me"): no dialog, and no snack when the phone blocks
/// notifications, because that control shows it in place.
Future<bool> toggleEventStarWithNotifications({
  required BuildContext context,
  required String eventId,
  required String eventName,
  String? timeControl,
  int? maxAvgElo,
  String? dates,
  bool? notify,
}) async {
  final container = ProviderScope.containerOf(context, listen: false);
  final messenger = ScaffoldMessenger.maybeOf(context);
  await container.read(favoriteEventsProvider.future);
  final notifier = container.read(favoriteEventsProvider.notifier);
  if (notifier.isFavorited(eventId, eventName: eventName)) {
    await notifier.removeFavorite(eventId, eventName: eventName);
    return false;
  }
  if (notify != null) {
    Telemetry.log(TelemetryEvents.starAlertChoiceResolved, {
      'subject': StarNotificationSubject.event.name,
      'choice': notify ? 'notify' : 'just_star',
      'method': 'button',
    });
  }
  final wantsAlerts =
      notify ??
      (context.mounted &&
          await askStarNotifications(
            context,
            subject: StarNotificationSubject.event,
          ));
  final prefs = wantsAlerts
      ? await container
            .read(notificationPreferencesProvider.future)
            .then<NotificationPreferences?>((p) => p, onError: (_, _) => null)
      : null;
  final bellOnly = kBellOnlyEvents.contains(eventId);
  // Not after "Star and remind me", which must not be followed by a question.
  final chosen =
      notify == null &&
          !bellOnly &&
          prefs != null &&
          prefs.asksEventChoices &&
          context.mounted
      ? await askStarredEventAlerts(context, prefs.eventAlerts)
      : null;
  if (chosen != null) {
    try {
      // Before the star, which may need a choice of its own beside it.
      await setStarredEventAlerts(container, chosen);
    } catch (_) {
      // Not saved: the next "Notify me" asks again.
      if (messenger != null && messenger.mounted) {
        showAppSnackOn(
          messenger,
          'Could not save your choice. Try again.',
          tone: AppSnackTone.danger,
        );
      }
    }
  }
  final own = prefs == null
      ? null
      : eventAlertsForYes(
          container.read(notificationPreferencesProvider).valueOrNull ?? prefs,
          eventId: eventId,
          timeControl: timeControl,
        );
  await notifier.addFavorite(
    eventId: eventId,
    eventName: eventName,
    timeControl: timeControl,
    maxAvgElo: maxAvgElo,
    dates: dates,
    extraMetadata: {
      kFavoriteAlertChoiceKey: wantsAlerts,
      kFavoriteAlertsKey: ?own?.toJson(),
    },
  );
  if (wantsAlerts) {
    // An event muted before it was starred again would stay silent.
    final star = eventStarFor(
      container.read(favoriteEventsProvider).valueOrNull ?? const [],
      id: eventId,
      name: eventName,
    );
    await unmuteEvent(
      container,
      star?.eventId ?? eventId,
    ).catchError((Object _) {});
    await activateEventStarNotifications(
      container: container,
      messenger: notify == null ? messenger : null,
    );
  }
  return true;
}

/// Turns the alerts of the already starred event [star] back on, whatever
/// holds them: the star's own choice, the event's mute, the account's switch
/// for starred events, then the phone. A phone that will not ask again opens
/// its notification settings.
Future<void> turnOnEventStarAlerts({
  required ProviderContainer container,
  required FavoriteEvent star,
  required String groupBroadcastId,
}) async {
  final prefs = await container.read(notificationPreferencesProvider.future);
  // Its own choice with nothing left in it holds them back as well, and so do
  // the account's when they send nothing for this event.
  final own = ownEventAlerts(star);
  final needs = own == null || own.isQuiet
      ? eventAlertsForYes(
          prefs,
          eventId: star.eventId,
          timeControl: star.metadata['timeControl'] as String?,
        )
      : own;
  if (needs != own || !starNotificationsEnabled(star)) {
    await container
        .read(favoriteEventsProvider.notifier)
        .updateMetadata(star.eventId, {
          kFavoriteAlertChoiceKey: true,
          if (needs != own) kFavoriteAlertsKey: needs?.toJson(),
        });
  }
  await unmuteEvent(container, groupBroadcastId);
  if (!prefs.favoriteEventAlerts) {
    await container
        .read(notificationPreferencesProvider.notifier)
        .setFavoriteEventAlerts(true);
  }
  final phone = container.read(notificationPermissionProvider.notifier);
  // Nobody may have looked yet in this run of the app: not known is not a yes.
  if (container.read(notificationPermissionProvider).valueOrNull == null) {
    await phone.refresh();
  }
  if (container.read(notificationPermissionProvider).valueOrNull == false) {
    await phone.handleMasterToggle();
  }
}

/// Whether [star] rings as things stand, for the switch in a menu and the
/// bell on a page. A collection's goes by its own answer alone.
bool starRings(
  FavoriteEvent star,
  NotificationPreferences? prefs, {
  bool muted = false,
}) {
  if (!starNotificationsEnabled(star) || muted) return false;
  if (_isCollectionStar(star)) return true;
  if (prefs?.favoriteEventAlerts == false) return false;
  return !isEventStar(star) ||
      !eventAlertsOf(star, prefs).isQuiet &&
          (ownEventAlerts(star) != null ||
              kBellOnlyEvents.contains(star.eventId) ||
              (prefs?.eventSpeedOn(star.metadata['timeControl'] as String?) ??
                  true));
}

bool _isCollectionStar(FavoriteEvent star) =>
    star.eventId.startsWith('collection:') ||
    star.metadata['kind'] == 'collection';

/// Sets whether the starred row [favorite] notifies, and when turning it on
/// makes sure this account and this device can actually be reached.
///
/// Takes the container and the messenger rather than a `ref` and a
/// `context`: it runs after a dialog or a menu has closed, by which time the
/// card that asked may be gone. [confirm] raises a snack for the new state,
/// for callers with no dialog of their own to show that it took.
Future<void> setStarNotifications({
  required ProviderContainer container,
  required ScaffoldMessengerState? messenger,
  required FavoriteEvent favorite,
  required bool enabled,
  required String surface,
  bool confirm = false,
}) async {
  void snack(String message, {AppSnackTone tone = AppSnackTone.neutral}) {
    if (messenger == null || !messenger.mounted) return;
    showAppSnackOn(messenger, message, tone: tone);
  }

  final event = isEventStar(favorite);
  try {
    if (event && enabled) {
      await turnOnEventStarAlerts(
        container: container,
        star: favorite,
        groupBroadcastId: favorite.eventId,
      );
    } else {
      await container
          .read(favoriteEventsProvider.notifier)
          .updateMetadata(favorite.eventId, {
            _isCollectionStar(favorite)
                    ? kStarNotificationsKey
                    : kFavoriteAlertChoiceKey:
                enabled,
          });
    }
  } catch (error) {
    snack(
      userFacingError(
        error,
        fallback: 'Could not change notifications. Try again.',
      ),
      tone: AppSnackTone.danger,
    );
    return;
  }
  AnalyticsService.instance.trackEventDetached(
    'Star Notifications Toggled',
    properties: {'surface': surface, 'enabled': enabled},
  );
  if (!enabled) {
    if (confirm) snack('Notifications turned off');
    return;
  }
  // An event's has already asked the phone, which may have said no.
  final reachable = event
      ? container.read(notificationPermissionProvider).valueOrNull != false
      : await _makeReachable(container, messenger);
  if (reachable && confirm) snack('Notifications turned on');
}

Future<bool> activateEventStarNotifications({
  required ProviderContainer container,
  required ScaffoldMessengerState? messenger,
}) => _makeReachable(container, messenger);

/// Only called on the add branch of a player favorite action.
PlayerStarFlow playerStarNotificationFlow(BuildContext context) {
  final container = ProviderScope.containerOf(context, listen: false);
  final messenger = ScaffoldMessenger.maybeOf(context);
  return (save) async {
    final wantsAlerts = await askStarNotifications(
      context,
      subject: StarNotificationSubject.player,
      heart: true,
    );
    await save(wantsAlerts);
    if (wantsAlerts) {
      await makePlayerStarReachable(container: container, messenger: messenger);
    }
  };
}

/// Makes a starred My Prep player's daily push reachable, as a yes does for
/// a starred event. The dispatcher sends it under favorite-player alerts.
Future<bool> makePlayerStarReachable({
  required ProviderContainer container,
  required ScaffoldMessengerState? messenger,
}) => _makeReachable(container, messenger, playerAlerts: true);

/// Makes a starred Repertoire's pushes reachable, as a yes does for a
/// starred event. The dispatcher sends them under the repertoire switch.
Future<bool> makeRepertoireStarReachable({
  required ProviderContainer container,
  required ScaffoldMessengerState? messenger,
}) => _makeReachable(container, messenger, repertoireAlerts: true);

/// A yes means nothing if starred alerts are switched off for the account or
/// the device refuses ChessEver's notifications: turn the first back on, and
/// for the second show the system prompt, or point at Settings when the
/// system will not ask again. False when it ended on that Settings hint.
/// [playerAlerts] picks the favorite-player switch over the event one;
/// [repertoireAlerts] picks the repertoire switch instead.
Future<bool> _makeReachable(
  ProviderContainer container,
  ScaffoldMessengerState? messenger, {
  bool playerAlerts = false,
  bool repertoireAlerts = false,
}) async {
  try {
    final prefs = await container.read(notificationPreferencesProvider.future);
    final settings = container.read(notificationPreferencesProvider.notifier);
    if (repertoireAlerts) {
      if (!prefs.repertoireAlerts) {
        await settings.setRepertoireAlerts(true);
      }
    } else if (playerAlerts) {
      if (!prefs.favoritePlayerAlerts) {
        await settings.setFavoritePlayerAlerts(true);
      }
    } else if (!prefs.favoriteEventAlerts) {
      await settings.setFavoriteEventAlerts(true);
    }
  } catch (_) {
    // The dispatcher treats a missing preference row as allowed.
  }

  final service = PushNotificationsService.instance;
  bool granted;
  try {
    await service.requestPermissionIfNotGranted();
    granted = await service.isPermissionGranted();
    // Keeps the Settings switch and the account's push flag on the OS truth.
    unawaited(
      container.read(notificationPermissionProvider.notifier).refresh(),
    );
  } catch (_) {
    // Permission could not be read: say nothing rather than guess a denial.
    return true;
  }
  if (granted) return true;
  if (messenger != null && messenger.mounted) {
    showAppSnackOn(
      messenger,
      'Notifications are off for ChessEver on this device.',
      actionLabel: 'Settings',
      onAction: () =>
          AppSettings.openAppSettings(type: AppSettingsType.notification),
    );
  }
  return false;
}

/// The focus-menu row that turns a starred row's notifications on or off.
/// Hidden while [favorite] is null: only a star can notify.
///
/// Like every menu row it runs after the menu route has popped, so what it
/// needs is resolved here, while the host is still mounted.
LibraryMenuAction starNotificationsMenuAction({
  required BuildContext context,
  required FavoriteEvent? favorite,
  required String surface,
}) {
  final container = ProviderScope.containerOf(context, listen: false);
  final enabled =
      favorite != null &&
      (_isCollectionStar(favorite)
          ? starNotificationsEnabled(favorite)
          : starRings(
              favorite,
              container.read(notificationPreferencesProvider).valueOrNull,
            ));
  final messenger = ScaffoldMessenger.maybeOf(context);
  return LibraryMenuAction(
    icon: enabled
        ? Icons.notifications_off_outlined
        : Icons.notifications_none_outlined,
    label: enabled ? 'Turn off notifications' : 'Turn on notifications',
    visible: favorite != null,
    enabled: favorite != null,
    onSelected: () async {
      if (favorite == null) return;
      await setStarNotifications(
        container: container,
        messenger: messenger,
        favorite: favorite,
        enabled: !enabled,
        surface: surface,
        confirm: true,
      );
    },
  );
}
