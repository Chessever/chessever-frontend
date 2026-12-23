import 'package:chessever2/screens/standings/player_standing_model.dart';
import 'package:chessever2/utils/country_utils.dart';
import 'package:chessever2/utils/share_card_palette.dart';
import 'package:chessever2/utils/share_poster.dart';
import 'package:flutter/material.dart';

/// Win / draw / loss of one game from the shared player's perspective.
/// Computed at the call site (where the [GameStatus] is known) so this widget
/// stays decoupled from the game models and can be screenshotted in isolation.
enum PlayerEventGameOutcome { win, draw, loss, other }

/// One opponent row rendered on the shareable player-event card.
class PlayerEventShareGameRow {
  const PlayerEventShareGameRow({
    required this.roundLabel,
    required this.countryCode,
    required this.title,
    required this.name,
    required this.rating,
    required this.ratingChange,
    required this.result,
    required this.outcome,
    required this.isWhite,
    this.ratingPool,
    this.isUnplayed = false,
  });

  final String? roundLabel;
  final String countryCode;
  final String? title;
  final String name;
  final int rating;
  final double? ratingChange;
  final String result;
  final PlayerEventGameOutcome outcome;
  final bool isWhite;
  final String? ratingPool;

  /// A forfeit or walkover: a result of the event with no rating change, as
  /// distinct from a played game whose change is not known.
  final bool isUnplayed;
}

/// The picture of one player's tournament: the face, the score, the name, and
/// every game underneath. Never a screenshot of the scorecard.
///
/// Long runs go in two columns so the picture stays near 4:5 and no feed cuts
/// it. Colours come from the capture's [ShareCardPalette].
class PlayerEventShareImageCard extends StatelessWidget {
  const PlayerEventShareImageCard({
    super.key,
    required this.width,
    required this.player,
    required this.photo,
    required this.eventName,
    required this.performanceRating,
    required this.eventScore,
    required this.eventTotalGames,
    required this.ratingDiff,
    required this.rating,
    required this.rows,
  });

  final double width;
  final PlayerStandingModel player;

  /// The player's photo, already decoded, or null.
  final ImageProvider? photo;
  final String? eventName;
  final int? performanceRating;
  final double? eventScore;
  final int? eventTotalGames;
  final int? ratingDiff;

  /// The player's rating in this event's time control.
  final int? rating;
  final List<PlayerEventShareGameRow> rows;

  /// More games than this read better in two columns.
  static const _oneColumnRows = 7;

  @override
  Widget build(BuildContext context) {
    return SharePoster(
      width: width,
      kicker: eventName,
      children: [
        Builder(builder: _buildHero),
        const SizedBox(height: 14),
        SharePosterHeadline(
          sharePosterName(player.name, federation: player.countryCode),
        ),
        const SizedBox(height: 7),
        Builder(builder: _buildIdentity),
        if (rows.isNotEmpty) ...[
          const SizedBox(height: 16),
          _GameList(rows: rows, twoColumns: rows.length > _oneColumnRows),
        ],
      ],
    );
  }

