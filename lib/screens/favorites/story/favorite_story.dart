import 'package:chessever2/screens/standings/utils/fide_rating_change.dart';
import 'package:chessever2/screens/tour_detail/games_tour/models/games_tour_model.dart';
import 'package:chessever2/utils/broadcast_custom_scoring.dart';
import 'package:flutter/foundation.dart';
import 'package:intl/intl.dart';

/// What the Favorites page says about each followed player: one true line,
/// taken from their games and their event's standings. No widgets here.

/// How many of a player's games the page reads, and how many a card shows.
const kStoryGamesRead = 20;
const kStoryGamesShown = 10;
const kStoryDayGamesShown = 13;

enum StoryResult { win, draw, loss }

/// A followed player, as the page names them.
@immutable
class StoryPlayer {
  StoryPlayer({
    required String name,
    required this.fideId,
    this.title,
    this.federation,
    this.rating = 0,
    this.peakRating,
  }) : name = _withoutTitle(name),
       _parts = _split(_withoutTitle(name), federation);

  final String name;
  final int? fideId;
  final String? title;
  final String? federation;

  /// Today's classical rating; 0 when there is none.
  final int rating;

  /// The highest classical rating, only when the record is complete.
  final int? peakRating;

  final ({String first, String last}) _parts;

  /// "Magnus"; empty for a name said whole ("Wei Yi", "Gukesh D").
  String get first => _parts.first;
  String get last => _parts.last;

  String get fullName => first.isEmpty ? last : '$first $last';

  /// The name inside a sentence: "Beat Caruana", "Beat Wei".
  String get inSentence => storySurname(name);

  static final _titles = RegExp(r'^(GM|IM|FM|CM|NM|WGM|WIM|WFM|WCM)\s+');
  static final _nameSuffix = RegExp(r'\s+(Jr|Sr)\.?$', caseSensitive: false);
  static final _whitespace = RegExp(r'\s+');

  static String _withoutTitle(String name) =>
      name.trim().replaceFirst(_titles, '');

  static ({String first, String last}) _split(String name, String? fed) {
    final comma = name.indexOf(',');
    if (comma > 0) {
      final last = name.substring(0, comma).trim();
      // "Moroni, Luca Jr" is Luca Moroni.
      final first = name
          .substring(comma + 1)
          .trim()
          .replaceFirst(_nameSuffix, '');
      // A family name leads in these countries: "Wei Yi", "Le Quang Liem".
      final whole = const {'CHN', 'VIE', 'CN', 'VN'}.contains(fed);
      return whole
          ? (first: '', last: '$last $first'.trim())
          : (first: first, last: last);
    }
    final words = name.split(_whitespace);
    // "Gukesh D", "Praggnanandhaa R": an initial is no surname.
    if (words.length < 2 || words.last.replaceAll('.', '').length < 2) {
      return (first: '', last: name);
    }
    return (
      first: words.sublist(0, words.length - 1).join(' '),
      last: words.last,
    );
  }
}

/// "Carlsen, Magnus" → "Carlsen"; "Gukesh D" → "Gukesh".
String storySurname(String name) {
  final comma = name.indexOf(',');
  if (comma > 0) return name.substring(0, comma).trim();
  return name
      .trim()
      .split(StoryPlayer._whitespace)
      .lastWhere(
        // Not an initial, and not "Md." or "Jr.".
        (word) => word.length > 1 && !word.endsWith('.'),
        orElse: () => name.trim(),
      );
}

/// One game, told from the followed player's side.
@immutable
class StoryGame {
  const StoryGame({
    required this.game,
    required this.isWhite,
    this.hidden = false,
  });

  /// Null when [fideId] did not play it.
  static StoryGame? of(GamesTourModel game, int fideId) {
    if (game.whitePlayer.fideId == fideId) {
      return StoryGame(game: game, isWhite: true);
    }
    if (game.blackPlayer.fideId == fideId) {
      return StoryGame(game: game, isWhite: false);
    }
    return null;
  }

  final GamesTourModel game;
  final bool isWhite;

  /// It is over and its event hides results: drawn as played, not how.
  final bool hidden;

  PlayerCard get me => isWhite ? game.whitePlayer : game.blackPlayer;
  PlayerCard get opponent => isWhite ? game.blackPlayer : game.whitePlayer;

