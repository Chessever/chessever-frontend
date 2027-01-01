import 'package:chessever2/screens/favorites/tabs/favorites_players_tab.dart';
import 'package:chessever2/screens/player_profile/widgets/lifted_row_menu.dart';
import 'package:chessever2/screens/standings/player_standing_model.dart';
import 'package:chessever2/theme/app_colors.dart';
import 'package:chessever2/utils/app_typography.dart';

import 'package:chessever2/utils/consultation_pairs.dart';
import 'package:chessever2/utils/responsive_helper.dart';
import 'package:chessever2/utils/text_scale.dart';
import 'package:chessever2/widgets/consultation_pair_label.dart';
import 'package:chessever2/widgets/federation_flag.dart';
import 'package:chessever2/widgets/player_initials_avatar.dart';
import 'package:flutter/material.dart';
import 'package:heroine/heroine.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:skeletonizer/skeletonizer.dart' as skel;

/// A player card widget matching the Figma design.
///
/// Two modes:
/// - [showFavoriteButton] = true: Shows heart icon on the right (for players/favorites lists)
/// - [showFavoriteButton] = false: Shows score on the right (for standings)
class FigmaPlayerCard extends ConsumerWidget {
  final PlayerStandingModel player;

  /// Nullable so search results can render immediately while the overall
  /// standing rank is still being resolved asynchronously. A shimmer
  /// placeholder is shown in the rank slot until the number arrives.
  final int? rank;

  /// Whether this list has a meaningful ordinal for the row at all. Search
  /// results inside a ranked list do not: numbering them 1..n would assert a
  /// world rank the player does not hold.
  final bool showRank;

  /// Keep the rank gutter for search results within ranked lists.
  /// Unranked collections can remove it entirely.
  final bool reserveRankSpace;
  final bool isFavorite;
  final bool showFavoriteButton;
  final bool isInactive;
  final bool hideMissingRating;

  /// Collection-specific data, such as liked games, in the shared trailing slot.
  final Widget? trailing;

  /// Optional archive/ranking detail beneath the rating, without displacing
  /// the favorite heart from the shared trailing column.
  final String? detail;

  /// Collection-specific secondary content using the same player row layout.
  final Widget? detailWidget;

  /// Uses the account photo for authors without inferring a FIDE identity.
  final Widget? avatar;
  final VoidCallback onTap;
  final VoidCallback? onToggleFavorite;
  final ValueChanged<LongPressStartDetails>? onLongPress;

  /// When set, the avatar is wrapped in a [Heroine] so the photo can fly
  /// into a detail screen that uses the same tag (e.g. miniature scorecard).
  final String? avatarHeroTag;

  /// The score on the right comes from a second source in some lists (the
  /// miniatures leaderboard resolves W-L per row from gamebase). Set this while
  /// that lookup is still out and the slot shimmers instead of sitting empty.
  final bool matchScorePending;

  /// Holds the score slot at one width for every row of the list. Lists whose
  /// records vary in length (`5W-2L` next to `172W-41L`) need it so the name
  /// column ends on the same x in every row, and so a record arriving after
  /// first paint does not shove that row's name sideways.
  final bool reserveMatchScoreSlot;

  /// Allows long collection counts to wrap without consuming the name column.
  final double? matchScoreMaxWidth;

  /// Whether the row rules itself off from the next. A list that puts more
  /// under a row draws the rule there instead; the row keeps the rule's
  /// height either way, so it measures the same.
  final bool showDivider;

  /// Set when the row's side is a pair playing one board together
  /// (`tours.info.consultationPairs`): the row then lists every member, one
  /// per line with their own flag and title, beside both members' photos.
  /// [player] stays the row's identity. Null renders the row as before.
  final ConsultationPair? consultationPair;

  const FigmaPlayerCard({
    super.key,
    required this.player,
    required this.rank,
    this.showRank = true,
    this.reserveRankSpace = true,
    this.isFavorite = false,
    this.showFavoriteButton = true,
    this.isInactive = false,
    this.hideMissingRating = false,
    this.trailing,
    this.detail,
    this.detailWidget,
    this.avatar,
    required this.onTap,
    this.onToggleFavorite,
    this.onLongPress,
    this.avatarHeroTag,
    this.matchScorePending = false,
    this.reserveMatchScoreSlot = false,
    this.matchScoreMaxWidth,
    this.showDivider = true,
    this.consultationPair,
  });

  /// The longest record the leaderboard produces. Both the reserved width and
  /// the pending placeholder are measured from this one string, so they cannot
  /// drift apart.
  static const _widestMatchScore = '000W-000L';

