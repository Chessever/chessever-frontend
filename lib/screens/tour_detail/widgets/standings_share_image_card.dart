import 'dart:math' as math;

import 'package:chessever2/screens/standings/player_standing_model.dart';
import 'package:chessever2/repository/gamebase/memorial_player.dart';
import 'package:chessever2/services/fide_photo_service.dart';
import 'package:chessever2/utils/share_card_palette.dart';
import 'package:chessever2/utils/share_poster.dart';
import 'package:flutter/material.dart';

/// A field no larger than this is shown whole; a larger one is cut to its
/// [kStandingsShareTop].
const int kStandingsShareWhole = 12;
const int kStandingsShareTop = 10;

/// The picture of a tournament's standings: the first three as faces, the
/// rest of the top as a list. Colours come from the capture's
/// [ShareCardPalette].
class StandingsShareImageCard extends StatelessWidget {
  const StandingsShareImageCard({
    super.key,
    required this.width,
    required this.eventName,
    required this.standings,
    this.photos = const [],
  });

  final double width;
  final String? eventName;
  final List<PlayerStandingModel> standings;

  /// Decoded photos of the first players, in order ([loadStandingsPhotos]).
  final List<ImageProvider?> photos;

  @override
  Widget build(BuildContext context) {
    final shown = standings.length <= kStandingsShareWhole
        ? standings
        : standings.sublist(0, kStandingsShareTop);
    // Before the first result the order is a start list, not a ranking.
    final started = shown.any((player) => shareScoreParts(player).$1 != '-');
    final podium = started && shown.length > 1 ? math.min(3, shown.length) : 0;
    final title = eventName?.trim() ?? '';
    return SharePoster(
      width: width,
      kicker: started ? 'Standings' : 'Players',
      footnote: shown.length < standings.length
          ? 'Top ${shown.length} of ${standings.length}'
          : null,
      children: [
        if (title.isNotEmpty)
          SharePosterHeadline(title, size: 34, minSize: 27, maxLines: 3),
        if (podium > 0) ...[
          const SizedBox(height: 20),
          SharePosterPodium(
            places: [for (var i = 0; i < podium; i++) _place(i, shown[i])],
          ),
        ],
        const SizedBox(height: 14),
        for (var i = podium; i < shown.length; i++)
          _StandingLine(
            rank: shown[i].overallRank ?? i + 1,
            player: shown[i],
            showRating: !started,
          ),
      ],
    );
  }

  SharePosterPlace _place(int index, PlayerStandingModel player) {
    final (score, outOf) = shareScoreParts(player);
    return SharePosterPlace(
      rank: player.overallRank ?? index + 1,
      name: SharePosterListName(
        player.name,
        size: index == 0 ? 15 : 13.5,
        weight: FontWeight.w700,
        surnameOnly: true,
        textAlign: TextAlign.center,
      ),
      score: score,
      outOf: outOf,
      picture: (width) => SharePosterPortrait(
        photo: index < photos.length ? photos[index] : null,
        federation: player.countryCode,
        name: player.name,
        size: width,
        radius: width * 0.2,
      ),
    );
  }
}

/// "10 / 14" as (10, 14). A player with no score yet shows a dash, never
/// their rating in the score's place.
(String, String?) shareScoreParts(PlayerStandingModel player) {
  final parts = (player.matchScore ?? '').split('/');
  final score = parts.first.trim();
  if (score.isEmpty) return ('-', null);
  final outOf = parts.length > 1 ? parts[1].trim() : '';
  return (score, outOf.isEmpty ? null : outOf);
}

/// The photos of the players a standings picture shows as faces.
Future<List<ImageProvider?>> loadStandingsPhotos(
  BuildContext context,
  List<PlayerStandingModel> standings,
) {
  final count = math.min(3, standings.length);
  if (count < 2) return Future.value(const []);
  return Future.wait([
    for (final player in standings.take(count))
      loadSharePhoto(
        context,
        player.memorialSourceIdentity?.isNotEmpty == true
            ? memorialPlayerPhotoUrl(
                playerName: player.name,
                sourceIdentity: player.memorialSourceIdentity,
              )
            : FidePhotoService.getPhotoUrlOrNull(player.fideId?.toString()),
      ),
  ]);
}

class _StandingLine extends StatelessWidget {
  const _StandingLine({
    required this.rank,
    required this.player,
    required this.showRating,
  });

  final int rank;
  final PlayerStandingModel player;

  /// The rating stands where the score will.
  final bool showRating;

  @override
  Widget build(BuildContext context) {
    final p = ShareCardPalette.of(context);
    final (score, outOf) = showRating
        ? ((player.shownRating ?? 0) > 0 ? '${player.shownRating}' : '', null)
        : shareScoreParts(player);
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
          SharePosterFlag(player.countryCode, height: 12, gap: 9),
          Expanded(
            child: SharePosterListName(
              player.name,
              federation: player.countryCode,
            ),
          ),
          const SizedBox(width: 10),
          Text.rich(
            TextSpan(
              text: score,
              children: [
                if (outOf != null)
                  TextSpan(
                    text: '/$outOf',
                    style: sharePosterText(p.textMid, size: 13),
                  ),
              ],
            ),
            style: sharePosterText(
              p.textHi,
              size: 15.5,
              weight: FontWeight.w700,
            ),
          ),
        ],
      ),
    );
  }
}
