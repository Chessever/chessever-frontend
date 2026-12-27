import 'package:chessever2/screens/feed/widgets/feed_format.dart'
    show feedSurname;
import 'package:chessever2/screens/standings/player_standing_model.dart';
import 'package:chessever2/screens/standings/team_standing_model.dart';
import 'package:chessever2/screens/standings/team_standings_builder.dart';
import 'package:chessever2/screens/tour_detail/widgets/team_standings_share_image_card.dart'
    show SharePosterTeamFlag;
import 'package:chessever2/utils/country_utils.dart';
import 'package:chessever2/utils/share_card_palette.dart';
import 'package:chessever2/utils/share_poster.dart';
import 'package:chessever2/widgets/team_country_code.dart';
import 'package:flutter/material.dart';

/// One match row on the shareable team-event card.
class TeamEventShareMatchRow {
  const TeamEventShareMatchRow({
    required this.opponentTeam,
    required this.ourPointsLabel,
    required this.opponentPointsLabel,
    required this.result,
    this.roundLabel,
  });

  final String opponentTeam;
  final String ourPointsLabel;
  final String opponentPointsLabel;
  final TeamMatchResult result;

  /// Numeric round label like `"6."` when available; null for knockout-style.
  final String? roundLabel;
}

/// The picture of one team's tournament: the flag, the match points, who
/// played and every match. Colours come from the capture's [ShareCardPalette].
class TeamEventShareImageCard extends StatelessWidget {
  const TeamEventShareImageCard({
    super.key,
    required this.width,
    required this.team,
    required this.eventName,
    required this.matches,
    this.averageElo,
  });

  final double width;
  final TeamStandingModel team;
  final String? eventName;
  final List<TeamEventShareMatchRow> matches;

  /// Mean roster Elo for the event time control (standard / rapid / blitz).
  final int? averageElo;

  /// More matches than this read better in two columns.
  static const _oneColumnMatches = 7;

  /// Compact share label: optional title + surname-first name, e.g. "GM Carlsen".
  static String playerShareLabel(PlayerStandingModel player) {
    final name = feedSurname(player.name);
    final title = player.title?.trim();
    if (title != null && title.isNotEmpty) return '$title $name';
    return name;
  }

  @override
  Widget build(BuildContext context) {
    return SharePoster(
      width: width,
      kicker: eventName,
      children: [
        Builder(builder: _buildHero),
        const SizedBox(height: 14),
        SharePosterHeadline(team.teamName),
        const SizedBox(height: 7),
        Builder(builder: _buildRecord),
        if (team.players.isNotEmpty) ...[
          const SizedBox(height: 14),
          Builder(builder: _buildSquad),
        ],
        if (matches.isNotEmpty) ...[
          const SizedBox(height: 14),
          _buildMatches(),
        ],
      ],
    );
  }

