import 'package:chessever2/repository/gamebase/search/gamebase_search_models.dart';
import 'package:chessever2/screens/tour_detail/games_tour/models/games_tour_model.dart';
import 'package:chessever2/utils/eco_openings.dart';
import 'package:flutter/foundation.dart';

/// Result filter options for chess games
enum GameResultFilter { all, whiteWins, blackWins, draw }

extension GameResultFilterX on GameResultFilter {
  String get displayText {
    switch (this) {
      case GameResultFilter.all:
        return 'All Results';
      case GameResultFilter.whiteWins:
        return '1-0';
      case GameResultFilter.blackWins:
        return '0-1';
      case GameResultFilter.draw:
        return '½-½';
    }
  }

  String? get statusValue {
    switch (this) {
      case GameResultFilter.all:
        return null;
      case GameResultFilter.whiteWins:
        return '1-0';
      case GameResultFilter.blackWins:
        return '0-1';
      case GameResultFilter.draw:
        return '1/2-1/2';
    }
  }

  bool matches(GameStatus status) {
    switch (this) {
      case GameResultFilter.all:
        return true;
      case GameResultFilter.whiteWins:
        return status == GameStatus.whiteWins;
      case GameResultFilter.blackWins:
        return status == GameStatus.blackWins;
      case GameResultFilter.draw:
        return status == GameStatus.draw;
    }
  }
}

/// Color filter options
enum GameColorFilter { all, white, black }

extension GameColorFilterX on GameColorFilter {
  String get displayText {
    switch (this) {
      case GameColorFilter.all:
        return 'All Colors';
      case GameColorFilter.white:
        return 'White';
      case GameColorFilter.black:
        return 'Black';
    }
  }
}

/// Desktop's short-game thresholds, available in Prepare's filter dialog.
enum GameFinishFilter {
  all('Any length', null),
  byMove25('By move 25', 25),
  byMove20('By move 20', 20),
  byMove15('By move 15', 15);

  const GameFinishFilter(this.displayText, this.maxMoveNumber);
  final String displayText;
  final int? maxMoveNumber;
}

/// Live/completed filter — filters games by ongoing vs finished state.
/// Mirrors the EventStatus filter from the event view, but applied to games.
enum GameLiveFilter { all, live, completed }

extension GameLiveFilterX on GameLiveFilter {
  String get displayText {
    switch (this) {
      case GameLiveFilter.all:
        return 'All Games';
      case GameLiveFilter.live:
        return 'Live';
      case GameLiveFilter.completed:
        return 'Completed';
    }
  }
}

/// Online vs OTB filter options
enum GameOnlineFilter { all, online, otb }

extension GameOnlineFilterX on GameOnlineFilter {
  String get displayText {
    switch (this) {
      case GameOnlineFilter.all:
        return 'All Formats';
      case GameOnlineFilter.online:
        return 'Online Only';
      case GameOnlineFilter.otb:
        return 'OTB Only';
    }
  }
}

/// Time control filter options
enum GameTimeControlFilter { all, rapid, blitz, classical }

extension GameTimeControlFilterX on GameTimeControlFilter {
  String get displayText {
    switch (this) {
      case GameTimeControlFilter.all:
        return 'All Time Controls';
      case GameTimeControlFilter.rapid:
        return 'Rapid';
      case GameTimeControlFilter.blitz:
        return 'Blitz';
      case GameTimeControlFilter.classical:
        return 'Classical';
    }
  }

  /// Asset path for time control icon (matches event card icons)
  String? get assetPath {
    switch (this) {
      case GameTimeControlFilter.all:
        return null; // No icon for "all"
      case GameTimeControlFilter.rapid:
        return 'assets/pngs/rapid.png';
      case GameTimeControlFilter.blitz:
        return 'assets/pngs/blitz.png';
      case GameTimeControlFilter.classical:
        return 'assets/pngs/classical.png';
    }
  }
}

/// Tournament type filter options
enum GameTournamentTypeFilter { all, roundRobin, swiss, knockout, team }

