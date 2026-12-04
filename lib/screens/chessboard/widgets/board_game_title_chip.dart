import 'package:chessever2/screens/tour_detail/games_tour/models/games_tour_model.dart';
import 'package:chessever2/theme/app_colors.dart';
import 'package:chessever2/theme/app_theme.dart';
import 'package:chessever2/utils/app_typography.dart';
import 'package:chessever2/utils/consultation_pair_registry.dart';
import 'package:chessever2/utils/responsive_helper.dart';
import 'package:flutter/material.dart';

/// A player's surname as the board's title chip shows it: the part before
/// the comma of "Surname, Given", else the last word that is not a suffix
/// ("Jr.", "III").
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

  // Find the last part that isn't a suffix
  for (int i = parts.length - 1; i >= 0; i--) {
    if (!suffixes.contains(parts[i].toLowerCase())) {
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
  });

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
        padding: EdgeInsets.symmetric(horizontal: 10.sp, vertical: 6.sp),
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
            // Game label ("Surname vs Surname"): one fixed size; a label too
            // wide for the chip fades at its end, never an ellipsis.
            Flexible(
              child: AnimatedSwitcher(
                duration: MediaQuery.disableAnimationsOf(context)
                    ? Duration.zero
                    : const Duration(milliseconds: 140),
                child: Text(
                  roundLabel ?? label,
                  key: ValueKey(roundLabel),
                  semanticsLabel: roundLabel == null
                      ? null
                      : '$label, $roundLabel',
                  style: AppTypography.textXsMedium.copyWith(
                    color: isOpen
                        ? context.colors.accentText
                        : context.colors.textPrimary,
                  ),
                  maxLines: 1,
                  softWrap: false,
                  overflow: TextOverflow.fade,
                  textAlign: TextAlign.center,
                ),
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
}
