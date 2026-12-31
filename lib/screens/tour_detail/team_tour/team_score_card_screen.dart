import 'dart:io' as io;
import 'dart:math' as math;

import 'package:chessever2/services/in_app_messaging/surface.dart';
import 'package:chessever2/screens/group_event/model/about_tour_model.dart';
import 'package:chessever2/screens/standings/team_avg_elo.dart';
import 'package:chessever2/screens/standings/team_standing_model.dart';
import 'package:chessever2/screens/standings/team_standings_builder.dart';
import 'package:chessever2/screens/standings/utils/player_event_share_utils.dart';
import 'package:chessever2/screens/tour_detail/about/results_cover.dart';
import 'package:chessever2/screens/tour_detail/combined/standings_category_scope.dart';
import 'package:chessever2/screens/tour_detail/games_tour/models/games_tour_model.dart'
    show PlayerCard;
import 'package:chessever2/screens/tour_detail/games_tour/providers/event_no_spoilers_provider.dart';
import 'package:chessever2/screens/tour_detail/provider/tour_detail_screen_provider.dart';
import 'package:chessever2/screens/tour_detail/team_tour/team_tour_screen_provider.dart';
import 'package:chessever2/screens/tour_detail/team_tour/widgets/team_event_share_image_card.dart';
import 'package:chessever2/screens/tour_detail/team_tour/widgets/team_player_chip.dart';
import 'package:chessever2/screens/tour_detail/team_tour/widgets/team_round_group.dart';
import 'package:chessever2/theme/app_colors.dart';
import 'package:chessever2/utils/app_typography.dart';
import 'package:chessever2/utils/responsive_helper.dart';
import 'package:chessever2/utils/share_card.dart';
import 'package:chessever2/widgets/app_snack.dart';
import 'package:chessever2/widgets/player_name_share_target.dart';
import 'package:chessever2/widgets/team_crest_avatar.dart';
import 'package:flutter/material.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:path_provider/path_provider.dart';
import 'package:share_plus/share_plus.dart';

const Color _drawGrey = Color(0xFF9AA0A6);

/// Team score card — the team analogue of the individual score card. Keeps the
/// same structure (avatar + stat boxes, then a list of result rows) but for a
/// team: crest, collected score, and the round-by-round matchups vs the other
/// teams with W/D/L colour induction and per-board circles that open the game.
class TeamScoreCardScreen extends ConsumerWidget {
  const TeamScoreCardScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    inAppMessageRoutes.identify(context, 'scorecard');
    final team = ref.watch(selectedTeamStandingProvider);
    if (team == null) {
      return const Scaffold(body: Center(child: CircularProgressIndicator()));
    }
    final matches = ref.watch(teamMatchesProvider);
    final horizontalPadding = ResponsiveHelper.adaptive(
      phone: 20.sp,
      tablet: 24.sp,
    );
    final detail = ref.watch(tourDetailScreenProvider).valueOrNull;
    // A team opened from another category's Combined standings: the card
    // names and links that category, not the one selected underneath.
    final categoryTourId = ref.watch(selectedTeamTourIdProvider);
    final category =
        categoryTourId == null
            ? null
            : detail?.tours
                .where((model) => model.tour.id == categoryTourId)
                .firstOrNull
                ?.tour;
    final about =
        category == null
            ? detail?.aboutTourModel
            : AboutTourModel.fromTour(category);
    final eventName = about?.name;
    final eventShareId = about?.groupBroadcastId?.isNotEmpty == true
        ? about!.groupBroadcastId!
        : about?.id;
    final shareUrl = buildTeamEventShareUrl(
      teamName: team.teamName,
      canonicalEventId: eventShareId,
      eventName: eventName,
      tourId: about?.id,
      tourSlug: about?.slug,
    );

