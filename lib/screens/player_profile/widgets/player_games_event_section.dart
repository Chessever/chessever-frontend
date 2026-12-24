import 'package:chessever2/screens/group_event/model/tour_event_card_model.dart';
import 'package:chessever2/screens/player_profile/player_profile_data_source.dart';
import 'package:chessever2/screens/player_profile/provider/player_profile_provider.dart';
import 'package:chessever2/screens/player_profile/utils/twic_event_navigation.dart';
import 'package:chessever2/screens/player_profile/widgets/player_profile_resolved_event_card.dart';
import 'package:chessever2/theme/app_colors.dart';
import 'package:chessever2/utils/app_typography.dart';
import 'package:chessever2/utils/responsive_helper.dart';
import 'package:chessever2/utils/time_utils.dart';
import 'package:chessever2/widgets/time_control_glyph.dart';
import 'package:chessever2/widgets/games_section_header.dart';
import 'package:chessever2/widgets/live_tag.dart';
import 'package:chessever2/widgets/event_card/event_card.dart'
    show EventMenuTrigger;
import 'package:chessever2/utils/count_label.dart';
import 'package:chessever2/utils/haptic_feedback_service.dart';
import 'package:flutter/material.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';

/// The player's points out of the games played, tinted by how they went.
class PlayerGamesScorePill extends StatelessWidget {
  const PlayerGamesScorePill({
    super.key,
    required this.gameCount,
    required this.playerScore,
  });

  final int gameCount;
  final double playerScore;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: EdgeInsets.symmetric(horizontal: 8.w, vertical: 3.h),
      decoration: BoxDecoration(
        color: _getScoreColor(context).withValues(alpha: 0.2),
        borderRadius: BorderRadius.circular(4.br),
      ),
      child: Text(
        '${_formatScore(playerScore)}/$gameCount',
        style: AppTypography.textXsBold.copyWith(
          color: _getScoreColor(context),
        ),
      ),
    );
  }

  String _formatScore(double score) {
    if (score == score.truncateToDouble()) {
      return score.toInt().toString();
    }
    return score.toStringAsFixed(1);
  }

  Color _getScoreColor(BuildContext context) {
    if (gameCount == 0) return context.colors.textPrimary;
    final percentage = playerScore / gameCount;
    if (percentage >= 0.6) return context.colors.successStrong;
    if (percentage >= 0.4) return context.colors.textPrimary;
    return context.colors.danger;
  }
}

/// An event over the player's games in it, as every heading over games. A tap
/// on its words opens the event and holding it opens the event's own menu, as
/// its card does elsewhere; the chevron folds the games.
class PlayerGamesEventSection extends ConsumerWidget {
  const PlayerGamesEventSection({
    super.key,
    this.eventData,
    required this.dataSource,
    required this.tourId,
    this.tourSlug,
    this.site,
    required this.gameCount,
    required this.playerScore,
    required this.isCollapsed,
    required this.onToggleCollapsed,
    this.selectionAction,
  });

  final PlayerEventData? eventData;
  final PlayerProfileDataSource dataSource;
  final String tourId;
  final String? tourSlug;
  final String? site;
  final int gameCount;
  final double playerScore;
  final bool isCollapsed;
  final VoidCallback onToggleCollapsed;
  final Widget? selectionAction;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final request = PlayerProfileEventCardRequest(
      dataSource: dataSource,
      tourId: tourId,
      tourName: eventData?.tourName ?? tourSlug ?? tourId,
      tourSlug: eventData?.tourSlug ?? tourSlug,
      broadcastSlug: eventData?.broadcastSlug,
      site: eventData?.site ?? site,
    );
    final gamebaseKey = eventData?.canonicalKey ?? tourSlug ?? tourId;
    final fallbackCard = _buildSyncCommunityCard();
    final resolvedCard = ref.watch(
      playerEventCardProvider(request).select((value) => value.valueOrNull),
    );
    final card = resolvedCard ?? fallbackCard;
    void open() {
      HapticFeedbackService.cardTap();
      _navigateToEvent(context, ref, card);
    }

