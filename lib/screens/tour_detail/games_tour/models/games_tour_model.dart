import 'package:chessever2/repository/supabase/game/games.dart';
import 'package:chessever2/screens/gamebase/event_view/gamebase_virtual_event_id.dart';
import 'package:chessever2/screens/tour_detail/games_tour/utils/live_game_position_resolver.dart';
import 'package:chessever2/utils/consultation_pair_registry.dart';
import 'package:chessever2/utils/consultation_pairs.dart';
import 'package:chessever2/utils/pgn_clock_utils.dart';
import 'package:chessever2/utils/time_control_bonus.dart';
import 'package:dartchess/dartchess.dart';
import 'package:chessever2/screens/chessboard/video/video_stream.dart';

enum GameDisplayMode { all, hideFinishedGames, showfinishedGame }

enum GameSource {
  supabase,
  gamebase,
  twic,
  openingExplorer,
  boardEditor,
  savedAnalysis,
  localAnalysis,
}

class GamesScreenModel {
  GamesScreenModel({
    required this.gamesTourModels,
    required this.pinnedGamedIs,
    this.gameDisplayMode = GameDisplayMode.all,
    this.isSearchMode = false,
    this.searchQuery,
  });

  final List<GamesTourModel> gamesTourModels;
  // Shared by all team match cards. Rebuilding this event-wide map once per
  // four-board matchup makes an Olympiad list quadratic as it is scrolled.
  late final Map<String, int> gameIndexById = Map.unmodifiable({
    for (var i = 0; i < gamesTourModels.length; i++)
      gamesTourModels[i].gameId: i,
  });
  final List<String> pinnedGamedIs;
  final bool isSearchMode;
  final String? searchQuery;
  final GameDisplayMode gameDisplayMode;

  /// True while [gamesTourModels] is a subset of the tournament's games:
  /// text search replaces the list with the query's hits and "Show Finished
  /// Games" drops live boards. Consumers that need full membership (the
  /// score card above all) must rebuild from the raw tour games instead.
  bool get isFiltered =>
      isSearchMode || gameDisplayMode == GameDisplayMode.showfinishedGame;

  GamesScreenModel copyWith({
    List<GamesTourModel>? gamesTourModels,
    List<String>? pinnedGamedIs,
    bool? isSearchMode,
    String? searchQuery,
    final GameDisplayMode? gameDisplayMode,
  }) {
    return GamesScreenModel(
      gamesTourModels: gamesTourModels ?? this.gamesTourModels,
      pinnedGamedIs: pinnedGamedIs ?? this.pinnedGamedIs,
      isSearchMode: isSearchMode ?? this.isSearchMode,
      searchQuery: searchQuery ?? this.searchQuery,
      gameDisplayMode: gameDisplayMode ?? this.gameDisplayMode,
    );
  }

  @override
  bool operator ==(Object other) {
    if (identical(this, other)) return true;
    return other is GamesScreenModel &&
        other.gamesTourModels == gamesTourModels &&
        other.pinnedGamedIs == pinnedGamedIs;
  }

  @override
  int get hashCode => gamesTourModels.hashCode ^ pinnedGamedIs.hashCode;
}

class GamesTourModel {
  final String gameId;
  final GameSource source;
  final PlayerCard whitePlayer;
  final PlayerCard blackPlayer;
  final String whiteTimeDisplay;
  final String blackTimeDisplay;
  final int whiteClockCentiseconds;
  final int blackClockCentiseconds;
  final int? whiteClockSeconds; // New: time in seconds from last_clock_white
  final int? blackClockSeconds; // New: time in seconds from last_clock_black
  final GameStatus gameStatus;

  /// Published 0-0 adjudication, separate from played win/draw/loss results.
  final bool isDoubleForfeit;
  final String? fen;
  final String? pgn;
  final bool isPgnDeferred;
  final String? lastMove;
  final int? boardNr;
  final String roundId;
  final String? roundSlug;
  final String tourId;
  final String? tourSlug;
  final DateTime? lastMoveTime;
  final DateTime? dateStart;
  final DateTime? gameDay;
  final String? eco;
  final String? openingName;
  final String?
  timeControl; // From group_broadcasts: 'standard', 'rapid', 'blitz'
  /// Raw tournament time control text (`tours.info->>'tc'`), e.g.
  /// `90 min / 40 moves + 30 min + 30 sec / move`. Drives the FIDE 40-move
  /// bonus correction; see [secondaryTimePeriod].
  final String? timeControlText;

