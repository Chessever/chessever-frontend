import 'package:chessever2/repository/supabase/game/games.dart';
import 'package:chessever2/screens/head_to_head/head_to_head_links.dart';
import 'package:chessever2/screens/tour_detail/bracket/utils/knockout_bracket_builder.dart';
import 'package:chessever2/screens/tour_detail/bracket/utils/knockout_round_name.dart';
import 'package:chessever2/screens/chessboard/widgets/chess_board_from_fen_new.dart'
    show showGameShareOverlay;
import 'package:chessever2/screens/library/widgets/library_context_menu.dart';
import 'package:chessever2/screens/library/widgets/menu_preview_surface.dart';
import 'package:chessever2/screens/my_space/actions/space_menu_action.dart';
import 'package:chessever2/screens/tour_detail/bracket/models/knockout_bracket.dart';
import 'package:chessever2/screens/tour_detail/bracket/utils/bracket_game_result.dart';
import 'package:chessever2/screens/tour_detail/games_tour/models/games_tour_model.dart';
import 'package:chessever2/screens/tour_detail/games_tour/utils/game_space_shortcut.dart';
import 'package:chessever2/theme/app_colors.dart';
import 'package:chessever2/utils/haptic_feedback_service.dart';
import 'package:chessever2/widgets/card_context_menu.dart';
import 'package:chessever2/widgets/federation_flag.dart';
import 'package:chessever2/widgets/popup_glass.dart';
import 'package:chessever2/widgets/smooth_bottom_sheet.dart';
import 'package:flutter/material.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';

Future<void> showKnockoutMatchSheet({
  required BuildContext context,
  required KnockoutMatch match,
  required ValueChanged<Games> onGameTap,
  VoidCallback? onHeadToHead,
}) async {
  await showGlassModalBottomSheet<void>(
    context: context,
    useSafeArea: true,
    isScrollControlled: true,
    builder:
        (sheetContext) => _KnockoutMatchSheet(
          match: match,
          onGameTap: (game) {
            Navigator.of(sheetContext).pop();
            WidgetsBinding.instance.addPostFrameCallback(
              (_) => onGameTap(game),
            );
          },
          onHeadToHead: onHeadToHead == null
              ? null
              : () {
                  Navigator.of(sheetContext).pop();
                  WidgetsBinding.instance.addPostFrameCallback(
                    (_) => onHeadToHead(),
                  );
                },
        ),
  );
}

class _KnockoutMatchSheet extends StatelessWidget {
  const _KnockoutMatchSheet({
    required this.match,
    required this.onGameTap,
    this.onHeadToHead,
  });

  final KnockoutMatch match;
  final ValueChanged<Games> onGameTap;
  final VoidCallback? onHeadToHead;

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final maxHeight = MediaQuery.sizeOf(context).height * 0.76;
    final liveGameId = _liveGameId(match);

