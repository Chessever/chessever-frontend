import 'package:chessever2/screens/for_you/discovery/versus/versus_models.dart';
import 'package:chessever2/screens/head_to_head/head_to_head_event.dart';
import 'package:chessever2/screens/standings/providers/player_utils_provider.dart'
    show formatPlayerDisplayName;
import 'package:chessever2/screens/tour_detail/games_tour/models/games_tour_model.dart';

/// [side] as the player card the event's head to head draws.
PlayerCard versusCard(VersusSide side) => PlayerCard(
  name: side.name,
  federation: side.federation ?? '',
  title: side.title?.trim() ?? '',
  rating: side.rating ?? 0,
  countryCode: side.federation ?? '',
  team: null,
  fideId: side.fideId,
);

/// What a side is called: the player's last name, as inside an event.
String versusName(VersusSide side) => _noEvent.shortName(versusCard(side));

/// Nobody else is on this page, so no surname is shared.
final _noEvent = HeadToHeadEvent(const []);

/// Both sides' names, in full where the two would read the same.
(String, String) versusNames(VersusSide a, VersusSide b) {
  final left = versusName(a);
  final right = versusName(b);
  return left == right
      ? (formatPlayerDisplayName(a.name), formatPlayerDisplayName(b.name))
      : (left, right);
}

/// Where the score is of: " in blitz", " online", " in online blitz",
/// " in blitz over the board"; empty for every game. [online] is null for
/// both kinds, false for over the board.
String _where(String? format, bool? online) => switch ((format, online)) {
  (null, null) => '',
  (null, true) => ' online',
  (null, false) => ' over the board',
  (final format, null) => ' in $format',
  (final format, true) => ' in online $format',
  (final format, false) => ' in $format over the board',
};

/// "game" or "games" of a kind: "online blitz games", "classical game",
/// "blitz games over the board".
String versusGamesOf(int count, {String? format, bool? online}) => [
  if (online == true) 'online',
  ?format,
  count == 1 ? 'game' : 'games',
  if (online == false) 'over the board',
].join(' ');

/// The headline over the photos: who is ahead, before anybody reads a
/// number. It says of what: of one time control when one is picked ([format],
/// "classical"), of the games played [online] or over the board, of those
/// [a] had White in or Black ([aWhite]), or only of the games a search or
/// filter left ([some]).
/// [total] is null while there is nothing to say yet: loading, or locked,
/// where the headline must not give the score away.
String versusHeadline(
  String a,
  String b,
  VersusTally? total, {
  String? format,
  bool? online,
  bool? aWhite,
  bool some = false,
}) {
  if (total == null) return '$a v $b';
  // With a colour and a time control in it the line is long enough; the one
  // over the bar says the rest.
  final where = some
      ? ' in these games'
      : _where(format, aWhite != null && format != null ? null : online);
  // The colour of the one the line is about.
  String as(bool isA) =>
      some || aWhite == null ? '' : ' as ${isA == aWhite ? 'White' : 'Black'}';
  final both = some || aWhite == null ? '' : ' with $a${as(true)}';
  final games = total.games;
  if (games == 0) return 'They have not met$both$where yet';
  final level = total.aPoints == total.bPoints;
  if (games == 1) {
    final game = some
        ? 'this game'
        : 'their only ${versusGamesOf(1, format: format, online: online)}';
    if (level) return 'They drew $game$both';
    final aWon = total.aWins == 1;
    return '${aWon ? a : b} won $game${as(aWon)}';
  }
  if (level) return 'They are level$both$where';
  final aAhead = total.aPoints > total.bPoints;
  final ahead = aAhead ? a : b;
  if (games < 5) {
    final what = '${as(aAhead)}$where';
    return '$ahead leads${what.isEmpty ? ' after $games games' : what}';
  }
  final share = (aAhead ? total.aPoints : total.bPoints) / games;
  final how = share <= .55
      ? 'just ahead'
      : share <= .65
      ? 'ahead'
      : 'far ahead';
  return '$ahead is $how${as(aAhead)}$where';
}

/// The headline of two sides whose every game was Chess960, or every one of
/// their [online] or over the board games.
String versusOnlyChess960({bool? online}) =>
    'They have only met${_where(null, online)} in Chess960';

/// The line over the bar: "They have played 98 times since 2022", "in 2026"
/// when it was all one year; of [some] of them, "7 classical games since
/// 2023".
String versusMetText(
  HeadToHeadHistory history, {
  String? format,
  bool? online,
  bool some = false,
}) {
  final since = history.since?.year;
  final oneYear = since != null && since == history.last?.day.year;
  if (some || format != null || online != null) {
    final games = history.total.games;
    final when = since == null ? '' : ' ${oneYear ? 'in' : 'since'} $since';
    return '$games '
        '${versusGamesOf(games, format: format, online: online)}$when';
  }
  final text = metText(history);
  return oneYear ? text.replaceFirst(' since $since', ' in $since') : text;
}