  /// The FIDE list the game's own section declares (`tours.info.fideTC`).
  /// Rating math reads it through `ratingPoolForGame`, never on its own.
  final String? fideTimeControl;

  /// The name of the game's section (`tours.name`), read with the two fields
  /// above by `ratingPoolForGame`.
  final String? sectionName;
  final int? avgElo; // New: average ELO of the tournament

  /// What orders it among a day's games, on the Favorites list.
  final DayPlace? dayPlace;
  final bool isOnline;

  /// Canonical source-game id for like/save identity. Set for saved-analysis
  /// games — where [gameId] is a synthetic `saved_analysis_<id>` to isolate
  /// board state — so the like system keys off the ORIGINAL game, exactly like
  /// the same game is liked everywhere else. Null for live sources, whose
  /// [gameId] is already the canonical id.
  final String? sourceGameId;

  /// Protected attachments from an authorized playable collection response.
  /// Browse/preview models must never populate this field.
  final List<EventVideoStream> collectionVideoStreams;

  /// A game of a ChessEver collection ([hydrateCollectionGameCard]): public
  /// like a broadcast game whatever its access, so a video added to it goes
  /// to ChessEver for review. Its [source] reads like an imported PGN's.
  final bool isCollectionGame;

  GamesTourModel({
    required this.gameId,
    this.source = GameSource.supabase,
    required this.whitePlayer,
    required this.blackPlayer,
    required this.whiteTimeDisplay,
    required this.blackTimeDisplay,
    required this.whiteClockCentiseconds,
    required this.blackClockCentiseconds,
    this.whiteClockSeconds,
    this.blackClockSeconds,
    required this.gameStatus,
    this.isDoubleForfeit = false,
    required this.roundId, // Make required
    this.roundSlug,
    required this.tourId, // Make required
    this.tourSlug,
    this.lastMove,
    this.fen,
    this.pgn,
    this.isPgnDeferred = false,
    this.boardNr,
    this.lastMoveTime,
    this.dateStart,
    this.gameDay,
    this.eco,
    this.openingName,
    this.timeControl,
    this.timeControlText,
    this.fideTimeControl,
    this.sectionName,
    this.avgElo,
    this.dayPlace,
    this.isOnline = false,
    this.sourceGameId,
    this.collectionVideoStreams = const [],
    this.isCollectionGame = false,
  });

  /// Identity used by the like/favorite system. Prefers [sourceGameId] (the
  /// original game) and falls back to [gameId] for live sources.
  String get likeId {
    final s = sourceGameId;
    return (s != null && s.isNotEmpty) ? s : gameId;
  }

  /// Calendar day the game belongs to, for UI bucketing.
  ///
  /// Priority: `gameDay` (PGN [Date], stable per round) → `lastMoveTime` (UTC
  /// day of latest move) → `dateStart` (broadcast pairing-upload day).
  /// `dateStart` is the day the broadcast pairings were uploaded to Lichess,
  /// which can drift several days from the actual round day on tournaments
  /// whose rounds are pre-created (e.g. GCT multi-round formats), so it is
  /// only used as a last-resort fallback.
  DateTime? get bucketDate => gameDay ?? lastMoveTime ?? dateStart;

  /// The reader's own calendar day the game was played on, for the days of a
  /// list that also says Today and Yesterday.
  ///
  /// The server files a game under the UTC day of its last move ([gameDay]).
  /// For an evening in America that is tomorrow: games in play stood under
  /// tomorrow's date, above Today.
  DateTime? get readerDay => readerDayIn((time) => time.toLocal());

  /// [readerDay] where [local] gives the clock on the wall.
  DateTime? readerDayIn(DateTime Function(DateTime time) local) {
    final moved = lastMoveTime;
    // A date alone (a PGN's, or the row's day where no move has a time) is the
    // same date everywhere.
    if (moved == null ||
        moved == gameDay ||
        moved == dateStart ||
        (moved.hour == 0 && moved.minute == 0 && moved.second == 0)) {
      return bucketDate;
    }
    final at = local(moved);
    final day = DateTime(at.year, at.month, at.day);
    // Further apart than any two places on earth: a day set by hand.
    final filed = gameDay;
    if (filed != null &&
        DateTime.utc(day.year, day.month, day.day)
                .difference(DateTime.utc(filed.year, filed.month, filed.day))
                .inDays
                .abs() >
            1) {
      return filed;
    }
    return day;
  }

