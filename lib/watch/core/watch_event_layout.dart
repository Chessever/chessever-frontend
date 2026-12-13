import '../../repository/supabase/game/games.dart';
import 'watch_models.dart';

/// One block of an event's list: a single round of a single section, with
/// the boards it has published. The same block the phone's Combined view
/// shows, laid out by the same rules, so the wrist and the phone read an
/// event in one order.
class WatchSection {
  const WatchSection({
    required this.tour,
    required this.label,
    required this.round,
    required this.games,
    required this.startsAt,
    required this.hasStarted,
    required this.isFullyPlayed,
    required this.roundOrder,
  });

  final WatchTour tour;

  /// The section as the phone's picker names it ("Group A", "Masters").
  final String label;
  final WatchRound round;

  /// Board order: numbered boards first, unnumbered ones after in feed order.
  final List<Games> games;

  /// When the round was played: its schedule, or the latest move on its
  /// boards when the schedule is missing.
  final DateTime? startsAt;

  /// Play is under way or over, as opposed to published pairings.
  final bool hasStarted;
  final bool isFullyPlayed;

  /// Position of the round inside its own section, oldest first.
  final int roundOrder;

  /// The round id, unique across sections.
  String get id => round.id;

  /// Team matches when this is a team round, else null.
  List<WatchTeamMatch>? get matches => watchTeamMatches(games);

  int get playing => games.where(watchGameIsPlaying).length;
}

/// Lays every section's rounds out as one list, in the phone's Combined
/// order (`buildCombinedRoundSections` in
/// lib/screens/tour_detail/combined/combined_round_sections.dart, 38.10.0).
/// Change one, change the other.
///
/// 1. Each section's rounds are ordered as its own Games tab orders them
///    ([_inRegularOrder], the phone's `selectGamesTourDisplayRounds`): the
///    next round on top once the latest one is fully played, played rounds
///    latest first, the other future rounds at the bottom.
/// 2. Sections that play the same rounds are merged round by round, the
///    strongest section first inside a round:
///
///      Group B, Round 8
///      Group C, Round 8
///      Group A, Round 8
///      Group B, Round 7
///      ...
///
///    "The same round" is the same round name on the same day.
/// 3. Sections that share no round are separate blocks, and a block's rounds
///    stay together. Blocks being played come first (latest started first),
///    then finished ones, see [_orderBlocks].
///
/// Sections are ranked by average rating (unrated last); equally rated ones
/// by the later start, then feed order. Only rounds with boards get a block.
///
/// No board is listed twice: an organiser's own combined section, flagged by
/// the database or named so (when real sections exist beside it), is left
/// out, and so is any section whose boards are copies of the others' (see
/// [watchMirrorTourIds]).
List<WatchSection> watchEventSections({
  required List<WatchTour> tours,
  required List<WatchRound> rounds,
  required List<Games> games,
  required DateTime now,
  String? eventName,
}) {
  final real = [
    for (final tour in tours)
      if (!tour.isMirror &&
          !watchIsCombinedLabel(name: tour.name, slug: tour.slug))
        tour,
  ];
  final source = real.isEmpty ? tours : real;
  final order = {for (var i = 0; i < source.length; i++) source[i].id: i};
  final ranked = List<WatchTour>.of(source)
    ..sort((a, b) {
      final byRating = (b.avgElo ?? -1).compareTo(a.avgElo ?? -1);
      if (byRating != 0) return byRating;
      final byStart = _compareDates(a.startsAt, b.startsAt, latestFirst: true);
      return byStart != 0 ? byStart : order[a.id]!.compareTo(order[b.id]!);
    });

  // A round names its tour; one that does not (an older feed) is still
  // matched to its boards by id.
  final roundsByTour = <String, List<WatchRound>>{};
  final roundById = <String, WatchRound>{};
  for (final round in rounds) {
    roundById[round.id] = round;
    (roundsByTour[round.tourId] ??= []).add(round);
  }
  final gamesByTour = <String, List<Games>>{};
  for (final game in games) {
    (gamesByTour[game.tourId] ??= []).add(game);
  }
  final mirrors = watchMirrorTourIds(
    tourIds: [for (final tour in ranked) tour.id],
    gamesByTour: gamesByTour,
    roundsByTour: roundsByTour,
  );

  final byTour = <List<WatchSection>>[];
  for (final tour in ranked) {
    if (mirrors.contains(tour.id)) continue;
    final tourGames = gamesByTour[tour.id];
    if (tourGames == null || tourGames.isEmpty) continue;
    final schedule = roundsByTour[tour.id] ?? roundsByTour[''] ?? const [];
    final roundOrder = {
      for (var i = 0; i < schedule.length; i++) schedule[i].id: i,
    };
    final byRound = <String, List<Games>>{};
    for (final game in tourGames) {
      (byRound[game.roundId] ??= []).add(game);
    }
    final label = watchCategoryLabel(tour.name, groupName: eventName);
    final own = <WatchSection>[];
    for (final entry in byRound.entries) {
      final boards = _orderBoards(entry.value);
      final round =
          roundById[entry.key] ??
          WatchRound(
            id: entry.key,
            name: watchRoundNameFromSlug(boards.first.roundSlug),
            tourId: tour.id,
          );
      final scheduled = round.startsAt;
      own.add(
        WatchSection(
          tour: tour,
          label: label,
          round: round,
          games: boards,
          startsAt: scheduled ?? _latestActivity(boards),
          hasStarted:
              boards.any(watchGameHasStarted) ||
              boards.any(watchGameIsPlaying) ||
              (scheduled != null && !scheduled.isAfter(now)),
          isFullyPlayed: boards.every(watchGameIsFinished),
          // An unknown round is newer than the ones the schedule has.
          roundOrder: roundOrder[entry.key] ?? schedule.length,
        ),
      );
    }
    byTour.add(own);
  }

  // Each section's rounds in the order its own Games tab shows them, one
  // section at a time: pooled, "Round N" would sort by number alone and a
  // side event's Round 4 would land beside the groups' Round 4.
  final ordered = [for (final own in byTour) _inRegularOrder(own, now)];
  final blocks = [
    for (final members in _blockMembers(ordered))
      _Block(
        _mergeByRound([for (final i in members) ordered[i]], now),
        isOpen: _hasMoreToPlay(
          [for (final i in members) ordered[i]],
          roundsByTour,
          now,
        ),
        now: now,
      ),
  ];
  return [for (final block in _orderBlocks(blocks)) ...block.sections];
}