extension GameTournamentTypeFilterX on GameTournamentTypeFilter {
  String get displayText {
    switch (this) {
      case GameTournamentTypeFilter.all:
        return 'All Types';
      case GameTournamentTypeFilter.roundRobin:
        return 'Round Robin';
      case GameTournamentTypeFilter.swiss:
        return 'Swiss';
      case GameTournamentTypeFilter.knockout:
        return 'Knockout';
      case GameTournamentTypeFilter.team:
        return 'Team';
    }
  }
}

/// ECO opening filter - supports individual codes and safe family prefixes.
class GameEcoFilter {
  const GameEcoFilter({this.code}) : _union = null;
  GameEcoFilter._union(List<String> codes)
    : code = null,
      _union = List.unmodifiable(codes);

  final List<String>? _union;

  /// OR across existing opening selections; expand families only once so a
  /// game matched by both a family and a named variation is queried once.
  factory GameEcoFilter.anyOf(Iterable<GameEcoFilter> picks) {
    final codes = {for (final pick in picks) ...pick.exactEcoCodes}.toList()
      ..sort();
    return switch (codes.length) {
      0 => all,
      1 => GameEcoFilter(code: codes.single),
      _ => GameEcoFilter._union(codes),
    };
  }

  /// Existing single/family keys stay unchanged.
  String? get criteriaKey => _union?.join(',') ?? code;

  /// A specific ECO code (B90), a family ID/range (B9, D30-D42, or
  /// E6+E7+E8+E9), or null.
  final String? code;

  /// Factory for "all openings" filter
  static const GameEcoFilter all = GameEcoFilter();

  /// Gamebase stores `'?'` verbatim for games whose PGN carried no ECO —
  /// Chess960/Freestyle broadcasts above all, plus a chess24 residue of
  /// `[Variant "From Position"]` standard games. It is a real stored value, so
  /// it filters like any other code; it just has no code to display.
  static const String unknownEcoCode = '?';
  static const String unknownEcoLabel = 'Chess960 & unclassified';

  bool get isUnknownEco => code == unknownEcoCode;

  /// Create a filter for a specific ECO code. A persisted visible range is
  /// canonicalized to its stable family ID for backward-compatible equality.
  factory GameEcoFilter.forCode(String code) {
    final normalized = code.trim().toUpperCase().replaceAll('–', '-');
    return GameEcoFilter(
      code: EcoOpenings.getFamily(normalized)?.id ?? normalized,
    );
  }

  /// Create a bulk filter for a parent family backed by an exact prefix cover.
  /// Unknown ranges are rejected so a family can never over-select.
  factory GameEcoFilter.forFamily(String codePrefix) {
    final normalized = codePrefix.trim().toUpperCase().replaceAll('–', '-');
    final family = EcoOpenings.getFamily(normalized);
    assert(family != null, '$normalized is not a safe ECO family prefix');
    return GameEcoFilter(code: family?.id ?? normalized);
  }

  /// Whether this filter shows all openings
  bool get isAll => code == null && _union == null;

  bool get isFamily => EcoOpenings.getFamily(code) != null;

  /// Exact ECO prefixes represented by this filter. Single codes and the old
  /// one-decade families remain one-element lists; broad families safely use
  /// several prefixes with OR semantics.
  List<String> get ecoPrefixes {
    if (_union case final codes?) return codes;
    if (isAll) return const [];
    final family = EcoOpenings.getFamily(code);
    return family?.codePrefixes ?? [code!];
  }

  /// Every exact three-character ECO code represented by this selection.
  ///
  /// Supabase stores normalized ECO values (`B97`, not a longer opening
  /// string), so its query path can use equality / `IN` rather than `ILIKE`.
  /// That lets PostgreSQL use the ordinary B-tree ECO index for exact codes,
  /// full families, and irregular inclusive ranges alike.
  List<String> get exactEcoCodes {
    if (_union case final codes?) return codes;
    if (isAll) return const [];
    final family = EcoOpenings.getFamily(code);
    if (family == null) return [code!];

    final range = EcoCodeRange(start: family.rangeStart, end: family.rangeEnd);
    return List<String>.unmodifiable([
      for (var number = range.startNumber; number <= range.endNumber; number++)
        '${family.rangeStart[0]}${number.toString().padLeft(2, '0')}',
    ]);
  }