  GamesTourModel copyWith({
    String? gameId,
    GameSource? source,
    PlayerCard? whitePlayer,
    PlayerCard? blackPlayer,
    String? whiteTimeDisplay,
    String? blackTimeDisplay,
    int? whiteClockCentiseconds,
    int? blackClockCentiseconds,
    int? whiteClockSeconds,
    int? blackClockSeconds,
    GameStatus? gameStatus,
    bool? isDoubleForfeit,
    String? lastMove,
    String? fen,
    String? pgn,
    bool? isPgnDeferred,
    int? boardNr,
    String? roundId,
    String? roundSlug,
    String? tourId,
    String? tourSlug,
    DateTime? lastMoveTime,
    DateTime? dateStart,
    DateTime? gameDay,
    String? eco,
    String? openingName,
    String? timeControl,
    String? timeControlText,
    String? fideTimeControl,
    String? sectionName,
    int? avgElo,
    bool? isOnline,
    String? sourceGameId,
    List<EventVideoStream>? collectionVideoStreams,
    bool? isCollectionGame,
    bool clearPgn = false,
    bool clearLastMove = false,
    bool clearLastMoveTime = false,
  }) {
    return GamesTourModel(
      gameId: gameId ?? this.gameId,
      source: source ?? this.source,
      whitePlayer: whitePlayer ?? this.whitePlayer,
      blackPlayer: blackPlayer ?? this.blackPlayer,
      whiteTimeDisplay: whiteTimeDisplay ?? this.whiteTimeDisplay,
      blackTimeDisplay: blackTimeDisplay ?? this.blackTimeDisplay,
      whiteClockCentiseconds:
          whiteClockCentiseconds ?? this.whiteClockCentiseconds,
      blackClockCentiseconds:
          blackClockCentiseconds ?? this.blackClockCentiseconds,
      whiteClockSeconds: whiteClockSeconds ?? this.whiteClockSeconds,
      blackClockSeconds: blackClockSeconds ?? this.blackClockSeconds,
      gameStatus: gameStatus ?? this.gameStatus,
      isDoubleForfeit:
          isDoubleForfeit ??
          (gameStatus != null && gameStatus != this.gameStatus
              ? false
              : this.isDoubleForfeit),
      lastMove: clearLastMove ? null : lastMove ?? this.lastMove,
      fen: fen ?? this.fen,
      pgn: clearPgn ? null : pgn ?? this.pgn,
      isPgnDeferred: isPgnDeferred ?? this.isPgnDeferred,
      boardNr: boardNr ?? this.boardNr,
      roundId: roundId ?? this.roundId,
      roundSlug: roundSlug ?? this.roundSlug,
      tourId: tourId ?? this.tourId,
      tourSlug: tourSlug ?? this.tourSlug,
      lastMoveTime: clearLastMoveTime
          ? null
          : lastMoveTime ?? this.lastMoveTime,
      dateStart: dateStart ?? this.dateStart,
      gameDay: gameDay ?? this.gameDay,
      eco: eco ?? this.eco,
      openingName: openingName ?? this.openingName,
      timeControl: timeControl ?? this.timeControl,
      timeControlText: timeControlText ?? this.timeControlText,
      fideTimeControl: fideTimeControl ?? this.fideTimeControl,
      sectionName: sectionName ?? this.sectionName,
      avgElo: avgElo ?? this.avgElo,
      dayPlace: dayPlace,
      isOnline: isOnline ?? this.isOnline,
      sourceGameId: sourceGameId ?? this.sourceGameId,
      collectionVideoStreams:
          collectionVideoStreams ?? this.collectionVideoStreams,
      isCollectionGame: isCollectionGame ?? this.isCollectionGame,
    );
  }

  /// Parsed FIDE-style secondary period for this game's event, or `null` when
  /// the event has none (or its time control text cannot be read confidently).
  ///
  /// Trello #1005: broadcast relays credit the move-40 block of time a move or
  /// more late, so every clock surface tops the reading up until the source
  /// catches up.
  TimeControlSecondaryPeriod? get secondaryTimePeriod =>
      parseSecondaryTimePeriod(timeControlText);