  /// Null while there is no result.
  StoryResult? get result => switch (game.effectiveGameStatus) {
    GameStatus.draw => StoryResult.draw,
    GameStatus.whiteWins => isWhite ? StoryResult.win : StoryResult.loss,
    GameStatus.blackWins => isWhite ? StoryResult.loss : StoryResult.win,
    _ => null,
  };

  /// "1", "½", "0", or what the event itself gives for the game.
  String get score => boardResultLabelForSide(game, isWhite: isWhite) ?? '';

  /// The reader's own day: a game that ends after midnight UTC is still this
  /// evening's in Chicago.
  DateTime? get day {
    final moved = game.lastMoveTime?.toLocal();
    final at = moved ?? game.gameDay ?? game.dateStart;
    return at == null ? null : DateTime(at.year, at.month, at.day);
  }

  String get eventName => shortEventName(game.sectionName ?? '');
}

/// What an event says about the followed players in it.
@immutable
class StoryEvent {
  const StoryEvent({
    required this.id,
    required this.name,
    required this.places,
    required this.leaderScore,
    this.nextRound,
    this.decidedLater = false,
  });

  final String id;
  final String name;

  /// A knockout or playoff settles the title after this stage: first place
  /// here won the stage, not the event.
  final bool decidedLater;

  /// By FIDE ID: the published place, score and rating change.
  final Map<int, ({int rank, double score, int played, int? ratingChange})>
  places;
  final double leaderScore;

  /// When the next round starts; null once none is left.
  final DateTime? nextRound;

  static final _rankedFormat = RegExp(
    r'swiss|round[\s-]*robin',
    caseSensitive: false,
  );

  /// Standings mean a place only where everybody plays for it: a Swiss or a
  /// round-robin, not a knockout, a match or a team league.
  static bool isRanked(String? format, {required bool teams}) =>
      !teams && format != null && _rankedFormat.hasMatch(format);
}

/// The one line about a player.
@immutable
class StoryLine {
  const StoryLine(
    this.text, {
    required this.weight,
    this.detail,
    this.gameId,
    this.saysNextRound = false,
  });

  /// "Beat Caruana today".
  final String text;

  /// Higher is bigger news.
  final int weight;

  /// The quiet line under it, when it is not the next round.
  final String? detail;

  /// The game the line is about; the card opens on it.
  final String? gameId;

  /// The line under it is when they play again.
  final bool saysNextRound;

  /// Today's or yesterday's news, worth a big card.
  bool get isNews => weight >= 68;
}

@immutable
class FavoriteStory {
  const FavoriteStory({
    required this.player,
    required this.line,
    required this.games,
    this.live,
    this.nextRound,
  });

  final StoryPlayer player;
  final StoryLine line;

  /// What the card's scores show, oldest first; a game being played is last.
  final List<StoryGame> games;
  final StoryGame? live;
  final DateTime? nextRound;

  int get weight => live != null ? 1000 + player.rating ~/ 10 : line.weight;

  /// The game the card opens on.
  int get firstGame {
    if (live == null && line.gameId != null) {
      final at = games.indexWhere((g) => g.game.gameId == line.gameId);
      if (at >= 0) return at;
    }
    return games.length - 1;
  }
}

/// Someone not followed yet, and the real reason they belong here.
@immutable
class StorySuggestion {
  const StorySuggestion({
    required this.player,
    required this.text,
    required this.via,
    required this.mine,
    required this.isLive,
    this.standing,
    this.rating = 0,
  });

  StorySuggestion withRating(int rating) => StorySuggestion(
    player: player,
    text: text,
    via: via,
    mine: mine,
    isLive: isLive,
    standing: standing,
    rating: rating,
  );

  final PlayerCard player;

  /// Today's classical rating; 0 when there is none.
  final int rating;

  /// "Leads the World Blitz", for the player on top of the event.
  final String? standing;

  String? get detail => standing ?? (rating > 0 ? 'Rated $rating' : null);

  /// "Drew with your Carlsen today".
  final String text;

  /// The game against the followed player, from that player's side.
  final StoryGame via;
  final StoryPlayer mine;
  final bool isLive;
}

final Map<String, DateFormat> _storyDateFormats = {};

/// "December 24", with the year when it is another one.
String storyDate(DateTime day, DateTime now) {
  final pattern = day.year == now.year ? 'MMMM d' : 'MMMM d, y';
  final locale = Intl.defaultLocale ?? '';
  return _storyDateFormats
      .putIfAbsent('$locale|$pattern', () => DateFormat(pattern))
      .format(day);
}

