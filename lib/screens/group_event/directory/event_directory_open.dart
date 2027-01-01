import 'package:chessever2/repository/api_utils/api_exceptions.dart';
import 'package:chessever2/repository/supabase/calendar_event/calendar_event.dart';
import 'package:chessever2/repository/supabase/group_broadcast/group_broadcast.dart';
import 'package:chessever2/repository/supabase/group_broadcast/group_tour_repository.dart';
import 'package:chessever2/screens/calendar/calendar_event_detail_screen.dart';
import 'package:chessever2/screens/group_event/directory/event_directory_models.dart';
import 'package:chessever2/screens/group_event/group_event_screen.dart'
    show GroupEventCategory;
import 'package:chessever2/screens/group_event/providers/group_event_screen_provider.dart';
import 'package:chessever2/screens/webview/app_webview_screen.dart';
import 'package:chessever2/services/analytics/telemetry.dart';
import 'package:chessever2/services/analytics/telemetry_events.dart';
import 'package:chessever2/services/app_destination_service.dart'
    show appDestinationPageNavigationProvider;
import 'package:chessever2/services/deep_link_service.dart';
import 'package:chessever2/utils/haptic_feedback_service.dart';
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

final _tourQualifier = RegExp(r'~([A-Za-z0-9]{8})$');

/// The one tour a card names: the broadcast of its series edition (a Titled
/// Tuesday, a 3+0 Thursday), or the id its slug ends in. Null when it names
/// none, or the edition has no games with us.
Future<String?> _namedTourId(EventCardData card) async {
  final edition = card.edition ?? '';
  if (edition.isEmpty) {
    return card.slug.startsWith('calendar~')
        ? null
        : _tourQualifier.firstMatch(card.slug)?.group(1);
  }
  final rows = await Supabase.instance.client
      .from('event_series_broadcasts')
      .select('tour_id')
      .eq('edition_id', edition)
      .order('tour_id')
      .limit(1);
  return rows.isEmpty ? null : rows.first['tour_id'] as String?;
}

/// How long a tap waits for the server's own row of an event. A slow one must
/// not leave the tap without an answer: the event page reads the row again.
const _rowPatience = Duration(milliseconds: 300);

/// The event as its card has it.
GroupBroadcast _broadcastOfCard(EventCardData card, String groupId) {
  DateTime? time(String? raw) => raw == null
      ? null
      : DateTime.tryParse(raw.contains('T') ? raw : '${raw}T00:00:00Z');
  return GroupBroadcast(
    id: groupId,
    createdAt: DateTime.now(),
    name: card.title,
    search: const [],
    maxAvgElo: card.maxAvgElo > 0 ? card.maxAvgElo : null,
    dateStart: time(card.startsAt ?? card.start),
    dateEnd: time(card.end),
    location: card.location ?? card.venue,
    pinnedAt: card.pinnedAt,
  );
}

/// Asks for Premium before a finished event; anything else opens freely.
Future<bool> _mayOpen(BuildContext context, {required bool isPast}) =>
    eventDirectoryPastAccess(
      isPast: isPast,
      askPremium: () => ensurePremiumGameAccess(
        context,
        featureId: 'past_events',
        returnTo: 'events/past',
        trigger: PaywallTrigger.pastEvent,
      ),
    );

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
/// opens its website page inside the app. Finished events pass the Past gate
/// first, whichever way they open.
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
          .getGroupBroadcastById(groupId)
          .timeout(
            _rowPatience,
            onTimeout: () => _broadcastOfCard(card, groupId),
          );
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

  // 2. A card that names one tour: its event page, on that tour.
  String? tourId;
  try {
    tourId = await _namedTourId(card);
  } catch (_) {
    // The event's web page still stands in for it below.
  }
  if (!context.mounted) return;
  var allowed = false;
  if (tourId != null) {
    allowed = await _mayOpen(context, isPast: isPast);
    if (!allowed || !context.mounted) return;
    final opened = await DeepLinkService.instance.openEventForShortcut(
      tourId: tourId,
      tab: card.section == 'results' ? 'standings' : null,
    );
    if (opened) {
      Telemetry.log(TelemetryEvents.contentCardOpened, {
        'card_type': 'event',
        'list': 'events_directory',
        'source': 'tour',
      });
      return;
    }
    if (!context.mounted) return;
  }

  // 3. A website slug that maps to one of our broadcasts (Past cards carry
  // no group ids in the directory response).
  final rawSlug = card.slug;
  final slug = rawSlug.contains('~')
      ? rawSlug.substring(0, rawSlug.lastIndexOf('~'))
      : rawSlug;
  // An edition's slug is its whole series, never this one event.
  final isEdition = card.edition?.isNotEmpty ?? false;
  if (!isEdition && !rawSlug.startsWith('calendar~') && slug.isNotEmpty) {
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

  // 4. A calendar entry (FIDE id first, then its name).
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

  // 5. No event page in the app (Bullet Brawl, for one): its web page, in the
  // app's own web view.
  if (!context.mounted) return;
  if (!allowed) allowed = await _mayOpen(context, isPast: isPast);
  if (!allowed || !context.mounted) return;
  Telemetry.log(TelemetryEvents.contentCardOpened, {
    'card_type': 'event',
    'list': 'events_directory',
    'source': 'website',
  });
  ref.read(appDestinationPageNavigationProvider)(
    context,
    AppWebViewScreen(url: eventDirectoryCardUri(card)),
    '/app/webview',
  );
}