  int get cardElo {
    final whiteElo = whitePlayer.rating;
    final blackElo = blackPlayer.rating;
    return whiteElo >= blackElo ? whiteElo : blackElo;
  }

  factory GamesTourModel.fromGame(Games game) =>
      GamesTourModel._fromGame(game, resolvePosition: true);

  /// Full tournament membership and metadata without replaying every board's
  /// moves. Visible cards resolve the position from the retained PGN when they
  /// mount; results, ratings, clocks and standings keep their existing inputs.
  factory GamesTourModel.fromGameIndex(Games game) =>
      GamesTourModel._fromGame(game, resolvePosition: false);

  factory GamesTourModel._fromGame(
    Games game, {
    required bool resolvePosition,
  }) {
    // Enhanced null safety and validation
    if (game.players == null || game.players!.length < 2) {
      throw ArgumentError(
        'Game must have at least 2 players, found: ${game.players?.length ?? 0}',
      );
    }

    final players = game.players!;

    // Ensure we have exactly 2 players, take first two if more
    final Player white = players.first;
    final Player black = players.length > 1 ? players[1] : players.first;

    // Validate player data
    if (white.name.isEmpty || black.name.isEmpty) {
      throw ArgumentError('Player names cannot be empty');
    }

    try {
      // Check if game has started (has moves)
      final gameHasStarted = game.lastMove != null && game.lastMove!.isNotEmpty;

      // Determine clock display
      String whiteTimeDisplay;
      String blackTimeDisplay;
      int? whiteClockSecondsToUse;
      int? blackClockSecondsToUse;

      if (gameHasStarted) {
        // Game has started - prefer last_clock values, then player clock, then PGN clocks
        final pgnClocks = _extractClockSecondsFromPgn(game.pgn);

        final rawWhiteSeconds =
            normalizeClockSeconds(
              clockSeconds: game.lastClockWhite,
              clockCentiseconds: white.clock,
            ) ??
            pgnClocks.whiteSeconds;
        final rawBlackSeconds =
            normalizeClockSeconds(
              clockSeconds: game.lastClockBlack,
              clockCentiseconds: black.clock,
            ) ??
            pgnClocks.blackSeconds;

        // Trello #1005: classical events credit an extra block of time on move
        // 40, but relays publish it a move (sometimes three) late. Top the
        // reading up until the source catches up.
        final corrected = applySecondaryBonusToLiveClocks(
          pgn: game.pgn,
          whiteSeconds: rawWhiteSeconds,
          blackSeconds: rawBlackSeconds,
          period: parseSecondaryTimePeriod(game.timeControlText),
        );
        whiteClockSecondsToUse = corrected.white;
        blackClockSecondsToUse = corrected.black;

        whiteTimeDisplay =
            whiteClockSecondsToUse != null && whiteClockSecondsToUse > 0
            ? _formatTimeFromSeconds(whiteClockSecondsToUse)
            : '--:--';
        blackTimeDisplay =
            blackClockSecondsToUse != null && blackClockSecondsToUse > 0
            ? _formatTimeFromSeconds(blackClockSecondsToUse)
            : '--:--';
      } else {
        final hasInitialClock = white.clock > 0 || black.clock > 0;

        if (hasInitialClock) {
          whiteTimeDisplay = _formatTime(white.clock);
          blackTimeDisplay = _formatTime(black.clock);
          whiteClockSecondsToUse = _centisecondsToSeconds(white.clock);
          blackClockSecondsToUse = _centisecondsToSeconds(black.clock);
        } else if (game.thinkTime != null && game.thinkTime! > 0) {
          whiteTimeDisplay = _formatTimeFromSeconds(game.thinkTime!);
          blackTimeDisplay = _formatTimeFromSeconds(game.thinkTime!);
          whiteClockSecondsToUse = game.thinkTime;
          blackClockSecondsToUse = game.thinkTime;
        } else {
          whiteTimeDisplay = '--:--';
          blackTimeDisplay = '--:--';
          whiteClockSecondsToUse = null;
          blackClockSecondsToUse = null;
        }
      }

      final normalizedEco = _normalizeEco(game.eco);
      final normalizedOpening = _normalizeOpeningName(game.openingName);
      String? resolvedEco = normalizedEco;
      String? resolvedOpening = normalizedOpening;

      if ((resolvedEco == null || resolvedOpening == null) &&
          game.pgn != null &&
          game.pgn!.isNotEmpty) {
        final parsed = _extractOpeningFromPgn(game.pgn);
        resolvedEco ??= parsed.eco;
        resolvedOpening ??= parsed.opening;
      }
      final freshestFen = resolvePosition
          ? resolveFreshestGameFen(
              fen: game.fen,
              pgn: game.pgn,
              lastMove: game.lastMove,
            )
          : (isValidGameFen(game.fen) ? game.fen?.trim() : null);

      return GamesTourModel(
        gameId: game.id,
        // Gamebase-only events (synthesized into the broadcast view) carry a
        // sentinel tourId; tag their games so the board re-fetches the full
        // PGN by gamebase UUID instead of hitting Supabase.
        source: isVirtualGamebaseId(game.tourId)
            ? GameSource.gamebase
            : GameSource.supabase,
        whitePlayer: _withConsultationPair(
          PlayerCard.fromPlayer(white),
          game.tourId,
        ),
        blackPlayer: _withConsultationPair(
          PlayerCard.fromPlayer(black),
          game.tourId,
        ),
        whiteTimeDisplay: whiteTimeDisplay,
        blackTimeDisplay: blackTimeDisplay,
        whiteClockCentiseconds: white.clock,
        blackClockCentiseconds: black.clock,
        whiteClockSeconds: whiteClockSecondsToUse,
        blackClockSeconds: blackClockSecondsToUse,
        gameStatus: GameStatus.fromString(game.status),
        isDoubleForfeit: game.status?.trim() == '0-0',
        roundId: game.roundId, // Include roundId in model
        roundSlug: game.roundSlug, // Include roundSlug for display
        tourId: game.tourId, // Include tourId in model
        tourSlug: game.tourSlug, // Include tourSlug for display
        fen: freshestFen,
        pgn: game.pgn?.isNotEmpty == true ? game.pgn : null,
        isPgnDeferred: game.isPgnDeferred,
        lastMove: game.lastMove?.isNotEmpty == true ? game.lastMove : null,
        boardNr: game.boardNr,
        // Prefer lastMoveTime, then gameDay (round start), then dateStart.
        lastMoveTime: game.lastMoveTime ?? game.gameDay ?? game.dateStart,
        dateStart: game.dateStart,
        gameDay: game.gameDay,
        eco: resolvedEco,
        openingName: resolvedOpening,
        timeControl: game.timeControl,
        timeControlText: game.timeControlText,
        fideTimeControl: game.fideTimeControl,
        sectionName: game.sectionName,
        avgElo: game.avgElo,
        dayPlace: game.dayPlace,
        // Without the event's own word this only says "relayed by Lichess".
        isOnline: game.playedOnline ?? game.lichessId?.isNotEmpty == true,
      );
    } catch (e) {
      throw ArgumentError(
        'Failed to create GamesTourModel from game ${game.id}: $e',
      );
    }
  }

