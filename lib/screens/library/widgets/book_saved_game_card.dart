import 'package:chessever2/repository/library/models/saved_analysis.dart';
import 'package:chessever2/repository/library/library_game_event.dart';
import 'package:chessever2/screens/library/utils/load_saved_analysis.dart';
import 'package:chessever2/screens/library/widgets/library_game_card.dart';
import 'package:chessever2/screens/library/widgets/saved_game_actions.dart';
import 'package:chessever2/screens/tour_detail/games_tour/models/games_tour_model.dart';
import 'package:chessever2/screens/chessboard/analysis/chess_game.dart';
import 'package:chessever2/widgets/card_context_menu.dart';
import 'package:flutter/material.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';

class BookSavedGameCard extends ConsumerWidget {
  const BookSavedGameCard({
    super.key,
    required this.analysis,
    this.onTap,
    this.tagCounts,
    this.onDelete,
    this.onChanged,
    this.readOnly = false,
    this.databaseName,
    this.beforeContentAction,
  });

  final SavedAnalysis analysis;
  final VoidCallback? onTap;

  /// Folder-wide tag → game-count map. When supplied, the card sorts its tag
  /// chips by count desc so the dominant tag in the enclosing database
  /// surfaces leftmost.
  final Map<String, int>? tagCounts;

  /// Host's remove handler (it owns the undo snack and the list refresh).
  /// When null the long-press menu hides its destructive row.
  final Future<void> Function()? onDelete;

  /// Called after an action that can change this game (edit, move) so the
  /// enclosing list can reload.
  final VoidCallback? onChanged;

  /// Games inside a subscribed database are not owned by this user, so the
  /// menu drops everything that would write.
  final bool readOnly;

  /// Where the game is saved, said on the card itself: a search lists games
  /// from every database together. The card then keeps no empty tag line.
  final String? databaseName;

  /// The host's Premium gate, asked before a menu row opens, edits, shares or
  /// copies the game. [onTap] asks it itself.
  final Future<bool> Function()? beforeContentAction;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    void open() {
      final handler = onTap;
      if (handler != null) {
        handler();
      } else {
        loadSavedAnalysis(context, analysis);
      }
    }

