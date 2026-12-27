import 'package:chessever2/repository/api_utils/api_exceptions.dart';
import 'package:chessever2/repository/supabase/calendar_event/calendar_event.dart';
import 'package:chessever2/repository/supabase/group_broadcast/group_broadcast.dart';
import 'package:chessever2/repository/supabase/group_broadcast/group_tour_repository.dart';
import 'package:chessever2/screens/calendar/calendar_event_detail_screen.dart';
import 'package:chessever2/screens/group_event/directory/event_directory_models.dart';
import 'package:chessever2/screens/group_event/group_event_screen.dart'
    show GroupEventCategory;
import 'package:chessever2/screens/group_event/providers/group_event_screen_provider.dart';
import 'package:chessever2/services/analytics/telemetry.dart';
import 'package:chessever2/services/analytics/telemetry_events.dart';
import 'package:chessever2/services/deep_link_service.dart';
import 'package:chessever2/utils/haptic_feedback_service.dart';
import 'package:chessever2/utils/own_web_page.dart';
import 'package:chessever2/widgets/app_snack.dart';
import 'package:chessever2/widgets/paywall/premium_game_access.dart';
import 'package:chessever2/widgets/paywall/premium_paywall_view.dart'
    show PaywallTrigger;
import 'package:flutter/material.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

/// The public chessever.com address of a directory card, the same shape the
/// desktop app writes for it. The round is a label, never an id, so it is
/// not put in the link.
Uri eventDirectoryCardUri(EventCardData card) {
  final section = card.section?.trim() ?? '';
  final path = ['events', card.slug, if (section.isNotEmpty) section].join('/');
  return Uri.https('chessever.com', '/$path', {
    if (card.edition case final edition? when edition.isNotEmpty)
      'edition': edition,
  });
}

/// The list a card belongs to by its own state, not by the tab it was found
/// under: Chess.com's "Latest results" are past cards shown under Current.
GroupEventCategory eventDirectoryCardCategory(EventCardData card) =>
    switch (card.state) {
      'past' => GroupEventCategory.past,
      'upcoming' => GroupEventCategory.upcoming,
      _ => GroupEventCategory.current,
    };

/// Whether a card is a finished event, whatever list it sits in.
bool eventDirectoryCardIsPast(EventCardData card) => card.state == 'past';

/// Runs the Premium gate for a past card before it opens on the website. A
/// non-past card never asks. Plain so a unit test can pin the revenue rule.
Future<bool> eventDirectoryPastAccess({
  required bool isPast,
  required Future<bool> Function() askPremium,
}) async => !isPast || await askPremium();

String? _fideEventIdFromCalendarSlug(String slug) {
  final match = RegExp(r'^calendar~fide-([0-9]+)').firstMatch(slug);
  return match?.group(1);
}

void _couldNotOpen(BuildContext context) {
  if (!context.mounted) return;
  showAppSnack(
    context,
    "Couldn't open this event. Check your connection and try again.",
  );
}

/// Opens a directory card the way the app already opens events: a broadcast
/// in our own records opens the app's event page (with its Past gate), a
/// calendar entry opens the app's calendar event page, and anything else
/// opens the website event page after the Past gate.
Future<void> openEventDirectoryCard(
  BuildContext context,
  WidgetRef ref,
  EventCardData card,
) async {
  HapticFeedbackService.navigation();
  final isPast = eventDirectoryCardIsPast(card);
  final category = eventDirectoryCardCategory(card);

  // 1. A card that names our own broadcast groups.
  for (final groupId in card.groupIds) {
    GroupBroadcast broadcast;
    try {
      broadcast = await ref
          .read(groupBroadcastRepositoryProvider)
          .getGroupBroadcastById(groupId);
    } on NotFoundException {
      continue;
    } catch (_) {
      if (context.mounted) _couldNotOpen(context);
      return;
    }
    if (!context.mounted) return;
    await ref
        .read(tournamentNavigationProvider)
        .openTournament(
          context: context,
          id: broadcast.id,
          category: category,
          knownBroadcasts: [broadcast],
        );
    return;
  }

  // 2. A website slug that maps to one of our broadcasts (Past cards carry
  // no group ids in the directory response).
  final rawSlug = card.slug;
  final slug = rawSlug.contains('~')
      ? rawSlug.substring(0, rawSlug.lastIndexOf('~'))
      : rawSlug;
  if (!rawSlug.startsWith('calendar~') && slug.isNotEmpty) {
    GroupBroadcast? broadcast;
    try {
      broadcast = await ref
          .read(groupBroadcastRepositoryProvider)
          .getGroupBroadcastBySlug(slug);
    } catch (_) {
      if (context.mounted) _couldNotOpen(context);
      return;
    }
    if (broadcast != null) {
      if (!context.mounted) return;
      await ref
          .read(tournamentNavigationProvider)
          .openTournament(
            context: context,
            id: broadcast.id,
            category: category,
            knownBroadcasts: [broadcast],
          );
      return;
    }
  }

  // 3. A calendar entry (FIDE id first, then its name).
  if (rawSlug.startsWith('calendar~')) {
    CalendarEvent? event;
    try {
      final fideId = _fideEventIdFromCalendarSlug(rawSlug);
      if (fideId != null) {
        final rows = await Supabase.instance.client
            .from('calendar_events')
            .select()
            .eq('fide_event_id', fideId)
            .limit(1);
        if (rows.isNotEmpty) {
          event = CalendarEvent.fromJson(Map<String, dynamic>.from(rows.first));
        }
      }
      if (event == null) {
        final rows = await Supabase.instance.client
            .from('calendar_events')
            .select()
            .eq('name', card.title)
            .limit(1);
        if (rows.isNotEmpty) {
          event = CalendarEvent.fromJson(Map<String, dynamic>.from(rows.first));
        }
      }
    } catch (_) {
      if (context.mounted) _couldNotOpen(context);
      return;
    }
    if (event != null) {
      Telemetry.log(TelemetryEvents.contentCardOpened, {
        'card_type': 'event',
        'list': 'events_directory',
        'source': 'calendar',
      });
      if (!context.mounted) return;
      await Navigator.of(context).push(
        MaterialPageRoute<void>(
          builder: (_) =>
              CalendarEventDetailScreen(events: [event!], initialIndex: 0),
        ),
      );
      return;
    }
  }

  // 4. The website. Past events ask for Premium first, and never go through
  // the deep-link router (which opens past events ungated).
  if (!context.mounted) return;
  final allowed = await eventDirectoryPastAccess(
    isPast: isPast,
    askPremium: () => ensurePremiumGameAccess(
      context,
      featureId: 'past_events',
      returnTo: 'events/past',
      trigger: PaywallTrigger.pastEvent,
    ),
  );
  if (!allowed || !context.mounted) return;
  Telemetry.log(TelemetryEvents.contentCardOpened, {
    'card_type': 'event',
    'list': 'events_directory',
    'source': 'website',
  });
  final uri = eventDirectoryCardUri(card);
  if (isPast) {
    await openOwnWebPage(uri);
  } else if (!DeepLinkService.instance.openLinkInPlace(uri)) {
    await openOwnWebPage(uri);
  }
}