  /// Right-hand score, held at a fixed width when the list asks for it. Measured
  /// rather than hardcoded so a large text scale widens the slot instead of
  /// clipping the number.
  Widget _buildMatchScore(BuildContext context) {
    final style = AppTypography.textMdMedium.copyWith(
      color: context.colors.textPrimary,
    );
    final pending = matchScorePending && (player.matchScore ?? '').isEmpty;
    final reserved = reserveMatchScoreSlot
        ? _measureMatchScoreSlot(context, style)
        : null;

    if (pending) {
      final bone = skel.Skeletonizer(
        enabled: true,
        effect: skel.ShimmerEffect(
          baseColor: context.colors.skeleton,
          highlightColor: context.colors.divider,
        ),
        child: Text(_widestMatchScore, style: style),
      );
      // Held to exactly the reserved width: a bone is a placeholder, so it may
      // be pinned, and pinning it is what keeps the name column still when the
      // real record replaces it.
      return reserved == null ? bone : SizedBox(width: reserved, child: bone);
    }

    final score = _MatchScoreText(score: player.matchScore ?? '');
    if (reserved == null) return score;

    // A minimum, not a fixed width: a record longer than the reserved string
    // widens its own row instead of being clipped by the slot.
    return ConstrainedBox(
      constraints: BoxConstraints(minWidth: reserved),
      child: Align(alignment: Alignment.centerRight, child: score),
    );
  }

  double _measureMatchScoreSlot(BuildContext context, TextStyle style) {
    final painter = TextPainter(
      text: TextSpan(text: _widestMatchScore, style: style),
      textDirection: Directionality.of(context),
      textScaler: MediaQuery.textScalerOf(context),
    )..layout();
    return painter.width;
  }

  String _getInitials(String name) {
    final parts = name.split(',');
    if (parts.length > 1) {
      final first = parts[0].trim();
      final second = parts[1].trim();
      return '${first.isNotEmpty ? first[0] : ''}${second.isNotEmpty ? second[0] : ''}'
          .toUpperCase();
    }
    final words = name.trim().split(' ');
    if (words.length >= 2) {
      return '${words[0].isNotEmpty ? words[0][0] : ''}${words[1].isNotEmpty ? words[1][0] : ''}'
          .toUpperCase();
    }
    return name.isNotEmpty
        ? name.substring(0, name.length >= 2 ? 2 : 1).toUpperCase()
        : '';
  }

  Widget _buildAvatar({
    required BuildContext context,
    required AsyncValue<String?> photoAsync,
    required String initials,
    required double avatarSize,
  }) {
    if (this.avatar != null) return this.avatar!;
    final pair = consultationPair;
    if (pair != null) {
      return ConsultationPairAvatar(
        pair: pair,
        size: avatarSize,
        borderRadius: 8.br,
        ringColor: context.colors.background,
      );
    }
    final tag = avatarHeroTag;
    final useHero = tag != null && tag.isNotEmpty;

    // Initials paint on the very first frame; the resolved photo (if any) swaps
    // in the instant its URL arrives. We never show a shimmer/blank box while
    // the FIDE photo URL is being fetched — the letters are the base layer.
    //
    // `valueOrNull` collapses loading + error + confirmed-absent all to null,
    // which PlayerInitialsAvatar renders as pure initials with zero network.
    // When the URL resolves, PlayerInitialsAvatar's own CachedNetworkImage
    // keeps the same initials as its placeholder *and* error fallback, so the
    // face is continuous: initials → photo, never initials → box → photo.
    final avatar = PlayerInitialsAvatar(
      photoUrl: photoAsync.valueOrNull,
      initials: initials,
      size: avatarSize,
      borderRadius: 8.br,
      title: player.title,
      titleBadgeColor: isInactive ? context.colors.dangerMuted : null,
    );

    if (!useHero) return avatar;

    return Heroine(
      tag: tag,
      motion: const CupertinoMotion.smooth(),
      flightShuttleBuilder: const FadeShuttleBuilder(),
      child: avatar,
    );
  }

