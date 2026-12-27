import 'package:chessever2/repository/supabase/tour/tour.dart';
import 'package:chessever2/screens/tour_detail/games_tour/models/games_tour_model.dart';
import 'package:chessever2/utils/broadcast_custom_scoring.dart';
import 'package:chessever2/widgets/game_filter/game_filter_model.dart'
    show GameFilterHelper;

/// Utility class to detect and handle knockout tournament formats
/// where players face each other multiple times in matches
class KnockoutMatchDetector {
  /// Whether an individual knockout feed is appending replay/decider games to
  /// one source round instead of publishing a new round for every leg.
  ///
  /// This is the shape used by double-elimination/GSL feeds such as EWC: the
  /// same player pair appears again under one [GamesTourModel.roundId], and
  /// each new game receives a higher board number. Requiring both a shared
  /// source round and a repeated matchup keeps ordinary Swiss/round-robin
  /// board order out of this special path.
  static bool hasRepeatedMatchupInSingleSourceRound({
    required bool isKnockoutTournament,
    required List<GamesTourModel> games,
  }) {
    if (!isKnockoutTournament) return false;
    if (games.length < 2) return false;
    if (games.map((game) => game.roundId).toSet().length != 1) return false;

    final matches = groupByMatches(games);
    if (matches.values.fold<int>(0, (count, match) => count + match.length) !=
        games.length) {
      return false;
    }
    return matches.values.any((match) => match.length > 1);
  }

  /// The MATCH-PLAY ROUND gate: a knockout round in which at least one
  /// unordered player pair has two or more games inside the same source round.
  ///
  /// Speed Chess Championship publishes every match of a stage in one round
  /// file and keeps appending games (game 1 of every match is created up
  /// front as a 0-move shell, then game 2, ...). Only rounds of that shape get
  /// the match-play presentation (a fixed side per player, chronological
  /// anchoring, shells that are not live). Legs published as separate source
  /// rounds (World Cup game-1 / game-2 rounds) and every non-knockout event
  /// are never match-play, so they keep their existing behaviour.
  static bool isMatchPlayRound({
    required bool isKnockoutTournament,
    required Iterable<GamesTourModel> games,
  }) {
    if (!isKnockoutTournament) return false;
    final list = games.toList(growable: false);
    return _repeatingSourceRoundIds(
      list,
      _ParticipantIdentityRegistry(list),
    ).isNotEmpty;
  }

  /// The matches of a knockout display round that get the match-play
  /// presentation, keyed like [groupByMatches] over the same [games].
  ///
  /// A match is match play when every one of its games sits in a source
  /// round where some pairing repeats ([isMatchPlayRound] for that round).
  /// Speed Chess Championship keeps every match of a stage in one such round,
  /// so all of them qualify, including matches that still have one shell;
  /// Women's Speed Chess Championship gives each match a round of its own.
  /// A match with legs in rounds of their own stays on the legacy path even
  /// when its tiebreak games share a round (Lichess `Round N.Tiebreaks`), and
  /// so do the other matches of that stage.
  static Set<String> matchPlayMatchKeys({
    required bool isKnockoutTournament,
    required Iterable<GamesTourModel> games,
  }) {
    if (!isKnockoutTournament) return const <String>{};
    final list = games.toList(growable: false);
    final identities = _ParticipantIdentityRegistry(list);
    final repeating = _repeatingSourceRoundIds(list, identities);
    if (repeating.isEmpty) return const <String>{};
    final allInRepeating = <String, bool>{};
    for (final game in list) {
      final key = _getMatchupKey(
        game.whitePlayer,
        game.blackPlayer,
        identities,
      );
      if (key == null) continue;
      allInRepeating[key] =
          (allInRepeating[key] ?? true) && repeating.contains(game.roundId);
    }
    return <String>{
      for (final entry in allInRepeating.entries)
        if (entry.value) entry.key,
    };
  }

  /// Source rounds in which one pairing has two or more games.
  static Set<String> _repeatingSourceRoundIds(
    List<GamesTourModel> games,
    _ParticipantIdentityRegistry identities,
  ) {
    final keysBySourceRound = <String, Set<String>>{};
    final repeating = <String>{};
    for (final game in games) {
      final key = _getMatchupKey(
        game.whitePlayer,
        game.blackPlayer,
        identities,
      );
      if (key == null) continue;
      final keys = keysBySourceRound.putIfAbsent(
        game.roundId,
        () => <String>{},
      );
      if (!keys.add(key)) repeating.add(game.roundId);
    }
    return repeating;
  }

  /// Source rounds that hold the games of one match and no other: a round
  /// per match (Women's Speed Chess Championship). Such a round's `starts_at`
  /// is that match's own scheduled start. A round shared by several matches
  /// (Speed Chess Championship) is every match's, so it is not in this set.
  static Set<String> singleMatchSourceRoundIds(Iterable<GamesTourModel> games) {
    final list = games.toList(growable: false);
    final identities = _ParticipantIdentityRegistry(list);
    final keysBySourceRound = <String, Set<String>>{};
    final unpaired = <String>{};
    for (final game in list) {
      final key = _getMatchupKey(
        game.whitePlayer,
        game.blackPlayer,
        identities,
      );
      if (key == null) {
        unpaired.add(game.roundId);
        continue;
      }
      keysBySourceRound.putIfAbsent(game.roundId, () => <String>{}).add(key);
    }
    return <String>{
      for (final entry in keysBySourceRound.entries)
        if (entry.value.length == 1 && !unpaired.contains(entry.key))
          entry.key,
    };
  }

  /// A match game's position inside its match, read from the PGN `[Round]`
  /// tag: `S.NN` gives game NN of stage S, `S.SET.G` gives game G of set SET.
  /// Null when the PGN is absent (deferred) or the tag is not of that shape.
  ///
  /// Board numbers cannot identify a game: the broadcast ingest renumbers
  /// `board_nr` every cycle to follow the source file's order, and the source
  /// inserts new games mid-file. `[Board]` tags are ignored on purpose.
  ///
  /// Lichess and organizer feeds write `round.board` in the same shape ('5.3'
  /// is round 5, board 3), so an index is only trusted for a whole match
  /// whose indexed games share one stage (see
  /// [orderMatchPlayGamesChronologically]).
  static ({int stage, int set, int game})? matchPlayGameIndexFromPgn(
    String? pgn,
  ) {
    if (pgn == null || pgn.isEmpty) return null;
    // Tags sit at the top; never scan a long movetext for a missing tag.
    final head = pgn.length > 4096 ? pgn.substring(0, 4096) : pgn;
    final value = _pgnRoundTagPattern.firstMatch(head)?.group(1)?.trim();
    if (value == null || value.isEmpty) return null;
    final parts = value.split('.');
    if (parts.length != 2 && parts.length != 3) return null;
    final numbers = <int>[];
    for (final part in parts) {
      final number = int.tryParse(part.trim());
      if (number == null || number < 0) return null;
      numbers.add(number);
    }
    return parts.length == 2
        ? (stage: numbers[0], set: 0, game: numbers[1])
        : (stage: numbers[0], set: numbers[1], game: numbers[2]);
  }