  Widget _buildHero(BuildContext context) {
    final p = ShareCardPalette.of(context);
    final score = eventScore;
    final diff = ratingDiff;
    return Row(
      children: [
        if (SharePosterPortrait.hasPicture(photo, player.countryCode)) ...[
          SharePosterPortrait(
            photo: photo,
            federation: player.countryCode,
            name: player.name,
            size: 128,
          ),
          const SizedBox(width: 18),
        ],
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisSize: MainAxisSize.min,
            children: [
              if (score != null)
                FittedBox(
                  fit: BoxFit.scaleDown,
                  alignment: Alignment.centerLeft,
                  child: Text.rich(
                    TextSpan(
                      text: formatShareScore(score),
                      children: [
                        if (eventTotalGames != null)
                          TextSpan(
                            text: '/$eventTotalGames',
                            style: TextStyle(color: p.display),
                          ),
                      ],
                    ),
                    maxLines: 1,
                    style: sharePosterDisplay(p.textHi, size: 82, height: 0.92),
                  ),
                ),
              const SizedBox(height: 12),
              Row(
                children: [
                  if (performanceRating != null)
                    SharePosterFigure(
                      value: '$performanceRating',
                      label: 'performance',
                    ),
                  if (performanceRating != null && diff != null)
                    const SizedBox(width: 18),
                  if (diff != null)
                    SharePosterFigure(
                      value: diff > 0 ? '+$diff' : '$diff',
                      label: 'rating',
                      color: diff > 0
                          ? p.win
                          : diff < 0
                          ? p.loss
                          : null,
                    ),
                ],
              ),
            ],
          ),
        ),
      ],
    );
  }

  Widget _buildIdentity(BuildContext context) {
    final p = ShareCardPalette.of(context);
    final country = CountryUtils.getCountryName(player.countryCode.trim());
    final facts = [
      if ((player.title ?? '').trim().isNotEmpty) player.title!.trim(),
      if (country.isNotEmpty) country,
      if (rating != null && rating! > 0) '$rating',
    ].join('  ·  ');
    return Row(
      children: [
        SharePosterFlag(player.countryCode, height: 13, gap: 8),
        Expanded(
          child: Text(
            facts,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: sharePosterText(p.textMid, size: 13.5),
          ),
        ),
      ],
    );
  }

  /// `9` or `8.5`, as a crosstable writes a score.
  @visibleForTesting
  static String formatShareScore(double score) =>
      score == score.truncate() ? '${score.truncate()}' : '$score';
}

class _GameList extends StatelessWidget {
  const _GameList({required this.rows, required this.twoColumns});

  final List<PlayerEventShareGameRow> rows;
  final bool twoColumns;

  @override
  Widget build(BuildContext context) {
    if (!twoColumns) return _column(0, rows.length);
    final half = (rows.length + 1) ~/ 2;
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Expanded(child: _column(0, half)),
        const SizedBox(width: 18),
        Expanded(child: _column(half, rows.length)),
      ],
    );
  }

  Widget _column(int from, int to) => Column(
    children: [
      for (var i = from; i < to; i++)
        _GameLine(row: rows[i], index: i, compact: twoColumns),
    ],
  );
}

class _GameLine extends StatelessWidget {
  const _GameLine({
    required this.row,
    required this.index,
    required this.compact,
  });

  final PlayerEventShareGameRow row;
  final int index;

  /// Half a poster wide: surname only, no rating.
  final bool compact;

  @override
  Widget build(BuildContext context) {
    final p = ShareCardPalette.of(context);
    final round = (row.roundLabel ?? '${index + 1}').replaceAll('.', '');
    return SizedBox(
      height: compact ? 25 : 31,
      child: Row(
        children: [
          SizedBox(
            width: compact ? 18 : 21,
            child: Text(
              round,
              maxLines: 1,
              softWrap: false,
              style: sharePosterText(p.textLo, size: 11.5),
            ),
          ),
          SharePosterFlag(row.countryCode, height: 11, gap: compact ? 6 : 8),
          Expanded(
            child: SharePosterListName(
              row.name,
              federation: row.countryCode,
              size: compact ? 13.5 : 14.5,
              surnameOnly: compact,
            ),
          ),
          if (!compact && row.rating > 0) ...[
            const SizedBox(width: 8),
            Text('${row.rating}', style: sharePosterText(p.textMid, size: 13)),
          ],
          SizedBox(width: compact ? 6 : 10),
          SharePosterResultChip(
            text: row.result,
            size: compact ? 19 : 22,
            result: switch (row.outcome) {
              PlayerEventGameOutcome.win => SharePosterResult.win,
              PlayerEventGameOutcome.draw => SharePosterResult.draw,
              PlayerEventGameOutcome.loss => SharePosterResult.loss,
              PlayerEventGameOutcome.other => SharePosterResult.none,
            },
          ),
        ],
      ),
    );
  }
}