  static int? _centisecondsToSeconds(int? value) {
    if (value == null || value <= 0) return null;
    return (value / 100).round();
  }

  static String? _normalizeEco(String? eco) {
    final trimmed = eco?.trim();
    if (trimmed == null || trimmed.isEmpty) return null;
    final upper = trimmed.toUpperCase();
    if (upper == '?' || upper == 'UNKNOWN') return null;
    return trimmed;
  }

  static String? _normalizeOpeningName(String? openingName) {
    final trimmed = openingName?.trim();
    if (trimmed == null || trimmed.isEmpty) return null;
    final upper = trimmed.toUpperCase();
    if (upper == '?' || upper == 'UNKNOWN') return null;
    return trimmed;
  }

  static int? normalizeClockSeconds({
    required int? clockSeconds,
    required int? clockCentiseconds,
  }) {
    if (clockSeconds != null && clockSeconds > 0) {
      return clockSeconds;
    }
    return _centisecondsToSeconds(clockCentiseconds);
  }

  static ({int? whiteSeconds, int? blackSeconds}) _extractClockSecondsFromPgn(
    String? pgn,
  ) {
    if (pgn == null || pgn.isEmpty) {
      return (whiteSeconds: null, blackSeconds: null);
    }

    int? lastWhite;
    int? lastBlack;
    var index = 0;

    for (final timeString in extractPgnClockStringsFromText(pgn)) {
      final seconds = parsePgnClockToSeconds(timeString);
      if (seconds != null) {
        if (index.isEven) {
          lastWhite = seconds;
        } else {
          lastBlack = seconds;
        }
      }
      index++;
    }

    return (whiteSeconds: lastWhite, blackSeconds: lastBlack);
  }

