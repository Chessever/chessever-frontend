import 'package:chessever2/utils/location_service_provider.dart';

/// What an event card does with its location line: the flag it may show and
/// the words it prints.
///
/// A database event's location is often the game's PGN `Site`, which for an
/// online event is a URL (`https://www.chess.com/events/2026-3-0-thursday-
/// december-10-first/04/...`). Read as a place, that URL's round segment
/// `04` is ISO 3166 numeric 004, Afghanistan, and every chess.com weekly got
/// the Afghan flag. An online event has no country: it gets no flag and is
/// labelled by its site.

const Set<String> _onlineWords = {'online', 'internet', 'virtual', 'int'};

final LocationService _platforms = LocationService();

String? _nonEmpty(String? value) {
  final trimmed = value?.trim();
  return trimmed == null || trimmed.isEmpty ? null : trimmed;
}

/// True when [location] names a website or says the event is online, so it
/// has no country to show. Sites are read by
/// [LocationService.isOnlinePlatform], as the About tab reads them.
bool isOnlineEventLocation(String? location) {
  final value = _nonEmpty(location);
  if (value == null) return false;
  final lower = value.toLowerCase();
  if (_onlineWords.contains(lower)) return true;
  if (lower.startsWith('www.')) return true;
  if (lower.contains('chess.com') || lower.contains('lichess')) return true;
  return _platforms.isOnlinePlatform(value);
}

/// The location line an event card prints. A URL or other online location
/// reads as its platform ("Chess.com", "Lichess") or "Online"; a real place
/// is kept as written. Null when there is nothing to print.
String? eventLocationLabel(String? location) {
  final value = _nonEmpty(location);
  if (value == null) return null;
  if (!isOnlineEventLocation(value)) return value;
  if (_onlineWords.contains(value.toLowerCase())) return 'Online';
  final lower = value.toLowerCase();
  if (lower.contains('chess.com')) return 'Chess.com';
  if (lower.contains('lichess')) return 'Lichess';
  final platform = _platforms.prettifyPlatformName(value);
  // An unknown host or a URL is not a name to print.
  return platform.isEmpty || platform.contains('.') || platform.contains('/')
      ? 'Online'
      : platform;
}

/// The ISO alpha-2 country code of a real place in [location], or null.
///
/// Null for online locations, and a piece with a digit in it is never read
/// as a country (round numbers, years and ids are not ISO numeric codes).
String? eventLocationCountryCode(LocationService service, String? location) {
  final value = _nonEmpty(location);
  if (value == null || isOnlineEventLocation(value)) return null;

  String? read(String text) {
    if (text.contains(RegExp(r'\d'))) return null;
    final fromCode = service.getValidCountryCode(text);
    if (fromCode.isNotEmpty) return fromCode.toUpperCase();
    final fromName = service.getValidCountryCodeFromName(text);
    if (fromName.isNotEmpty) return fromName.toUpperCase();
    return null;
  }

  final direct = read(value);
  if (direct != null) return direct;

  for (final part in value.split(RegExp(r'[,|/]'))) {
    final trimmed = part.trim();
    if (trimmed.isEmpty) continue;
    final code = read(trimmed);
    if (code != null) return code;
  }
  return null;
}

const Set<String> _months = {
  'january',
  'february',
  'march',
  'april',
  'may',
  'june',
  'july',
  'august',
  'september',
  'october',
  'november',
  'december',
};

final RegExp _chessComEventPattern = RegExp(
  r'chess\.com/events/([a-z0-9-]+)',
  caseSensitive: false,
);

/// The ChessEver `tours.slug` of the chess.com event a game's `Site` URL
/// names, or null when [site] is not a dated chess.com event URL.
///
/// chess.com writes the year first
/// (`/events/2026-3-0-thursday-december-10-first/04/...`); the ingest keeps it
/// after the day (`3-0-thursday-december-10-2026-first`), as Lichess does.
String? chessComEventTourSlug(String? site) {
  final value = _nonEmpty(site);
  if (value == null) return null;
  final slug = _chessComEventPattern.firstMatch(value)?.group(1)?.toLowerCase();
  if (slug == null) return null;
  final tokens = slug.split('-').where((t) => t.isNotEmpty).toList();
  if (tokens.length < 4 || !RegExp(r'^(?:19|20)\d{2}$').hasMatch(tokens[0])) {
    return null;
  }
  final year = tokens.first;
  for (var i = 2; i < tokens.length - 1; i++) {
    if (!_months.contains(tokens[i])) continue;
    final day = int.tryParse(tokens[i + 1]);
    if (day == null || day < 1 || day > 31) continue;
    return [
      ...tokens.sublist(1, i + 2),
      year,
      ...tokens.sublist(i + 2),
    ].join('-');
  }
  return null;
}
