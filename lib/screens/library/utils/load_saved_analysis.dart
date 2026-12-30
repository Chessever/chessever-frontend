import 'dart:async';

import 'package:chessever2/repository/library/library_repository.dart';
import 'package:chessever2/repository/library/library_game_event.dart';
import 'package:chessever2/repository/library/models/saved_analysis.dart';
import 'package:chessever2/repository/library/saved_game_edits.dart';
import 'package:chessever2/screens/chessboard/chess_board_screen_new.dart';
import 'package:chessever2/screens/chessboard/notation/notation_tree.dart';
import 'package:chessever2/screens/chessboard/provider/chess_board_screen_provider_new.dart';
import 'package:chessever2/screens/chessboard/utils/game_share_utils.dart';
import 'package:chessever2/screens/tour_detail/games_tour/models/games_tour_model.dart';
import 'package:chessever2/screens/chessboard/analysis/chess_game.dart'
    show ChessColor, ChessMove;
import 'package:chessever2/utils/own_route.dart';
import 'package:chessever2/utils/pgn_clock_utils.dart';
import 'package:flutter/material.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';

/// Navigates to chess board screen with a loaded saved analysis (single game, no swiping)
///
/// This creates a SavedAnalysisData from the SavedAnalysis and passes it
/// to ChessBoardScreenNew for full state restoration including:
/// - All variations from the ChessGame tree
/// - variationComments restoration
/// - movePointer navigation position (via lastViewedPosition)
/// - isBoardFlipped preference (from analysisState)
Future<void> loadSavedAnalysis(
  BuildContext context,
  SavedAnalysis analysis, {
  bool showSaveAnalysisOnLoad = false,
}) async {
  var resolvedAnalysis = analysis;
  final container = ProviderScope.containerOf(context, listen: false);

  // Update last opened timestamp but don't block navigation on errors
  try {
    final repository = container.read(libraryRepositoryProvider);
    final latest = await repository.getSavedAnalysis(analysis.id);
    if (latest != null) {
      resolvedAnalysis = latest;
    }
    await repository.updateLastOpened(analysis.id);
  } catch (_) {
    // Best-effort update; proceed even if we cannot write
  }

  [resolvedAnalysis] = await container
      .read(savedGameEditsProvider)
      .overAll([resolvedAnalysis], opened: 0);

  // A second tap can land while the row is read: one board per game, since
  // two of them save over each other.
  if (!context.mounted || !isPageOnTop(context)) return;

  // Convert SavedAnalysis to GamesTourModel format
  final game = convertSavedAnalysisToGame(resolvedAnalysis);

  // Create SavedAnalysisData for full state restoration
  final savedAnalysisData = createSavedAnalysisData(resolvedAnalysis);

  // Navigate to chess board with saved analysis data
  await Navigator.of(context).push(
    MaterialPageRoute(
      builder:
          (_) => ChessBoardScreenNew(
            currentIndex: 0,
            games: [game],
            viewSource: ChessboardView.tour,
            savedAnalysisData: savedAnalysisData,
            showGamebaseButton: false,
            showSaveAnalysisOnLoad: showSaveAnalysisOnLoad,
          ),
    ),
  );
}