  bool get hasMultiplePrefixes => ecoPrefixes.length > 1;

  String? get openingName => EcoOpenings.getFilterName(code);

  /// Get the category letter (A, B, C, D, E) or null
  String? get categoryLetter => code?.isNotEmpty == true ? code![0] : null;

  /// Display text for the filter
  String get displayText => isUnknownEco
      ? unknownEcoLabel
      : (_union != null
            ? 'Multiple openings'
            : (_familyDisplayText ?? code ?? 'All Openings'));

  String? get _familyDisplayText {
    final family = EcoOpenings.getFamily(code);
    if (family == null) return null;
    return family.codePrefixes.length == 1
        ? family.codePrefix
        : family.rangeLabel;
  }

  /// Check if a game's ECO code matches this filter
  bool matches(String? eco) {
    if (isAll) return true;
    if (eco == null || eco.isEmpty) return false;
    final normalized = eco.toUpperCase();
    return ecoPrefixes.any(normalized.startsWith);
  }

  @override
  bool operator ==(Object other) {
    if (identical(this, other)) return true;
    return other is GameEcoFilter &&
        other.code == code &&
        listEquals(other._union, _union);
  }

  @override
  int get hashCode => _union == null ? code.hashCode : Object.hashAll(_union);
}

/// A single ordered sort key: a field plus its direction. Multiple criteria
/// combine into a multi-key sort (applied in list order — index 0 is the
/// primary key, index 1 the tie-breaker, and so on).
class GameSortCriterion {
  const GameSortCriterion({
    required this.field,
    this.direction = GamebaseSortDirection.desc,
  });

  final GamebaseSortField field;
  final GamebaseSortDirection direction;

  GameSortCriterion copyWith({
    GamebaseSortField? field,
    GamebaseSortDirection? direction,
  }) {
    return GameSortCriterion(
      field: field ?? this.field,
      direction: direction ?? this.direction,
    );
  }

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is GameSortCriterion &&
          other.field == field &&
          other.direction == direction;

  @override
  int get hashCode => Object.hash(field, direction);
}

/// Complete filter state for chess games
class GameFilter {
  static const int defaultMinYear = 1800;
  static const int absoluteMinYear = 1800;
  static const int defaultMinRating = 0;
  static const int absoluteMinRating = 0;
  static const int absoluteMaxRating = 3500;

  GameFilter({
    GameResultFilter result = GameResultFilter.all,
    this.color = GameColorFilter.all,
    this.finish = GameFinishFilter.all,
    this.timeControl = GameTimeControlFilter.all,
    this.online = GameOnlineFilter.all,
    GameLiveFilter live = GameLiveFilter.all,
    GameEcoFilter? eco,
    int minYear = defaultMinYear,
    int? maxYear,
    this.minRating = defaultMinRating,
    this.maxRating = absoluteMaxRating,
    this.addChess960 = false,
    List<GameSortCriterion>? sorts,
  }) : result = live == GameLiveFilter.live ? GameResultFilter.all : result,
       live = live,
       eco = eco ?? GameEcoFilter.all,
       minYear = live == GameLiveFilter.live && minYear > DateTime.now().year
           ? DateTime.now().year
           : minYear,
       maxYear = live == GameLiveFilter.live
           ? DateTime.now().year
           : (maxYear ?? DateTime.now().year),
       sorts = sorts ?? const [];

  final GameResultFilter result;
  final GameColorFilter color;
  final GameFinishFilter finish;
  final GameTimeControlFilter timeControl;
  final GameOnlineFilter online;
  final GameLiveFilter live;
  final GameEcoFilter eco;
  final int minYear;
  final int maxYear;
  final int minRating;
  final int maxRating;

  /// Asks for Chess960 (Freestyle) games on a screen that leaves them out by
  /// default: Head to Head. No other screen offers it or reads it.
  final bool addChess960;

  /// Ordered multi-key presentation sort, surfaced when the caller's dialog
  /// enables the Sort section (database/My-Likes contexts). Empty means the
  /// consumer falls back to its own default ordering. Sort is *not* counted as
  /// an "active filter" ([activeFilterCount]) — it shapes presentation, not the
  /// result set — but it is surfaced in the filter-bar badge via
  /// [activeSortCount] so users can tell a sort is applied.
  final List<GameSortCriterion> sorts;