  static ({String? eco, String? opening}) _extractOpeningFromPgn(String? pgn) {
    if (pgn == null || pgn.isEmpty) {
      return (eco: null, opening: null);
    }

    final ecoMatch = RegExp(r'\[ECO\s+"([^"]+)"\]').firstMatch(pgn);
    final openingMatch = RegExp(r'\[Opening\s+"([^"]+)"\]').firstMatch(pgn);

    final eco = _normalizeEco(ecoMatch?.group(1));
    final opening = _normalizeOpeningName(openingMatch?.group(1));

    return (eco: eco, opening: opening);
  }

  static String _formatTime(int? clockTimeCentiseconds) {
    // Enhanced null safety for clock time
    if (clockTimeCentiseconds == null || clockTimeCentiseconds < 0) {
      return '--:--';
    }

    // Convert centiseconds (1/100 second) to seconds
    final totalSeconds = (clockTimeCentiseconds / 100).floor();
    final minutes = totalSeconds ~/ 60;
    final seconds = totalSeconds % 60;

    // Handle display for very long games (over 99 minutes)
    if (minutes > 99) {
      final hours = minutes ~/ 60;
      final remainingMinutes = minutes % 60;
      return '${hours}h${remainingMinutes.toString().padLeft(2, '0')}m';
    }

    return '${minutes.toString().padLeft(2, '0')}:${seconds.toString().padLeft(2, '0')}';
  }

  static String _formatTimeFromSeconds(int totalSeconds) {
    // Enhanced null safety for time in seconds
    if (totalSeconds < 0) {
      return '--:--';
    }

    final minutes = totalSeconds ~/ 60;
    final seconds = totalSeconds % 60;

    // Handle display for very long games (over 99 minutes)
    if (minutes > 99) {
      final hours = minutes ~/ 60;
      final remainingMinutes = minutes % 60;
      return '${hours}h${remainingMinutes.toString().padLeft(2, '0')}m';
    }

    return '${minutes.toString().padLeft(2, '0')}:${seconds.toString().padLeft(2, '0')}';
  }

  // Helper method to get round display name
  String get roundDisplayName {
    // Extract round number for display (e.g., "round7" -> "Round 7")
    final match = RegExp(
      r'round(\d+)',
      caseSensitive: false,
    ).firstMatch(roundId);
    if (match != null) {
      final roundNumber = match.group(1);
      return 'Round $roundNumber';
    }
    // Fallback to original roundId with capitalization
    return roundId.replaceAllMapped(
      RegExp(r'\b\w'),
      (match) => match.group(0)!.toUpperCase(),
    );
  }

  bool get hasStarted => lastMove != null && lastMove!.isNotEmpty;

  Side? get activePlayer {
    final raw = fen;
    if (raw == null || raw.isEmpty) return Side.white; // Default to white

    final len = raw.length;
    var i = 0;
    while (i < len && raw.codeUnitAt(i) <= 0x20) {
      i++;
    }
    final space = raw.indexOf(' ', i);
    if (space < 0) return null;

    var turnIndex = space + 1;
    while (turnIndex < len && raw.codeUnitAt(turnIndex) == 0x20) {
      turnIndex++;
    }
    if (turnIndex >= len) return null;

    final nextIndex = turnIndex + 1;
    if (nextIndex < len && raw.codeUnitAt(nextIndex) > 0x20) return null;

    final ch = raw.codeUnitAt(turnIndex);
    if (ch == 0x77) return Side.white; // 'w'
    if (ch == 0x62) return Side.black; // 'b'
    return null;
  }

  /// The entered result, or before there is one, what the board itself
  /// proves: checkmate, stalemate, a dead position. Desktop has the same
  /// rule. Neither the clocks nor the pieces say who won: every other game
  /// stays unfinished until its result is entered.
  GameStatus get effectiveGameStatus =>
      gameStatus.isFinished ? gameStatus : _provenByBoard(fen) ?? gameStatus;