/// "today", "yesterday" or "on December 24".
String _when(DateTime day, DateTime now) => switch (_daysAgo(day, now)) {
  0 => 'today',
  1 => 'yesterday',
  _ => 'on ${storyDate(day, now)}',
};

int _daysAgo(DateTime day, DateTime now) => DateTime.utc(
  now.year,
  now.month,
  now.day,
).difference(DateTime.utc(day.year, day.month, day.day)).inDays;

/// A result over moves: not a no-show, and not a bare score with no game.
bool _wasPlayed(StoryGame game) =>
    game.result != null && game.game.hasStarted && !isUnplayedGame(game.game);

String storyVerb(StoryResult result) => switch (result) {
  StoryResult.win => 'Beat',
  StoryResult.draw => 'Drew with',
  StoryResult.loss => 'Lost to',
};

/// "9½", "½", "0".
String storyPoints(num points) {
  final whole = points.floor();
  final half = points - whole >= .5;
  return half ? '${whole == 0 ? '' : whole}½' : '$whole';
}

String storyPlace(int n) {
  final teen = n % 100 >= 11 && n % 100 <= 13;
  return '$n${teen ? 'th' : switch (n % 10) {
          1 => 'st',
          2 => 'nd',
          3 => 'rd',
          _ => 'th',
        }}';
}

final _colonSectionRegex = RegExp(
  r':\s*(Open|Women|Men|Girls|Boys)$',
  caseSensitive: false,
);
final _worldRapidBlitzRegex = RegExp(
  'world rapid (&|and) blitz',
  caseSensitive: false,
);
final _ageSectionRegex = RegExp(r'\b([og])(\d{1,2})\b');
final _uAgeNameRegex = RegExp(r'\bU\d');
final _inBracketsRegex = RegExp(r'\(([A-Za-z][A-Za-z .&-]{5,})\)');
final _nonAsciiRegex = RegExp(r'[^\x00-\x7F]');
final _parenYearRegex = RegExp(r'\s*\([^)]*\d{4}[^)]*\)');
final _monthDayRegex = RegExp(
  r'\b(January|February|March|April|May|June|July|August|September|October|'
  r'November|December)\s+\d{1,2}(,)?\b',
);
final _yearRangeRegex = RegExp(r'\b(19|20)\d\d(\s*[/–-]\s*\d{2,4})?\b');
final _dayMonthRegex = RegExp(r'\b\d{1,2}[./]\d{1,2}[./]?(?=\s|$)');
final _leadingFideRegex = RegExp(r'^\s*FIDE\s+');
final _multiSpaceRegex = RegExp(r'\s+');
final _spaceBeforePunctRegex = RegExp(r' ([:,])');
final _edgePunctRegex = RegExp(r'^[\s,:–-]+|[\s,:–-]+$');
final _eventArticleRegex = RegExp(
  r'^World\b|\b(Championships?|Olympiad|Cup|Open|Classic|Memorial|Prix|'
  r'Candidates|League|Festival|Congress|Tournament|Swiss|Masters)\b',
);
final _roundSuffixRegex = RegExp(r'^(.*?)(\d+)$');

