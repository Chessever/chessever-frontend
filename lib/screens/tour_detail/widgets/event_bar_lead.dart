import 'dart:async';

import 'package:chessever2/providers/event_mute_provider.dart';
import 'package:chessever2/providers/favorite_events_provider.dart';
import 'package:chessever2/providers/notification_permission_provider.dart';
import 'package:chessever2/providers/notification_preferences_provider.dart';
import 'package:chessever2/providers/starred_events_provider.dart';
import 'package:chessever2/repository/supabase/group_broadcast/group_broadcast.dart';
import 'package:chessever2/screens/gamebase/event_view/gamebase_virtual_event_id.dart';
import 'package:chessever2/screens/group_event/model/tour_event_card_model.dart';
import 'package:chessever2/screens/tour_detail/combined/combined_category.dart';
import 'package:chessever2/screens/tour_detail/combined/combined_games_provider.dart';
import 'package:chessever2/screens/tour_detail/games_tour/providers/games_app_bar_provider.dart';
import 'package:chessever2/screens/tour_detail/games_tour/providers/games_tour_screen_provider.dart';
import 'package:chessever2/screens/tour_detail/provider/tour_detail_mode_provider.dart';
import 'package:chessever2/screens/tour_detail/provider/tour_detail_screen_provider.dart';
import 'package:chessever2/screens/tour_detail/widgets/event_games_quick_actions.dart';
import 'package:chessever2/utils/time_utils.dart';
import 'package:chessever2/utils/user_error_message.dart';
import 'package:chessever2/widgets/app_snack.dart';
import 'package:chessever2/widgets/event_card/event_context_menu.dart';
import 'package:chessever2/widgets/star_notifications.dart';
import 'package:flutter/material.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';

/// What the first place of the Games tab's bar is for right now. It goes by
/// the moment, so the bar always holds the same number of marks and none of
/// the others ever moves.
enum EventBarLead {
  /// A game is in play, or Live first is on: Live first.
  live,

  /// Between rounds: the bell, for the event's alerts.
  alerts,

  /// Nothing more will be played: Collapse all rounds.
  rounds,
}

/// The play an event still has ahead of it.
typedef EventPlayAhead = ({
  /// More will be played, also where the next round is not announced yet.
  bool more,

  /// The next round with a time of its own.
  String? round,
  DateTime? startsAt,
});

/// [rounds] and [lastDays] are those of the categories the list shows. A
/// round without a time says nothing: old events are full of them.
@visibleForTesting
EventPlayAhead resolveEventPlayAhead({
  required Iterable<({String name, DateTime? startsAt})> rounds,
  required Iterable<DateTime> lastDays,
  required DateTime now,
}) {
  ({String name, DateTime startsAt})? next;
  for (final round in rounds) {
    final start = round.startsAt;
    if (start == null || !start.isAfter(now)) continue;
    if (next == null || start.isBefore(next.startsAt)) {
      next = (name: round.name, startsAt: start);
    }
  }
  return (
    more: next != null || lastDays.any((day) => day.isAfter(now)),
    round: next?.name,
    startsAt: next?.startsAt,
  );
}

/// The same answer from [event]'s own dates, for the moment before its page
/// has loaded: "not known yet" must never read as "nothing more is played",
/// or the bar opens on one mark and swaps it for another.
EventPlayAhead _seedEventPlayAhead(GroupBroadcast? event, DateTime now) =>
    resolveEventPlayAhead(
      rounds: const [],
      lastDays: [?event?.dateStart, ?event?.dateEnd],
      now: now,
    );

/// How often the clock is looked at again: a round's start passes with
/// nothing else to say so.
const Duration _clockCheckInterval = Duration(minutes: 1);

final eventPlayAheadProvider = Provider.autoDispose<EventPlayAhead>((ref) {
  final detail = ref.watch(tourDetailScreenProvider).valueOrNull;
  if (detail == null) {
    return _seedEventPlayAhead(
      ref.watch(selectedBroadcastModelProvider),
      DateTime.now(),
    );
  }
  final combined = ref.watch(combinedCategorySelectedProvider);
  final tourIds = combined
      ? ref.watch(combinedCategoriesProvider).tourIds.toSet()
      : {detail.aboutTourModel.id};
  final ahead = resolveEventPlayAhead(
    rounds: combined
        ? [
            for (final rounds
                in ref
                        .watch(
                          combinedRoundsProvider(
                            combinedRoundsKey(
                              ref.watch(combinedCategoriesProvider).tourIds,
                            ),
                          ),
                        )
                        .valueOrNull
                        ?.values ??
                    const <Never>[])
              for (final round in rounds)
                (name: round.name, startsAt: round.startsAt),
          ]
        : [
            for (final round
                in ref
                        .watch(gamesAppBarProvider)
                        .valueOrNull
                        ?.gamesAppBarModels ??
                    const <Never>[])
              (name: round.name, startsAt: round.startsAt),
          ],
    lastDays: [
      for (final model in detail.tours)
        if (tourIds.contains(model.tour.id)) ?model.tour.dates.lastOrNull,
    ],
    now: DateTime.now(),
  );
  if (ahead.more) {
    final timer = Timer(_clockCheckInterval, ref.invalidateSelf);
    ref.onDispose(timer.cancel);
  }
  return ahead;
});