  Widget _buildHero(BuildContext context) {
    final p = ShareCardPalette.of(context);
    return Row(
      children: [
        SharePosterTeamFlag(team.teamName, width: 150, radius: 18),
        const SizedBox(width: 18),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisSize: MainAxisSize.min,
            children: [
              Row(
                crossAxisAlignment: CrossAxisAlignment.baseline,
                textBaseline: TextBaseline.alphabetic,
                children: [
                  Text(
                    '${team.matchPoints}',
                    style: sharePosterDisplay(p.textHi, size: 72, height: 0.9),
                  ),
                  const SizedBox(width: 6),
                  Text(
                    'match\npoints',
                    style: sharePosterText(p.textMid, size: 11.5, height: 1.15),
                  ),
                ],
              ),
              const SizedBox(height: 8),
              Row(
                children: [
                  SharePosterFigure(
                    value: team.gamePointsLabel,
                    label: 'board pts',
                    size: 17,
                  ),
                  if ((averageElo ?? 0) > 0) ...[
                    const SizedBox(width: 16),
                    SharePosterFigure(
                      value: '$averageElo',
                      label: 'average',
                      size: 17,
                    ),
                  ],
                ],
              ),
            ],
          ),
        ),
      ],
    );
  }

  Widget _buildRecord(BuildContext context) {
    final p = ShareCardPalette.of(context);
    return Text(
      [
        if (team.rank > 0) 'Rank ${team.rank}',
        '${team.matchesWon} won',
        '${team.matchesDrawn} drawn',
        '${team.matchesLost} lost',
      ].join('  ·  '),
      maxLines: 1,
      overflow: TextOverflow.ellipsis,
      style: sharePosterText(p.textMid, size: 13.5),
    );
  }

  /// The players, strongest first, run on as a line of names.
  Widget _buildSquad(BuildContext context) {
    final p = ShareCardPalette.of(context);
    final players = [...team.players]
      ..sort((a, b) {
        if (b.score != a.score) return b.score.compareTo(a.score);
        return a.name.compareTo(b.name);
      });
    return Wrap(
      spacing: 14,
      runSpacing: 4,
      children: [
        for (final player in players)
          Text.rich(
            TextSpan(
              text: feedSurname(player.name),
              children: [
                if (player.score > 0)
                  TextSpan(
                    text: ' ${player.score}',
                    style: sharePosterText(p.textLo, size: 12.5),
                  ),
              ],
            ),
            style: sharePosterText(p.textHi, size: 13.5),
          ),
      ],
    );
  }

  Widget _buildMatches() {
    Widget column(int from, int to, {bool compact = false}) => Column(
      children: [
        for (var i = from; i < to; i++)
          _MatchLine(row: matches[i], compact: compact),
      ],
    );
    // Two columns only have room for three-letter codes, which clubs lack.
    final national = matches.every(
      (match) => resolveTeamCountryCode(match.opponentTeam) != null,
    );
    if (matches.length <= _oneColumnMatches || !national) {
      return column(0, matches.length);
    }
    final half = (matches.length + 1) ~/ 2;
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Expanded(child: column(0, half, compact: true)),
        const SizedBox(width: 18),
        Expanded(child: column(half, matches.length, compact: true)),
      ],
    );
  }
}

class _MatchLine extends StatelessWidget {
  const _MatchLine({required this.row, required this.compact});

  final TeamEventShareMatchRow row;
  final bool compact;

  @override
  Widget build(BuildContext context) {
    final p = ShareCardPalette.of(context);
    final (fill, ink) = switch (row.result) {
      TeamMatchResult.win => (p.winFill, Colors.white),
      TeamMatchResult.loss => (p.lossFill, Colors.white),
      _ => (p.chip, p.textHi),
    };
    final round = row.roundLabel?.replaceAll('.', '') ?? '';
    final iso2 = resolveTeamCountryCode(row.opponentTeam);
    // Half a poster is too narrow for "United States of America": beside its
    // flag the three letters every scoreboard uses are enough.
    final code = compact && iso2 != null ? CountryUtils.toFideCode(iso2) : '';
    final name = code.isNotEmpty ? code : row.opponentTeam;
    return SizedBox(
      height: compact ? 26 : 28,
      child: Row(
        children: [
          if (round.isNotEmpty)
            SizedBox(
              width: 24,
              child: Text(
                round,
                maxLines: 1,
                softWrap: false,
                style: sharePosterText(p.textLo, size: 11.5),
              ),
            ),
          if (!compact || iso2 != null) ...[
            SharePosterTeamFlag(row.opponentTeam, width: 19, radius: 2.5),
            const SizedBox(width: 8),
          ],
          Expanded(
            child: Text(
              name,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: sharePosterText(p.textHi, size: compact ? 13.5 : 14.5),
            ),
          ),
          const SizedBox(width: 8),
          Container(
            width: compact ? 52 : 58,
            height: 21,
            alignment: Alignment.center,
            decoration: BoxDecoration(
              color: fill,
              borderRadius: BorderRadius.circular(6),
            ),
            child: Text(
              '${row.ourPointsLabel} – ${row.opponentPointsLabel}',
              maxLines: 1,
              softWrap: false,
              style: sharePosterText(
                ink,
                size: compact ? 11.5 : 12.5,
                weight: FontWeight.w700,
                height: 1,
              ),
            ),
          ),
        ],
      ),
    );
  }
}
