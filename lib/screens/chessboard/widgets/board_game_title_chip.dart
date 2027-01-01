import 'package:chessever2/utils/string_utils.dart';
import 'package:chessever2/screens/tour_detail/games_tour/models/games_tour_model.dart';
import 'package:chessever2/theme/app_colors.dart';
import 'package:chessever2/theme/app_theme.dart';
import 'package:chessever2/utils/app_typography.dart';
import 'package:chessever2/utils/consultation_pair_registry.dart';
import 'package:chessever2/utils/responsive_helper.dart';
import 'package:chessever2/utils/switcher_layers.dart';
import 'package:chessever2/utils/tour_names.dart';
import 'package:flutter/material.dart';

/// A player's surname as the board's title chip shows it: the part before
/// the comma of "Surname, Given", else the last word that is not a suffix
/// ("Jr.", "III") nor an initial ("Gukesh D").
String boardGameTitleLastName(String fullName) {
  final name = fullName.trim();
  if (name.isEmpty) return fullName;

  // Handle "LastName, FirstName" format (common in chess)
  if (name.contains(',')) {
    final lastName = name.split(',').first.trim();
    if (lastName.isNotEmpty) return lastName;
  }

  // Suffixes to ignore when finding last name
  const suffixes = {
    'jr',
    'jr.',
    'sr',
    'sr.',
    'ii',
    'iii',
    'iv',
    'v',
    '2nd',
    '3rd',
    '4th',
    '5th',
  };

  final parts = name.split(' ').where((p) => p.isNotEmpty).toList();
  if (parts.isEmpty) return fullName;
  if (parts.length == 1) return parts.first;

  // Find the last part that isn't a suffix or an initial
  for (int i = parts.length - 1; i >= 0; i--) {
    if (!suffixes.contains(parts[i].toLowerCase()) &&
        parts[i].replaceAll('.', '').length > 1) {
      return parts[i];
    }
  }

  return parts.last;
}

/// The title chip's label uses both surnames for a consultation side.
String boardGameTitleLabel(GamesTourModel game) {
  String sideLabel(PlayerCard player) =>
      resolveConsultationPair(player, game.tourId)?.shortLabel ??
      boardGameTitleLastName(player.displayName);

  return '${sideLabel(game.whitePlayer)} vs ${sideLabel(game.blackPlayer)}';
}

/// Where the game was played, for a chip under which the board already names
/// both players: "Round 7 · Board 3" over the event. Null when the game knows
/// neither its round nor its board; the chip then names the players.
({String place, String event})? boardGameTitlePlace(GamesTourModel game) {
  final slug = game.roundSlug?.trim() ?? '';
  final board = game.boardNr;
  if (slug.isEmpty || game.source != GameSource.supabase) return null;
  final event = game.tourSlug?.trim() ?? '';
  return (
    place: [
      StringUtils.formatRoundLabel(slug),
      if (board != null && board > 0) 'Board $board',
    ].join(' · '),
    event:
        TourNames.eventOf(game.tourId) ??
        StringUtils.titleFromSlugOrName(TourNames.timeControlFirst(event)),
  );
}

/// The board app bar's title chip for the game at [currentGameIndex] of
/// [games], with no game switcher behind it: the board's own chip opens the
/// switcher; this one (for a demo) only shows the label and, when there is
/// more than one game, the chevron. [isOpen] draws it as the board does
/// while the switcher is open.
class BoardGameTitleChip extends StatelessWidget {
  const BoardGameTitleChip({
    super.key,
    required this.games,
    required this.currentGameIndex,
    this.isOpen = false,
    this.isLoading = false,
  });

  final List<GamesTourModel> games;
  final int currentGameIndex;
  final bool isOpen;
  final bool isLoading;

  @override
  Widget build(BuildContext context) {
    if (games.isEmpty) return const SizedBox.shrink();
    final game = games[currentGameIndex.clamp(0, games.length - 1)];
    return BoardGameTitleChipButton(
      label: boardGameTitleLabel(game),
      place: boardGameTitlePlace(game),
      isOpen: isOpen,
      isLoading: isLoading,
      showChevron: games.length > 1,
    );
  }
}