  /// Whether any sort criterion is applied.
  bool get hasActiveSorts => sorts.isNotEmpty;

  /// Number of applied sort criteria (folded into the filter-bar badge count).
  int get activeSortCount => sorts.length;

  /// Check if any filter is active (not default)
  bool get hasActiveFilters =>
      result != GameResultFilter.all ||
      color != GameColorFilter.all ||
      finish != GameFinishFilter.all ||
      timeControl != GameTimeControlFilter.all ||
      online != GameOnlineFilter.all ||
      live != GameLiveFilter.all ||
      !eco.isAll ||
      minYear != defaultMinYear ||
      maxYear != DateTime.now().year ||
      minRating != defaultMinRating ||
      maxRating != absoluteMaxRating ||
      addChess960;

  /// Count of active filters
  int get activeFilterCount {
    int count = 0;
    if (result != GameResultFilter.all) count++;
    if (color != GameColorFilter.all) count++;
    if (finish != GameFinishFilter.all) count++;
    if (timeControl != GameTimeControlFilter.all) count++;
    if (online != GameOnlineFilter.all) count++;
    if (live != GameLiveFilter.all) count++;
    if (!eco.isAll) count++;
    if (minYear != defaultMinYear || maxYear != DateTime.now().year) count++;
    if (minRating != defaultMinRating ||
        maxRating != GameFilter.absoluteMaxRating) {
      count++;
    }
    if (addChess960) count++;
    return count;
  }

  /// Count of dimensions that differ from [base], the dimensions
  /// [activeFilterCount] counts against the defaults. A screen that opens
  /// already narrowed (a smart event's own level or opening) badges only
  /// what the reader changed since, not the criteria it opened with.
  int changedFilterCount(GameFilter base) {
    int count = 0;
    if (result != base.result) count++;
    if (color != base.color) count++;
    if (finish != base.finish) count++;
    if (timeControl != base.timeControl) count++;
    if (online != base.online) count++;
    if (live != base.live) count++;
    if (eco != base.eco) count++;
    if (minYear != base.minYear || maxYear != base.maxYear) count++;
    if (minRating != base.minRating || maxRating != base.maxRating) count++;
    if (addChess960 != base.addChess960) count++;
    return count;
  }

  GameFilter copyWith({
    GameResultFilter? result,
    GameColorFilter? color,
    GameFinishFilter? finish,
    GameTimeControlFilter? timeControl,
    GameOnlineFilter? online,
    GameLiveFilter? live,
    GameEcoFilter? eco,
    int? minYear,
    int? maxYear,
    int? minRating,
    int? maxRating,
    bool? addChess960,
    List<GameSortCriterion>? sorts,
  }) {
    return GameFilter(
      result: result ?? this.result,
      color: color ?? this.color,
      finish: finish ?? this.finish,
      timeControl: timeControl ?? this.timeControl,
      online: online ?? this.online,
      live: live ?? this.live,
      eco: eco ?? this.eco,
      minYear: minYear ?? this.minYear,
      maxYear: maxYear ?? this.maxYear,
      minRating: minRating ?? this.minRating,
      maxRating: maxRating ?? this.maxRating,
      addChess960: addChess960 ?? this.addChess960,
      sorts: sorts ?? this.sorts,
    );
  }

  static GameFilter defaultFilter() => GameFilter(maxYear: DateTime.now().year);

  @override
  bool operator ==(Object other) {
    if (identical(this, other)) return true;
    return other is GameFilter &&
        other.result == result &&
        other.color == color &&
        other.finish == finish &&
        other.timeControl == timeControl &&
        other.online == online &&
        other.live == live &&
        other.eco == eco &&
        other.minYear == minYear &&
        other.maxYear == maxYear &&
        other.minRating == minRating &&
        other.maxRating == maxRating &&
        other.addChess960 == addChess960 &&
        listEquals(other.sorts, sorts);
  }