  /// Game indexes of one match, or every index null when they cannot be
  /// trusted: the indexed games must share one stage and no two may claim the
  /// same game. Decided from the indexed games alone, so a game whose PGN is
  /// deferred once it finishes never turns a rejected index into an accepted
  /// one (or the reverse) for the rest of the match.
  static Map<String, _GameIndex?> _trustedGameIndexes(
    List<GamesTourModel> games,
  ) {
    final indexById = <String, _GameIndex?>{
      for (final game in games)
        game.gameId: matchPlayGameIndexFromPgn(game.pgn),
    };
    final indexed = indexById.values.whereType<_GameIndex>().toList(
      growable: false,
    );
    final stages = indexed.map((index) => index.stage).toSet();
    if (stages.length > 1) {
      // Feeds that number each game of a match by its first part (2026
      // Turkish Championship: game 1 `1.8`, game 2 `2.8`, tiebreaks `3.2`,
      // `4.2`, `5.2`, `6.2`, `7.1`; the second part is the board): A is the
      // game when every indexed game has its own (contract §5).
      if (stages.length != indexed.length) {
        return <String, _GameIndex?>{for (final game in games) game.gameId: null};
      }
      return <String, _GameIndex?>{
        for (final entry in indexById.entries)
          entry.key: entry.value == null
              ? null
              : (stage: 0, set: 0, game: entry.value!.stage),
      };
    }
    final claimed = indexed.map((index) => (index.set, index.game)).toSet();
    if (claimed.length != indexed.length) {
      return <String, _GameIndex?>{for (final game in games) game.gameId: null};
    }
    return indexById;
  }

  /// Game numbers from the `[Round "A.B"]` tags of one match (contract §5):
  /// A when it varies across the match's games (2026 Turkish Championship
  /// `1.8`, `2.8`, `3.2` ... `7.1`), B when A is the same for all of them
  /// (chess.com match files: Speed Chess Championship `04.01` ... `04.21`,
  /// Women's SCC `2.1` ... `2.14`). Empty when the tags do not number every
  /// tagged game once (fewer than two, or a number claimed twice).
  static Map<String, int> roundTagGameNumbers(List<GamesTourModel> games) {
    final parts = <String, ({int a, int? b})>{};
    for (final game in games) {
      final pgn = game.pgn;
      if (pgn == null || pgn.isEmpty) continue;
      final head = pgn.length > 4096 ? pgn.substring(0, 4096) : pgn;
      final value = _pgnRoundTagPattern.firstMatch(head)?.group(1)?.trim();
      final pieces = (value ?? '').split('.');
      final a = int.tryParse(pieces.first.trim());
      if (a == null) continue;
      parts[game.gameId] = (
        a: a,
        b: pieces.length == 2 ? int.tryParse(pieces[1].trim()) : null,
      );
    }
    if (parts.length < 2) return const <String, int>{};
    final firstParts = parts.values.map((part) => part.a).toSet();
    final Map<String, int> numbers;
    if (firstParts.length > 1) {
      numbers = {for (final entry in parts.entries) entry.key: entry.value.a};
    } else {
      if (parts.values.any((part) => part.b == null)) {
        return const <String, int>{};
      }
      numbers = {for (final entry in parts.entries) entry.key: entry.value.b!};
    }
    if (numbers.values.toSet().length != numbers.length) {
      return const <String, int>{};
    }
    return numbers;
  }

  static final RegExp _pgnRoundTagPattern = RegExp(
    r'^\s*\[Round\s+"([^"]*)"\s*\]',
    multiLine: true,
  );

  /// Whether a match-play game has been started: a move exists. A 0-move
  /// shell is not started, whatever its `*` status says.
  static bool matchPlayGameHasMoves(GamesTourModel game) {
    if (game.hasStarted) return true;
    final board = game.fen?.trim().split(RegExp(r'\s+')).first;
    return board != null &&
        board.isNotEmpty &&
        board != 'rnbqkbnr/pppppppp/8/8/8/8/PPPPPPPP/RNBQKBNR';
  }

  /// A match-play game is live only once it has a move and is not finished.
  static bool isMatchPlayGameLive(GamesTourModel game) =>
      !game.effectiveGameStatus.isFinished && matchPlayGameHasMoves(game);

  /// Whether a board of a legacy knockout has been played. The live feed
  /// can report the first move before the Games list refreshes its row.
  static bool knockoutGameStarted(
    GamesTourModel game, {
    Set<String> inPlayGameIds = const {},
  }) =>
      game.effectiveGameStatus.isFinished ||
      _hasKnockoutMove(game, inPlayGameIds: inPlayGameIds);

  /// A knockout board in play: started and not finished.
  static bool isKnockoutGameLive(
    GamesTourModel game, {
    Set<String> inPlayGameIds = const {},
  }) =>
      !game.effectiveGameStatus.isFinished &&
      _hasKnockoutMove(game, inPlayGameIds: inPlayGameIds);

  static bool _hasKnockoutMove(
    GamesTourModel game, {
    required Set<String> inPlayGameIds,
  }) {
    if (inPlayGameIds.contains(game.gameId) || matchPlayGameHasMoves(game)) {
      return true;
    }
    // fromGame uses the scheduled day when the feed has no last_move_time.
    final moved = game.lastMoveTime;
    return moved != null && moved != game.gameDay && moved != game.dateStart;
  }