/// The stadium-shaped chip the board's app bar titles a game with.
class BoardGameTitleChipButton extends StatelessWidget {
  const BoardGameTitleChipButton({
    super.key,
    required this.label,
    required this.isOpen,
    this.roundLabel,
    this.onTap,
    this.isLoading = false,
    this.showChevron = true,
    this.place,
  });

  /// Shown instead of [label], which stays the chip's spoken name.
  final ({String place, String event})? place;

  final String label;
  final String? roundLabel;
  final bool isOpen;
  final bool isLoading;
  final bool showChevron;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: onTap,
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 200),
        curve: Curves.easeOutCubic,
        padding: EdgeInsets.symmetric(
          horizontal: 12.sp,
          vertical: place == null || roundLabel != null ? 6.sp : 3.5.sp,
        ),
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(100.br),
          color: isOpen
              ? kPrimaryColor.withValues(alpha: 0.15)
              : context.colors.textPrimary.withValues(alpha: 0.06),
          border: Border.all(
            color: isOpen
                ? kPrimaryColor.withValues(alpha: 0.4)
                : context.colors.textPrimary.withValues(alpha: 0.12),
            width: 1.0,
          ),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.max,
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            if (isLoading) ...[
              SizedBox(
                width: 10.sp,
                height: 10.sp,
                child: CircularProgressIndicator(
                  strokeWidth: 1.5,
                  color: context.colors.accentText,
                ),
              ),
              SizedBox(width: 6.sp),
            ],
            // One fixed size; players too wide for the chip fade at their end,
            // an event's name ends in an ellipsis.
            Flexible(
              child: AnimatedSwitcher(
                layoutBuilder: switcherStack,
                duration: MediaQuery.disableAnimationsOf(context)
                    ? Duration.zero
                    : const Duration(milliseconds: 140),
                child: _words(context),
              ),
            ),
            if (showChevron) ...[
              SizedBox(width: 4.sp),
              AnimatedRotation(
                turns: isOpen ? 0.5 : 0,
                duration: const Duration(milliseconds: 250),
                curve: Curves.easeOutCubic,
                child: Icon(
                  Icons.keyboard_arrow_down_rounded,
                  color: isOpen
                      ? context.colors.accentText
                      : context.colors.textPrimary.withValues(alpha: 0.7),
                  size: 16.ic,
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }

  Widget _words(BuildContext context) {
    final ink = isOpen ? context.colors.accentText : context.colors.textPrimary;
    Widget line(
      String text,
      TextStyle style, {
      TextOverflow overflow = TextOverflow.fade,
    }) => Text(
      text,
      style: style,
      maxLines: 1,
      softWrap: false,
      overflow: overflow,
      textAlign: TextAlign.center,
    );
    final spot = roundLabel == null ? place : null;
    if (spot == null) {
      return KeyedSubtree(
        key: ValueKey(roundLabel),
        child: Semantics(
          label: roundLabel == null ? null : '$label, $roundLabel',
          excludeSemantics: roundLabel != null,
          child: line(
            roundLabel ?? label,
            AppTypography.textXsMedium.copyWith(color: ink),
          ),
        ),
      );
    }
    return Semantics(
      key: const ValueKey('place'),
      label: '$label, ${spot.place}, ${spot.event}',
      excludeSemantics: true,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          // The board number closes this line, so a narrow chip draws the
          // whole line smaller rather than losing its end.
          FittedBox(
            fit: BoxFit.scaleDown,
            child: line(
              spot.place,
              AppTypography.textXsBold.copyWith(
                color: ink,
                height: 1.2,
                letterSpacing: 0,
              ),
            ),
          ),
          if (spot.event.isNotEmpty)
            line(
              spot.event,
              AppTypography.textXxsMedium.copyWith(
                color: context.colors.textPrimaryMuted,
                fontSize: 10.f,
                height: 1.25,
                letterSpacing: 0,
              ),
              overflow: TextOverflow.ellipsis,
            ),
        ],
      ),
    );
  }
}