  /// Lists ask for every game many times over, so each position is read once.
  static final Map<String, GameStatus?> _provenResults = {};

  static GameStatus? _provenByBoard(String? fen) {
    if (fen == null || fen.isEmpty) return null;
    if (_provenResults.length >= 4000) _provenResults.clear();
    return _provenResults.putIfAbsent(fen, () {
      try {
        final position = Chess.fromSetup(Setup.parseFen(fen));
        if (position.isCheckmate) {
          return position.turn == Side.white
              ? GameStatus.blackWins
              : GameStatus.whiteWins;
        }
        if (position.isStalemate || position.isInsufficientMaterial) {
          return GameStatus.draw;
        }
      } catch (_) {
        // A partial or broken position proves nothing.
      }
      return null;
    });
  }

  @override
  bool operator ==(Object other) {
    if (identical(this, other)) return true;
    return other is GamesTourModel &&
        other.gameId == gameId &&
        other.source == source &&
        other.whitePlayer == whitePlayer &&
        other.blackPlayer == blackPlayer &&
        other.whiteTimeDisplay == whiteTimeDisplay &&
        other.blackTimeDisplay == blackTimeDisplay &&
        other.whiteClockCentiseconds == whiteClockCentiseconds &&
        other.blackClockCentiseconds == blackClockCentiseconds &&
        other.whiteClockSeconds == whiteClockSeconds &&
        other.blackClockSeconds == blackClockSeconds &&
        other.lastMoveTime == lastMoveTime &&
        other.dateStart == dateStart &&
        other.gameDay == gameDay &&
        other.gameStatus == gameStatus &&
        other.isDoubleForfeit == isDoubleForfeit &&
        other.lastMove == lastMove &&
        other.fen == fen &&
        other.pgn == pgn &&
        other.isPgnDeferred == isPgnDeferred &&
        other.boardNr == boardNr &&
        other.roundId == roundId &&
        other.roundSlug == roundSlug &&
        other.tourId == tourId &&
        other.tourSlug == tourSlug &&
        other.eco == eco &&
        other.openingName == openingName &&
        other.timeControl == timeControl &&
        other.avgElo == avgElo &&
        other.isOnline == isOnline &&
        other.sourceGameId == sourceGameId;
  }

  @override
  int get hashCode {
    return Object.hashAll([
      gameId,
      source,
      whitePlayer,
      blackPlayer,
      whiteTimeDisplay,
      blackTimeDisplay,
      whiteClockCentiseconds,
      blackClockCentiseconds,
      whiteClockSeconds,
      blackClockSeconds,
      lastMoveTime,
      dateStart,
      gameDay,
      gameStatus,
      isDoubleForfeit,
      lastMove,
      fen,
      pgn,
      isPgnDeferred,
      boardNr,
      roundId,
      roundSlug,
      tourId,
      tourSlug,
      eco,
      openingName,
      timeControl,
      avgElo,
      isOnline,
      sourceGameId,
    ]);
  }
}

/// [card] with its pair attached when its tour has been read and names this
/// side as a pair; the very same card otherwise. Models built in a
/// background isolate see an empty registry and stay unpaired; their widgets
/// resolve the pair at render time instead.
PlayerCard _withConsultationPair(PlayerCard card, String tourId) {
  final pair = ConsultationPairRegistry.instance.lookup(tourId, card.name);
  return pair == null ? card : card.copyWith(pair: pair);
}

// Rest of the classes remain the same...
class PlayerCard {
  final String name;
  final String federation;
  final String title;
  final int rating;
  final String countryCode;
  final int? fideId;
  final String? team;
  final String? gamebasePlayerId;
  final double? customPoints;

  /// `Player.onlineRating`: for showing inside a chess.com event only.
  final int? onlineRating;

  /// The FIDE rating our cloud holds for this player (`Player.rating`), or
  /// null for a card made from anything else. The board replaces [rating] with
  /// the PGN's, which in some chess.com rows is chess.com's number. For Toby
  /// only, so two cards that differ in it alone are equal.
  final int? cloudRating;

  /// The members when this side is a pair playing one board together
  /// (`tours.info.consultationPairs`), else null. Display only: [name] stays
  /// the side's identity, and [fideId] stays the side's own (null for a
  /// pair), never a member's.
  final ConsultationPair? pair;