  @override
  int get hashCode => Object.hash(
    result,
    color,
    finish,
    timeControl,
    online,
    live,
    eco,
    minYear,
    maxYear,
    minRating,
    maxRating,
    addChess960,
    Object.hashAll(sorts),
  );
}

/// Helper to filter games locally based on GameFilter
class GameFilterHelper {
  /// A game is live only while it is marked ongoing and belongs to today.
  ///
  /// Prefer `lastMoveTime` because it proves active play. For not-yet-moved
  /// same-day games, fall back to the scheduled game day/date.
  ///
  /// The game filter's "Live" option and PiP read this. "See N live" and
  /// Live first fall back on the stricter [isInPlay].
  static bool isLiveNow(GamesTourModel game, {DateTime? now}) {
    if (!game.effectiveGameStatus.isOngoing) return false;

    final comparisonTime = now ?? DateTime.now();
    if (game.lastMoveTime != null) {
      return _isSameUtcDay(game.lastMoveTime!, comparisonTime);
    }

    final liveDate = game.gameDay ?? game.dateStart;
    if (liveDate == null) return false;

    return _isSameCalendarDay(liveDate, _todayUtc(comparisonTime));
  }

  /// How long after its last move a game still counts as in play past UTC
  /// midnight ([isInPlay]): the freshness `get_live_game_ids` gives a live
  /// round.
  static const Duration inPlayCarry = Duration(hours: 2);

  /// Whether [game] is in play by its own row: what "See N live" and Live
  /// first fall back on while the server cannot say (`get_live_game_ids`
  /// unknown, or missing on the backend). The server's rule, as far as one
  /// row can tell it (docs/agents/tournament-structure.md: "a game with a
  /// move that is not finished"):
  /// marked ongoing, with a move, and moved today (UTC) or within
  /// [inPlayCarry].
  ///
  /// A 0-move shell is never in play, whatever its day and the reader's
  /// time zone; a game still in play past UTC midnight stays in play.
  static bool isInPlay(GamesTourModel game, {DateTime? now}) {
    if (!game.hasStarted) return false;
    if (!game.effectiveGameStatus.isOngoing) return false;
    return movedLately(game, now: now);
  }

  /// The date half of [isInPlay]: moved today (UTC) or within [inPlayCarry].
  /// A game nobody ever closed keeps its ongoing status for good, so a live
  /// mark needs this too.
  static bool movedLately(GamesTourModel game, {DateTime? now}) {
    final comparisonTime = now ?? DateTime.now();
    final moved = _ownLastMoveTime(game);
    if (moved == null) {
      // Moved, with no time on the row: its day, as a plain date, is today
      // in UTC (never a local midnight read as an instant).
      final day = game.gameDay ?? game.dateStart;
      return day != null && _isSameCalendarDay(day, _todayUtc(comparisonTime));
    }
    if (_isSameUtcDay(moved, comparisonTime)) return true;
    final since = comparisonTime.difference(moved);
    return !since.isNegative && since <= inPlayCarry;
  }

  /// The row's own last-move instant. A game with no `last_move_time` is
  /// filed under its game day (or start date) instead
  /// (`GamesTourModel.fromGame`): that is a day, a local midnight, not an
  /// instant, so it is never read as one.
  static DateTime? _ownLastMoveTime(GamesTourModel game) {
    final moved = game.lastMoveTime;
    if (moved == null) return null;
    if (moved == game.gameDay || moved == game.dateStart) return null;
    return moved;
  }

  static bool _isSameUtcDay(DateTime left, DateTime right) {
    final leftUtc = left.toUtc();
    final rightUtc = right.toUtc();
    return leftUtc.year == rightUtc.year &&
        leftUtc.month == rightUtc.month &&
        leftUtc.day == rightUtc.day;
  }

  static DateTime _todayUtc(DateTime now) {
    final nowUtc = now.toUtc();
    return DateTime.utc(nowUtc.year, nowUtc.month, nowUtc.day);
  }

  static bool _isSameCalendarDay(DateTime left, DateTime right) {
    return left.year == right.year &&
        left.month == right.month &&
        left.day == right.day;
  }