/// The event as people say it: "FIDE World Rapid & Blitz Championships 2026 |
/// Blitz | Open" → "World Blitz", "Titled Tuesday December 22 2026" → "Titled
/// Tuesday".
String shortEventName(String full) {
  final parts = [
    // "FIDE Candidates 2026: Open" names its section after a colon.
    for (final part
        in full
            .replaceFirstMapped(_colonSectionRegex, (match) => '| ${match[1]}')
            .split('|'))
      if (part.trim().isNotEmpty) part.trim(),
  ];
  if (parts.isEmpty) return '';
  final sections = parts.skip(1).join(' ').toLowerCase();
  var name = parts.first;
  if (_worldRapidBlitzRegex.hasMatch(name)) {
    final speed = sections.contains('blitz')
        ? 'Blitz'
        : sections.contains('rapid')
        ? 'Rapid'
        : null;
    // The children's championships are named the same but for the age: "FIDE
    // World Rapid and Blitz U7-U17 Chess Championships 2026 | Rapid | G15".
    final age = _ageSectionRegex.firstMatch(sections);
    if (speed != null && age != null) {
      return 'World U${int.parse(age[2]!)} '
          '${age[1] == 'g' ? 'Girls ' : ''}$speed';
    }
    if (speed != null && !_uAgeNameRegex.hasMatch(name)) {
      return "${sections.contains('women') ? 'Women’s ' : ''}World $speed";
    }
  }
  // An English name in brackets beside another language's: "Türkiye Satranç
  // Şampiyonası (Turkish Championship)".
  final inBrackets = _inBracketsRegex.firstMatch(name);
  if (inBrackets != null &&
      _nonAsciiRegex.hasMatch(name.substring(0, inBrackets.start))) {
    name = inBrackets.group(1)!;
  }
  name = name
      .replaceAll(_parenYearRegex, ' ')
      .replaceAll(_monthDayRegex, ' ')
      .replaceAll(_yearRangeRegex, ' ')
      // The day and month a club event keeps after its year: "08/08/2026".
      .replaceAll(_dayMonthRegex, ' ')
      .replaceFirst(_leadingFideRegex, '')
      .replaceAll(_multiSpaceRegex, ' ')
      .replaceAllMapped(_spaceBeforePunctRegex, (match) => match[1]!)
      .replaceAll(_edgePunctRegex, '')
      .trim();
  return name.isEmpty ? parts.first : name;
}

/// "the World Blitz" but "Titled Tuesday".
String eventInSentence(String event) =>
    _eventArticleRegex.hasMatch(event) ? 'the $event' : event;

/// Two or three short lines on a card; a longer event name goes under it.
const _headlineRoom = 40;

StoryLine _withEvent(
  String Function(String? event) say,
  String event, {
  required int weight,
  required bool next,
  String? gameId,
  String? past,
}) {
  final named = event.isEmpty ? null : say(eventInSentence(event));
  final fits = named != null && named.length <= _headlineRoom;
  return StoryLine(
    fits ? named : say(null),
    weight: weight,
    detail: fits || event.isEmpty ? (next ? null : past) : event,
    saysNextRound: next && (fits || event.isEmpty),
    gameId: gameId,
  );
}

