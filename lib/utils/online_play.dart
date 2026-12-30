import 'package:chessever2/utils/event_location.dart';

// Played on screens even when the players sit in one hall: the Speed Chess
// finals in London, the Esports World Cup in Riyadh and Paris, the Meltwater
// Tour's in Miami and San Francisco.
final _screens = RegExp(
  r'\be-?sports\b|speed chess|\bftx\b|meltwater',
  caseSensitive: false,
);

// The streak ledger's words (`player_streak_is_online` in Supabase), and the
// online events of 2022-26 whose broadcast names no location: found by
// running this rule over all 12,000 broadcasts (December 2026).
final _onlineNames = RegExp(
  r'titled (?:tue|arena)|\bonline\b|chess\.com|\bchesscom\b|\blichess\b'
  r'|\binternet\b|\bvirtual\b|\btornelo\b|\bchess24\b|\bbullet\b|\bbrawl\b'
  r'|champions chess tour|\bcct\b|freestyle friday'
  r'|\d\s*\+?\s*\d thursday|collegiate chess league|chessable masters'
  r'|aimchess rapid|airthings masters|julius b(?:ae|ä)r|chesskid cup'
  r'|charity cup \(|indian chess tour|challengers chess tour|mrdodgy'
  r'|\bfrc world championship qualifier'
  r'|freestyle chess world championship.*(?:qualifier|play[ -]in)',
  caseSensitive: false,
);

// The one stop of that tour played over the board (Toronto, December 2023).
final _boardNames = RegExp(
  r'champions chess tour finals 2023|\bcct final.*2023',
  caseSensitive: false,
);

final _onlineLocation = RegExp(
  r'\bonline\b|\binternet\b|\bvirtual\b|\bchess24|\btornelo|\bplaychess'
  r'|\bchesskid',
  caseSensitive: false,
);

// TWIC writes the place as "Saint Louis USA", and "chess.com INT" online.
final _twicPlace = RegExp(r'\s(?!INT$)[A-Z]{3}$');

/// Whether an event is played online rather than over the board, by its
/// location and its [names] (event names and slugs). An event that says
/// nothing of the kind is over the board.
///
/// A Lichess id says nothing here: every relayed over-the-board game has one.
/// Nor does an event's page on chess.com: they cover both kinds.
bool isPlayedOnline({String? location, required Iterable<String?> names}) {
  final text = names
      .whereType<String>()
      .map((name) => '$name ${name.replaceAll(RegExp(r'[-_]+'), ' ')}')
      .join(' | ');
  if (_screens.hasMatch(text)) return true;
  if (_boardNames.hasMatch(text)) return false;
  if (location != null && _twicPlace.hasMatch(location.trim())) return false;
  return isOnlineEventLocation(location) ||
      _onlineLocation.hasMatch(location ?? '') ||
      _onlineNames.hasMatch(text);
}

/// The event's slug in the link to its broadcast or its chess.com page, which
/// some archive games carry as their site; null for any other site.
String? eventSlugOfSite(String? site) => RegExp(
  r'^https?://(?:www\.)?(?:lichess\.org/broadcast|chess\.com/events)/([^/?#]+)',
  caseSensitive: false,
).firstMatch(site?.trim() ?? '')?.group(1);
