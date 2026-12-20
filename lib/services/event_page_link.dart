import 'package:chessever2/screens/tour_detail/provider/tour_detail_mode_provider.dart';
import 'package:chessever2/screens/tour_detail/provider/tour_detail_tabs.dart';
import 'package:chessever2/utils/own_web_page.dart';

/// Where a chessever.com event page link points
/// (`/events/<slug>[/<section>]?tour=<tourId>&round=<roundId>`). [slug] null
/// is the Events directory (`/events`, `/events?filter=...`). [tourSlug] is
/// the slug without its `~<qualifier>`, the form a tour's own slug takes.
typedef EventPageLinkTarget = ({
  String? slug,
  String? tourSlug,
  String? tourId,
  String? roundId,
  TournamentDetailScreenMode? mode,
});

final _shortIdSegment = RegExp(r'^[A-Za-z0-9]{8}$');
final _eventImage = RegExp(
  r'\.(?:png|webp|jpe?g|svg|gif|avif)$',
  caseSensitive: false,
);
final _eventLinkId = RegExp(r'^[A-Za-z0-9_-]{1,64}$');
final _eventSlugControl = RegExp(r'[\x00-\x1f\x7f/\\]');

/// Reads a chessever.com event page link as the website's
/// `parseEventLocation` does, plus its older forms: `/event/...` for
/// `/events/...`, `?tab=home|about` on a bare event page, and the coverage
/// tab (`?tab=standings`) on its Games section. The section names the tab
/// ([tournamentDetailModeFromTabQuery]): the web's Players section is the
/// standings table, so it opens Standings. Also reads the app scheme's
/// `com.chessever.app://events/<slug>/...`.
///
/// The tour is `?tour=`, else a slug's `~<id>` qualifier when it is a tour's
/// 8-character id. A round is kept only when it is an id (`?round=latest` is
/// not). Null for every page the app has no screen for: chess.com events
/// (`/events/chesscom/...`), calendar entries without a broadcast
/// (`/events/calendar~...`), an unknown section, a deeper path. Those open
/// on the web.
EventPageLinkTarget? eventPageLinkTarget(Uri uri) {
  final List<String> parts;
  if (isOwnWebHost(uri)) {
    parts = uri.pathSegments.toList();
  } else if (uri.scheme == 'com.chessever.app' &&
      (uri.host == 'events' || uri.host == 'event')) {
    parts = [uri.host, ...uri.pathSegments];
  } else {
    return null;
  }
  // A trailing slash is harmless. Dropping an interior empty segment
  // would turn /events//games into an event whose slug is "games".
  if (parts.lastOrNull == '') parts.removeLast();
  if (parts.isEmpty ||
      (parts.first != 'events' && parts.first != 'event') ||
      parts.contains('')) {
    return null;
  }
  final query = uri.queryParameters;
  if (parts.length == 1) {
    return (
      slug: null,
      tourSlug: null,
      tourId: null,
      roundId: null,
      mode: null,
    );
  }
  if (parts.length > 3) return null;

  final slug = parts[1].trim();
  final lowerSlug = slug.toLowerCase();
  if (slug.isEmpty ||
      slug.length > 200 ||
      _eventSlugControl.hasMatch(parts[1]) ||
      _eventImage.hasMatch(slug) ||
      lowerSlug == 'chesscom' ||
      lowerSlug.startsWith('calendar~')) {
    return null;
  }

  final String? tab;
  if (parts.length == 2) {
    // A bare event page: only the legacy `?tab=home|about` names a tab.
    final legacy = query['tab']?.trim().toLowerCase();
    tab = legacy == 'home' || legacy == 'about' ? 'about' : null;
  } else {
    final section = parts[2].trim().toLowerCase();
    if (!const {
      'home',
      'about',
      'games',
      'players',
      'results',
      'schedule',
      'news',
    }.contains(section)) {
      return null;
    }
    final coverage = query['tab']?.trim().toLowerCase();
    tab = switch (section) {
      // The Games section's coverage tab picks the panel it shows.
      'games'
          when const {
            'standings',
            'bracket',
            'players',
            'board-prizes',
            'about',
          }.contains(coverage) =>
        coverage,
      // The web's Players section is the standings table (and the roster).
      'players' => 'standings',
      _ => section,
    };
  }

  final qualifier = slug.contains('~')
      ? slug.substring(slug.lastIndexOf('~') + 1)
      : null;
  final tourSlug = slug.contains('~')
      ? slug.substring(0, slug.indexOf('~'))
      : slug;
  final tourParam = query['tour']?.trim();
  final tourId = tourParam != null && _eventLinkId.hasMatch(tourParam)
      ? tourParam
      : qualifier != null && _shortIdSegment.hasMatch(qualifier)
      ? qualifier
      : null;
  return (
    slug: slug,
    tourSlug: tourSlug.isEmpty ? null : tourSlug,
    tourId: tourId,
    roundId: eventRoundId(uri),
    mode: tournamentDetailModeFromTabQuery(tab),
  );
}

/// Also accepted on legacy broadcast URLs.
String? eventRoundId(Uri uri) {
  final roundParam = uri.queryParameters['round']?.trim();
  return roundParam != null &&
          roundParam.toLowerCase() != 'latest' &&
          _eventLinkId.hasMatch(roundParam)
      ? roundParam
      : null;
}