    return ConstrainedBox(
      constraints: BoxConstraints(maxHeight: maxHeight),
      child: Padding(
        padding: const EdgeInsets.fromLTRB(10, 0, 10, 10),
        // A floating card of the popups' frosted glass: its lit rim is the
        // edge, its one tight contact shadow the lift.
        child: PopupGlass(
          key: const ValueKey('knockout-match-sheet'),
          borderRadius: BorderRadius.circular(22),
          tone: colors.surface,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              const SizedBox(height: 10),
              Container(
                width: 36,
                height: 4,
                decoration: BoxDecoration(
                  color: colors.textPrimary.withValues(alpha: 0.2),
                  borderRadius: BorderRadius.circular(2),
                ),
              ),
              Padding(
                padding: const EdgeInsets.fromLTRB(18, 16, 12, 14),
                child: Row(
                  children: [
                    Expanded(
                      child: Text(
                        'Match details',
                        style: TextStyle(
                          fontFamily: 'InterDisplay',
                          color: colors.textPrimary,
                          fontSize: 18,
                          height: 1.2,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                    ),
                    IconButton(
                      tooltip: 'Close',
                      onPressed: () => Navigator.of(context).pop(),
                      icon: const Icon(Icons.close_rounded),
                      color: colors.iconSecondary,
                      visualDensity: VisualDensity.compact,
                    ),
                  ],
                ),
              ),
              Padding(
                padding: const EdgeInsets.fromLTRB(14, 0, 14, 14),
                child: _AggregateCard(match: match),
              ),
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 18),
                child: HeadToHeadHeading(
                  above: 2,
                  below: 8,
                  onOpen: onHeadToHead,
                  heading: Row(
                    children: [
                      Text(
                        'Games',
                        style: TextStyle(
                          fontFamily: 'InterDisplay',
                          color: colors.textPrimary,
                          fontSize: 13,
                          height: 1,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                      const SizedBox(width: 7),
                      Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 7,
                          vertical: 3,
                        ),
                        decoration: BoxDecoration(
                          color: colors.surfaceRecessed,
                          borderRadius: BorderRadius.circular(8),
                        ),
                        child: Text(
                          '${match.games.length}',
                          style: TextStyle(
                            fontFamily: 'InterDisplay',
                            color: colors.textSecondary,
                            fontSize: 10,
                            height: 1,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
              Flexible(
                child: ListView.separated(
                  shrinkWrap: true,
                  padding: const EdgeInsets.fromLTRB(14, 0, 14, 18),
                  itemCount: match.games.length,
                  separatorBuilder: (_, _) => const SizedBox(height: 8),
                  itemBuilder: (context, index) {
                    final game = match.games[index];
                    void open() {
                      HapticFeedbackService.navigation();
                      onGameTap(game);
                    }

                    final tile = _LegTile(
                      game: game,
                      label: knockoutMatchLegLabel(match.games, index),
                      isLive: game.id == liveGameId,
                      onTap: open,
                    );
                    // Long-press lifts the leg into the same game menu every
                    // other game card raises: open, share, My Space.
                    return Consumer(
                      builder:
                          (context, ref, _) => CardContextMenu(
                            onPreviewTap: open,
                            actions:
                                (tileContext) =>
                                    _legMenuActions(tileContext, ref, game, open),
                            // The leg's fill is translucent over the sheet; a
                            // plate of the sheet's colour keeps its lifted copy
                            // reading the same over the menu scrim.
                            child: MenuPreviewSurface(
                              color: context.colors.surface,
                              outset: EdgeInsets.zero,
                              borderRadius: BorderRadius.circular(12),
                              child: tile,
                            ),
                          ),
                    );
                  },
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// The leg's game as the shared game model, so its pin is the same shortcut
/// the Games tab and the board make for this game.
List<LibraryMenuAction> _legMenuActions(
  BuildContext context,
  WidgetRef ref,
  Games game,
  VoidCallback open,
) {
  final model = _legGameModel(game);
  final spaceDraft = model == null ? null : gameSpaceShortcutDraft(model);
  return [
    LibraryMenuAction(
      icon: Icons.open_in_new_rounded,
      label: 'Open game',
      onSelected: open,
    ),
    if (model != null)
      LibraryMenuAction(
        icon: Icons.ios_share_rounded,
        label: 'Share',
        onSelected: () => showGameShareOverlay(context, ref, model),
      ),
    if (spaceDraft != null)
      spaceMenuAction(context: context, ref: ref, draft: spaceDraft),
  ];
}

/// [GamesTourModel.fromGameIndex] throws for a leg whose pairing is not
/// filled in yet (fewer than two players, or a blank name). Such a leg keeps
/// only "Open game" instead of a long-press that throws.
GamesTourModel? _legGameModel(Games game) {
  try {
    return GamesTourModel.fromGameIndex(game);
  } catch (e) {
    debugPrint('[KnockoutMatchSheet] leg ${game.id} has no game model: $e');
    return null;
  }
}

class _AggregateCard extends StatelessWidget {
  const _AggregateCard({required this.match});

  final KnockoutMatch match;

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;

    return Container(
      decoration: BoxDecoration(
        color: colors.popup,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: colors.divider),
      ),
      child: Column(
        children: [
          _AggregateParticipantRow(
            participant: match.participant1,
            score: match.participant1Score,
            isWinner: match.winner?.id == match.participant1.id,
            isEliminated:
                match.winner != null &&
                match.winner?.id != match.participant1.id,
            isLive: match.isLive,
          ),
          Divider(height: 1, thickness: 1, color: colors.divider),
          _AggregateParticipantRow(
            participant: match.participant2,
            score: match.participant2Score,
            isWinner: match.winner?.id == match.participant2.id,
            isEliminated:
                match.winner != null &&
                match.winner?.id != match.participant2.id,
            isLive: false,
          ),
        ],
      ),
    );
  }
}

class _AggregateParticipantRow extends StatelessWidget {
  const _AggregateParticipantRow({
    required this.participant,
    required this.score,
    required this.isWinner,
    required this.isEliminated,
    required this.isLive,
  });

  final BracketParticipant participant;
  final double score;
  final bool isWinner;
  final bool isEliminated;
  final bool isLive;

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final hasFlag = FederationFlag.hasVisibleFlag(participant.federation);

    return SizedBox(
      height: 54,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 14),
        child: Row(
          children: [
            if (isLive) ...[
              Container(
                width: 6,
                height: 6,
                decoration: BoxDecoration(
                  color: colors.accentText,
                  shape: BoxShape.circle,
                ),
              ),
              const SizedBox(width: 8),
            ],
            if (hasFlag) ...[
              FederationFlag(
                federation: participant.federation,
                width: 20,
                height: 14,
                borderRadius: BorderRadius.circular(2),
              ),
              const SizedBox(width: 9),
            ],
            Expanded(
              child: Text(
                participant.displayName,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  fontFamily: 'InterDisplay',
                  color:
                      isEliminated ? colors.textTertiary : colors.textPrimary,
                  fontSize: 14,
                  height: 1,
                  fontWeight: isWinner ? FontWeight.w700 : FontWeight.w600,
                ),
              ),
            ),
            if (isWinner) ...[
              Icon(Icons.check_rounded, size: 17, color: context.colors.accentText),
              const SizedBox(width: 5),
            ],
            Text(
              _scoreLabel(score),
              style: TextStyle(
                fontFamily: 'InterDisplay',
                color:
                    isWinner
                        ? context.colors.accentText
                        : isEliminated
                        ? colors.textTertiary
                        : colors.textPrimary,
                fontSize: 19,
                height: 1,
                fontWeight: FontWeight.w700,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _LegTile extends StatelessWidget {
  const _LegTile({
    required this.game,
    required this.label,
    required this.isLive,
    required this.onTap,
  });

  final Games game;
  final String label;
  final bool isLive;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final players = game.players ?? const <Player>[];
    final whiteName = players.isNotEmpty ? players.first.name : '';
    final blackName = players.length > 1 ? players[1].name : '';
    final parsedResult = bracketGameResult(game);
    final result =
        isLive
            ? 'LIVE'
            : parsedResult.displayText.isNotEmpty
            ? parsedResult.displayText
            : '—';

    return Material(
      color: Colors.transparent,
      child: InkWell(
        key: ValueKey('bracket-leg-${game.id}'),
        onTap: onTap,
        borderRadius: BorderRadius.circular(12),
        child: Ink(
          padding: const EdgeInsets.fromLTRB(13, 11, 10, 11),
          decoration: BoxDecoration(
            color: colors.surfaceRecessed.withValues(
              alpha: context.isLightTheme ? 0.72 : 0.62,
            ),
            borderRadius: BorderRadius.circular(12),
            border: Border.all(color: colors.divider.withValues(alpha: 0.72)),
          ),
          child: Row(
            children: [
              Container(
                width: 34,
                height: 34,
                decoration: BoxDecoration(
                  color:
                      isLive
                          ? colors.brand.withValues(alpha: 0.12)
                          : colors.surface,
                  borderRadius: BorderRadius.circular(9),
                ),
                child: Icon(
                  isLive
                      ? Icons.radio_button_checked_rounded
                      : Icons.sports_esports_outlined,
                  size: 17,
                  color: isLive ? context.colors.accentText : colors.iconSecondary,
                ),
              ),
              const SizedBox(width: 11),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      label,
                      style: TextStyle(
                        fontFamily: 'InterDisplay',
                        color: colors.textPrimary,
                        fontSize: 12.5,
                        height: 1.1,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                    if (whiteName.isNotEmpty || blackName.isNotEmpty) ...[
                      const SizedBox(height: 4),
                      Text(
                        '$whiteName${whiteName.isNotEmpty && blackName.isNotEmpty ? ' · ' : ''}$blackName',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontFamily: 'InterDisplay',
                          color: colors.textSecondary,
                          fontSize: 10.5,
                          height: 1,
                          fontWeight: FontWeight.w500,
                        ),
                      ),
                    ],
                  ],
                ),
              ),
              const SizedBox(width: 8),
              Text(
                result,
                style: TextStyle(
                  fontFamily: 'InterDisplay',
                  color: isLive ? context.colors.accentText : colors.textPrimary,
                  fontSize: isLive ? 10 : 13,
                  height: 1,
                  fontWeight: FontWeight.w700,
                  letterSpacing: isLive ? 0.3 : 0,
                ),
              ),
              const SizedBox(width: 5),
              Icon(
                Icons.chevron_right_rounded,
                color: colors.iconSecondary,
                size: 19,
              ),
            ],
          ),
        ),
      ),
    );
  }
}

String? _liveGameId(KnockoutMatch match) {
  if (!match.isLive) return null;
  final undecided = match.games
      .where((game) => bracketGameResult(game) == BracketGameResult.undecided)
      .toList(growable: false);
  if (undecided.isEmpty) return null;

  // Prefer the latest leg with actual move evidence. When a live round has
  // started but its first move has not arrived, the latest undecided leg is
  // still the only evidence-backed active candidate.
  for (final game in undecided.reversed) {
    if (game.lastMove?.trim().isNotEmpty ?? false) return game.id;
  }
  return undecided.last.id;
}

String _scoreLabel(double score) {
  if (score == score.roundToDouble()) return score.toInt().toString();
  return score.toStringAsFixed(1);
}

/// A match leg's label in the sheet (contract §5).
///
/// When the match's `[Round "A.B"]` tags number its games, the label is
/// "Game N": N is A when A varies across the match, else B (chess.com match
/// files, SCC `04.01` ... `04.21`), with the leg kind after it for a tiebreak
/// or decider ("Game 5 · Tiebreak"). Otherwise legs are counted by kind:
/// "Game 2", "Tiebreak 1", "Rapid tiebreak 2". The kind is read from the
/// round slug in any language ("esitlik-bozma-maclar", "desempate").
String knockoutMatchLegLabel(List<Games> games, int index) {
  final kinds = [for (final game in games) _legKindOf(game)];
  final kind = kinds[index];
  final tags = roundTagGameOrder(games.map((game) => game.pgn));
  if (tags.gameNumbers.isNotEmpty) {
    final gameNumber = tags.gameNumbers[games[index].pgn];
    if (gameNumber != null) {
      final suffix = _legSuffix(kind);
      return suffix == null ? 'Game $gameNumber' : 'Game $gameNumber · $suffix';
    }
  }
  final sameKindBefore = kinds
      .take(index)
      .where((candidate) => candidate == kind)
      .length;
  return switch (kind) {
    _LegKind.game => 'Game ${sameKindBefore + 1}',
    _LegKind.rapid => 'Rapid tiebreak ${sameKindBefore + 1}',
    _LegKind.blitz => 'Blitz tiebreak ${sameKindBefore + 1}',
    _LegKind.tiebreak => 'Tiebreak ${sameKindBefore + 1}',
    _LegKind.decider => 'Armageddon',
  };
}

enum _LegKind { game, rapid, blitz, tiebreak, decider }

String? _legSuffix(_LegKind kind) => switch (kind) {
  _LegKind.game => null,
  _LegKind.rapid => 'Rapid tiebreak',
  _LegKind.blitz => 'Blitz tiebreak',
  _LegKind.tiebreak => 'Tiebreak',
  _LegKind.decider => 'Armageddon',
};

_LegKind _legKindOf(Games game) {
  for (final text in [
    game.roundSlug.replaceAll(RegExp(r'[-_]+'), ' '),
    game.name ?? '',
  ]) {
    final parsed = parseKnockoutRoundName(text);
    switch (parsed.legKind) {
      case KnockoutLegKind.decider:
        return _LegKind.decider;
      case KnockoutLegKind.tiebreak:
      case KnockoutLegKind.timeControl:
        final folded = foldKnockoutRoundName(text);
        if (RegExp(r'\b(?:rapid|hizli|rapida|rapide)\b').hasMatch(folded)) {
          return _LegKind.rapid;
        }
        if (RegExp(r'\bblitz\b').hasMatch(folded) || folded.contains('блиц')) {
          return _LegKind.blitz;
        }
        return _LegKind.tiebreak;
      // A reset is a stage of its own; inside it, its legs are games.
      case KnockoutLegKind.reset:
      case KnockoutLegKind.game:
      case KnockoutLegKind.none:
        continue;
    }
  }
  return _LegKind.game;
}