// ---------------------------------------------------------------------------
// The phone's single-section round order (`selectGamesTourDisplayRounds` and
// `sortRoundsForDisplay` in lib/screens/tour_detail/games_tour/providers),
// on watch models. The phone reads a round's status from the server's live
// round ids; the watch has none, so a round with a board being played is
// live and the rest follow the phone's clock rule.
// ---------------------------------------------------------------------------

enum _Status { live, ongoing, completed, upcoming }

_Status _status(WatchSection section, DateTime now) {
  if (section.playing > 0) return _Status.live;
  final start = section.round.startsAt;
  if (start == null) return _Status.upcoming;
  if (start.isAfter(now)) return _Status.upcoming;
  // A rolling day, so a round that began at 23:50 is not "completed" at
  // midnight while it is still being played.
  return now.difference(start).inHours < 24
      ? _Status.ongoing
      : _Status.completed;
}

/// An open round with no board the phone's list would show as played.
bool _isPairingOnly(WatchSection section, DateTime now) =>
    _status(section, now) != _Status.completed &&
    !section.games.any(watchGameHasStarted);

List<WatchSection> _inRegularOrder(List<WatchSection> sections, DateTime now) {
  final status = {for (final s in sections) s.id: _status(s, now)};
  final pairing = {
    for (final s in sections)
      if (_isPairingOnly(s, now)) s.id,
  };
  final source = [
    for (final s in sections)
      if (!pairing.contains(s.id)) s,
  ];

  final isPreConfigured = source.every((s) => s.round.startsAt != null);
  final hasLiveOrOngoing = source.any(
    (s) => status[s.id] == _Status.live || status[s.id] == _Status.ongoing,
  );
  final hasCompleted = source.any((s) => status[s.id] == _Status.completed);
  final allAreUpcoming = source.every((s) => status[s.id] == _Status.upcoming);
  final firstUpcoming =
      (source.where((s) => status[s.id] == _Status.upcoming).toList()
            ..sort(_byStartThenName))
          .firstOrNull;

  final visible = source.where((s) {
    if (isPreConfigured || allAreUpcoming) return true;
    final upcoming = status[s.id] == _Status.upcoming;
    if (hasLiveOrOngoing) return !upcoming;
    if (hasCompleted && upcoming) return firstUpcoming?.id == s.id;
    return !upcoming;
  });

  final models = [
    ...visible,
    for (final s in sections)
      if (pairing.contains(s.id)) s,
  ];
  if (models.length <= 1) return models;

  bool activity(WatchSection s) => !pairing.contains(s.id);
  bool started(WatchSection s) {
    if (activity(s)) return true;
    if (status[s.id] != _Status.upcoming) return true;
    final start = s.round.startsAt;
    return start != null && !start.isAfter(now);
  }

  bool fullyPlayed(WatchSection s) =>
      status[s.id] == _Status.completed ||
      (s.games.isNotEmpty && s.games.every(watchGameIsFinished));

  final generic =
      !models.every((s) => status[s.id] == _Status.upcoming) &&
      models.every((s) => _genericRoundNumber(s.round.name) != null);
  final startedRounds = models.where(started).toList()
    ..sort((a, b) {
      // A live round leads (the phone's `compareRoundsByStart`).
      final aLive = status[a.id] == _Status.live;
      final bLive = status[b.id] == _Status.live;
      if (aLive != bLive) return aLive ? -1 : 1;
      if (generic) {
        final byNumber = _byRoundNumber(a, b);
        if (byNumber != 0) return byNumber;
      }
      return _byStart(a, b, ascending: false);
    });
  final future = models.where((s) => !started(s)).toList()
    ..sort((a, b) => _byStart(a, b, ascending: true));

  // The next round leads once every round with activity is played out,
  // unless a round is live.
  WatchSection? promoted;
  if (!models.any((s) => status[s.id] == _Status.live)) {
    final withActivity = models.where(activity);
    if (withActivity.isNotEmpty && withActivity.every(fullyPlayed)) {
      promoted =
          (models.where((s) => !activity(s)).toList()
                ..sort((a, b) => _byStart(a, b, ascending: true)))
              .firstOrNull;
    }
  }
  return [
    ?promoted,
    ...startedRounds.where((s) => s.id != promoted?.id),
    ...future.where((s) => s.id != promoted?.id),
  ];
}