  /// Total chronological order of one match's games (game 1 first).
  ///
  /// When every game carries a trusted PGN game index, that index decides,
  /// then `board_nr` ascending, then game id. Lean rows defer the PGN of
  /// finished games, so with any index missing the order falls back to what
  /// a match guarantees: games are played one after another, so finished
  /// games come first (by index when all of them have one, else by last move
  /// time), then the game in play, then the unplayed shells (by index, else
  /// `board_nr`). Every tier ends on `board_nr` then game id, so the order is
  /// total and never depends on the input order. Indexes that disagree on
  /// the stage, or claim one game twice, are round.board tags and are not
  /// used at all.
  static List<GamesTourModel> orderMatchPlayGamesChronologically(
    List<GamesTourModel> games,
  ) {
    if (games.length < 2) return games.toList();
    final indexById = _trustedGameIndexes(games);
    int byIndex(GamesTourModel a, GamesTourModel b) {
      final aIndex = indexById[a.gameId]!;
      final bIndex = indexById[b.gameId]!;
      final bySet = aIndex.set.compareTo(bIndex.set);
      return bySet != 0 ? bySet : aIndex.game.compareTo(bIndex.game);
    }

    bool allIndexed(Iterable<GamesTourModel> list) =>
        list.every((game) => indexById[game.gameId] != null);

    if (allIndexed(games)) {
      return games.toList()..sort((a, b) {
        final index = byIndex(a, b);
        return index != 0 ? index : _compareBoardThenId(a, b);
      });
    }

    final finished = <GamesTourModel>[];
    final live = <GamesTourModel>[];
    final unstarted = <GamesTourModel>[];
    for (final game in games) {
      if (game.effectiveGameStatus.isFinished) {
        finished.add(game);
      } else if (matchPlayGameHasMoves(game)) {
        live.add(game);
      } else {
        unstarted.add(game);
      }
    }

    void sortTier(
      List<GamesTourModel> tier, {
      bool byLastMoveTime = false,
    }) {
      final indexed = allIndexed(tier);
      tier.sort((a, b) {
        if (indexed) {
          final index = byIndex(a, b);
          if (index != 0) return index;
        } else if (byLastMoveTime) {
          final aTime = a.lastMoveTime;
          final bTime = b.lastMoveTime;
          if (aTime != null && bTime != null) {
            final byTime = aTime.compareTo(bTime);
            if (byTime != 0) return byTime;
          } else if (aTime != null) {
            return -1;
          } else if (bTime != null) {
            return 1;
          }
        }
        return _compareBoardThenId(a, b);
      });
    }

    sortTier(finished, byLastMoveTime: true);
    sortTier(live);
    sortTier(unstarted);
    return [...finished, ...live, ...unstarted];
  }

  /// Display order inside one match-play match: the game in play first, then
  /// finished games newest first, then unplayed shells in game order.
  /// [chronologicalGames] must come from [orderMatchPlayGamesChronologically].
  static List<GamesTourModel> orderMatchPlayGamesForDisplay(
    List<GamesTourModel> chronologicalGames,
  ) {
    final live = <GamesTourModel>[];
    final finished = <GamesTourModel>[];
    final unstarted = <GamesTourModel>[];
    for (final game in chronologicalGames) {
      if (game.effectiveGameStatus.isFinished) {
        finished.add(game);
      } else if (matchPlayGameHasMoves(game)) {
        live.add(game);
      } else {
        unstarted.add(game);
      }
    }
    return [...live.reversed, ...finished.reversed, ...unstarted];
  }

  /// Per game id, whether the match's side A plays White in that game.
  ///
  /// Side A is White of the match's first game ([chronologicalGames] must
  /// come from [orderMatchPlayGamesChronologically]): game 1 belongs to the
  /// higher seed. Players are matched by FIDE id first, then by name. A stays
  /// on the left of every card, the top of the header and the bottom of every
  /// board, whatever the score.
  static Map<String, bool> matchPlayAnchorIsWhiteByGameId(
    List<GamesTourModel> chronologicalGames,
  ) {
    if (chronologicalGames.isEmpty) return const <String, bool>{};
    final identities = _ParticipantIdentityRegistry(chronologicalGames);
    final anchorId = identities.idFor(chronologicalGames.first.whitePlayer);
    return <String, bool>{
      for (final game in chronologicalGames)
        game.gameId:
            anchorId == null || identities.idFor(game.blackPlayer) != anchorId,
    };
  }

  /// When a match-play match was last played: the latest last-move time of
  /// its started or finished games, and the `starts_at` of any source round
  /// that holds this match alone ([ownRoundStartsById], keyed by source round
  /// id). Bulk-imported finished games carry only their game day (midnight),
  /// so a round of its own is the one precise time two matches of one day
  /// can be told apart by (Women's Speed Chess Championship). Null for a
  /// match whose games are all unplayed shells, which never borrow a
  /// scheduled start.
  static DateTime? matchPlayRecency(
    Iterable<GamesTourModel> games, {
    Map<String, DateTime?> ownRoundStartsById = const <String, DateTime?>{},
  }) {
    DateTime? latest;
    void consider(DateTime? candidate) {
      if (candidate == null) return;
      final current = latest;
      if (current == null || candidate.isAfter(current)) latest = candidate;
    }

    var played = false;
    for (final game in games) {
      if (!game.effectiveGameStatus.isFinished &&
          !matchPlayGameHasMoves(game)) {
        continue;
      }
      played = true;
      consider(game.lastMoveTime);
    }
    if (!played) return null;
    for (final game in games) {
      consider(ownRoundStartsById[game.roundId]);
    }
    return latest;
  }