/// Navigates to chess board screen with swiping support across multiple saved analyses.
///
/// Converts all analyses to GamesTourModel (with PGN for swiped-to games)
/// and passes the tapped game's SavedAnalysisData for full state restoration.
Future<void> loadSavedAnalysisWithSwiping(
  BuildContext context,
  List<SavedAnalysis> allAnalyses,
  int tappedIndex, {
  bool readOnly = false,
}) async {
  var analysesForNavigation = List<SavedAnalysis>.from(allAnalyses);
  final container = ProviderScope.containerOf(context, listen: false);
  var tappedAnalysis = analysesForNavigation[tappedIndex];

  // Update last opened timestamp but don't block navigation on errors
  if (!readOnly) {
    try {
      final repository = container.read(libraryRepositoryProvider);
      final latest = await repository.getSavedAnalysis(tappedAnalysis.id);
      if (latest != null) {
        tappedAnalysis = latest;
        analysesForNavigation[tappedIndex] = latest;
      }
      await repository.updateLastOpened(tappedAnalysis.id);
    } catch (_) {
      // Best-effort update; proceed even if we cannot write
    }
  }

  if (!readOnly) {
    analysesForNavigation = await container
        .read(savedGameEditsProvider)
        .overAll(analysesForNavigation, opened: tappedIndex);
  }

  if (!context.mounted || !isPageOnTop(context)) return;

  // Convert all analyses to GamesTourModel with PGN populated for swiping
  final games = analysesForNavigation.map(convertSavedAnalysisToGame).toList();
  final savedAnalysesDataByIndex = analysesForNavigation
      .map(
        (analysis) =>
            readOnly
                ? createReadOnlySavedAnalysisData(analysis)
                : createSavedAnalysisData(analysis),
      )
      .toList(growable: false);

  // Create SavedAnalysisData for the tapped game only
  final savedAnalysisData = savedAnalysesDataByIndex[tappedIndex];

  await Navigator.of(context).push(
    MaterialPageRoute(
      builder:
          (_) => ChessBoardScreenNew(
            currentIndex: tappedIndex,
            games: games,
            viewSource: ChessboardView.tour,
            savedAnalysisData: savedAnalysisData,
            savedAnalysesDataByIndex: savedAnalysesDataByIndex,
            showGamebaseButton: false,
          ),
    ),
  );
}

/// Creates SavedAnalysisData from SavedAnalysis for state restoration
SavedAnalysisData createSavedAnalysisData(SavedAnalysis analysis) {
  // Extract board flip preference from analysisState (snake_case from DB)
  final isBoardFlipped =
      analysis.analysisState['is_board_flipped'] as bool? ?? false;

  // Extract movePointer from analysisState if saved (snake_case from DB)
  List<int>? movePointer;
  final savedPointer = analysis.analysisState['move_pointer'];
  if (savedPointer is List) {
    movePointer = savedPointer.cast<int>();
  }

  return SavedAnalysisData(
    analysisId: analysis.id,
    sourceGameId: analysis.sourceGameId,
    chessGame: analysis.chessGame,
    variationComments: analysis.variationComments,
    moveNags: analysis.moveNags,
    movePointer: movePointer,
    isBoardFlipped: isBoardFlipped,
    lastViewedPosition: analysis.lastViewedPosition,
    title: analysis.title,
    folderId: analysis.folderId,
    tags: analysis.tags,
  );
}

/// Creates a read-only SavedAnalysisData (no analysisId, so board won't save back).
/// Used for shared/subscribed database games.
SavedAnalysisData createReadOnlySavedAnalysisData(SavedAnalysis analysis) {
  return SavedAnalysisData(
    analysisId: null,
    sourceGameId: analysis.sourceGameId,
    chessGame: analysis.chessGame,
    variationComments: analysis.variationComments,
    moveNags: analysis.moveNags,
    movePointer: null,
    isBoardFlipped: false,
    lastViewedPosition: analysis.lastViewedPosition,
    tags: analysis.tags,
  );
}

