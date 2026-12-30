import 'dart:async';

import 'package:chessever2/repository/supabase/group_broadcast/group_tour_repository.dart';
import 'package:chessever2/screens/gamebase/event_view/gamebase_virtual_event.dart';
import 'package:chessever2/screens/player_profile/player_profile_data_source.dart';
import 'package:chessever2/screens/player_profile/utils/twic_event_identity.dart';
import 'package:chessever2/screens/tour_detail/provider/event_section_visits.dart';
import 'package:chessever2/screens/tour_detail/provider/tour_detail_mode_provider.dart';
import 'package:chessever2/screens/tour_detail/provider/tour_detail_screen_provider.dart';
import 'package:chessever2/utils/haptic_feedback_service.dart';
import 'package:chessever2/utils/own_route.dart';
import 'package:chessever2/widgets/app_snack.dart';
import 'package:chessever2/widgets/paywall/past_event_access.dart';
import 'package:flutter/material.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';

/// Routes a tapped event card/group from a player profile to the right place.
///
/// - Non-TWIC (real ChessEver events): resolve the canonical event page by id,
///   preserving the previous behaviour (including the error snackbar).
/// - TWIC/database events: try to resolve the canonical ChessEver event via
///   the Lichess broadcast slug carried in [site]; open its event page when it
///   exists. Otherwise open the normal tournament detail screen backed by a
///   virtual Gamebase event. TWIC events never surface "Unable to open event" —
///   a database-only event is an expected, useful destination, not an error.
///
/// [sectionTourId] opens a ChessEver event on that section (a trophy knows which
/// one it was won in) instead of the event's default one.
///
/// See Trello "Route TWIC database event clicks to ChessEver Database".
Future<void> openProfileEvent({
  required BuildContext context,
  required WidgetRef ref,
  required PlayerProfileDataSource dataSource,
  required String tourId,
  required String eventName,
  String? site,
  String? broadcastSlug,
  String? gamebaseKey,
  String? canonicalBroadcastId,
  String? sectionTourId,
}) async {
  HapticFeedbackService.buttonPress();
  final repo = ref.read(groupBroadcastRepositoryProvider);

  Future<bool> openBroadcastById(String id) async {
    final trimmed = id.trim();
    if (trimmed.isEmpty) return false;
    try {
      final broadcast = await repo.getGroupBroadcastById(trimmed);
      if (!context.mounted ||
          !isPageOnTop(context) ||
          !await ensurePastEventAccess(context, broadcast: broadcast) ||
          !context.mounted) {
        return true;
      }
      final releaseSection = _openOnSection(ref, broadcast.id, sectionTourId);
      ref.read(selectedBroadcastModelProvider.notifier).state = broadcast;
      ref.read(selectedTourModeProvider.notifier).state =
          TournamentDetailScreenMode.games;
      final page = Navigator.pushNamed(context, '/tournament_detail_screen');
      if (releaseSection != null) {
        unawaited(page.whenComplete(releaseSection));
      }
      return true;
    } catch (_) {
      return false;
    }
  }

  if (canonicalBroadcastId != null &&
      canonicalBroadcastId.trim().isNotEmpty &&
      await openBroadcastById(canonicalBroadcastId)) {
    return;
  }

  // Real ChessEver event — resolve by id (unchanged behaviour).
  if (dataSource != PlayerProfileDataSource.twic) {
    if (!await openBroadcastById(tourId)) {
      if (!context.mounted) return;
      showAppSnack(context, 'Unable to open event', tone: AppSnackTone.danger);
    }
    return;
  }

  // TWIC/database event: resolve the canonical ChessEver broadcast. Try the
  // Lichess `Site` slug first (broadcast-linked games), then the slugified
  // event name (games whose Site is a venue string, e.g. "Pasching AUT") —
  // the name slugifies to the same `tours.slug` ChessEver stores.
  final siteSlug = broadcastSlugFromSite(site);
  final nameSlugs = eventNameToBroadcastSlugCandidates(eventName);
  final rawBroadcastSlug = broadcastSlug?.trim();
  final rawGamebaseKey = gamebaseKey?.trim();
  final candidates = <String>{
    if (rawBroadcastSlug != null && rawBroadcastSlug.isNotEmpty)
      rawBroadcastSlug,
    if (siteSlug != null && siteSlug.isNotEmpty) siteSlug,
    ...nameSlugs,
  };
  for (final candidate in candidates) {
    try {
      final broadcast = await repo.getGroupBroadcastBySlug(candidate);
      if (broadcast != null) {
        if (!context.mounted ||
          !isPageOnTop(context) ||
            !await ensurePastEventAccess(context, broadcast: broadcast) ||
            !context.mounted) {
          return;
        }
        ref.read(selectedBroadcastModelProvider.notifier).state = broadcast;
        ref.read(selectedTourModeProvider.notifier).state =
            TournamentDetailScreenMode.games;
        Navigator.pushNamed(context, '/tournament_detail_screen');
        return;
      }
    } catch (_) {
      // Try the next candidate / fall through to the database view.
    }
  }

  // No canonical cloud event — render a gamebase-only event through the same
  // TournamentDetailScreen shell as broadcast events, backed by virtual tours
  // and games synthesized from /api/event.
  if (!context.mounted || !isPageOnTop(context)) return;
  final broadcast = virtualGroupBroadcastForEvent(
    eventName.trim(),
    site: site,
    slug: (rawGamebaseKey != null && rawGamebaseKey.isNotEmpty)
        ? rawGamebaseKey
        : (rawBroadcastSlug != null && rawBroadcastSlug.isNotEmpty)
        ? rawBroadcastSlug
        : siteSlug,
  );
  if (!await ensurePastEventAccess(context, broadcast: broadcast) ||
      !context.mounted) {
    return;
  }
  ref.read(selectedBroadcastModelProvider.notifier).state = broadcast;
  ref.read(selectedTourModeProvider.notifier).state =
      TournamentDetailScreenMode.games;
  Navigator.pushNamed(context, '/tournament_detail_screen');
}

/// Opens the event on a section, as an event link does: a jump, not a pick of
/// the reader's. Call the result once the page is closed.
void Function()? _openOnSection(
  WidgetRef ref,
  String broadcastId,
  String? tourId,
) {
  final id = tourId?.trim();
  if (id == null || id.isEmpty) return null;
  final release = ref
      .read(eventSectionVisitsProvider)
      .openFromLink(broadcastId, id);
  // An event that is still loaded keeps its section until it is read again.
  if (ref.read(selectedBroadcastModelProvider)?.id == broadcastId &&
      ref.exists(tourDetailScreenProvider) &&
      ref.read(tourDetailScreenProvider).valueOrNull?.aboutTourModel.id != id) {
    ref.invalidate(tourDetailScreenProvider);
  }
  return release;
}