/// Everything true and worth saying about a player who is not playing right
/// now, strongest first. [followed] are the reader's other players.
List<StoryLine> storyLines({
  required StoryPlayer player,
  required List<StoryGame> games,
  required Set<int> followed,
  required DateTime now,
  StoryEvent? event,
}) {
  final lines = <StoryLine>[];
  final played = [
    for (final game in games)
      if (_wasPlayed(game)) game,
  ];
  if (played.isEmpty) {
    return [
      StoryLine(
        // A player of the past has a page of games, not a next round.
        player.fideId == null
            ? 'See all games'
            : player.rating > 0
            ? 'Rated ${player.rating}'
            : 'No games yet',
        weight: 1,
      ),
    ];
  }
  final last = played.last;
  final lastDay = last.day;
  final ago = lastDay == null ? 9999 : _daysAgo(lastDay, now);
  // The line itself says "today": the event says more under it.
  final lastPlayed = lastDay == null
      ? null
      : ago <= 1 && last.eventName.isNotEmpty
      ? last.eventName
      : 'Last played ${switch (ago) {
          0 => 'today',
          1 => 'yesterday',
          _ => storyDate(lastDay, now),
        }}';
  final next = event?.nextRound != null;

  void add(StoryLine line) => lines.add(line);
  StoryLine quiet(String text, int weight, {String? gameId}) => StoryLine(
    text,
    weight: weight,
    gameId: gameId,
    detail: next ? null : lastPlayed,
    saysNextRound: next,
  );

  // The event they are in, or have just finished.
  final place = event?.places[player.fideId];
  if (event != null && place != null && place.played > 0) {
    final gap = event.leaderScore - place.score;
    if (next) {
      if (place.rank == 1) {
        add(
          _withEvent(
            (e) => e == null ? 'In the lead' : 'Leads $e',
            event.name,
            weight: 100,
            next: true,
          ),
        );
      } else if (gap <= 1 && place.played >= 3) {
        final behind = gap <= 0 ? 'Level with the leader' : null;
        final points = '${storyPoints(gap)} point off the';
        add(
          _withEvent(
            (e) => behind != null
                ? '$behind${e == null ? '' : ' in $e'}'
                : e == null
                ? '$points lead'
                : '$points ${e.replaceFirst('the ', '')} lead',
            event.name,
            weight: 99,
            next: true,
          ),
        );
      }
      if (place.rank > 1 && place.rank <= 10 && place.played >= 3) {
        add(
          _withEvent(
            (e) =>
                '${storyPlace(place.rank)}${e == null ? ' place' : ' in $e'}',
            event.name,
            weight: 92,
            next: true,
          ),
        );
      }
    } else if (place.rank <= 10 && ago <= 14) {
      add(
        _withEvent(
          (e) => place.rank == 1 && !event.decidedLater
              ? (e == null ? 'Finished 1st' : 'Won $e')
              : 'Finished ${storyPlace(place.rank)}${e == null ? '' : ' in $e'}',
          event.decidedLater ? '${event.name}, first stage' : event.name,
          weight: (place.rank <= 3 ? 98 : 84) - ago * 3 - place.rank,
          next: false,
          past: switch (ago) {
            0 => 'Today',
            1 => 'Yesterday',
            _ => storyDate(lastDay!, now),
          },
        ),
      );
    }
    final gain = place.ratingChange ?? 0;
    if (gain >= 15 && ago <= 2) {
      add(
        _withEvent(
          (e) => 'Up $gain points${e == null ? '' : ' in $e'}',
          event.name,
          weight: 86,
          next: next,
        ),
      );
    }
  }

  // The last day they played, when it is today or yesterday.
  if (ago <= 1) {
    final fresh = ago == 0;
    final when = fresh ? 'today' : 'yesterday';
    final step = fresh ? 0 : 12;
    final day = [
      for (final game in played)
        if (game.day == lastDay) game,
    ];
    for (final game in day.reversed) {
      final result = game.result!;
      if (result == StoryResult.draw ||
          !followed.contains(game.opponent.fideId)) {
        continue;
      }
      add(
        quiet(
          '${storyVerb(result)} ${storySurname(game.opponent.name)} $when',
          (result == StoryResult.win ? 96 : 83) - step,
          gameId: game.game.gameId,
        ),
      );
      break;
    }
    final losses = day.where((g) => g.result == StoryResult.loss).length;
    if (day.length >= 6 && losses <= 1) {
      add(
        quiet(
          losses == 0
              ? 'Unbeaten in ${day.length} games $when'
              : 'Lost only 1 of ${day.length} games $when',
          90 - step,
        ),
      );
    }
    if (losses >= 4) {
      add(quiet('Lost $losses of ${day.length} games $when', 81 - step));
    }
    if (day.length >= 4) {
      final points = day.fold<double>(
        0,
        (sum, g) =>
            sum +
            switch (g.result!) {
              StoryResult.win => 1,
              StoryResult.draw => .5,
              StoryResult.loss => 0,
            },
      );
      add(
        quiet('${storyPoints(points)} out of ${day.length} $when', 80 - step),
      );
    } else {
      final result = last.result!;
      add(
        quiet(
          '${storyVerb(result)} ${storySurname(last.opponent.name)} $when',
          switch (result) {
                StoryResult.win => 89,
                StoryResult.draw => 81,
                StoryResult.loss => 80,
              } -
              step,
          gameId: last.game.gameId,
        ),
      );
    }
  }

  // Lately.
  final recent = played.length > 10
      ? played.sublist(played.length - 10)
      : played;
  final wins = recent.where((g) => g.result == StoryResult.win).length;
  final losses = recent.where((g) => g.result == StoryResult.loss).length;
  if (recent.length == 10 && ago <= 14) {
    if (wins >= 8) add(quiet('Won $wins of the last 10 games', 64));
    if (losses == 0) add(quiet('Unbeaten in the last 10 games', 62));
  }
  final streak = played.reversed
      .takeWhile((g) => g.result == StoryResult.win)
      .length;
  if (streak >= 3 && ago <= 14) {
    add(quiet('Won the last $streak games', 56));
  }
  if (player.peakRating != null &&
      player.rating >= 2000 &&
      player.rating >= player.peakRating!) {
    add(quiet('Highest rating ever, ${player.rating}', 44));
  }
  if (ago > 1 && ago <= 30) {
    final result = last.result!;
    add(
      StoryLine(
        '${storyVerb(result)} ${storySurname(last.opponent.name)}',
        weight: 40,
        detail: storyDate(lastDay!, now),
        gameId: last.game.gameId,
      ),
    );
  }
  if (ago > 30 && lastDay != null) {
    add(StoryLine('Quiet since ${storyDate(lastDay, now)}', weight: 20));
  }
  if (lines.isEmpty) {
    add(StoryLine(lastPlayed ?? 'Rated ${player.rating}', weight: 5));
  }
  lines.sort((a, b) => b.weight.compareTo(a.weight));
  return lines;
}