  PlayerCard({
    required this.name,
    required this.federation,
    required this.title,
    required this.rating,
    required this.countryCode,
    required this.team,
    this.fideId,
    this.gamebasePlayerId,
    this.customPoints,
    this.pair,
    this.onlineRating,
    this.cloudRating,
  });

  factory PlayerCard.fromPlayer(Player player) {
    final name = player.name.trim();
    if (name.isEmpty) {
      throw ArgumentError('Player name cannot be empty');
    }

    return PlayerCard(
      name: name,
      federation: player.fed.trim(),
      title: player.title.trim(),
      rating: player.rating >= 0 ? player.rating : 0,
      countryCode: player.fed.trim(),
      fideId: player.fideId > 0 ? player.fideId : null,
      team: player.team.trim().isEmpty ? null : player.team.trim(),
      customPoints: player.customPoints,
      onlineRating: player.onlineRating,
      cloudRating: player.rating > 0 ? player.rating : null,
    );
  }

  PlayerCard copyWith({
    String? name,
    String? federation,
    String? title,
    int? rating,
    String? countryCode,
    int? fideId,
    String? team,
    String? gamebasePlayerId,
    double? customPoints,
    ConsultationPair? pair,
  }) {
    return PlayerCard(
      name: name ?? this.name,
      federation: federation ?? this.federation,
      title: title ?? this.title,
      rating: rating ?? this.rating,
      countryCode: countryCode ?? this.countryCode,
      fideId: fideId ?? this.fideId,
      team: team ?? this.team,
      gamebasePlayerId: gamebasePlayerId ?? this.gamebasePlayerId,
      customPoints: customPoints ?? this.customPoints,
      pair: pair ?? this.pair,
      onlineRating: onlineRating,
      cloudRating: cloudRating,
    );
  }

  String get displayName => name;
  String get displayTitle => title.isNotEmpty ? title : '';
  String get displayRating => rating > 0 ? rating.toString() : 'Unrated';

  @override
  bool operator ==(Object other) {
    if (identical(this, other)) return true;
    return other is PlayerCard &&
        other.name == name &&
        other.federation == federation &&
        other.title == title &&
        other.rating == rating &&
        other.countryCode == countryCode &&
        other.fideId == fideId &&
        other.team == team &&
        other.gamebasePlayerId == gamebasePlayerId &&
        other.customPoints == customPoints &&
        other.onlineRating == onlineRating &&
        other.pair == pair;
  }

  // [pair] is left out on purpose: equal cards still hash equal, and a 1v1
  // card hashes exactly as it did before pairs existed.
  @override
  int get hashCode {
    return Object.hash(
      name,
      federation,
      title,
      rating,
      countryCode,
      fideId,
      team,
      gamebasePlayerId,
      customPoints,
    );
  }
}

enum GameStatus {
  ongoing,
  whiteWins,
  blackWins,
  draw,
  unknown;

  static GameStatus fromString(String? status) {
    if (status == null || status.trim().isEmpty) {
      return GameStatus.unknown;
    }

    final normalizedStatus = status.trim();
    final upper = normalizedStatus.toUpperCase();

    switch (normalizedStatus) {
      case '1-0':
        return GameStatus.whiteWins;
      case '0-1':
        return GameStatus.blackWins;
      case '1/2-1/2':
      case '1/2':
      case '½-½':
      case '½':
      case '0.5-0.5':
        return GameStatus.draw;
      case '*':
        return GameStatus.ongoing;
      default:
        // Support Gamebase API result codes (W/B/D)
        switch (upper) {
          case 'W':
            return GameStatus.whiteWins;
          case 'B':
            return GameStatus.blackWins;
          case 'D':
          case 'DRAW':
            return GameStatus.draw;
          default:
            return GameStatus.unknown;
        }
    }
  }

  String get displayText {
    switch (this) {
      case GameStatus.whiteWins:
        return '1-0';
      case GameStatus.blackWins:
        return '0-1';
      case GameStatus.draw:
        return '½-½';
      case GameStatus.ongoing:
        return '*';
      case GameStatus.unknown:
        return '';
    }
  }

  bool get isFinished {
    return this != GameStatus.ongoing && this != GameStatus.unknown;
  }

  bool get isOngoing {
    return this == GameStatus.ongoing;
  }
}