    return EventMenuTrigger(
      model: card,
      // A fallback can still be saved, with a target that reopens the event
      // before a broadcast resolves.
      spaceDraft: resolvedCard == null
          ? playerProfileFallbackEventSpaceDraft(
              request: request,
              card: fallbackCard,
              gamebaseKey: gamebaseKey,
            )
          : null,
      onOpen: open,
      // The lifted copy: no gestures, on a surface of its own.
      previewBuilder: (size) => SizedBox.fromSize(
        size: size,
        child: Material(
          color: context.colors.surface,
          borderRadius: BorderRadius.circular(12.br),
          child: IgnorePointer(child: _heading(card, onOpen: open)),
        ),
      ),
      child: _heading(card, onOpen: open),
    );
  }

  Widget _heading(GroupEventCardModel card, {required VoidCallback onOpen}) {
    final dates = card.startDate != null || card.endDate != null
        ? TimeUtils.shortDateRange(card.startDate, card.endDate)
        : TimeUtils.shortDates(card.dates);
    return GamesSectionHeader(
      title: card.title,
      titleMaxLines: 2,
      subtitle: [
        countLabel(gameCount, 'game'),
        if (dates.isNotEmpty) dates,
      ].join(' · '),
      trailing: [
        if (card.tourEventCategory == TourEventCategory.live) const LiveTag(),
        if (gameCount > 0) ...[
          ?selectionAction,
          PlayerGamesScorePill(gameCount: gameCount, playerScore: playerScore),
        ],
      ],
      isExpanded: !isCollapsed,
      onTap: onOpen,
      onToggle: onToggleCollapsed,
      toggleLabel: 'event games',
    );
  }

  Future<void> _navigateToEvent(
    BuildContext context,
    WidgetRef ref,
    GroupEventCardModel displayCard,
  ) {
    return openProfileEvent(
      context: context,
      ref: ref,
      dataSource: dataSource,
      tourId: tourId,
      eventName: eventData?.tourName ?? tourSlug ?? tourId,
      site: eventData?.site ?? site,
      broadcastSlug: eventData?.broadcastSlug,
      gamebaseKey: eventData?.canonicalKey ?? tourSlug ?? tourId,
      canonicalBroadcastId:
          displayCard.eventSource == EventSource.lichessBroadcast
          ? displayCard.id
          : null,
    );
  }

  /// Build a community event card synchronously from the data the header
  /// already has (event name, dates, location). Used so the card renders fully
  /// on first frame instead of flashing a short fallback while an async card
  /// provider resolves.
  GroupEventCardModel _buildSyncCommunityCard() {
    final title = (eventData?.tourName ?? tourSlug ?? tourId).trim();
    final id = 'twic_event_$tourId';
    final start = eventData?.startDate;
    final end = eventData?.endDate;
    // The card draws a clock only as its coin. Naming one it has no coin
    // for, or none, leaves that slot empty rather than printing a word.
    final clock = eventData?.dominantTimeControl;
    return GroupEventCardModel(
      id: id,
      title: title.isEmpty ? 'Event' : title,
      dates: TimeUtils.formatDateRange(start, end),
      maxAvgElo: eventData?.avgElo ?? eventData?.maxElo ?? 0,
      timeUntilStart: TimeUtils.timeUntilStart(start),
      tourEventCategory: GroupEventCardModel.getCategory(
        groupId: id,
        groupName: title,
        startDate: start,
        endDate: end,
        liveGroupIds: const [],
      ),
      timeControl:
          clock != null && TimeControlGlyph.assetForLabel(clock) != null
          ? clock
          : '',
      endDate: end,
      startDate: start,
      location: site ?? eventData?.site,
      searchTerms: [title],
      eventSource: EventSource.communityEvent,
    );
  }
}