  /// Apply filter to a list of games
  ///
  /// [targetFideId] - When provided, color filter checks if target player
  /// played as white/black using FIDE ID matching (most accurate)
  ///
  /// [playerNameQuery] - Fallback for color filter when targetFideId not
  /// available, uses name containment matching
  static List<GamesTourModel> applyFilter(
    List<GamesTourModel> games,
    GameFilter filter, {
    String? playerNameQuery,
    int? targetFideId,
  }) {
    return games.where((game) {
      // Live/completed filter. A stale ongoing marker from an old day is
      // neither live nor completed.
      if (filter.live != GameLiveFilter.all) {
        final isLive = isLiveNow(game);
        final isCompleted = game.effectiveGameStatus.isFinished;
        if (filter.live == GameLiveFilter.live && !isLive) return false;
        if (filter.live == GameLiveFilter.completed && !isCompleted) {
          return false;
        }
      }

      // Result filter
      if (!filter.result.matches(game.gameStatus)) return false;

      // Time control filter
      if (filter.timeControl != GameTimeControlFilter.all) {
        final inferred = _inferTimeControl(game);
        // If we can't determine the time control (returns 'all'), don't filter out the game
        // This prevents games with missing time_control data from being excluded
        if (inferred != GameTimeControlFilter.all &&
            inferred != filter.timeControl) {
          return false;
        }
      }

      // Online vs OTB filter
      if (filter.online != GameOnlineFilter.all) {
        final isOnline = game.isOnline;
        if (filter.online == GameOnlineFilter.online && !isOnline) return false;
        if (filter.online == GameOnlineFilter.otb && isOnline) return false;
      }

      // ECO filter - uses the new class-based filter
      if (!filter.eco.matches(game.eco)) return false;

      // Year filter
      final year = game.lastMoveTime?.year;
      if (year != null) {
        if (year < filter.minYear || year > filter.maxYear) return false;
      }

      // Rating filter - use the game's top rating
      final cardElo = game.cardElo;
      if (cardElo < filter.minRating || cardElo > filter.maxRating) {
        return false;
      }

      // Color filter - determine if target player is white or black
      if (filter.color != GameColorFilter.all) {
        bool isTargetWhite = false;
        bool isTargetBlack = false;

        // Use FIDE ID matching when available (most accurate)
        if (targetFideId != null) {
          isTargetWhite = game.whitePlayer.fideId == targetFideId;
          isTargetBlack = game.blackPlayer.fideId == targetFideId;
        } else if (playerNameQuery != null && playerNameQuery.isNotEmpty) {
          // Fallback to name matching
          final qLower = playerNameQuery.toLowerCase();
          isTargetWhite = game.whitePlayer.name.toLowerCase().contains(qLower);
          isTargetBlack = game.blackPlayer.name.toLowerCase().contains(qLower);
        }

        // Only apply filter if we could identify the target player
        if (targetFideId != null ||
            (playerNameQuery != null && playerNameQuery.isNotEmpty)) {
          if (filter.color == GameColorFilter.white && !isTargetWhite) {
            return false;
          }
          if (filter.color == GameColorFilter.black && !isTargetBlack) {
            return false;
          }
        }
      }

      return true;
    }).toList();
  }

  /// Get time control from game data
  /// Primary source: timeControl field from group_broadcasts table
  /// No fallback - we only use the authoritative time_control from the database
  /// Using remaining clock time is unreliable (a classical game with 5min left
  /// would be wrongly classified as blitz)
  static GameTimeControlFilter _inferTimeControl(GamesTourModel game) {
    // Use the actual time_control from group_broadcasts (via tours join)
    if (game.timeControl != null && game.timeControl!.isNotEmpty) {
      switch (game.timeControl!.toLowerCase()) {
        case 'standard':
        case 'classical':
          return GameTimeControlFilter.classical;
        case 'rapid':
          return GameTimeControlFilter.rapid;
        case 'blitz':
          return GameTimeControlFilter.blitz;
        case 'bullet':
          return GameTimeControlFilter.blitz; // Treat bullet as blitz
      }
    }

    // No fallback - if timeControl is not set in the database, we can't reliably
    // determine it. Return 'all' which means "unknown" and won't filter out the game.
    return GameTimeControlFilter.all;
  }
}