/// One event, whose knockout is a section of its own: "…-blitz-open" and
/// "…-blitz-open-knockout".
bool _sameEvent(StoryGame game, StoryGame last) {
  if (game.game.tourId == last.game.tourId) return true;
  final section = game.game.tourSlug ?? '';
  return section.isNotEmpty &&
      (last.game.tourSlug ?? '').startsWith('$section-');
}

/// The scores on a card: the whole day when they played a series today,
/// otherwise their last games.
List<StoryGame> storyCardGames(List<StoryGame> games, DateTime now) {
  final shown = [
    for (final game in games)
      if (_wasPlayed(game)) game,
  ];
  if (shown.isEmpty) return shown;
  final last = shown.last;
  final day = [
    for (final game in shown)
      if (game.day == last.day && _sameEvent(game, last)) game,
  ];
  final series =
      day.length >= 4 && last.day != null && _daysAgo(last.day!, now) <= 1;
  final from = series ? day : shown;
  final room = series ? kStoryDayGamesShown : kStoryGamesShown;
  return from.length > room ? from.sublist(from.length - room) : from;
}

/// The page, biggest news first. No two players get the same line while one
/// of them has another.
List<FavoriteStory> buildFavoriteStories({
  required List<StoryPlayer> players,
  required Map<int, List<StoryGame>> gamesByPlayer,
  required Map<String, StoryEvent> events,
  required bool Function(GamesTourModel game) isLive,
  required DateTime now,
}) {
  final followed = {
    for (final player in players)
      if (player.fideId != null) player.fideId!,
  };
  final told =
      <({StoryPlayer player, List<StoryLine> lines, List<StoryGame> games})>[];
  for (final player in players) {
    final games = _inOrder(gamesByPlayer[player.fideId] ?? const []);
    final last = games.where((g) => g.result != null).lastOrNull;
    told.add((
      player: player,
      games: games,
      lines: storyLines(
        player: player,
        games: games,
        followed: {...followed}..remove(player.fideId),
        now: now,
        event: last == null ? null : events[last.game.tourId],
      ),
    ));
  }

  // The strongest news in the whole list chooses first.
  final claims = [
    for (final (index, entry) in told.indexed)
      for (final line in entry.lines) (index: index, line: line),
  ]..sort((a, b) => b.line.weight.compareTo(a.line.weight));
  final chosen = <int, StoryLine>{};
  final used = <String>{};
  for (final claim in claims) {
    if (chosen.containsKey(claim.index) || used.contains(claim.line.text)) {
      continue;
    }
    chosen[claim.index] = claim.line;
    used.add(claim.line.text);
  }

  final stories = [
    for (final (index, entry) in told.indexed)
      () {
        final live = entry.games.reversed
            .where((g) => g.result == null && isLive(g.game))
            .firstOrNull;
        final cardGames = storyCardGames(entry.games, now);
        final last = entry.games.where((g) => g.result != null).lastOrNull;
        return FavoriteStory(
          player: entry.player,
          line: chosen[index] ?? entry.lines.first,
          live: live,
          games: [
            // A game being played joins its own event's day.
            ...live == null
                ? cardGames
                : cardGames.length >= kStoryDayGamesShown
                ? cardGames.skip(1)
                : cardGames,
            ?live,
          ],
          nextRound: last == null ? null : events[last.game.tourId]?.nextRound,
        );
      }(),
  ];
  // Ties keep the higher rating first.
  stories.sort((a, b) {
    final byNews = b.weight.compareTo(a.weight);
    return byNews != 0 ? byNews : b.player.rating.compareTo(a.player.rating);
  });
  return stories;
}

