import 'package:chessever2/screens/my_prep/services/prep_analysis.dart';
import 'package:chessever2/screens/player_profile/utils/twic_event_identity.dart';

class PlayerArchiveTournament {
  PlayerArchiveTournament(this.title, this.games);

  final String title;
  final List<PrepGame> games;
}

class PlayerArchivePlayDay {
  PlayerArchivePlayDay(this.date, this.games);

  final DateTime date;
  final List<PrepGame> games;
}

class PlayerArchiveEventGroups {
  const PlayerArchiveEventGroups({
    required this.tournaments,
    required this.playDays,
    required this.undatedOnline,
    required this.unidentified,
  });

  final List<PlayerArchiveTournament> tournaments;
  final List<PlayerArchivePlayDay> playDays;
  final List<PrepGame> undatedOnline;
  final List<PrepGame> unidentified;
}

/// Partition the selected index, not the visible Games page or the career
/// database. A play day is not a tournament. Each indexed game enters one group.
PlayerArchiveEventGroups groupPlayerArchiveGames(Iterable<PrepGame> games) {
  final events = <Object, PlayerArchiveTournament>{};
  final playDays = <DateTime, List<PrepGame>>{};
  final undatedOnline = <PrepGame>[];
  final unidentified = <PrepGame>[];
  for (final game in games) {
    final tournament = _tournamentIdentity(game);
    if (tournament != null) {
      final (key, title) = tournament;
      events
          .putIfAbsent(key, () => PlayerArchiveTournament(title, []))
          .games
          .add(game);
    } else if (game.isOnline) {
      final day = game.date;
      if (day == null) {
        undatedOnline.add(game);
      } else {
        playDays.putIfAbsent(_day(day), () => []).add(game);
      }
    } else {
      unidentified.add(game);
    }
  }
  final dates = playDays.keys.toList()..sort((a, b) => b.compareTo(a));
  return PlayerArchiveEventGroups(
    tournaments: events.values.toList(growable: false),
    playDays: [
      for (final date in dates) PlayerArchivePlayDay(date, playDays[date]!),
    ],
    undatedOnline: undatedOnline,
    unidentified: unidentified,
  );
}

DateTime _day(DateTime date) => DateTime.utc(date.year, date.month, date.day);

final _url = RegExp(r'https?://[^\s]+', caseSensitive: false);
final _spaces = RegExp(r'\s+');
final _year = RegExp(r'\b\d{4}\b');
final _placeholder = RegExp(
  r"^(?:[?*\-]+|unknown|untitled|none|n/a|game|chess|tournament|arena|swiss|standard|blitz|bullet|rapid|classical|casual|rated|(?:rated|casual|unrated)\b.*|(?:live|daily|online) chess|let'?s play!?|round\s+\d.*)$",
  caseSensitive: false,
);

(Object, String)? _tournamentIdentity(PrepGame game) {
  final raw = game.event ?? '';
  // Use actual PGN or broadcast names. A URL slug and a round/pairing do not
  // give us the tournament's display name.
  final title = _named(game.eventName) ?? _named(raw);
  if (title == null) return null;

  final stableId = _nonEmpty(game.eventId);
  if (stableId != null) return ('broadcast:$stableId', title);
  final slug = _nonEmpty(game.eventSlug);
  if (slug != null) return ('broadcast-slug:$slug', title);

  final tournamentUrl = [
    game.site,
    game.url,
    for (final match in _url.allMatches(raw)) match[0],
  ].whereType<String>().map(_onlineTournamentKey).nonNulls.firstOrNull;
  if (tournamentUrl != null) return (tournamentUrl, title);

  final normalizedTitle = title.toLowerCase();
  final editionDate = game.eventDate;
  final site = _nonEmpty(game.site);
  final venue = site == null || _url.hasMatch(site) ? '' : site.toLowerCase();
  if (editionDate != null) {
    return (('edition', normalizedTitle, _day(editionDate), venue), title);
  }

  // Ordinary online Event tags are often site/pool labels. Without an ID,
  // tournament URL or edition date do not infer an online tournament.
  if (game.isOnline) return null;
  // Without edition metadata, limit a title/site fallback to the actual day
  // and source. This errs toward splitting rather than inventing a multi-day
  // event or merging unrelated editions sharing a title.
  final played = game.date;
  final source = game.sourcePath.isEmpty ? game.source.name : game.sourcePath;
  if (played == null) return null;
  if (_year.allMatches(title).any((year) => year[0] == '${played.year}')) {
    // The source named its edition (e.g. "City Open 2026"). It need not
    // repeat EventDate on every game for the games to belong together.
    return (('year-in-title', source, normalizedTitle, venue), title);
  }
  return (('dated', source, normalizedTitle, _day(played), venue), title);
}

String? _named(String? text) {
  final name = _nonEmpty(text?.replaceAll(_url, '').replaceAll(_spaces, ' '));
  return name == null ||
          _placeholder.hasMatch(name) ||
          isTwicRoundDisplayTitle(name)
      ? null
      : name;
}

String? _nonEmpty(String? value) {
  final text = value?.trim();
  return text == null || text.isEmpty || text == '?' || text == '*'
      ? null
      : text;
}

String? _onlineTournamentKey(String text) {
  final uri = Uri.tryParse(text.trim());
  if (uri == null || !['https', 'http'].contains(uri.scheme)) return null;
  final host = uri.host.toLowerCase();
  final parts = uri.pathSegments.where((part) => part.isNotEmpty).toList();
  if ((host == 'lichess.org' || host == 'www.lichess.org') &&
      parts.length == 2 &&
      {'tournament', 'swiss'}.contains(parts[0]) &&
      RegExp(r'^[a-zA-Z0-9]{8}$').hasMatch(parts[1])) {
    return 'lichess:${parts[0]}:${parts[1]}';
  }
  if ((host == 'chess.com' || host == 'www.chess.com') &&
      parts.length >= 2 &&
      parts.length <= 3 &&
      parts[0] == 'tournament' &&
      (parts.length == 2 || parts[1] == 'live') &&
      parts.last != 'live' &&
      RegExp(r'^[a-zA-Z0-9][a-zA-Z0-9_-]*$').hasMatch(parts.last)) {
    return 'chesscom:${parts.skip(1).join('/').toLowerCase()}';
  }
  return null;
}