  /// One line per member, in the row's name style with the title in the
  /// app's title ink, each member's flag before their name.
  List<Widget> _pairNameLines(BuildContext context, ConsultationPair pair) {
    final nameStyle = AppTypography.textSmBold.copyWith(
      color: context.colors.textPrimary,
    );
    return [
      for (final (index, member) in pair.members.indexed) ...[
        if (index > 0) SizedBox(height: 2.h),
        ConsultationPairLine(
          pair: ConsultationPair(side: pair.side, members: [member]),
          titleStyle: nameStyle.copyWith(color: context.colors.titleAccent),
          nameStyle: nameStyle,
          separatorStyle: nameStyle,
          preferFull: true,
          flagWidth: 18.w,
          flagHeight: 12.h,
          flagGap: 6.w,
          flagRadius: BorderRadius.circular(2.br),
          textScaler: MediaQuery.textScalerOf(context),
          overflow: TextOverflow.ellipsis,
          // The single-player name is a [Text]: same ambient style.
          inheritDefaultStyle: true,
        ),
      ],
    ];
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final pair = consultationPair;
    final photoAsync = avatar == null && pair == null
        ? ref.watch(playerPhotoProvider(player.fideId))
        : const AsyncData<String?>(null);
    final avatarSize = 56.w;
    final initials = _getInitials(player.name);
    final federationForFlag = player.countryCode.trim();
    final showFlag = FederationFlag.hasVisibleFlag(federationForFlag);
    final rating = player.shownRating;
    final ratingChange = player.onlineRating == null
        ? player.scoreChange
        : player.onlineRatingChange ?? 0;
    // A pair's flags sit beside its members' names, so its second line is
    // drawn only for the side's own rating.
    final showMetaLine =
        pair == null ||
        (rating != null && (!hideMissingRating || rating > 0)) ||
        ratingChange != 0;

    return GestureDetector(
      onTap: onTap,
      onLongPressStart: onLongPress,
      child: Container(
        padding: EdgeInsets.symmetric(horizontal: 12.w, vertical: 12.h),
        decoration: BoxDecoration(
          border: Border(
            // The rule separates rows in a list. A lifted copy is one whole
            // object, so it keeps the rule's height (the copy stays in
            // register over the original) but draws nothing.
            bottom: BorderSide(
              color: !showDivider || LiftedRowSurface.isLifted(context)
                  ? Colors.transparent
                  : context.colors.divider,
              width: 1,
            ),
          ),
        ),
        child: Row(
          children: [
            // Rank number. Three distinct states: a number, a shimmer while
            // the overall standing rank is still resolving, and — when the
            // surrounding list has no meaningful ordinal to give — an empty
            // slot. Ranked lists retain the gutter to align search results;
            // unranked collections can remove it with reserveRankSpace.
            if (showRank || reserveRankSpace) ...[
              // A two-digit rank must stay on one line in the 24-wide gutter.
              CappedTextScale(
                child: SizedBox(
                  width: 24.w,
                  child: !showRank
                      ? const SizedBox.shrink()
                      : rank != null
                      ? Text(
                          rank.toString(),
                          style: AppTypography.textSmMedium.copyWith(
                            color: context.colors.textTertiary,
                          ),
                          textAlign: TextAlign.center,
                        )
                      : skel.Skeletonizer(
                          enabled: true,
                          effect: skel.ShimmerEffect(
                            baseColor: context.colors.skeleton,
                            highlightColor: context.colors.divider,
                          ),
                          child: Text(
                            '00',
                            style: AppTypography.textSmMedium.copyWith(
                              color: context.colors.textTertiary,
                            ),
                            textAlign: TextAlign.center,
                          ),
                        ),
                ),
              ),
              SizedBox(width: 12.w),
            ],
            // Player photo with title badge overlay
            _buildAvatar(
              context: context,
              photoAsync: photoAsync,
              initials: initials,
              avatarSize: avatarSize,
            ),
            SizedBox(width: 12.w),
            // Player info (name + flag/rating)
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisSize: MainAxisSize.min,
                children: [
                  if (pair != null)
                    Semantics(
                      label: pair.fullLabel,
                      excludeSemantics: true,
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        mainAxisSize: MainAxisSize.min,
                        children: _pairNameLines(context, pair),
                      ),
                    )
                  else ...[
                    // Player name
                    Text(
                      player.name,
                      style: AppTypography.textSmBold.copyWith(
                        color: context.colors.textPrimary,
                      ),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                  ],
                  if (showMetaLine) SizedBox(height: 4.h),
                  // Flag + Rating (+ optional change)
                  if (showMetaLine)
                    FittedBox(
                      fit: BoxFit.scaleDown,
                      alignment: Alignment.centerLeft,
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          // Country flag
                          if (showFlag && pair == null)
                            Padding(
                              padding: EdgeInsets.only(right: 6.w),
                              child: SizedBox(
                                width: 18.w,
                                height: 12.h,
                                child: FederationFlag(
                                  federation: federationForFlag,
                                  height: 12.h,
                                  width: 18.w,
                                  borderRadius: BorderRadius.circular(2.br),
                                ),
                              ),
                            ),
                          // Rating. A rating the source never published stays
                          // blank rather than reading as 0.
                          if (rating != null &&
                              (!hideMissingRating || rating > 0))
                            Text(
                              '$rating',
                              style: AppTypography.textSmRegular.copyWith(
                                color: context.colors.textSecondary,
                              ),
                            ),
                          // Rating change (if any), set flush against the rating
                          // exactly as shipped. The tokens are kGreenColor /
                          // kRedColor in dark and the deeper paper inks in light.
                          if (ratingChange != 0)
                            Text(
                              ratingChange > 0
                                  ? '+$ratingChange'
                                  : '$ratingChange',
                              style: AppTypography.textSmMedium.copyWith(
                                color: ratingChange > 0
                                    ? context.colors.successStrong
                                    : context.colors.danger,
                              ),
                            ),
                        ],
                      ),
                    ),
                  if (detailWidget != null) ...[
                    SizedBox(height: 3.h),
                    detailWidget!,
                  ] else if (detail != null) ...[
                    SizedBox(height: 3.h),
                    Text(
                      detail!,
                      style: AppTypography.textXsRegular.copyWith(
                        color: context.colors.textSecondary,
                      ),
                    ),
                  ],
                ],
              ),
            ),
            // Right side: collection data, heart, or score.
            if (trailing != null)
              Padding(
                padding: EdgeInsets.only(left: 8.w),
                child: trailing!,
              )
            else if (showFavoriteButton && onToggleFavorite != null)
              Semantics(
                button: true,
                label: isFavorite
                    ? 'Remove from favorites'
                    : 'Add to favorites',
                onTap: onToggleFavorite,
                excludeSemantics: true,
                child: GestureDetector(
                  onTap: onToggleFavorite,
                  behavior: HitTestBehavior.opaque,
                  child: ConstrainedBox(
                    constraints: const BoxConstraints(
                      minWidth: 44,
                      minHeight: 44,
                    ),
                    child: Padding(
                      padding: EdgeInsets.all(8.sp),
                      child: Icon(
                        isFavorite ? Icons.favorite : Icons.favorite_border,
                        color: isFavorite
                            ? const Color(0xFFEF4444)
                            : context.colors.textTertiary,
                        size: 24.ic,
                      ),
                    ),
                  ),
                ),
              )
            else if (!showFavoriteButton)
              Padding(
                padding: EdgeInsets.only(left: 8.w),
                child: matchScoreMaxWidth == null
                    ? _buildMatchScore(context)
                    : ConstrainedBox(
                        constraints: BoxConstraints(
                          maxWidth: matchScoreMaxWidth!,
                        ),
                        child: _buildMatchScore(context),
                      ),
              ),
          ],
        ),
      ),
    );
  }
}