/// Oldest first. A game whose feed never sent the time of its last move
/// carries only its day; it goes where its round belongs, after round 3 and
/// before round 5.
List<StoryGame> _inOrder(List<StoryGame> games) {
  int at(DateTime? time) => time?.millisecondsSinceEpoch ?? 0;
  int? moved(StoryGame game) {
    final time = game.game.lastMoveTime;
    return time == null ||
            time == game.game.gameDay ||
            time == game.game.dateStart
        ? null
        : at(time);
  }

  final round = _roundSuffixRegex;
  int order(StoryGame game) {
    final known = moved(game);
    if (known != null) return known;
    final own = round.firstMatch(game.game.roundSlug ?? '');
    int? before, after;
    var under = -1, over = 1 << 30;
    if (own != null) {
      final number = int.parse(own[2]!);
      for (final other in games) {
        final time = moved(other);
        if (time == null || other.game.tourId != game.game.tourId) continue;
        final match = round.firstMatch(other.game.roundSlug ?? '');
        if (match == null || match[1] != own[1]) continue;
        final n = int.parse(match[2]!);
        if (n < number && n > under) {
          under = n;
          before = time + number - n;
        } else if (n > number && n < over) {
          over = n;
          after = time - (n - number);
        }
      }
    }
    return before ?? after ?? at(game.game.gameDay ?? game.game.dateStart);
  }

  final times = {for (final game in games) game: order(game)};
  return [...games]..sort((a, b) => times[a]!.compareTo(times[b]!));
}

/// Who to follow next: people who have just played the reader's players.
List<StorySuggestion> buildStorySuggestions({
  required List<FavoriteStory> stories,
  required Map<int, List<StoryGame>> gamesByPlayer,
  required Map<String, StoryEvent> events,
  required int count,
  required DateTime now,
}) {
  if (count <= 0) return const [];
  final followed = {for (final story in stories) ?story.player.fideId};
  final best = <int, ({double value, StorySuggestion suggestion})>{};
  for (final story in stories) {
    final mine = story.player;
    for (final game in gamesByPlayer[mine.fideId] ?? const <StoryGame>[]) {
      final them = game.opponent;
      final id = them.fideId;
      if (id == null || id <= 0 || them.rating <= 0 || followed.contains(id)) {
        continue;
      }
      final isLive = identical(game, story.live);
      final result = game.result;
      final day = game.day;
      if (!isLive && (result == null || day == null)) continue;
      final ago = isLive ? 0 : _daysAgo(day!, now);
      if (ago > 30) continue;
      final rank = events[game.game.tourId]?.places[id]?.rank;
      final event = events[game.game.tourId];
      final value =
          (isLive
              ? 100
              : switch (result!) {
                  StoryResult.loss => 66,
                  StoryResult.draw => 52,
                  StoryResult.win => 34,
                }) -
          ago * 2.5 +
          (them.rating - 2400) / 12 +
          (rank == 1
              ? 30
              : rank != null && rank <= 10
              ? 8
              : 0);
      if ((best[id]?.value ?? double.negativeInfinity) >= value) continue;
      final verb = switch (result) {
        StoryResult.loss => 'Beat',
        StoryResult.draw => 'Drew with',
        StoryResult.win => 'Lost to',
        null => 'Playing',
      };
      best[id] = (
        value: value,
        suggestion: StorySuggestion(
          player: them,
          text:
              '$verb your ${mine.inSentence} '
              '${isLive ? 'now' : _when(day!, now)}',
          standing: rank == 1 && event != null && event.name.length <= 18
              ? event.nextRound != null
                    ? 'Leads ${eventInSentence(event.name)}'
                    : event.decidedLater
                    ? null
                    : 'Won ${eventInSentence(event.name)}'
              : null,
          via: game,
          mine: mine,
          isLive: isLive,
        ),
      );
    }
  }
  final sorted = best.values.toList()
    ..sort((a, b) => b.value.compareTo(a.value));
  return [for (final entry in sorted.take(count)) entry.suggestion];
}

/// How a live position reads for the player ([whitePawns] is the evaluation
/// in pawns, White's side), in words, never a number. Null when unknown.
String liveStoryText(StoryGame game, double? whitePawns) {
  final them = storySurname(game.opponent.name);
  if (whitePawns == null) return 'Playing $them now';
  final mine = game.isWhite ? whitePawns : -whitePawns;
  return switch (mine) {
    >= 3 => 'Winning against $them',
    >= 1 => 'Better against $them',
    > -1 => 'Equal with $them',
    > -3 => 'Worse against $them',
    _ => 'Losing to $them',
  };
}