  /// Match order for a match-play stage: matches with a game in play first,
  /// in bracket order (two matches played at once must not swap places on
  /// every move); then matches that have been played, most recent activity
  /// first; then matches not started yet in bracket order. Bracket order is
  /// the board of the match's first game, then the scheduled start of a
  /// round of its own, then the match key. Values must be chronological
  /// match game lists.
  ///
  /// [matchPlayKeys] names the match-play matches when a stage mixes them
  /// with legacy ones (null: every match). A legacy match keeps its legacy
  /// reading: any unfinished board makes it live, and [legacyRecency] dates
  /// it.
  static Map<String, List<GamesTourModel>> orderMatchPlayMatches(
    Map<String, List<GamesTourModel>> chronologicalMatches, {
    Map<String, DateTime?> ownRoundStartsById = const <String, DateTime?>{},
    Map<String, DateTime?> scheduledStartsByMatchKey = const {},
    Set<String>? matchPlayKeys,
    DateTime? Function(List<GamesTourModel> games)? legacyRecency,
  }) {
    if (chronologicalMatches.length <= 1) return chronologicalMatches;
    final keys = chronologicalMatches.keys.toList();
    final tierByKey = <String, int>{};
    final recency = <String, DateTime?>{};
    final bracketBoard = <String, int>{};
    final scheduledAt = <String, DateTime?>{};
    for (final key in keys) {
      final games = chronologicalMatches[key]!;
      final isMatchPlay = matchPlayKeys?.contains(key) ?? true;
      if (isMatchPlay) {
        tierByKey[key] =
            games.any(isMatchPlayGameLive)
                ? 0
                : games.any(
                  (game) =>
                      game.effectiveGameStatus.isFinished ||
                      matchPlayGameHasMoves(game),
                )
                ? 1
                : 2;
        recency[key] = matchPlayRecency(
          games,
          ownRoundStartsById: ownRoundStartsById,
        );
      } else {
        // A 0-move board published ahead of its day is not play.
        tierByKey[key] = games.any(isKnockoutGameLive) ? 0 : 1;
        recency[key] = legacyRecency?.call(games);
      }
      bracketBoard[key] =
          games.isEmpty ? _noBoard : (games.first.boardNr ?? _noBoard);
      DateTime? scheduled;
      for (final game in games) {
        final start = ownRoundStartsById[game.roundId];
        if (start != null && (scheduled == null || start.isBefore(scheduled))) {
          scheduled = start;
        }
      }
      scheduledAt[key] = scheduled;
    }
    int byBracket(String a, String b) {
      final byBoard = bracketBoard[a]!.compareTo(bracketBoard[b]!);
      if (byBoard != 0) return byBoard;
      final aScheduled = scheduledAt[a];
      final bScheduled = scheduledAt[b];
      if (aScheduled != null && bScheduled != null) {
        final byScheduled = aScheduled.compareTo(bScheduled);
        if (byScheduled != 0) return byScheduled;
      } else if (aScheduled != null) {
        return -1;
      } else if (bScheduled != null) {
        return 1;
      }
      return a.compareTo(b);
    }

    keys.sort((a, b) {
      final aTier = tierByKey[a]!;
      final bTier = tierByKey[b]!;
      if (aTier != bTier) return aTier.compareTo(bTier);
      if (aTier == 2) {
        final aStart = scheduledStartsByMatchKey[a];
        final bStart = scheduledStartsByMatchKey[b];
        if (aStart != null && bStart != null) {
          final order = aStart.compareTo(bStart);
          if (order != 0) return order;
        } else if (aStart != null) {
          return -1;
        } else if (bStart != null) {
          return 1;
        }
      }
      if (aTier == 1) {
        final aTime = recency[a];
        final bTime = recency[b];
        if (aTime != null && bTime != null) {
          final byTime = bTime.compareTo(aTime);
          if (byTime != 0) return byTime;
        } else if (aTime != null) {
          return -1;
        } else if (bTime != null) {
          return 1;
        }
      }
      return byBracket(a, b);
    });
    return <String, List<GamesTourModel>>{
      for (final key in keys) key: chronologicalMatches[key]!,
    };
  }

  static const int _noBoard = 0x7fffffff;

  static int _compareBoardThenId(GamesTourModel a, GamesTourModel b) {
    final byBoard = (a.boardNr ?? _noBoard).compareTo(b.boardNr ?? _noBoard);
    return byBoard != 0 ? byBoard : a.gameId.compareTo(b.gameId);
  }

  /// Whether one source round holds two or more games that are all the same
  /// pairing, i.e. an open-ended head-to-head that keeps appending games.
  ///
  /// Dubov vs BulletGrandpa (2026-11-07) put all 100 games into one round,
  /// board 1..100 in play order; "play until someone leads by two" matches
  /// have the same shape. Such a round is not a knockout, so
  /// [hasRepeatedMatchupInSingleSourceRound] skips it and the live game sank
  /// to the bottom. A Swiss, round-robin or team round always has several
  /// pairings, so this never matches them.
  static bool isSinglePairingAppendRound(List<GamesTourModel> games) {
    if (games.length < 2) return false;
    if (games.map((game) => game.roundId).toSet().length != 1) return false;

    final matches = groupByMatches(games);
    return matches.length == 1 && matches.values.single.length == games.length;
  }

  /// Detects if this is a 1v1 match format event (e.g., "12-game Match").
  ///
  /// Returns true when the tour format string contains "match"
  /// (case-insensitive) AND there are exactly 2 unique players.
  static bool isMatchFormat(String? formatString, List<GamesTourModel> games) {
    if (formatString == null || formatString.isEmpty || games.isEmpty) {
      return false;
    }

    if (!formatString.toLowerCase().contains('match')) return false;

    final identities = _ParticipantIdentityRegistry(games);
    // Count unique players
    final players = <String>{};
    for (final game in games) {
      final whiteId = identities.idFor(game.whitePlayer);
      final blackId = identities.idFor(game.blackPlayer);
      if (whiteId == null || blackId == null) continue;
      players.add(whiteId);
      players.add(blackId);
      if (players.length > 2) return false; // early exit
    }

    return players.length == 2;
  }

  /// Detects if games follow a knockout match format
  ///
  /// A knockout match format is identified by:
  /// 1. Multiple games between the same player pairs
  /// 2. Round slugs following patterns like "game-1", "game-2", "tiebreak-*"
  /// 3. Sequential games (game-1, game-2, etc.) for same players
  static bool isKnockoutMatchFormat(List<GamesTourModel> games) {
    if (games.length < 4) return false; // Need at least 2 matches of 2 games

    // Check for game-N pattern in round slugs
    final gamePatternCount =
        games.where((g) {
          final slug = g.roundSlug?.toLowerCase() ?? '';
          return RegExp(r'game-\d+').hasMatch(slug);
        }).length;

    // Check for tiebreak pattern
    final tiebreakPatternCount =
        games.where((g) {
          final slug = g.roundSlug?.toLowerCase() ?? '';
          return slug.contains('tiebreak');
        }).length;

    // If more than 30% of games follow these patterns, likely a knockout format
    final patternRatio =
        (gamePatternCount + tiebreakPatternCount) / games.length;
    if (patternRatio < 0.3) return false;

    // Check for repeated player matchups
    final matchups = <String, int>{};
    final identities = _ParticipantIdentityRegistry(games);
    for (final game in games) {
      final key = _getMatchupKey(
        game.whitePlayer,
        game.blackPlayer,
        identities,
      );
      if (key == null) continue;
      matchups[key] = (matchups[key] ?? 0) + 1;
    }

    // A single unique matchup means a 1v1 match (e.g., World Championship,
    // Gurel vs Van Foreest), NOT a knockout bracket. Knockouts require
    // multiple distinct matchups (e.g., Player A vs B, Player C vs D).
    if (matchups.length <= 1) return false;

    // Count matchups with 2+ games (actual matches)
    final multiGameMatchups =
        matchups.values.where((count) => count >= 2).length;
    final matchupRatio = multiGameMatchups / matchups.length;

    // If more than 50% of matchups have multiple games, it's a knockout format
    return matchupRatio > 0.5;
  }