    // Long-press and the 3-dot open one menu, with this card lifted in place
    // as its own preview. The 3-dot sits in the tag slot's empty end, sized
    // to the footer's time-control coin; it takes no room, so the card lays
    // out exactly as it would without it.
    return CardContextMenu(
      onPreviewTap: open,
      actions:
          (cardContext) => savedGameMenuActions(
            context: cardContext,
            ref: ref,
            analysis: analysis,
            onOpen: open,
            onDelete: onDelete,
            onChanged: onChanged,
            readOnly: readOnly,
            beforeContentAction: beforeContentAction,
          ),
      child: _card(
        context,
        trailing: CardMoreButton(size: LibraryGameCard.trailingGlyphSize),
      ),
    );
  }

  Widget _card(BuildContext context, {Widget? trailing}) {
    final game = _bookAnalysisToGamesTourModel(analysis);
    final eventName = _eventNameFromMetadata(
      analysis.chessGame.metadata,
      whiteName: game.whitePlayer.name,
      blackName: game.blackPlayer.name,
    );

    return LibraryGameCard(
      game: game,
      eventName: eventName,
      tags: analysis.tags,
      reserveTagSlot: databaseName == null,
      footerNote: databaseName == null ? null : 'In $databaseName',
      tagCounts: tagCounts,
      onTap: onTap ?? () => loadSavedAnalysis(context, analysis),
      trailing: trailing,
    );
  }

  GamesTourModel _bookAnalysisToGamesTourModel(SavedAnalysis analysis) {
    final md = analysis.chessGame.metadata;
    final whiteName = md['White'] as String? ?? 'White';
    final blackName = md['Black'] as String? ?? 'Black';
    final whiteTitle = (md['WhiteTitle'] ?? '').toString().trim();
    final blackTitle = (md['BlackTitle'] ?? '').toString().trim();
    final whiteCountryCode = _countryCodeFromMetadata(md, isWhite: true);
    final blackCountryCode = _countryCodeFromMetadata(md, isWhite: false);
    final whiteElo = _parseRating(md['WhiteElo']);
    final blackElo = _parseRating(md['BlackElo']);

    final result = (md['Result'] as String? ?? '*').trim();
    final status = GameStatus.fromString(result);

    final mainline = analysis.chessGame.mainline;
    final last = mainline.isNotEmpty ? mainline.last : null;

    final (whiteClockSeconds, blackClockSeconds) = _extractClockSeconds(
      mainline,
    );

    final eco = md['ECO']?.toString() ?? '';
    final openingName = md['Opening']?.toString() ?? '';
    final event =
        md['Event']?.toString() ?? md['Site']?.toString() ?? 'library';
    final round = md['Round']?.toString() ?? 'saved_analysis';
    // Speed word first: `TimeControl` is the PGN machine field
    // (`40/5400+30:1800+30`) and this row wants "Standard".
    final tcCategory = md['TcCategory']?.toString();
    final timeControl =
        (tcCategory != null && tcCategory.isNotEmpty)
            ? tcCategory
            : md['TimeControl']?.toString();
    final dateStr = md['Date']?.toString();

    DateTime? parsedDate;
    if (dateStr != null && dateStr.isNotEmpty) {
      try {
        if (dateStr.contains('.')) {
          final parts = dateStr.split('.');
          if (parts.length == 3) {
            final year = int.tryParse(parts[0]);
            final month = int.tryParse(parts[1]);
            final day = int.tryParse(parts[2]);
            if (year != null && month != null && day != null) {
              parsedDate = DateTime(year, month, day);
            }
          }
        } else {
          parsedDate = DateTime.tryParse(dateStr);
        }
      } catch (_) {}
    }

    return GamesTourModel(
      gameId: analysis.id,
      source: GameSource.savedAnalysis,
      whitePlayer: PlayerCard(
        name: whiteName,
        federation: whiteCountryCode,
        title: whiteTitle,
        rating: whiteElo,
        countryCode: whiteCountryCode,
        team: null,
      ),
      blackPlayer: PlayerCard(
        name: blackName,
        federation: blackCountryCode,
        title: blackTitle,
        rating: blackElo,
        countryCode: blackCountryCode,
        team: null,
      ),
      whiteTimeDisplay: '--:--',
      blackTimeDisplay: '--:--',
      whiteClockCentiseconds: (whiteClockSeconds ?? 0) * 100,
      blackClockCentiseconds: (blackClockSeconds ?? 0) * 100,
      whiteClockSeconds: whiteClockSeconds,
      blackClockSeconds: blackClockSeconds,
      gameStatus: status,
      roundId: round,
      tourId: event,
      timeControl: timeControl,
      lastMoveTime: parsedDate,
      lastMove: last?.uci,
      fen: last?.fen ?? analysis.chessGame.startingFen,
      eco: eco.isNotEmpty ? eco : null,
      openingName: openingName.isNotEmpty ? openingName : null,
    );
  }

  String _eventNameFromMetadata(
    Map<String, dynamic> md, {
    required String whiteName,
    required String blackName,
  }) {
    return chooseLibraryEventName(
          metadataEvent: md['Event']?.toString(),
          site: md['Site']?.toString(),
          whiteName: whiteName,
          blackName: blackName,
        ) ??
        'Library';
  }

  int _parseRating(Object? raw) {
    final value = raw?.toString().trim() ?? '';
    if (value.isEmpty) return 0;
    return int.tryParse(value) ?? 0;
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

  (int?, int?) _extractClockSeconds(List<ChessMove> mainline) {
    String? lastWhiteClock;
    String? lastBlackClock;

    for (final move in mainline) {
      final clock = move.clockTime;
      if (clock == null || clock.isEmpty) continue;

      // `ChessMove.turn` is the side to move AFTER the move.
      // If it's black to move, white just moved (white clock).
      if (move.turn == ChessColor.black) {
        lastWhiteClock = clock;
      } else if (move.turn == ChessColor.white) {
        lastBlackClock = clock;
      }
    }

    return (
      _parseClockToSeconds(lastWhiteClock),
      _parseClockToSeconds(lastBlackClock),
    );
  }

  int? _parseClockToSeconds(String? clock) {
    if (clock == null || clock.trim().isEmpty) return null;

    final parts = clock.trim().split(':').map((p) => p.trim()).toList();
    if (parts.length == 2) {
      final m = int.tryParse(parts[0]);
      final s = int.tryParse(parts[1]);
      if (m == null || s == null) return null;
      return m * 60 + s;
    }
    if (parts.length == 3) {
      final h = int.tryParse(parts[0]);
      final m = int.tryParse(parts[1]);
      final s = int.tryParse(parts[2]);
      if (h == null || m == null || s == null) return null;
      return h * 3600 + m * 60 + s;
    }
    return null;
  }
}