/// Standings use plain tournament scores (`5.0/9`); miniatures leaderboard
/// rows use `12W-4L`. Color W with brand primary and L with danger red so the
/// record reads like result chips elsewhere (board player rows, team W/D/L).
class _MatchScoreText extends StatelessWidget {
  const _MatchScoreText({required this.score});

  final String score;

  static final _winLoss = RegExp(r'^(\d+)W-(\d+)L$');

  @override
  Widget build(BuildContext context) {
    final base = AppTypography.textMdMedium;
    final match = _winLoss.firstMatch(score.trim());
    if (match == null) {
      return Text(
        score,
        style: base.copyWith(color: context.colors.textPrimary),
      );
    }

    return Text.rich(
      TextSpan(
        style: base,
        children: [
          TextSpan(
            text: '${match.group(1)}W',
            style: base.copyWith(color: context.colors.accentText),
          ),
          TextSpan(
            text: '-',
            style: base.copyWith(color: context.colors.textSecondary),
          ),
          TextSpan(
            text: '${match.group(2)}L',
            style: base.copyWith(color: context.colors.danger),
          ),
        ],
      ),
    );
  }
}

/// Header row for standings lists matching the Figma design.
class FigmaStandingsHeader extends StatelessWidget {
  final bool showScore;

  const FigmaStandingsHeader({super.key, this.showScore = true});

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: EdgeInsets.symmetric(horizontal: 12.w, vertical: 8.h),
      child: Row(
        children: [
          // # column
          SizedBox(
            width: 24.w,
            child: Text(
              '#',
              style: AppTypography.textXsMedium.copyWith(
                color: context.colors.textTertiary,
              ),
              textAlign: TextAlign.center,
            ),
          ),
          SizedBox(width: 12.w),
          // Player column
          Expanded(
            child: Text(
              'Player',
              style: AppTypography.textXsMedium.copyWith(
                color: context.colors.textTertiary,
              ),
            ),
          ),
          // Score column
          if (showScore)
            Padding(
              padding: EdgeInsets.only(right: 8.w),
              child: Text(
                'Score',
                style: AppTypography.textXsMedium.copyWith(
                  color: context.colors.textTertiary,
                ),
              ),
            ),
        ],
      ),
    );
  }
}