  /// Groups games by matches (same player pairs) within the SAME round
  /// This ensures matches from different rounds (e.g., Round 1 vs Round 2) are separate
  /// Returns a map of match key -> list of games in that match
  static Map<String, List<GamesTourModel>> groupByMatches(
    List<GamesTourModel> games,
  ) {
    final matches = <String, List<GamesTourModel>>{};
    final identities = _ParticipantIdentityRegistry(games);

    for (final game in games) {
      final key = _getMatchupKey(
        game.whitePlayer,
        game.blackPlayer,
        identities,
      );
      if (key == null) continue;
      matches.putIfAbsent(key, () => []).add(game);
    }

    for (final matchGames in matches.values) {
      _sortMatchGamesInOrder(matchGames);
    }

    return matches;
  }

  /// A match's games in game order: by `[Round]` game number when the tags
  /// number them (contract §5), else by round slug (game-1, game-2,
  /// tiebreak-1, etc.).
  static void _sortMatchGamesInOrder(List<GamesTourModel> matchGames) {
    final numbers = roundTagGameNumbers(matchGames);
    matchGames.sort((a, b) {
      final aNumber = numbers[a.gameId];
      final bNumber = numbers[b.gameId];
      if (aNumber != null && bNumber != null && aNumber != bNumber) {
        return aNumber.compareTo(bNumber);
      }
      return _compareRoundSlugs(a.roundSlug, b.roundSlug);
    });
  }

  /// Groups games by MATCHES first (same player pairs across ALL rounds/games)
  /// This is the correct structure for knockout tournaments where:
  /// - Adams vs Alrehaili play Game 1 (round_id: t8DzIZPc)
  /// - Same match Game 2 (round_id: NUcmLDqC)
  /// - Same match Tiebreaks (round_id: xyz)
  /// Returns a map of match key -> all games in that match (across all rounds)
  static Map<String, List<GamesTourModel>> groupByMatchesAcrossAllRounds(
    List<GamesTourModel> allGames,
  ) {
    final matches = <String, List<GamesTourModel>>{};
    final identities = _ParticipantIdentityRegistry(allGames);

    for (final game in allGames) {
      final key = _getMatchupKey(
        game.whitePlayer,
        game.blackPlayer,
        identities,
      );
      if (key == null) continue;
      matches.putIfAbsent(key, () => []).add(game);
    }

    for (final matchGames in matches.values) {
      _sortMatchGamesInOrder(matchGames);
    }

    return matches;
  }

  /// Display order for one matchup's boards: the board in play first, then
  /// finished boards latest-played first, then boards not started yet in
  /// game order (the next one first).
  ///
  /// A board is in play only once it was started ([isKnockoutGameLive]).
  /// Organizers publish every round of a stage up front as 0-move `*`
  /// boards (Total Chess: Games 1-14 on day one), each row dated; counting
  /// those as live put the next game left of the game being played in the
  /// board grid, and the finished games under all of them.
  ///
  /// Board numbers do not exist in a knockout (the same two players meet
  /// again and again) and on matchup-labeled feeds every game shares one
  /// round slug, so the chronological slug sort ties everywhere. Finished
  /// boards follow actual play time, with the chronological slug order
  /// reversed as the undated fallback, descending append board number when
  /// source metadata ties, and gameId keeping the order total.
  static List<GamesTourModel> orderMatchGamesLatestFirst(
    List<GamesTourModel> games, {
    Set<String> inPlayGameIds = const {},
  }) {
    if (games.length < 2) return games;
    // `[Round]` game numbers, when the tags number this match's games: they
    // order played games before any move time does (the feed's move times
    // are the minute it read the file).
    final tagNumbers = roundTagGameNumbers(games);
    // Resolved once per game instead of once per comparison.
    final sortKeyByGameId = <String, ({int tier, DateTime? playedAt})>{
      for (final game in games)
        game.gameId: (
          tier: game.effectiveGameStatus.isFinished
              ? 1
              : _hasKnockoutMove(game, inPlayGameIds: inPlayGameIds)
              ? 0
              : 2,
          playedAt: game.lastMoveTime ?? game.bucketDate,
        ),
    };
    return games.toList()..sort((a, b) {
      final aKey = sortKeyByGameId[a.gameId]!;
      final bKey = sortKeyByGameId[b.gameId]!;
      if (aKey.tier != bKey.tier) return aKey.tier.compareTo(bKey.tier);
      if (aKey.tier == 2) {
        // Not started: game order, the next game first.
        final bySlug = _compareRoundSlugs(a.roundSlug, b.roundSlug);
        if (bySlug != 0) return bySlug;
        return _compareBoardThenId(a, b);
      }
      final aNumber = tagNumbers[a.gameId];
      final bNumber = tagNumbers[b.gameId];
      if (aNumber != null && bNumber != null && aNumber != bNumber) {
        return bNumber.compareTo(aNumber);
      }
      final aPlayedAt = aKey.playedAt;
      final bPlayedAt = bKey.playedAt;
      if (aPlayedAt != null && bPlayedAt != null) {
        final byPlayedAt = bPlayedAt.compareTo(aPlayedAt);
        if (byPlayedAt != 0) return byPlayedAt;
      } else if (aPlayedAt != null) {
        return -1;
      } else if (bPlayedAt != null) {
        return 1;
      }
      final bySlug = _compareRoundSlugs(b.roundSlug, a.roundSlug);
      if (bySlug != 0) return bySlug;
      // Some live-PGN feeds stamp every game in a round with the same sync
      // time and round slug. In those feeds board_nr is the only authoritative
      // append sequence: a higher number is a newer decider.
      final aBoard = a.boardNr;
      final bBoard = b.boardNr;
      if (aBoard != null && bBoard != null) {
        final byBoard = bBoard.compareTo(aBoard);
        if (byBoard != 0) return byBoard;
      } else if (aBoard != null) {
        return -1;
      } else if (bBoard != null) {
        return 1;
      }
      return a.gameId.compareTo(b.gameId);
    });
  }

  /// Extracts the tournament round name from tour name
  /// Examples:
  /// - "FIDE World Cup 2025 | Quarterfinals" → "Quarterfinals"
  /// - "Tournament Name | Round 1" → "Round 1"
  /// - "Tournament Name | Semifinals" → "Semifinals"
  /// - "Tournament Name" → "Round 1" (default if no separator found)
  static String extractTournamentRoundName(String tourName) {
    // Look for pipe separator
    if (tourName.contains('|')) {
      final parts = tourName.split('|');
      if (parts.length >= 2) {
        // Return the part after the last pipe, trimmed
        return parts.last.trim();
      }
    }

    // Check if the tour name itself contains round indicators
    final roundMatch = RegExp(
      r'round\s+(\d+)',
      caseSensitive: false,
    ).firstMatch(tourName);
    if (roundMatch != null) {
      return 'Round ${roundMatch.group(1)}';
    }

    // Check for common stage names in the tour name
    final lowerName = tourName.toLowerCase();
    if (lowerName.contains('final') && !lowerName.contains('semifinal')) {
      return 'Finals';
    } else if (lowerName.contains('semifinal')) {
      return 'Semifinals';
    } else if (lowerName.contains('quarterfinal')) {
      return 'Quarterfinals';
    }

    // Default fallback
    return 'Round 1';
  }