/// The first place, and whether its games are known yet: a live event shows
/// Live first from the start, and it answers once its games are in.
final eventBarLeadProvider =
    Provider.autoDispose<({EventBarLead lead, bool ready})>((ref) {
      final combined = ref.watch(combinedCategorySelectedProvider);
      final loading = combined
          ? ref.watch(
              combinedGamesPresentationProvider.select((g) => g.isLoading),
            )
          : ref.watch(gamesTourScreenProvider.select((g) => !g.hasValue));
      final liveNow =
          ref.watch(eventGamesAnyLiveProvider) ||
          ref.watch(eventGamesLiveFirstProvider);
      if (liveNow) return (lead: EventBarLead.live, ready: true);
      if (loading) {
        final detail = ref.watch(tourDetailScreenProvider).valueOrNull;
        final live = detail?.liveTourIds ?? const <String>[];
        final onAir = combined
            ? live.isNotEmpty
            : live.contains(detail?.aboutTourModel.id);
        if (onAir) return (lead: EventBarLead.live, ready: false);
      }
      final event = ref.watch(selectedBroadcastModelProvider);
      final alerts =
          event != null &&
          !isVirtualGamebaseId(event.id) &&
          ref.watch(eventPlayAheadProvider.select((ahead) => ahead.more));
      return (
        lead: alerts ? EventBarLead.alerts : EventBarLead.rounds,
        ready: true,
      );
    });

/// Whether the alerts of [event] reach the reader as things stand: it is
/// starred with its bell on, and neither the event, the account nor the phone
/// holds them back.
bool watchEventAlertsOn(WidgetRef ref, GroupBroadcast event) {
  final star = eventStarFor(
    ref.watch(favoriteEventsProvider).valueOrNull ?? const [],
    id: event.id,
    name: event.name,
  );
  // Watched whether starred or not: the tap reads them.
  final muted = ref.watch(eventMuteProvider(event.id)).valueOrNull ?? false;
  final preferences = ref.watch(notificationPreferencesProvider).valueOrNull;
  final phone = ref.watch(notificationPermissionProvider).valueOrNull;
  return star != null &&
      phone != false &&
      starRings(star, preferences, muted: muted);
}

/// The bar's bell. On, it is "Star and remind me" in one tap: the event is
/// starred if it was not, whatever held its alerts back is lifted, and the
/// message says when the next round starts. Off, only the alerts stop; the
/// star is the reader's own and stays.
Future<void> toggleEventAlerts(
  BuildContext context,
  WidgetRef ref,
  GroupBroadcast event, {
  required bool on,
}) async {
  // Resolved before the first await: the page may be gone after it.
  final container = ProviderScope.containerOf(context, listen: false);
  final messenger = ScaffoldMessenger.maybeOf(context);
  final ahead = ref.read(eventPlayAheadProvider);
  void say(String message, {AppSnackTone tone = AppSnackTone.neutral}) {
    if (messenger == null || !messenger.mounted) return;
    showAppSnackOn(messenger, message, tone: tone);
  }

  try {
    await container.read(favoriteEventsProvider.future);
    final star = eventStarFor(
      container.read(favoriteEventsProvider).valueOrNull ?? const [],
      id: event.id,
      name: event.name,
    );
    if (on) {
      if (star == null) return;
      await setStarNotifications(
        container: container,
        messenger: messenger,
        favorite: star,
        enabled: false,
        surface: 'event_bar',
      );
      say('Alerts are off for this event');
      return;
    }
    if (star == null) {
      if (!context.mounted) return;
      final starred = await toggleEventFavorite(
        context: context,
        ref: ref,
        model: GroupEventCardModel.fromGroupBroadcast(event, const []),
        notify: true,
      );
      // Not signed in, or it could not be saved.
      if (starred != true) return;
    } else {
      await turnOnEventStarAlerts(
        container: container,
        star: star,
        groupBroadcastId: event.id,
      );
    }
    if (container.read(notificationPermissionProvider).valueOrNull == false) {
      say('Notifications are off on this phone');
      return;
    }
    say(eventAlertsOnMessage(ahead));
  } catch (error) {
    say(
      userFacingError(
        error,
        fallback: 'Could not change notifications. Try again.',
      ),
      tone: AppSnackTone.danger,
    );
  }
}

/// "Alerts on. Round 5 starts Dec 31, 05:00."
@visibleForTesting
String eventAlertsOnMessage(EventPlayAhead ahead) {
  final round = ahead.round?.trim() ?? '';
  final start = TimeUtils.roundStart(ahead.startsAt);
  return round.isEmpty || start.isEmpty
      ? 'Alerts on for this event'
      : 'Alerts on. $round starts $start';
}