/// Converts a SavedAnalysis to GamesTourModel format
///
/// This creates a minimal GamesTourModel that the chess board can display.
/// Uses analysis.id as gameId to avoid conflicts with live games.
/// PGN is populated via exportGameToPgn so swiped-to games can load moves.
GamesTourModel convertSavedAnalysisToGame(SavedAnalysis analysis) {
  final chessGame = analysis.chessGame;

  // Extract player info from metadata
  final md = chessGame.metadata;
  final whiteName = md['White'] as String? ?? 'White';
  final blackName = md['Black'] as String? ?? 'Black';
  final result = md['Result'] as String? ?? '*';
  final whiteTitle = (md['WhiteTitle'] ?? '').toString().trim();
  final blackTitle = (md['BlackTitle'] ?? '').toString().trim();
  final whiteRating = _parseRating(md['WhiteElo']);
  final blackRating = _parseRating(md['BlackElo']);
  final whiteCountryCode = _countryCodeFromMetadata(md, isWhite: true);
  final blackCountryCode = _countryCodeFromMetadata(md, isWhite: false);

  // Create player cards with minimal info. FIDE ids (present in PGN metadata)
  // are recovered so the games-tab color filter can identify each side.
  final whitePlayer = PlayerCard(
    name: whiteName,
    federation: whiteCountryCode,
    title: whiteTitle,
    rating: whiteRating,
    countryCode: whiteCountryCode,
    team: null,
    fideId: _parseFideId(md['WhiteFideId']),
  );

  final blackPlayer = PlayerCard(
    name: blackName,
    federation: blackCountryCode,
    title: blackTitle,
    rating: blackRating,
    countryCode: blackCountryCode,
    team: null,
    fideId: _parseFideId(md['BlackFideId']),
  );

  final eco = md['ECO']?.toString();
  final openingName = md['Opening']?.toString();
  final event =
      chooseLibraryEventName(
        metadataEvent: md['Event']?.toString(),
        site: md['Site']?.toString(),
        whiteName: whiteName,
        blackName: blackName,
      ) ??
      'library';
  final round = md['Round']?.toString() ?? 'saved_analysis';
  final date = md['Date']?.toString();
  // Prefer the broadcast time-control category captured at like-time
  // ('standard'/'rapid'/'blitz') — the raw PGN TimeControl increment string
  // can't be interpreted by the time-control filter. Falls back to it anyway.
  final tcCategory = md['TcCategory']?.toString();
  final timeControl =
      (tcCategory != null && tcCategory.isNotEmpty)
          ? tcCategory
          : md['TimeControl']?.toString();
  final isOnline = md['IsOnline']?.toString().toLowerCase() == 'true';

  DateTime? parsedDate;
  if (date != null && date.isNotEmpty) {
    // Attempt to parse PGN date format (YYYY.MM.DD) or standard ISO format
    try {
      if (date.contains('.')) {
        final parts = date.split('.');
        if (parts.length == 3) {
          final year = int.tryParse(parts[0]);
          final month = int.tryParse(parts[1]);
          final day = int.tryParse(parts[2]);
          if (year != null && month != null && day != null) {
            parsedDate = DateTime(year, month, day);
          }
        }
      } else {
        parsedDate = DateTime.tryParse(date);
      }
    } catch (_) {}
  }

  final whiteTimeDisplay = md['WhiteTimeDisplay']?.toString() ?? '--:--';
  final blackTimeDisplay = md['BlackTimeDisplay']?.toString() ?? '--:--';
  final whiteClockSeconds = _savedClockSeconds(
    md,
    chessGame.mainline,
    isWhite: true,
  );
  final blackClockSeconds = _savedClockSeconds(
    md,
    chessGame.mainline,
    isWhite: false,
  );
  final boardNr =
      md['BoardNr'] != null ? int.tryParse(md['BoardNr'].toString()) : null;
  final tourSlug = md['TourSlug']?.toString();
  final roundSlug = md['RoundSlug']?.toString();

  // Determine tournament ID: prefer the saved UUID from sourceTournamentId
  // which allows fetching full event info (images, website, etc.)
  final tourId =
      (analysis.sourceTournamentId?.isNotEmpty == true)
          ? analysis.sourceTournamentId!
          : event;

  // Use analysis.id as gameId to avoid conflicts with live games
  // The original source game ID is preserved in analysis.sourceGameId
  return GamesTourModel(
    gameId: 'saved_analysis_${analysis.id}',
    // Original game id drives like/favorite identity (the synthetic gameId
    // above is only for board-state isolation), so likes match this game
    // everywhere else it appears.
    sourceGameId: analysis.sourceGameId,
    source: GameSource.savedAnalysis,
    whitePlayer: whitePlayer,
    blackPlayer: blackPlayer,
    whiteTimeDisplay: whiteTimeDisplay,
    blackTimeDisplay: blackTimeDisplay,
    whiteClockCentiseconds: (whiteClockSeconds ?? 0) * 100,
    blackClockCentiseconds: (blackClockSeconds ?? 0) * 100,
    whiteClockSeconds: whiteClockSeconds,
    blackClockSeconds: blackClockSeconds,
    boardNr: boardNr,
    tourSlug: tourSlug,
    roundSlug: roundSlug,
    gameStatus: GameStatus.fromString(result),
    roundId: round,
    tourId: tourId,
    timeControl: timeControl,
    isOnline: isOnline,
    // PGN populated for swiped-to games (the tapped game uses savedAnalysisData
    // instead, which carries `moveNags` directly). Hydrating the reader's own
    // annotations here keeps a swiped-to game showing the same badges as the
    // tapped one rather than a bare move list.
    pgn: exportGameToPgn(
      mergeUserMoveNagsForExport(chessGame, analysis.moveNags),
    ),
    eco: eco,
    openingName: openingName,
    lastMoveTime: parsedDate,
  );
}