  /// Determines the actual tournament round/stage for a match
  /// (e.g., "Round 1", "Quarterfinals", "Semifinals", "Finals")
  /// Currently extracts from roundId, but could be enhanced to detect stage from number of players
  static String getTournamentStage(List<GamesTourModel> matchGames) {
    if (matchGames.isEmpty) return 'Unknown';

    // Try to extract round number from first game's roundId
    final firstGame = matchGames.first;
    final roundId = firstGame.roundId;

    // Check if there's a round number in the roundId
    final match = RegExp(
      r'round[\s-]*(\d+)',
      caseSensitive: false,
    ).firstMatch(roundId);
    if (match != null) {
      return 'Round ${match.group(1)}';
    }

    // Default: return "Round 1" for simplicity
    return 'Round 1';
  }

  /// Creates a match header model for displaying match information
  static MatchHeaderModel createMatchHeader(
    String matchKey,
    List<GamesTourModel> matchGames, {
    DateTime? playedAt,
    Map<String, List<TournamentPlayer>> sourceStandingsByTourId = const {},
    bool isMatchPlay = false,
  }) {
    if (matchGames.isEmpty) {
      throw ArgumentError('Match must have at least one game');
    }

    final matchTourIds = matchGames.map((game) => game.tourId).toSet();
    final hasDailySets =
        matchTourIds.length == 1 &&
        _totalChessKnockoutTourIds.contains(matchTourIds.single);
    final firstGame = hasDailySets
        ? matchGames.reduce((first, game) {
            final firstSlot = _totalChessSlot(first.roundSlug);
            final nextSlot = _totalChessSlot(game.roundSlug);
            return nextSlot != null &&
                    (firstSlot == null || nextSlot < firstSlot)
                ? game
                : first;
          })
        : matchGames.first;
    final player1 = firstGame.whitePlayer.name;
    final player2 = firstGame.blackPlayer.name;
    final setScores = hasDailySets
        ? _totalChessSetScores(matchGames, firstGame.whitePlayer)
        : null;
    var score = setScores == null
        ? _calculateMatchScore(matchGames)
        : (
            player1Score: setScores.lastOrNull?.player1Score ?? 0.0,
            player2Score: setScores.lastOrNull?.player2Score ?? 0.0,
          );
    final sourceStandings = !hasDailySets && matchTourIds.length == 1
        ? sourceStandingsByTourId[matchTourIds.single]
        : null;
    if (sourceStandings != null && sourceStandings.isNotEmpty) {
      final officialScore = resolveOfficialMatchScoreFromStandings(
        standings: sourceStandings,
        firstName: player1,
        firstFideId: firstGame.whitePlayer.fideId,
        secondName: player2,
        secondFideId: firstGame.blackPlayer.fideId,
        completedGames:
            matchGames
                .where((game) => game.effectiveGameStatus.isFinished)
                .length,
      );
      if (officialScore != null) {
        score = (
          player1Score: officialScore.first,
          player2Score: officialScore.second,
        );
      }
    }

    // Extract base round name (e.g., "Round 1" from "game-1")
    final roundName = _extractBaseRoundName(matchGames);

    return MatchHeaderModel(
      matchKey: matchKey,
      player1: player1,
      player2: player2,
      player1Score: score.player1Score,
      player2Score: score.player2Score,
      setScores: setScores,
      games: matchGames,
      roundName: roundName,
      isComplete: _isMatchComplete(matchGames),
      playedAt: playedAt,
      isMatchPlay: isMatchPlay,
    );
  }

  static const _totalChessKnockoutTourIds = {'qEXour3L', '6PTzCQFL'};
  static final _totalChessGameSlug = RegExp(
    r'^game-(\d+)(?:-(?:blitz|rapid|fast-classic))?$',
  );

  // Source round slugs carry the slot even when a PGN copied its Round or
  // Date header from another game. These two tours use the same schedule.
  static int? _totalChessSlot(String? slug) {
    if (slug == null) return null;
    if (slug == 'armageddon') return 15;
    final slot = int.tryParse(
      _totalChessGameSlug.firstMatch(slug)?.group(1) ?? '',
    );
    return slot != null && slot >= 1 && slot <= 14 ? slot : null;
  }

  static List<MatchSetScore> _totalChessSetScores(
    List<GamesTourModel> games,
    PlayerCard player1,
  ) {
    final identities = _ParticipantIdentityRegistry(games);
    final player1Id = identities.idFor(player1);
    final scores = <int, ({double player1, double player2})>{};
    for (final game in games) {
      final slot = _totalChessSlot(game.roundSlug);
      if (slot == null) continue;
      final set = (slot - 1) ~/ 7 + 1;
      final gameOfDay = (slot - 1) % 7 + 1;
      final weight = gameOfDay <= 4
          ? 1.0
          : gameOfDay <= 6
          ? 4.0
          : 8.0;

      // Only the recorded result awards points. A scheduled shell awards
      // nothing and can become a visible 0–0 once its first move arrives.
      final status = game.gameStatus;
      if (!game.isDoubleForfeit &&
          !status.isFinished &&
          !knockoutGameStarted(game)) {
        continue;
      }
      final previous = scores[set] ?? (player1: 0.0, player2: 0.0);
      // Black advances on an Armageddon draw. The board keeps its PGN draw.
      final drawOdds = set == 3 && status == GameStatus.draw;
      final white = drawOdds
          ? 0.0
          : standardResultValueForSide(status, isWhite: true);
      final black = drawOdds
          ? 1.0
          : standardResultValueForSide(status, isWhite: false);
      if (game.isDoubleForfeit || white == null || black == null) {
        scores[set] = previous;
        continue;
      }
      final stampWhite = game.whitePlayer.customPoints;
      final stampBlack = game.blackPlayer.customPoints;
      final hasScoringStamp =
          set <= 2 &&
          stampWhite != null &&
          stampBlack != null &&
          stampWhite >= 0 &&
          stampBlack >= 0 &&
          stampWhite + stampBlack == weight &&
          stampWhite.compareTo(stampBlack) == white.compareTo(black);
      final whitePoints = hasScoringStamp ? stampWhite : white * weight;
      final blackPoints = hasScoringStamp ? stampBlack : black * weight;
      final player1IsWhite = identities.idFor(game.whitePlayer) == player1Id;
      scores[set] = (
        player1:
            previous.player1 + (player1IsWhite ? whitePoints : blackPoints),
        player2:
            previous.player2 + (player1IsWhite ? blackPoints : whitePoints),
      );
    }
    return [
      for (final set in [1, 2, 3])
        if (scores[set] case final score?)
          MatchSetScore(
            label: set == 3 ? 'Armageddon' : 'Day $set',
            player1Score: score.player1,
            player2Score: score.player2,
          ),
    ];
  }