int _byStartThenName(WatchSection a, WatchSection b) {
  final aStart = a.round.startsAt;
  final bStart = b.round.startsAt;
  if (aStart == null && bStart == null) {
    return a.round.name.compareTo(b.round.name);
  }
  if (aStart == null) return 1;
  if (bStart == null) return -1;
  final byStart = aStart.compareTo(bStart);
  return byStart != 0 ? byStart : a.round.name.compareTo(b.round.name);
}

/// The phone's `compareRoundsByStart`: by schedule, a round with no time
/// last whichever way the list runs, ties and undated pairs by round number
/// in the list's direction.
int _byStart(WatchSection a, WatchSection b, {required bool ascending}) {
  final aStart = _sectionTime(a);
  final bStart = _sectionTime(b);
  if (aStart == null || bStart == null) {
    if (aStart != null) return -1;
    if (bStart != null) return 1;
    return _byRoundNumber(a, b, ascending: ascending);
  }
  final compare = aStart.compareTo(bStart);
  if (compare != 0) return ascending ? compare : -compare;
  return _byRoundNumber(a, b, ascending: ascending);
}

/// A round's start, else its boards' latest move: a round the feed left
/// undated but already played still has a time.
DateTime? _sectionTime(WatchSection section) {
  final start = section.round.startsAt;
  if (start != null) return start;
  DateTime? latest;
  for (final game in section.games) {
    final played = game.lastMoveTime;
    if (played != null && (latest == null || played.isAfter(latest))) {
      latest = played;
    }
  }
  return latest;
}

int _byRoundNumber(WatchSection a, WatchSection b, {bool ascending = false}) {
  final aNumber = _genericRoundNumber(a.round.name);
  final bNumber = _genericRoundNumber(b.round.name);
  if (aNumber == null && bNumber == null) {
    return a.round.name.compareTo(b.round.name);
  }
  if (aNumber == null) return 1;
  if (bNumber == null) return -1;
  final byNumber = ascending
      ? aNumber.compareTo(bNumber)
      : bNumber.compareTo(aNumber);
  return byNumber != 0 ? byNumber : a.round.name.compareTo(b.round.name);
}

