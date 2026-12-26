import 'dart:math' as math;

import 'package:chessever2/screens/standings/team_standing_model.dart';
import 'package:chessever2/screens/tour_detail/widgets/standings_share_image_card.dart';
import 'package:chessever2/utils/country_utils.dart';
import 'package:chessever2/utils/share_card_palette.dart';
import 'package:chessever2/utils/share_poster.dart';
import 'package:chessever2/widgets/team_country_code.dart';
import 'package:chessever2/widgets/team_crest_avatar.dart';
import 'package:country_flags/country_flags.dart'
    show CountryFlag, FlagCode, ImageTheme, RoundedRectangle;
import 'package:flutter/material.dart';

/// The picture of a team event's standings, the team sibling of
/// [StandingsShareImageCard]: flags on the podium, match points as the score
/// and board points beside them.
class TeamStandingsShareImageCard extends StatelessWidget {
  const TeamStandingsShareImageCard({
    super.key,
    required this.width,
    required this.eventName,
    required this.standings,
  });

  final double width;
  final String? eventName;
  final List<TeamStandingModel> standings;

  @override
  Widget build(BuildContext context) {
    final p = ShareCardPalette.of(context);
    final shown = standings.length <= kStandingsShareWhole
        ? standings
        : standings.sublist(0, kStandingsShareTop);
    final podium = shown.length > 1 ? math.min(3, shown.length) : 0;
    final title = eventName?.trim() ?? '';
    return SharePoster(
      width: width,
      kicker: 'Team standings',
      footnote: shown.length < standings.length
          ? 'Top ${shown.length} of ${standings.length}'
          : null,
      children: [
        if (title.isNotEmpty)
          SharePosterHeadline(title, size: 34, minSize: 27, maxLines: 3),
        if (podium > 0) ...[
          const SizedBox(height: 22),
          SharePosterPodium(
            places: [for (var i = 0; i < podium; i++) _place(p, i, shown[i])],
          ),
        ],
        const SizedBox(height: 12),
        if (shown.length > podium)
          Padding(
            padding: const EdgeInsets.only(bottom: 2),
            child: Text(
              'Match points, then board points',
              textAlign: TextAlign.right,
              style: sharePosterText(p.textLo, size: 11),
            ),
          ),
        for (var i = podium; i < shown.length; i++)
          _TeamLine(
            rank: shown[i].rank > 0 ? shown[i].rank : i + 1,
            team: shown[i],
          ),
      ],
    );
  }

  SharePosterPlace _place(
    ShareCardPalette p,
    int index,
    TeamStandingModel team,
  ) => SharePosterPlace(
    rank: team.rank > 0 ? team.rank : index + 1,
    name: SizedBox(
      height: 20,
      child: FittedBox(
        fit: BoxFit.scaleDown,
        child: Text(
          _shortName(team.teamName),
          maxLines: 1,
          style: sharePosterText(
            p.textHi,
            size: index == 0 ? 15 : 13.5,
            weight: FontWeight.w700,
          ),
        ),
      ),
    ),
    score: '${team.matchPoints}',
    picture: (width) => SharePosterTeamFlag(team.teamName, width: width),
  );

  /// "United States" for "United States of America"; anything the country
  /// table does not make shorter stays as the event wrote it.
  static String _shortName(String teamName) {
    final iso2 = resolveTeamCountryCode(teamName);
    if (iso2 == null) return teamName;
    final country = CountryUtils.getCountryName(CountryUtils.toFideCode(iso2));
    return country.isNotEmpty && country.length < teamName.length
        ? country
        : teamName;
  }
}

/// A national team's whole flag, or a club's crest, [width] wide.
///
/// The flag is the vector one: the app's small raster flags blur at a
/// poster's size.
class SharePosterTeamFlag extends StatelessWidget {
  const SharePosterTeamFlag(
    this.teamName, {
    super.key,
    required this.width,
    this.radius,
  });

  final String teamName;
  final double width;
  final double? radius;

  @override
  Widget build(BuildContext context) {
    final height = width * 0.7;
    final corner = radius ?? width * 0.13;
    final iso2 = resolveTeamCountryCode(teamName);
    if (iso2 != null && FlagCode.fromCountryCode(iso2) != null) {
      return CountryFlag.fromCountryCode(
        iso2,
        theme: ImageTheme(
          width: width,
          height: height,
          shape: RoundedRectangle(corner),
        ),
      );
    }
    return TeamCrestAvatar(
      teamName: teamName,
      size: height,
      borderRadius: corner,
    );
  }
}

class _TeamLine extends StatelessWidget {
  const _TeamLine({required this.rank, required this.team});

  final int rank;
  final TeamStandingModel team;

  @override
  Widget build(BuildContext context) {
    final p = ShareCardPalette.of(context);
    return SizedBox(
      height: 28,
      child: Row(
        children: [
          SizedBox(
            width: 24,
            child: Text(
              '$rank',
              maxLines: 1,
              softWrap: false,
              style: sharePosterText(p.textLo, size: 13),
            ),
          ),
          SharePosterTeamFlag(team.teamName, width: 21, radius: 2.5),
          const SizedBox(width: 9),
          Expanded(
            child: FittedBox(
              fit: BoxFit.scaleDown,
              alignment: Alignment.centerLeft,
              child: Text(
                team.teamName,
                maxLines: 1,
                style: sharePosterText(p.textHi, size: 14.5),
              ),
            ),
          ),
          const SizedBox(width: 10),
          SizedBox(
            width: 26,
            child: Text(
              '${team.matchPoints}',
              textAlign: TextAlign.right,
              style: sharePosterText(
                p.textHi,
                size: 15.5,
                weight: FontWeight.w700,
              ),
            ),
          ),
          SizedBox(
            width: 42,
            child: Text(
              team.gamePointsLabel,
              textAlign: TextAlign.right,
              maxLines: 1,
              softWrap: false,
              style: sharePosterText(p.textMid, size: 13),
            ),
          ),
        ],
      ),
    );
  }
}
