import 'package:chessever2/screens/for_you/discovery/models/discovery_models.dart'
    show discoveryShortEventName;
import 'package:chessever2/screens/for_you/discovery/versus/versus_models.dart';
import 'package:chessever2/screens/for_you/discovery/widgets/discovery_common.dart'
    show discoveryReturnTo, unlockThen;
import 'package:chessever2/screens/for_you/discovery/widgets/discovery_game_cards.dart'
    show openDiscoveryGame;
import 'package:chessever2/screens/head_to_head/head_to_head_event.dart'
    show gamesText;
import 'package:chessever2/screens/tour_detail/games_tour/models/games_tour_model.dart';
import 'package:chessever2/theme/app_colors.dart';
import 'package:chessever2/utils/app_typography.dart';
import 'package:chessever2/widgets/popup_glass.dart';
import 'package:chessever2/widgets/smooth_bottom_sheet.dart';
import 'package:flutter/material.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:intl/intl.dart';

/// Every game two players have on ChessEver, newest first. The score is open
/// to everyone; the games behind it are Premium, as on Head to Head.
Future<void> showHeadToHeadGames(
  BuildContext context,
  WidgetRef ref, {
  required VersusPair pair,
  required String aName,
  required String bName,
  required List<GamesTourModel> games,
  required int total,
}) {
  final shown = [
    for (final game in games)
      if (game.gameStatus.isFinished) game,
  ];
  return unlockThen(
    context,
    ref,
    () async {
      if (!context.mounted) return;
      final picked = await showGlassModalBottomSheet<int>(
        context: context,
        useSafeArea: true,
        isScrollControlled: true,
        builder: (_) => _GamesSheet(
          pair: pair,
          title: '$aName v $bName',
          names: (aName, bName),
          games: shown,
          total: total,
        ),
      );
      if (picked == null || !context.mounted) return;
      openDiscoveryGame(
        context,
        ref,
        shown,
        picked,
        analyticsList: 'head_to_head',
      );
    },
    featureId: 'versus_head_to_head',
    returnTo: discoveryReturnTo('versus'),
  );
}

class _GamesSheet extends StatelessWidget {
  const _GamesSheet({
    required this.pair,
    required this.title,
    required this.names,
    required this.games,
    required this.total,
  });

  final VersusPair pair;
  final String title;
  final (String, String) names;
  final List<GamesTourModel> games;
  final int total;

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final month = DateFormat('MMM yyyy');
    return ConstrainedBox(
      constraints: BoxConstraints(
        maxHeight: MediaQuery.sizeOf(context).height * .76,
      ),
      child: Padding(
        padding: const EdgeInsets.fromLTRB(10, 0, 10, 10),
        child: PopupGlass(
          borderRadius: BorderRadius.circular(22),
          tone: colors.surface,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(18, 18, 18, 2),
                child: Text(
                  title,
                  maxLines: 2,
                  style: AppTypography.textLgBold.copyWith(
                    color: colors.textPrimary,
                  ),
                ),
              ),
              Padding(
                padding: const EdgeInsets.fromLTRB(18, 0, 18, 10),
                child: Text(
                  '${gamesText(total)} on ChessEver',
                  style: AppTypography.textSmRegular.copyWith(
                    color: colors.textSecondary,
                  ),
                ),
              ),
              Flexible(
                child: ListView.builder(
                  shrinkWrap: true,
                  padding: const EdgeInsets.only(bottom: 14),
                  itemCount: games.length,
                  itemBuilder: (context, index) {
                    final game = games[index];
                    final day = versusPlayedOn(game) ?? game.bucketDate;
                    final aWhite = pair.a.holds(game.whitePlayer);
                    final drawn = game.gameStatus == GameStatus.draw;
                    final aWon =
                        !drawn &&
                        (game.gameStatus == GameStatus.whiteWins) == aWhite;
                    final event =
                        discoveryShortEventName(
                          game.sectionName ??
                              (game.source == GameSource.gamebase
                                  ? game.tourSlug
                                  : null),
                        ) ??
                        '';
                    return InkWell(
                      onTap: () => Navigator.of(context).pop(index),
                      child: Padding(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 18,
                          vertical: 7,
                        ),
                        child: Row(
                          children: [
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text(
                                    drawn
                                        ? 'Draw'
                                        : '${aWon ? names.$1 : names.$2} won',
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: AppTypography.textSmMedium.copyWith(
                                      color: drawn
                                          ? colors.textSecondary
                                          : colors.textPrimary,
                                    ),
                                  ),
                                  if (event.isNotEmpty)
                                    Text(
                                      event,
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                      style: AppTypography.textXsRegular
                                          .copyWith(
                                            color: colors.textSecondary,
                                          ),
                                    ),
                                ],
                              ),
                            ),
                            if (day != null)
                              Text(
                                month.format(day),
                                style: AppTypography.textXsRegular.copyWith(
                                  color: colors.textSecondary,
                                ),
                              ),
                          ],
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