/// Lightweight SavedAnalysis → GamesTourModel mapping for list rendering and
/// filtering. Unlike [convertSavedAnalysisToGame] it does NOT export a PGN
/// (which walks the whole move tree), so it is cheap to call for every liked
/// game on each filter/search keystroke. Use the full converter only at
/// navigation time, when the board actually needs the moves.
GamesTourModel savedAnalysisToCardGame(SavedAnalysis analysis) {
  final md = analysis.chessGame.metadata;
  final whiteName = md['White'] as String? ?? 'White';
  final blackName = md['Black'] as String? ?? 'Black';
  final result = md['Result'] as String? ?? '*';
  final whiteTitle = (md['WhiteTitle'] ?? '').toString().trim();
  final blackTitle = (md['BlackTitle'] ?? '').toString().trim();
  final whiteRating = _parseRating(md['WhiteElo']);
  final blackRating = _parseRating(md['BlackElo']);
  final whiteCountryCode = _countryCodeFromMetadata(md, isWhite: true);
  final blackCountryCode = _countryCodeFromMetadata(md, isWhite: false);

  final eco = md['ECO']?.toString();
  final openingName = md['Opening']?.toString();
  final event =
      chooseLibraryEventName(
        metadataEvent: md['Event']?.toString(),
        site: md['Site']?.toString(),
        whiteName: whiteName,
        blackName: blackName,
      ) ??
      'library';
  final round = md['Round']?.toString() ?? 'saved_analysis';

  final tcCategory = md['TcCategory']?.toString();
  final timeControl =
      (tcCategory != null && tcCategory.isNotEmpty)
          ? tcCategory
          : md['TimeControl']?.toString();
  final isOnline = md['IsOnline']?.toString().toLowerCase() == 'true';

  final date = md['Date']?.toString();
  DateTime? parsedDate;
  if (date != null && date.isNotEmpty) {
    try {
      if (date.contains('.')) {
        final parts = date.split('.');
        if (parts.length == 3) {
          final year = int.tryParse(parts[0]);
          final month = int.tryParse(parts[1]);
          final day = int.tryParse(parts[2]);
          if (year != null && month != null && day != null) {
            parsedDate = DateTime(year, month, day);
          }
        }
      } else {
        parsedDate = DateTime.tryParse(date);
      }
    } catch (_) {}
  }

  final tourId =
      (analysis.sourceTournamentId?.isNotEmpty == true)
          ? analysis.sourceTournamentId!
          : event;

  // The game's final position and move, from the already parsed mainline,
  // so a card of it can draw the real board rather than a list row.
  final mainline = analysis.chessGame.mainline;
  final last = mainline.isEmpty ? null : mainline.last;
  final whiteClockSeconds = _savedClockSeconds(md, mainline, isWhite: true);
  final blackClockSeconds = _savedClockSeconds(md, mainline, isWhite: false);

  return GamesTourModel(
    gameId: analysis.id,
    sourceGameId: analysis.sourceGameId,
    source: GameSource.savedAnalysis,
    whitePlayer: PlayerCard(
      name: whiteName,
      federation: whiteCountryCode,
      title: whiteTitle,
      rating: whiteRating,
      countryCode: whiteCountryCode,
      team: null,
      fideId: _parseFideId(md['WhiteFideId']),
    ),
    blackPlayer: PlayerCard(
      name: blackName,
      federation: blackCountryCode,
      title: blackTitle,
      rating: blackRating,
      countryCode: blackCountryCode,
      team: null,
      fideId: _parseFideId(md['BlackFideId']),
    ),
    whiteTimeDisplay:
        whiteClockSeconds == null
            ? '--:--'
            : formatClockDisplayFromSeconds(whiteClockSeconds),
    blackTimeDisplay:
        blackClockSeconds == null
            ? '--:--'
            : formatClockDisplayFromSeconds(blackClockSeconds),
    whiteClockCentiseconds: (whiteClockSeconds ?? 0) * 100,
    blackClockCentiseconds: (blackClockSeconds ?? 0) * 100,
    whiteClockSeconds: whiteClockSeconds,
    blackClockSeconds: blackClockSeconds,
    gameStatus: GameStatus.fromString(result),
    roundId: round,
    tourId: tourId,
    timeControl: timeControl,
    isOnline: isOnline,
    eco: eco,
    openingName: openingName,
    lastMoveTime: parsedDate,
    fen: last?.fen ?? analysis.chessGame.startingFen,
    lastMove: last?.uci,
  );
}