final RegExp _genericRound = RegExp(r'^round\s+(\d+)$', caseSensitive: false);
int? _genericRoundNumber(String name) {
  final match = _genericRound.firstMatch(name.trim());
  return match == null ? null : int.tryParse(match.group(1)!);
}

// ---------------------------------------------------------------------------
// Merging sections into one list, as the phone's Combined does.
// ---------------------------------------------------------------------------

/// Sections whose rounds read as one uninterrupted run of rounds.
class _Block {
  _Block(this.sections, {required this.isOpen, required this.now});
  final DateTime now;

  /// Round by round, in display order.
  final List<WatchSection> sections;

  /// Something is still to be played: an unfinished round, or one the
  /// schedule has yet to start.
  final bool isOpen;

  late final bool hasStarted = sections.any((s) => !_isPairingOnly(s, now));

  late final DateTime? latestStart = _extremeStart(
    sections.where((s) => !_isPairingOnly(s, now)),
    latest: true,
  );

  late final DateTime? earliestStart = _extremeStart(sections, latest: false);
}

DateTime? _extremeStart(
  Iterable<WatchSection> sections, {
  required bool latest,
}) {
  DateTime? result;
  for (final section in sections) {
    final start = section.startsAt;
    if (start == null) continue;
    if (result == null ||
        (latest ? start.isAfter(result) : start.isBefore(result))) {
      result = start;
    }
  }
  return result;
}

/// Same round across sections: the same name ("Round 8", "round  8") on the
/// same day. A side event reusing the names on another day keeps its own.
String watchRoundKey(WatchSection section) {
  final name = section.round.name.trim().toLowerCase().replaceAll(
    RegExp(r'\s+'),
    ' ',
  );
  final start = section.startsAt?.toUtc();
  if (start == null) return name;
  return '$name@${start.year}-${start.month}-${start.day}';
}

/// Which sections (by index, strongest first) belong together: those that
/// share a round, directly or through another section.
List<List<int>> _blockMembers(List<List<WatchSection>> byTour) {
  final members = <List<int>>[];
  final keys = <Set<String>>[];
  for (var index = 0; index < byTour.length; index++) {
    if (byTour[index].isEmpty) continue;
    final own = {for (final s in byTour[index]) watchRoundKey(s)};
    int? target;
    for (var block = 0; block < members.length; block++) {
      if (!keys[block].any(own.contains)) continue;
      if (target == null) {
        target = block;
        continue;
      }
      // This section links two blocks that were apart until now.
      members[target].addAll(members[block]);
      keys[target].addAll(keys[block]);
      members.removeAt(block);
      keys.removeAt(block);
      block--;
    }
    if (target == null) {
      members.add([index]);
      keys.add(own);
    } else {
      members[target].add(index);
      keys[target].addAll(own);
    }
  }
  for (final block in members) {
    block.sort();
  }
  return members;
}

/// Merges one block's sections, strongest first. A round another section
/// already listed joins it; a new round goes right after the previous round
/// of its own section, or, with nothing of its section placed yet, by date.
List<WatchSection> _mergeByRound(
  List<List<WatchSection>> byTour,
  DateTime now,
) {
  final keys = <String>[];
  final byKey = <String, List<WatchSection>>{};
  final dateByKey = <String, DateTime?>{};
  final futureKeys = <String>{};
  for (final sections in byTour) {
    int? previous;
    for (final section in sections) {
      final key = watchRoundKey(section);
      final existing = keys.indexOf(key);
      if (existing >= 0) {
        previous = existing;
      } else {
        final at = previous != null
            ? previous + 1
            : _positionByDate(keys, dateByKey, futureKeys, section.startsAt);
        keys.insert(at, key);
        dateByKey[key] = section.startsAt;
        if (_isPairingOnly(section, now)) futureKeys.add(key);
        previous = at;
      }
      (byKey[key] ??= []).add(section);
    }
  }
  return [for (final key in keys) ...byKey[key]!];
}

/// Above the first played round that started before [date]; future rounds
/// at the bottom stay the bottom.
int _positionByDate(
  List<String> keys,
  Map<String, DateTime?> dateByKey,
  Set<String> futureKeys,
  DateTime? date,
) {
  var tail = keys.length;
  while (tail > 0 && futureKeys.contains(keys[tail - 1])) {
    tail--;
  }
  if (date == null) return tail;
  for (var i = 0; i < tail; i++) {
    if (futureKeys.contains(keys[i])) continue;
    final other = dateByKey[keys[i]];
    if (other == null || other.isBefore(date)) return i;
  }
  return tail;
}