    // The player chips below open score cards; under this scope they load
    // the team's own category.
    return StandingsCategoryScope(
      tourId: category == null ? null : categoryTourId,
      child: _buildCard(
        context,
        ref,
        team: team,
        matches: matches,
        tourId: about?.id ?? '',
        eventName: eventName,
        shareUrl: shareUrl,
        horizontalPadding: horizontalPadding,
      ),
    );
  }

  Widget _buildCard(
    BuildContext context,
    WidgetRef ref, {
    required TeamStandingModel team,
    required List<TeamMatch> matches,
    required String tourId,
    required String? eventName,
    required String? shareUrl,
    required double horizontalPadding,
  }) {
    // No Spoilers, as on the event's own pages.
    final covered = ref.watch(eventResultsCoveredProvider(tourId));
    final hides = covered != false && matches.isNotEmpty;
    final name = Text(
      team.teamName,
      maxLines: 1,
      overflow: TextOverflow.ellipsis,
      style: AppTypography.textMdBold.copyWith(
        color: context.colors.textPrimary,
      ),
    );
    return Scaffold(
      backgroundColor: context.colors.background,
      body: SafeArea(
        bottom: false,
        child: Center(
          child: ConstrainedBox(
            constraints: BoxConstraints(
              maxWidth: ResponsiveHelper.contentMaxWidth,
            ),
            child: CustomScrollView(
              slivers: [
                SliverAppBar(
                  pinned: true,
                  backgroundColor: context.colors.background,
                  elevation: 0,
                  centerTitle: false,
                  leading: IconButton(
                    icon: Icon(
                      Icons.arrow_back_ios_new_outlined,
                      color: context.colors.textPrimary,
                      size: 22.ic,
                    ),
                    onPressed: () => Navigator.of(context).pop(),
                  ),
                  title: hides ? name : PlayerNameShareTarget(
                    playerName: team.teamName,
                    onShare: () => _shareTeamScorecard(
                      context: context,
                      ref: ref,
                      team: team,
                      matches: matches,
                      eventName: eventName,
                      shareUrl: shareUrl,
                    ),
                    coachmarkMessage:
                        'Tap the team’s name to share this performance.',
                    child: name,
                  ),
                  actions: [
                    // Average roster Elo for the event's time control
                    // (standard / rapid / blitz) — not board-point average.
                    Padding(
                      padding: EdgeInsets.only(right: 12.w),
                      child: _TeamAvgEloLabel(team: team),
                    ),
                  ],
                ),
                if (hides)
                  SliverFillRemaining(
                    child: covered == null
                        ? null
                        : PlayerResultsCover(
                            tourIds: [tourId],
                            title: eventName ?? '',
                            players: [
                              for (final player in team.players)
                                PlayerCard(
                                  name: player.name,
                                  federation: player.countryCode,
                                  title: player.title ?? '',
                                  rating: player.score,
                                  countryCode: player.countryCode,
                                  team: team.teamName,
                                  fideId: player.fideId,
                                ),
                            ],
                          ),
                  )
                else ...[
                SliverToBoxAdapter(
                  child: Padding(
                    padding: EdgeInsets.symmetric(
                      horizontal: horizontalPadding,
                    ),
                    child: _TeamHeader(team: team),
                  ),
                ),
                if (team.players.isNotEmpty)
                  SliverToBoxAdapter(
                    child: Padding(
                      padding: EdgeInsets.fromLTRB(
                        horizontalPadding,
                        18.h,
                        horizontalPadding,
                        10.h,
                      ),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            'TEAM',
                            style: AppTypography.textXsMedium.copyWith(
                              color: context.colors.textTertiary,
                              letterSpacing: 1.2,
                            ),
                          ),
                          SizedBox(height: 10.h),
                          TeamPlayerChipsGrid(players: team.players),
                        ],
                      ),
                    ),
                  ),
                if (teamMatchesSectionHeading(matches) case final heading?)
                  SliverToBoxAdapter(
                    child: Padding(
                      padding: EdgeInsets.fromLTRB(
                        horizontalPadding,
                        18.h,
                        horizontalPadding,
                        10.h,
                      ),
                      child: Text(
                        heading,
                        style: AppTypography.textXsMedium.copyWith(
                          color: context.colors.textTertiary,
                          letterSpacing: 1.2,
                        ),
                      ),
                    ),
                  )
                else if (matches.isNotEmpty)
                  SliverToBoxAdapter(child: SizedBox(height: 18.h)),
                if (matches.isEmpty)
                  SliverToBoxAdapter(
                    child: Padding(
                      padding: EdgeInsets.symmetric(
                        horizontal: horizontalPadding,
                        vertical: 24.h,
                      ),
                      child: Text(
                        'No matches played yet',
                        style: AppTypography.textSmMedium.copyWith(
                          color: context.colors.textSecondary,
                        ),
                      ),
                    ),
                  )
                else
                  SliverList(
                    delegate: SliverChildBuilderDelegate((context, index) {
                      return Padding(
                        padding: EdgeInsets.symmetric(
                          horizontal: horizontalPadding,
                        ),
                        child: TeamRoundGroup(
                          match: matches[index],
                          teamName: team.teamName,
                          index: index,
                        ),
                      );
                    }, childCount: matches.length),
                  ),
                SliverToBoxAdapter(
                  child: SizedBox(
                    height: 24.h + MediaQuery.of(context).padding.bottom,
                  ),
                ),
                ],
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _TeamHeader extends StatelessWidget {
  final TeamStandingModel team;

  const _TeamHeader({required this.team});

  @override
  Widget build(BuildContext context) {
    final avatarSize = ResponsiveHelper.isTablet ? 120.sp : 90.w;
    final gap = ResponsiveHelper.adaptive(phone: 10.w, tablet: 16.sp);
    final boxGap = ResponsiveHelper.adaptive(phone: 6.w, tablet: 10.sp);

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        SizedBox(height: 10.h),
        Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            TeamCrestAvatar(
              teamName: team.teamName,
              size: avatarSize,
              borderRadius: 12.br,
            ),
            SizedBox(width: gap),
            Expanded(
              child: IntrinsicHeight(
                child: Row(
                  children: [
                    Expanded(
                      child: _StatBox(
                        label: 'Team Pts',
                        value: team.matchPointsLabel,
                        height: avatarSize,
                      ),
                    ),
                    SizedBox(width: boxGap),
                    Expanded(
                      child: _StatBox(
                        label: 'Board Pts',
                        value: team.gamePointsLabel,
                        height: avatarSize,
                      ),
                    ),
                    SizedBox(width: boxGap),
                    Expanded(
                      child: _StatBox(
                        label: 'Rank',
                        value: '#${team.rank}',
                        height: avatarSize,
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ],
        ),
        SizedBox(height: 12.h),
        _RecordLine(
          won: team.matchesWon,
          drawn: team.matchesDrawn,
          lost: team.matchesLost,
        ),
      ],
    );
  }
}

class _StatBox extends StatelessWidget {
  final String label;
  final String value;
  final double height;

  const _StatBox({
    required this.label,
    required this.value,
    required this.height,
  });

  @override
  Widget build(BuildContext context) {
    return Container(
      height: height,
      padding: EdgeInsets.symmetric(
        horizontal: ResponsiveHelper.isTablet ? 6.sp : 3.sp,
        vertical: ResponsiveHelper.isTablet ? 12.sp : 8.sp,
      ),
      decoration: BoxDecoration(
        color: context.colors.surface,
        borderRadius: BorderRadius.circular(8.br),
      ),
      child: Column(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          Text(
            value,
            style: ResponsiveHelper.isTablet
                ? AppTypography.textLgBold.copyWith(
                    color: context.colors.textPrimary,
                  )
                : AppTypography.textMdBold.copyWith(
                    color: context.colors.textPrimary,
                  ),
          ),
          SizedBox(height: ResponsiveHelper.isTablet ? 6.h : 4.h),
          Text(
            label,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: AppTypography.textXsMedium.copyWith(
              color: context.colors.textPrimaryMuted,
              fontSize: ResponsiveHelper.isTablet ? 12.sp : 10.sp,
            ),
            textAlign: TextAlign.center,
          ),
        ],
      ),
    );
  }
}

class _RecordLine extends StatelessWidget {
  final int won;
  final int drawn;
  final int lost;

  const _RecordLine({
    required this.won,
    required this.drawn,
    required this.lost,
  });

  @override
  Widget build(BuildContext context) {
    TextSpan seg(String v, Color color) => TextSpan(
      text: v,
      style: AppTypography.textSmMedium.copyWith(color: color),
    );
    final dim = AppTypography.textSmMedium.copyWith(
      color: context.colors.textTertiary,
    );
    return RichText(
      text: TextSpan(
        style: dim,
        children: [
          seg('$won W', context.colors.accentText),
          const TextSpan(text: '   ·   '),
          seg(
            '$drawn D',
            // 9AA0A6 is 2.5:1 on paper.
            context.isLightTheme ? context.colors.textSecondary : _drawGrey,
          ),
          const TextSpan(text: '   ·   '),
          seg('$lost L', context.colors.danger),
        ],
      ),
    );
  }
}

class _TeamAvgEloLabel extends ConsumerWidget {
  const _TeamAvgEloLabel({required this.team});

  final TeamStandingModel team;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final async = ref.watch(teamAvgEloProvider(team.teamName));
    final avg = async.valueOrNull ?? teamAverageEloFromStandings(team);
    return Column(
      mainAxisAlignment: MainAxisAlignment.center,
      crossAxisAlignment: CrossAxisAlignment.end,
      children: [
        Text(
          'AVG ELO',
          style: AppTypography.textXsMedium.copyWith(
            color: context.colors.textTertiary,
            fontSize: 9.sp,
            letterSpacing: 0.6,
          ),
        ),
        Text(
          formatTeamAvgElo(avg),
          style: AppTypography.textSmBold.copyWith(
            color: context.colors.textPrimary,
          ),
        ),
      ],
    );
  }
}

Future<void> _shareTeamScorecard({
  required BuildContext context,
  required WidgetRef ref,
  required TeamStandingModel team,
  required List<TeamMatch> matches,
  required String? eventName,
  required String? shareUrl,
}) async {
  try {
    final logicalWidth = math.min(MediaQuery.of(context).size.width, 430.0);
    final matchRows = <TeamEventShareMatchRow>[
      for (final m in matches)
        TeamEventShareMatchRow(
          opponentTeam: m.opponentTeam,
          ourPointsLabel: m.ourPointsLabel,
          opponentPointsLabel: m.opponentPointsLabel,
          result: m.result,
          roundLabel: teamMatchHasRoundNumber(m) ? m.roundLabel : null,
        ),
    ];
    final avgElo =
        ref.read(teamAvgEloProvider(team.teamName)).valueOrNull ??
        teamAverageEloFromStandings(team);

    final imageBytes = await captureCardPng(
      context,
      width: logicalWidth,
      pixelRatio: 3.0,
      child: TeamEventShareImageCard(
        width: logicalWidth,
        team: team,
        eventName: eventName,
        matches: matchRows,
        averageElo: avgElo,
      ),
    );
    if (imageBytes == null) {
      throw StateError('Team share card render produced no image');
    }
    if (!context.mounted) return;

    final tempDir = await getTemporaryDirectory();
    final safe = team.teamName
        .replaceAll(RegExp(r'[^A-Za-z0-9]+'), '-')
        .replaceAll(RegExp(r'^-+|-+$'), '')
        .toLowerCase();
    final file = io.File(
      '${tempDir.path}/${safe.isEmpty ? 'team' : safe}-scorecard.png',
    );
    await file.writeAsBytes(imageBytes);
    if (!context.mounted) return;

    final subject = eventName?.trim().isNotEmpty == true
        ? '${team.teamName} — $eventName'
        : team.teamName;

    await showShareImagePreview(
      context,
      imageBytes: imageBytes,
      onShareImage: () async {
        await shareFilesWithText(
          [XFile(file.path, mimeType: 'image/png')],
          text: shareUrl,
          subject: subject,
          sharePositionOrigin: sharePreviewOrigin(),
          telemetryObject: 'team_scorecard',
        );
      },
      onShareLink: shareUrl == null || shareUrl.isEmpty
          ? null
          : () async {
              final shared = await Share.share(
                shareUrl,
                subject: subject,
                sharePositionOrigin: sharePreviewOrigin(),
              );
              logContentShared(
                object: 'team_scorecard',
                method: 'system_sheet',
                contentKind: 'link',
                status: shared.status,
              );
            },
    );
  } catch (e) {
    debugPrint('Failed to share team scorecard: $e');
    if (!context.mounted) return;
    showAppSnack(
      context,
      'Could not share team scorecard',
      tone: AppSnackTone.danger,
    );
  }
}