/// A clock captured when liking the game, or the latest real PGN sample for
/// that side. Missing data stays null; even 00:00 is a real recorded clock.
int? _savedClockSeconds(
  Map<String, dynamic> metadata,
  List<ChessMove> mainline, {
  required bool isWhite,
}) {
  final side = isWhite ? 'White' : 'Black';
  final snapshot = int.tryParse('${metadata['${side}ClockSeconds'] ?? ''}');
  if (snapshot != null && snapshot >= 0) return snapshot;
  final display = parsePgnClockToSeconds(
    metadata['${side}TimeDisplay']?.toString(),
  );
  if (display != null && display >= 0) return display;
  for (var i = mainline.length - 1; i >= 0; i--) {
    if ((mainline[i].turn == ChessColor.white) != isWhite) continue;
    final seconds = parsePgnClockToSeconds(mainline[i].clockTime);
    if (seconds != null && seconds >= 0) return seconds;
  }
  return null;
}

int _parseRating(Object? raw) {
  final value = raw?.toString().trim() ?? '';
  if (value.isEmpty) return 0;
  return int.tryParse(value) ?? 0;
}

int? _parseFideId(Object? raw) {
  final value = raw?.toString().trim() ?? '';
  if (value.isEmpty) return null;
  return int.tryParse(value);
}

String _countryCodeFromMetadata(
  Map<String, dynamic> md, {
  required bool isWhite,
}) {
  final prefix = isWhite ? 'White' : 'Black';

  final candidates = <Object?>[
    md['${prefix}Fed'],
    md['${prefix}Federation'],
    md['${prefix}Country'],
    md['${prefix}FideFederation'],
    md['${prefix}Nationality'],
  ];

  for (final value in candidates) {
    final s = value?.toString().trim() ?? '';
    if (s.isNotEmpty) return s;
  }

  return '';
}