bool _hasMoreToPlay(
  List<List<WatchSection>> byTour,
  Map<String, List<WatchRound>> roundsByTour,
  DateTime now,
) {
  for (final sections in byTour) {
    for (final section in sections) {
      final over =
          _status(section, now) == _Status.completed || section.isFullyPlayed;
      if (!over) return true;
    }
    final schedule = roundsByTour[sections.first.tour.id] ?? const [];
    if (schedule.any((r) => r.startsAt?.isAfter(now) ?? false)) return true;
  }
  return false;
}

/// Blocks being played first (latest started first); with none, the next
/// block to start leads; then finished blocks, then ones not started yet.
List<_Block> _orderBlocks(List<_Block> blocks) {
  if (blocks.length < 2) return blocks;
  final rank = {for (var i = 0; i < blocks.length; i++) blocks[i]: i};
  int byRank(_Block a, _Block b) => rank[a]!.compareTo(rank[b]!);
  int latestFirst(_Block a, _Block b) {
    final byStart = _compareDates(
      a.latestStart,
      b.latestStart,
      latestFirst: true,
    );
    return byStart != 0 ? byStart : byRank(a, b);
  }

  final inPlay = blocks.where((b) => b.hasStarted && b.isOpen).toList()
    ..sort(latestFirst);
  final finished = blocks.where((b) => b.hasStarted && !b.isOpen).toList()
    ..sort(latestFirst);
  final upcoming = blocks.where((b) => !b.hasStarted).toList()
    ..sort((a, b) {
      final byStart = _compareDates(
        a.earliestStart,
        b.earliestStart,
        latestFirst: false,
      );
      return byStart != 0 ? byStart : byRank(a, b);
    });
  final promoted = inPlay.isEmpty && upcoming.isNotEmpty
      ? upcoming.removeAt(0)
      : null;
  return [...inPlay, ?promoted, ...finished, ...upcoming];
}

/// How far apart two rounds may start and still be the same sitting. An
/// organiser's copy of a round starts with the original, give or take the
/// seconds between two feeds; a replay or a tiebreak is hours away.
const Duration _sameSittingWindow = Duration(minutes: 30);

/// Sections whose boards are copies of boards in the other sections.
///
/// Two boards are the same game when the same player has White, the same
/// player has Black, and their rounds start within half an hour of each
/// other (or, unscheduled, carry the same round name). A section is a copy
/// when most of its boards are such copies. A copy and its original accuse
/// each other, so the section with more boards goes first: it is the one
/// that gathers several sections. Removing it clears what it repeated, and
/// the check runs again until nothing accuses anything.
Set<String> watchMirrorTourIds({
  required List<String> tourIds,
  required Map<String, List<Games>> gamesByTour,
  required Map<String, List<WatchRound>> roundsByTour,
}) {
  final boardsByTour = <String, List<_Board>>{};
  for (final tourId in tourIds) {
    final games = gamesByTour[tourId];
    if (games == null || games.length < 2) continue;
    final starts = {
      for (final round in roundsByTour[tourId] ?? const <WatchRound>[])
        round.id: round.startsAt,
    };
    boardsByTour[tourId] = [
      for (final game in games)
        _Board(
          pairing:
              '${_playerKey(game.players?.elementAtOrNull(0)?.name)}|'
              '${_playerKey(game.players?.elementAtOrNull(1)?.name)}',
          startsAt: starts[game.roundId],
          roundSlug: game.roundSlug,
        ),
    ];
  }
  if (boardsByTour.length < 2) return const {};

  final mirrors = <String>{};
  while (true) {
    final remaining = [
      for (final tourId in tourIds)
        if (boardsByTour.containsKey(tourId) && !mirrors.contains(tourId))
          tourId,
    ];
    if (remaining.length < 2) break;
    final byPairing = <String, List<(String, _Board)>>{};
    for (final tourId in remaining) {
      for (final board in boardsByTour[tourId]!) {
        (byPairing[board.pairing] ??= []).add((tourId, board));
      }
    }
    String? worst;
    var worstSize = 0;
    // Later in the list loses a tie, so of two identical sections the first
    // in rank order stays.
    for (final tourId in remaining.reversed) {
      final boards = boardsByTour[tourId]!;
      var copies = 0;
      for (final board in boards) {
        if (byPairing[board.pairing]!.any(
          (other) => other.$1 != tourId && board.isSameGameAs(other.$2),
        )) {
          copies++;
        }
      }
      if (copies * 2 > boards.length && boards.length > worstSize) {
        worst = tourId;
        worstSize = boards.length;
      }
    }
    if (worst == null) break;
    mirrors.add(worst);
  }
  return mirrors;
}