  /// Formats round slug for display
  /// Examples:
  /// - "game-1" -> "Game 1"
  /// - "game-2" -> "Game 2"
  /// - "tiebreak-1-rapid-1" -> "Tiebreak 1 - Rapid 1"
  /// - "tiebreak-2-blitz-1" -> "Tiebreak 2 - Blitz 1"
  static String formatRoundSlug(String? slug) {
    if (slug == null || slug.isEmpty) return '';

    final lower = slug.toLowerCase();

    // Handle standard game format
    if (lower.startsWith('game-')) {
      final num = lower.replaceAll('game-', '');
      return 'Game $num';
    }

    // Handle tiebreak formats
    if (lower.contains('tiebreak')) {
      // Extract tiebreak number and type
      final tiebreakMatch = RegExp(r'tiebreak-(\d+)').firstMatch(lower);
      final rapidMatch = RegExp(r'rapid-(\d+)').firstMatch(lower);
      final blitzMatch = RegExp(r'blitz-(\d+)').firstMatch(lower);
      final armageddonMatch = RegExp(r'armageddon').hasMatch(lower);

      final parts = <String>[];

      if (tiebreakMatch != null) {
        final tbNum = tiebreakMatch.group(1);
        parts.add('Tiebreak $tbNum');
      } else {
        parts.add('Tiebreak');
      }

      if (rapidMatch != null) {
        parts.add('Rapid ${rapidMatch.group(1)}');
      } else if (blitzMatch != null) {
        parts.add('Blitz ${blitzMatch.group(1)}');
      } else if (armageddonMatch) {
        parts.add('Armageddon');
      }

      return parts.join(' - ');
    }

    // Fallback: capitalize first letter of each word
    return slug
        .split(RegExp(r'[-_\s]'))
        .where((s) => s.isNotEmpty)
        .map((s) => s[0].toUpperCase() + s.substring(1))
        .join(' ');
  }

  /// Groups matches by their base round (e.g., all "game-1" matches together)
  static Map<String, List<MatchHeaderModel>> groupMatchesByRound(
    List<MatchHeaderModel> matches,
  ) {
    final grouped = <String, List<MatchHeaderModel>>{};

    for (final match in matches) {
      grouped.putIfAbsent(match.roundName, () => []).add(match);
    }

    return grouped;
  }

  // Private helper methods

  static String? _getMatchupKey(
    PlayerCard player1,
    PlayerCard player2,
    _ParticipantIdentityRegistry identities,
  ) {
    final player1Id = identities.idFor(player1);
    final player2Id = identities.idFor(player2);
    if (player1Id == null || player2Id == null) return null;
    final sorted = [player1Id, player2Id]..sort();
    return '${sorted[0]}|${sorted[1]}';
  }

  static int _compareRoundSlugs(String? a, String? b) {
    if (a == null && b == null) return 0;
    if (a == null) return 1;
    if (b == null) return -1;

    // Extract numbers and types for sorting
    final aInfo = _parseRoundSlugInfo(a);
    final bInfo = _parseRoundSlugInfo(b);

    // First compare by type priority (game < tiebreak)
    if (aInfo.typePriority != bInfo.typePriority) {
      return aInfo.typePriority.compareTo(bInfo.typePriority);
    }

    // Then compare by main number
    if (aInfo.mainNumber != bInfo.mainNumber) {
      return aInfo.mainNumber.compareTo(bInfo.mainNumber);
    }

    // Then compare by sub number
    return aInfo.subNumber.compareTo(bInfo.subNumber);
  }

  static _RoundSlugInfo _parseRoundSlugInfo(String slug) {
    final lower = slug.toLowerCase();

    // Check if it's a regular game
    if (lower.startsWith('game-')) {
      final num = int.tryParse(lower.replaceAll('game-', '')) ?? 0;
      return _RoundSlugInfo(typePriority: 0, mainNumber: num, subNumber: 0);
    }

    // Check if it's a tiebreak
    if (lower.contains('tiebreak')) {
      final tiebreakMatch = RegExp(r'tiebreak-(\d+)').firstMatch(lower);
      final rapidMatch = RegExp(r'rapid-(\d+)').firstMatch(lower);
      final blitzMatch = RegExp(r'blitz-(\d+)').firstMatch(lower);

      final tiebreakNum = int.tryParse(tiebreakMatch?.group(1) ?? '1') ?? 1;
      final subNum =
          int.tryParse(rapidMatch?.group(1) ?? blitzMatch?.group(1) ?? '1') ??
          1;

      // Priority: 10 for rapid, 20 for blitz, 30 for armageddon
      int typePriority = 10;
      if (blitzMatch != null) typePriority = 20;
      if (lower.contains('armageddon')) typePriority = 30;

      return _RoundSlugInfo(
        typePriority: typePriority + tiebreakNum,
        mainNumber: tiebreakNum,
        subNumber: subNum,
      );
    }

    // A stage-prefixed leg ("finals-game-2", "round-of-16-game-1") is the
    // same game N; a decider named in another language or style
    // ("finals-esitlik-bozma-maclar", "semifinals-playoff", "armageddon")
    // comes after every game of the match.
    final stageGame = RegExp(r'(?:^|-)game-(\d+)$').firstMatch(lower);
    if (stageGame != null) {
      return _RoundSlugInfo(
        typePriority: 0,
        mainNumber: int.parse(stageGame.group(1)!),
        subNumber: 0,
      );
    }
    if (RegExp(
      r'esitlik|playoff|play-off|armageddon|rapid|blitz|sudden-death',
    ).hasMatch(lower)) {
      return _RoundSlugInfo(
        typePriority: lower.contains('armageddon') ? 30 : 10,
        mainNumber: 0,
        subNumber: 0,
      );
    }

    // Fallback
    return _RoundSlugInfo(typePriority: 999, mainNumber: 0, subNumber: 0);
  }

  /// White's and Black's points of a finished game, as the match score
  /// counts them (the broadcast's custom points included). Null until the
  /// game has a result.
  static ({double white, double black})? gameResultPoints(GamesTourModel game) {
    final (double, double) standard;
    switch (game.effectiveGameStatus) {
      case GameStatus.whiteWins:
        standard = (1, 0);
      case GameStatus.blackWins:
        standard = (0, 1);
      case GameStatus.draw:
        standard = (0.5, 0.5);
      default:
        return null;
    }
    return aggregateBroadcastResultPoints(
      standardWhitePoints: standard.$1,
      standardBlackPoints: standard.$2,
      whiteCustomPoints: game.whitePlayer.customPoints,
      blackCustomPoints: game.blackPlayer.customPoints,
    );
  }

