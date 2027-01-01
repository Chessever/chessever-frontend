import 'package:chessever2/screens/player_profile/provider/player_profile_provider.dart';
import 'package:chessever2/utils/country_utils.dart';
import 'package:chessever2/utils/share_card_palette.dart';
import 'package:chessever2/utils/share_poster.dart';
import 'package:flutter/material.dart';

/// The picture of a player's career: the face, the ratings, the record and
/// what they play. One tournament is [PlayerEventShareImageCard]'s job.
///
/// Colours come from the capture's [ShareCardPalette].
class PlayerProfileShareImageCard extends StatelessWidget {
  const PlayerProfileShareImageCard({
    super.key,
    required this.width,
    required this.playerName,
    required this.title,
    required this.countryCode,
    required this.photo,
    required this.standardRating,
    required this.rapidRating,
    required this.blitzRating,
    required this.analytics,
    this.isMemorial = false,
    this.lifespan,
  });

  final double width;
  final String playerName;
  final String? title;
  final String countryCode;

  /// The player's photo, already decoded, or null.
  final ImageProvider? photo;
  final int? standardRating;
  final int? rapidRating;
  final int? blitzRating;
  final PlayerAnalytics? analytics;
  final bool isMemorial;
  final String? lifespan;

  static const _maxOpenings = 3;

  bool get _hasStats => (analytics?.resultStats.totalGames ?? 0) > 0;

  @override
  Widget build(BuildContext context) {
    final openings = _topOpenings();
    return SharePoster(
      width: width,
      kicker: isMemorial ? 'In memoriam' : 'Player profile',
      children: [
        Builder(builder: _buildHero),
        const SizedBox(height: 14),
        SharePosterHeadline(
          sharePosterName(playerName, federation: countryCode),
        ),
        const SizedBox(height: 7),
        Builder(builder: _buildIdentity),
        if (_hasStats) ...[
          const SizedBox(height: 20),
          _Record(stats: analytics!.resultStats),
          if (openings.isNotEmpty) ...[
            const SizedBox(height: 18),
            _Openings(openings: openings),
          ],
        ],
      ],
    );
  }

  List<OpeningStatistic> _topOpenings() {
    // Never the unknown-ECO buckets: "Unknown, 661 games" says less than one
    // opening fewer.
    final named = [
      ...?analytics?.openingStats.where((stat) => stat.hasRealEcoCode),
    ]..sort((a, b) => b.count.compareTo(a.count));
    return named.take(_maxOpenings).toList(growable: false);
  }