class _Board {
  const _Board({
    required this.pairing,
    required this.startsAt,
    required this.roundSlug,
  });
  final String pairing;
  final DateTime? startsAt;
  final String roundSlug;

  bool isSameGameAs(_Board other) {
    final a = startsAt;
    final b = other.startsAt;
    if (a != null && b != null) {
      return a.difference(b).abs() <= _sameSittingWindow;
    }
    return roundSlug.isNotEmpty && roundSlug == other.roundSlug;
  }
}

String _playerKey(String? name) => (name ?? '').trim().toLowerCase();

/// Undated rounds sink below dated ones in either direction.
int _compareDates(DateTime? a, DateTime? b, {required bool latestFirst}) {
  if (a == null && b == null) return 0;
  if (a == null) return 1;
  if (b == null) return -1;
  return latestFirst ? b.compareTo(a) : a.compareTo(b);
}

List<Games> _orderBoards(List<Games> games) {
  final indexed = [for (var i = 0; i < games.length; i++) (i, games[i])];
  indexed.sort((a, b) {
    final aBoard = a.$2.boardNr;
    final bBoard = b.$2.boardNr;
    if (aBoard != null && bBoard != null && aBoard != bBoard) {
      return aBoard.compareTo(bBoard);
    }
    if (aBoard == null && bBoard != null) return 1;
    if (aBoard != null && bBoard == null) return -1;
    return a.$1.compareTo(b.$1);
  });
  return [for (final entry in indexed) entry.$2];
}

DateTime? _latestActivity(List<Games> games) {
  DateTime? latest;
  for (final game in games) {
    final candidate = game.lastMoveTime;
    if (candidate == null) continue;
    if (latest == null || candidate.isAfter(latest)) latest = candidate;
  }
  return latest;
}

/// "round-3" reads "Round 3" until the schedule supplies the real name.
/// "round-1" reads "Round 1", "quarter-final-2" reads "Quarter Final 2".
String watchRoundNameFromSlug(String slug) {
  final words = slug.split(RegExp(r'[-_\s]+')).where((w) => w.isNotEmpty);
  if (words.isEmpty) return 'Round';
  return words
      .map((word) => '${word[0].toUpperCase()}${word.substring(1)}')
      .join(' ');
}

/// What the event list is made of, in order: for each round of each section
/// a heading card (it names the section too when the event has several),
/// then the round's boards, each team match introduced by its match card.
/// Every item is one Digital Crown step.
sealed class WatchFeedItem {
  const WatchFeedItem(this.section);
  final WatchSection section;
  String get id;
}

class WatchRoundItem extends WatchFeedItem {
  const WatchRoundItem(super.section);
  @override
  String get id => 'round-${section.id}';
}

class WatchMatchItem extends WatchFeedItem {
  const WatchMatchItem(super.section, this.match);
  final WatchTeamMatch match;
  @override
  String get id => 'match-${section.id}-${match.key}';
}

class WatchBoardItem extends WatchFeedItem {
  const WatchBoardItem(super.section, this.game, {this.match});
  final Games game;
  final WatchTeamMatch? match;
  @override
  String get id => 'board-${game.id}';
}

List<WatchFeedItem> watchFeedItems(List<WatchSection> sections) {
  final items = <WatchFeedItem>[];
  for (final section in sections) {
    items.add(WatchRoundItem(section));
    final matches = section.matches;
    if (matches == null) {
      items.addAll([
        for (final game in section.games) WatchBoardItem(section, game),
      ]);
      continue;
    }
    final inMatch = <String>{};
    for (final match in matches) {
      items.add(WatchMatchItem(section, match));
      for (final game in match.games) {
        inMatch.add(game.id);
        items.add(WatchBoardItem(section, game, match: match));
      }
    }
    // Boards without teams still belong to the round.
    items.addAll([
      for (final game in section.games)
        if (!inMatch.contains(game.id)) WatchBoardItem(section, game),
    ]);
  }
  return items;
}