  static ({double player1Score, double player2Score}) _calculateMatchScore(
    List<GamesTourModel> games,
  ) {
    double player1Score = 0.0;
    double player2Score = 0.0;

    if (games.isEmpty) return (player1Score: 0.0, player2Score: 0.0);

    // Use first game to determine which player is player1 and player2
    final identities = _ParticipantIdentityRegistry(games);
    final player1Id = identities.idFor(games.first.whitePlayer);

    for (final game in games) {
      final isPlayer1White = identities.idFor(game.whitePlayer) == player1Id;
      final points = gameResultPoints(game);
      if (points == null) continue;
      if (isPlayer1White) {
        player1Score += points.white;
        player2Score += points.black;
      } else {
        player1Score += points.black;
        player2Score += points.white;
      }
    }

    return (player1Score: player1Score, player2Score: player2Score);
  }

  static String _extractBaseRoundName(List<GamesTourModel> games) {
    if (games.isEmpty) return 'Round';

    // Try to find the base round from the first game's round slug
    final firstSlug = games.first.roundSlug?.toLowerCase() ?? '';

    // If it's a "game-N" pattern, extract the round number
    if (firstSlug.startsWith('game-')) {
      return 'Round 1'; // All games in same knockout round are "Round 1"
    }

    // For tournaments with actual round numbers in roundId
    final roundId = games.first.roundId;
    final match = RegExp(
      r'round[\s-]*(\d+)',
      caseSensitive: false,
    ).firstMatch(roundId);
    if (match != null) {
      return 'Round ${match.group(1)}';
    }

    return 'Round 1';
  }

  static bool _isMatchComplete(List<GamesTourModel> games) {
    // A match is complete if all games are finished
    return games.every((g) => g.effectiveGameStatus.isFinished);
  }
}

typedef _GameIndex = ({int stage, int set, int game});

class _ParticipantIdentityRegistry {
  _ParticipantIdentityRegistry(Iterable<GamesTourModel> games) {
    final fideIdsByName = <String, Set<int>>{};
    for (final game in games) {
      for (final player in [game.whitePlayer, game.blackPlayer]) {
        final name = _normalizedPlayerName(player.name);
        final fideId = player.fideId;
        if (name.isEmpty || fideId == null || fideId <= 0) continue;
        fideIdsByName.putIfAbsent(name, () => <int>{}).add(fideId);
      }
    }
    for (final entry in fideIdsByName.entries) {
      if (entry.value.length == 1) {
        _fideIdByName[entry.key] = entry.value.single;
      }
    }
  }

  final Map<String, int> _fideIdByName = <String, int>{};

  String? idFor(PlayerCard player) {
    final name = _normalizedPlayerName(player.name);
    if (_isPlaceholderPlayerName(name)) return null;
    final fideId =
        (player.fideId != null && player.fideId! > 0)
            ? player.fideId
            : _fideIdByName[name];
    return fideId == null ? 'name:$name' : 'fide:$fideId';
  }
}

bool _isPlaceholderPlayerName(String name) {
  final normalized =
      name.toLowerCase().replaceAll(RegExp(r'[^a-z0-9?]+'), ' ').trim();
  return normalized.isEmpty ||
      normalized == '?' ||
      normalized == 'tbd' ||
      normalized == 'tba' ||
      normalized == 'unknown' ||
      normalized == 'unknown player' ||
      normalized == 'to be determined' ||
      normalized.startsWith('winner of ') ||
      normalized.startsWith('loser of ');
}

String _normalizedPlayerName(String name) =>
    name
        .trim()
        .replaceFirst(
          RegExp(
            r'^(?:(?:GM|IM|FM|CM|WGM|WIM|WFM|WCM|NM|WNM)\.?\s+)+',
            caseSensitive: false,
          ),
          '',
        )
        .toLowerCase()
        .replaceAll('’', "'")
        .replaceAll(RegExp(r'\s+'), ' ')
        .trim();

/// Information parsed from a round slug for sorting
class _RoundSlugInfo {
  final int typePriority;
  final int mainNumber;
  final int subNumber;

  _RoundSlugInfo({
    required this.typePriority,
    required this.mainNumber,
    required this.subNumber,
  });
}

/// Model representing a match header with player information and score
class MatchHeaderModel {
  final String matchKey;
  final String player1;
  final String player2;
  final double player1Score;
  final double player2Score;

  /// A match with independent sets has no single board-points total.
  final List<MatchSetScore>? setScores;
  final List<GamesTourModel> games;
  final String roundName;
  final bool isComplete;

  /// When this matchup was (or is scheduled to be) played — the same recency
  /// signal the collapsed-stage ordering sorts by, surfaced so the card makes
  /// the latest-first order verifiable at a glance.
  final DateTime? playedAt;

  /// Built for a match-play round ([KnockoutMatchDetector.isMatchPlayRound]):
  /// [player1] is side A and a 0-move shell never makes the match live.
  final bool isMatchPlay;

  const MatchHeaderModel({
    required this.matchKey,
    required this.player1,
    required this.player2,
    required this.player1Score,
    required this.player2Score,
    this.setScores,
    required this.games,
    required this.roundName,
    required this.isComplete,
    this.playedAt,
    this.isMatchPlay = false,
  });

  /// Whether the match is being played now: a started, unfinished board.
  /// A 0-move board published ahead of its day never lights a match, nor
  /// does an old board whose result was never entered.
  bool get hasLiveGame => games.any(
    (game) =>
        (isMatchPlay
            ? KnockoutMatchDetector.isMatchPlayGameLive(game)
            : KnockoutMatchDetector.isKnockoutGameLive(game)) &&
        GameFilterHelper.movedLately(game),
  );

  String get matchTitle => '$player1 vs $player2';

  String get scoreDisplay {
    final sets = setScores;
    if (sets != null) return sets.lastOrNull?.scoreDisplay ?? '–';
    return '$player1Score - $player2Score';
  }

  String get fullTitle => '$roundName: $matchTitle';
}

class MatchSetScore {
  const MatchSetScore({
    required this.label,
    required this.player1Score,
    required this.player2Score,
  });

  final String label;
  final double player1Score;
  final double player2Score;

  String get scoreDisplay =>
      '$label ${formatBroadcastScore(player1Score)}–${formatBroadcastScore(player2Score)}';
}