  Widget _buildHero(BuildContext context) {
    final p = ShareCardPalette.of(context);
    final ratings = [
      if ((standardRating ?? 0) > 0) (standardRating!, 'classical'),
      if ((rapidRating ?? 0) > 0) (rapidRating!, 'rapid'),
      if ((blitzRating ?? 0) > 0) (blitzRating!, 'blitz'),
    ];
    // A player of the past may have no rating: their games lead instead.
    final (lead, leadLabel) = ratings.isNotEmpty
        ? (
            ratings.first.$1,
            isMemorial
                ? 'Peak ${ratings.first.$2}'
                : ratings.first.$2.replaceFirstMapped(
                    RegExp('^.'),
                    (letter) => letter[0]!.toUpperCase(),
                  ),
          )
        : (analytics?.resultStats.totalGames ?? 0, 'Games');
    return Row(
      children: [
        if (SharePosterPortrait.hasPicture(photo, countryCode)) ...[
          SharePosterPortrait(
            photo: photo,
            federation: countryCode,
            name: playerName,
            size: 128,
          ),
          const SizedBox(width: 18),
        ],
        if (lead > 0)
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(leadLabel, style: sharePosterText(p.textMid, size: 12.5)),
                const SizedBox(height: 4),
                FittedBox(
                  fit: BoxFit.scaleDown,
                  alignment: Alignment.centerLeft,
                  child: Text(
                    '$lead',
                    maxLines: 1,
                    style: sharePosterDisplay(p.textHi, size: 82, height: 0.88),
                  ),
                ),
                if (ratings.length > 1) ...[
                  const SizedBox(height: 12),
                  FittedBox(
                    fit: BoxFit.scaleDown,
                    alignment: Alignment.centerLeft,
                    child: Row(
                      children: [
                        for (final (i, (rating, label))
                            in ratings.skip(1).indexed) ...[
                          if (i > 0) const SizedBox(width: 22),
                          SharePosterFigure(
                            value: '$rating',
                            label: label,
                            size: 18,
                          ),
                        ],
                      ],
                    ),
                  ),
                ],
              ],
            ),
          ),
      ],
    );
  }

  Widget _buildIdentity(BuildContext context) {
    final p = ShareCardPalette.of(context);
    final country = CountryUtils.getCountryName(countryCode.trim());
    final facts = [
      if ((title ?? '').trim().isNotEmpty) title!.trim(),
      if (country.isNotEmpty) country,
      if ((lifespan ?? '').trim().isNotEmpty) lifespan!.trim(),
    ].join('  ·  ');
    return Row(
      children: [
        SharePosterFlag(countryCode, height: 13, gap: 8),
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
}

/// Wins, draws and losses as one bar, each count under its own stretch.
class _Record extends StatelessWidget {
  const _Record({required this.stats});

  final ResultStatistics stats;

  @override
  Widget build(BuildContext context) {
    final p = ShareCardPalette.of(context);
    final parts = [
      (stats.wins, 'won', p.winFill, p.win),
      (stats.draws, 'drawn', p.track, p.textHi),
      (stats.losses, 'lost', p.lossFill, p.loss),
    ];
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        ClipRRect(
          borderRadius: BorderRadius.circular(6),
          child: SizedBox(
            height: 12,
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                for (final (i, (count, _, color, _)) in parts.indexed)
                  if (count > 0)
                    Expanded(
                      flex: count,
                      child: Padding(
                        padding: EdgeInsets.only(left: i == 0 ? 0 : 2),
                        child: ColoredBox(color: color),
                      ),
                    ),
              ],
            ),
          ),
        ),
        const SizedBox(height: 9),
        Row(
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          children: [
            for (final (count, label, _, ink) in parts)
              Text.rich(
                TextSpan(
                  text: '$count',
                  children: [
                    TextSpan(
                      text: ' $label',
                      style: sharePosterText(p.textMid, size: 12.5),
                    ),
                  ],
                ),
                style: sharePosterText(ink, size: 16, weight: FontWeight.w700),
              ),
          ],
        ),
      ],
    );
  }
}

/// The openings played most, and how many games each.
class _Openings extends StatelessWidget {
  const _Openings({required this.openings});

  final List<OpeningStatistic> openings;

  @override
  Widget build(BuildContext context) {
    final p = ShareCardPalette.of(context);
    return Column(
      children: [
        Row(
          children: [
            Expanded(
              child: Text(
                'Plays most',
                style: sharePosterText(p.textMid, size: 12),
              ),
            ),
            Text('Scores', style: sharePosterText(p.textMid, size: 12)),
          ],
        ),
        const SizedBox(height: 4),
        for (final stat in openings)
          SizedBox(
            height: 27,
            child: Row(
              children: [
                Expanded(
                  child: FittedBox(
                    fit: BoxFit.scaleDown,
                    alignment: Alignment.centerLeft,
                    child: Text(
                      _family(stat.openingName ?? stat.eco),
                      maxLines: 1,
                      style: sharePosterText(p.textHi, size: 14.5),
                    ),
                  ),
                ),
                const SizedBox(width: 10),
                Text(
                  '${(stat.score * 100).round()}%',
                  style: sharePosterText(
                    p.textHi,
                    size: 14.5,
                    weight: FontWeight.w700,
                  ),
                ),
              ],
            ),
          ),
      ],
    );
  }

  /// "Sicilian Defense: Najdorf Variation" as players say it: "Sicilian,
  /// Najdorf". A name with no variation stays whole.
  static String _family(String name) {
    final parts = name.split(':');
    String trim(String text, String word) => text.endsWith(' $word')
        ? text.substring(0, text.length - word.length - 1)
        : text;
    if (parts.length < 2) return name.trim();
    final family = trim(trim(parts[0].trim(), 'Defense'), 'Game');
    final line = trim(
      trim(parts[1].split(',').first.trim(), 'Variation'),
      'Defense',
    );
    return '$family, $line';
  }
}
