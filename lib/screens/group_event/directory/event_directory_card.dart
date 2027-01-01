import 'package:chessever2/providers/favorite_events_provider.dart';
import 'package:chessever2/screens/group_event/directory/event_directory_models.dart';
import 'package:chessever2/screens/group_event/model/tour_event_card_model.dart';
import 'package:chessever2/theme/app_colors.dart';
import 'package:chessever2/utils/app_typography.dart';
import 'package:chessever2/utils/event_location.dart';
import 'package:chessever2/utils/haptic_feedback_service.dart';
import 'package:chessever2/utils/responsive_helper.dart';
import 'package:chessever2/utils/svg_asset.dart';
import 'package:chessever2/utils/time_utils.dart';
import 'package:chessever2/widgets/app_button.dart';
import 'package:chessever2/widgets/event_card/event_card.dart'
    show EventMenuTrigger, EventPlaceholderArtwork;
import 'package:chessever2/widgets/event_card/event_context_menu.dart';
import 'package:chessever2/widgets/event_card/event_image_provider.dart';
import 'package:chessever2/widgets/event_card/event_next_round_provider.dart'
    show lateRoundLabel;
import 'package:chessever2/widgets/federation_flag.dart';
import 'package:chessever2/widgets/live_tag.dart';
import 'package:chessever2/widgets/retrying_network_image.dart';
import 'package:chessever2/widgets/svg_widget.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:intl/intl.dart';
import 'package:skeletonizer/skeletonizer.dart';

/// Resolves the directory's artwork URL against chessever.com, as the
/// desktop directory does. Null for empty or unsafe values.
String? eventDirectoryArtworkUrl(String? raw) {
  final value = raw?.trim();
  if (value == null || value.isEmpty) return null;
  final image = Uri.tryParse(value);
  if (image == null) return null;
  final url = Uri.https('chessever.com').resolveUri(image);
  if (url.scheme != 'https' || url.host.isEmpty || url.userInfo.isNotEmpty) {
    return null;
  }
  return url.toString();
}

/// One event of the directory: its cover beside the name, dates and place,
/// its live mark or winner, and the star. The desktop compact card, in the
/// app's own surface and type.
class EventDirectoryCard extends ConsumerWidget {
  const EventDirectoryCard({
    super.key,
    required this.card,
    required this.now,
    required this.onOpen,
    this.live,
    this.nowListenable,
  });

  final EventCardData card;
  final DateTime now;
  final VoidCallback onOpen;

  /// The shared Live rule's answer; null reads the server's state alone.
  final bool? live;

  /// Optional 1-minute clock scoped exclusively to the round countdown line.
  final ValueListenable<DateTime>? nowListenable;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final isLive = live ?? card.state == 'live';
    final model = card.toCardModel(live: isLive);
    final showStar = card.edition == null || card.edition!.isEmpty;
    final body = _DirectoryCardBody(
      card: card,
      now: now,
      nowListenable: nowListenable,
      isLive: isLive,
      model: model,
      showStar: showStar,
    );
    // Only events our own records (or the calendar) can act on get the
    // long-press focus menu: editorial and Chess.com cards have no broadcast
    // to share, silence or pin.
    final withMenu =
        card.groupIds.isNotEmpty || card.slug.startsWith('calendar~');
    return Semantics(
      button: true,
      label: card.title,
      child: TappableScale(
        onTap: () {
          HapticFeedbackService.cardTap();
          onOpen();
        },
        child: withMenu
            ? EventMenuTrigger(
                model: model,
                onOpen: onOpen,
                previewBuilder: (size) =>
                    SizedBox.fromSize(size: size, child: body),
                child: body,
              )
            : body,
      ),
    );
  }
}

class _DirectoryCardBody extends ConsumerWidget {
  const _DirectoryCardBody({
    required this.card,
    required this.now,
    required this.nowListenable,
    required this.isLive,
    required this.model,
    required this.showStar,
  });

  final EventCardData card;
  final DateTime now;
  final ValueListenable<DateTime>? nowListenable;
  final bool isLive;
  final GroupEventCardModel model;
  final bool showStar;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final colors = context.colors;
    final start = eventDirectoryCalendarDay(card.start ?? card.startsAt);
    final end = eventDirectoryCalendarDay(card.end);
    final dates = TimeUtils.shortDateRange(start, end, now: now);
    final meta = [
      if (dates.isNotEmpty) dates,
      if (card.maxAvgElo > 0) 'Avg ${card.maxAvgElo}',
    ];
    final place = eventLocationLabel(card.location ?? card.venue) ?? '';
    final enlarged = MediaQuery.textScalerOf(context).scale(14) > 18;
    final coverWidth = _coverWidth(context, enlarged);
    final coverHeight = coverWidth / 2;
    final cacheWidth = (coverWidth * MediaQuery.devicePixelRatioOf(context))
        .round();

    return Container(
      decoration: BoxDecoration(
        color: colors.surface,
        borderRadius: BorderRadius.circular(8.br),
        border: context.isLightTheme
            ? Border.all(color: colors.divider.withValues(alpha: 0.4))
            : null,
        boxShadow: context.isLightTheme
            ? [
                BoxShadow(
                  color: colors.shadow,
                  blurRadius: 8,
                  offset: const Offset(0, 1),
                ),
              ]
            : null,
      ),
      padding: EdgeInsets.all(6.sp),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          ExcludeSemantics(
            child: ClipRRect(
              borderRadius: BorderRadius.circular(6.br),
              child: SizedBox(
                width: coverWidth,
                height: coverHeight,
                child: _DirectoryCover(card: card, cacheWidth: cacheWidth),
              ),
            ),
          ),
          SizedBox(width: 10.w),
          Expanded(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  card.title,
                  maxLines: enlarged ? 3 : 2,
                  overflow: TextOverflow.ellipsis,
                  style: AppTypography.textSmMedium.copyWith(
                    color: colors.textPrimary,
                    fontSize: 14.f,
                    fontWeight: FontWeight.w700,
                    letterSpacing: -0.1,
                    height: 1.2,
                  ),
                ),
                if (meta.isNotEmpty) ...[
                  SizedBox(height: 4.h),
                  _DatesAndRating(
                    parts: meta,
                    style: AppTypography.textXsMedium.copyWith(
                      color: colors.textPrimaryMuted,
                    ),
                  ),
                ],
                if (place.isNotEmpty) ...[
                  SizedBox(height: 1.h),
                  Text(
                    place,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: AppTypography.textXsMedium.copyWith(
                      color: colors.textSecondary,
                    ),
                  ),
                ],
                if (isLive) ...[
                  SizedBox(height: 4.h),
                  Row(
                    children: [
                      const LiveTag(),
                      if ((card.round ?? '').trim().isNotEmpty) ...[
                        SizedBox(width: 6.w),
                        Flexible(
                          child: Text(
                            card.round!.trim(),
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: AppTypography.textXsMedium.copyWith(
                              color: colors.accentText,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                        ),
                      ],
                    ],
                  ),
                ] else if (card.winner case final winner?) ...[
                  SizedBox(height: 4.h),
                  _WinnerLine(winner),
                ] else ...[
                  _DirectoryRoundLine(
                    card: card,
                    fallbackNow: now,
                    nowListenable: nowListenable,
                  ),
                ],
              ],
            ),
          ),
          if (showStar) ...[SizedBox(width: 2.w), _DirectoryStar(model: model)],
        ],
      ),
    );
  }

  static double _coverWidth(BuildContext context, bool enlarged) {
    var width = enlarged ? 84.w : 120.w;
    if (MediaQuery.sizeOf(context).width < 360) {
      width = width.clamp(72.0, 108.0);
    }
    if (ResponsiveHelper.isTablet) width = enlarged ? 80.w : 96.w;
    return width;
  }
}

/// The dates and the average rating on one line, or each on its own when
/// larger text leaves no room for both: a rating cut to "Avg 25…" says
/// nothing.
class _DatesAndRating extends StatelessWidget {
  const _DatesAndRating({required this.parts, required this.style});

  final List<String> parts;
  final TextStyle style;

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, room) {
      final line = parts.join(' · ');
      final painter = TextPainter(
        text: TextSpan(
          text: line,
          style: DefaultTextStyle.of(context).style.merge(style),
        ),
        textDirection: Directionality.of(context),
        textScaler: MediaQuery.textScalerOf(context),
      )..layout();
      final fits = painter.width <= room.maxWidth;
      painter.dispose();
      return Text(
        fits ? line : parts.join('\n'),
        maxLines: fits ? 1 : parts.length,
        overflow: TextOverflow.ellipsis,
        style: style,
      );
    },
  );
}

/// The event's picture, else the flag of where it is played. When the card
/// says neither, our own record of the event may: another section's picture,
/// a venue, or where most of its players are from.
class _DirectoryCover extends ConsumerWidget {
  const _DirectoryCover({required this.card, required this.cacheWidth});

  final EventCardData card;
  final int cacheWidth;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    var url = eventDirectoryArtworkUrl(card.image);
    final place = card.location ?? card.venue;
    var country = eventLocationCountryCode(place);
    if (url == null &&
        country == null &&
        card.groupIds.isNotEmpty &&
        !isOnlineEventLocation(place)) {
      final known = ref
          .watch(eventImageProvider(card.groupIds.first))
          .valueOrNull;
      url = eventDirectoryArtworkUrl(known?.imageUrl);
      country = known?.fallbackCountryCode;
    }
    final fallback = EventPlaceholderArtwork(
      title: card.title,
      countryCode: country,
    );
    if (url == null) return fallback;
    return RetryingNetworkImage(
      imageUrl: url,
      memCacheWidth: cacheWidth,
      errorWidget: (context) => fallback,
      placeholder: (context) => RepaintBoundary(
        child: Skeletonizer(
          enabled: true,
          effect: ShimmerEffect(
            baseColor: context.colors.surfaceRecessed,
            highlightColor: context.colors.divider,
            duration: const Duration(seconds: 1),
          ),
          child: Container(color: context.colors.surfaceRecessed),
        ),
      ),
    );
  }
}

class _DirectoryStar extends ConsumerWidget {
  const _DirectoryStar({required this.model});

  final GroupEventCardModel model;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final isStarred = ref.watch(
      favoriteEventsProvider.select(
        (favorites) => favorites.maybeWhen(
          data: (events) => eventIsFavorited(events, model),
          orElse: () => false,
          skipLoadingOnRefresh: true,
          skipLoadingOnReload: true,
        ),
      ),
    );
    return Semantics(
      button: true,
      label: isStarred ? 'Unstar ${model.title}' : 'Star ${model.title}',
      excludeSemantics: true,
      child: SizedBox(
        width: 44,
        height: 44,
        child: InkWell(
          borderRadius: BorderRadius.circular(10.br),
          onTap: () =>
              toggleEventFavorite(context: context, ref: ref, model: model),
          child: Center(
            child: SvgWidget(
              isStarred ? SvgAsset.starFilledIcon : SvgAsset.starIcon,
              semanticsLabel: 'Favorite Icon',
              height: 20.h,
              width: 20.w,
              preserveOriginalColors: isStarred,
            ),
          ),
        ),
      ),
    );
  }
}

class _WinnerLine extends StatelessWidget {
  const _WinnerLine(this.winner);

  final ({String name, String? title, String? federation}) winner;

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final style = AppTypography.textXsMedium.copyWith(
      color: colors.textSecondary,
      height: 1.4,
    );
    return Row(
      children: [
        Text('Winner', style: style),
        SizedBox(width: 5.w),
        if (winner.federation case final code?
            when FederationFlag.hasVisibleFlag(code)) ...[
          FederationFlag(federation: code, width: 16, height: 11),
          SizedBox(width: 4.w),
        ],
        Flexible(
          child: Text.rich(
            TextSpan(
              children: [
                if (winner.title case final title? when title.isNotEmpty)
                  TextSpan(
                    text: '$title ',
                    style: TextStyle(color: colors.accentText),
                  ),
                TextSpan(text: winner.name),
              ],
            ),
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: style.copyWith(
              color: colors.textPrimary,
              fontWeight: FontWeight.w600,
            ),
          ),
        ),
      ],
    );
  }
}

class _DirectoryRoundLine extends StatelessWidget {
  const _DirectoryRoundLine({
    required this.card,
    required this.fallbackNow,
    required this.nowListenable,
  });

  final EventCardData card;
  final DateTime fallbackNow;
  final ValueListenable<DateTime>? nowListenable;

  @override
  Widget build(BuildContext context) {
    if (card.state == 'past') return const SizedBox.shrink();
    final listenable = nowListenable;
    if (listenable == null) {
      return _buildText(context, fallbackNow);
    }
    return ValueListenableBuilder<DateTime>(
      valueListenable: listenable,
      builder: (context, now, _) => _buildText(context, now),
    );
  }

  Widget _buildText(BuildContext context, DateTime now) {
    final status = _roundLine(card, now);
    if (status == null) return const SizedBox.shrink();
    return Padding(
      padding: EdgeInsets.only(top: 3.h),
      child: Text(
        status,
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
        style: AppTypography.textXsMedium.copyWith(
          color: context.colors.accentText,
          fontWeight: FontWeight.w500,
        ),
      ),
    );
  }
}

final DateFormat _roundMonthDayFormat = DateFormat.MMMd('en_US');
final DateFormat _roundMonthDayHmFormat = DateFormat.MMMd('en_US').add_Hm();
final DateFormat _roundHmFormat = DateFormat.Hm('en_US');

/// "Dec 19-24 · Next round ...", as the directory cards put it.
String? _roundLine(EventCardData card, DateTime now) {
  if (card.state == 'past') return null;
  final round = card.round?.trim() ?? '';
  final time =
      card.nextRoundAt ?? (card.state == 'upcoming' ? card.startsAt : null);
  if (time == null) return null;
  final next = DateTime.tryParse(time);
  if (next == null) return null;
  if (card.nextRoundAt != null && card.isLateAt(next, now)) {
    return '${round.isEmpty ? 'Next round' : round} · $lateRoundLabel';
  }
  if (!next.isAfter(now)) return null;
  if (card.nextRoundDateOnly) {
    final day = _roundMonthDayFormat.format(next.toUtc());
    return round.isEmpty ? 'Next round · $day' : '$round · $day';
  }
  final remaining = next.difference(now);
  final local = next.toLocal();
  final label = switch (remaining.inMinutes) {
    >= 1440 => _roundMonthDayHmFormat.format(local),
    >= 60 => 'in ${remaining.inHours}h ${remaining.inMinutes % 60}m',
    > 0 => 'in ${remaining.inMinutes}m',
    _ => 'in <1m',
  };
  final when = remaining.inMinutes < 1440
      ? '${_roundHmFormat.format(local)} · $label'
      : label;
  if (round.isNotEmpty) return '$round · $when';
  return card.state == 'current' ? 'Next round · $when' : 'Starts $when';
}

/// The outline of a card while the list is loading, in the shape it will
/// take: the cover plate and the name, dates and place lines.
class EventDirectoryCardPending extends StatelessWidget {
  const EventDirectoryCardPending({super.key});

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    return Container(
      decoration: BoxDecoration(
        color: colors.surface,
        borderRadius: BorderRadius.circular(8.br),
        border: context.isLightTheme
            ? Border.all(color: colors.divider.withValues(alpha: 0.4))
            : null,
      ),
      padding: EdgeInsets.all(6.sp),
      child: Row(
        children: [
          Bone(
            width: _DirectoryCardBody._coverWidth(context, false),
            height: _DirectoryCardBody._coverWidth(context, false) / 2,
            uniRadius: 6,
          ),
          SizedBox(width: 10.w),
          const Expanded(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Bone(width: 168, height: 15, uniRadius: 4),
                SizedBox(height: 9),
                Bone(width: 112, height: 11, uniRadius: 4),
                SizedBox(height: 8),
                Bone(width: 136, height: 11, uniRadius: 4),
              ],
            ),
          ),
        ],
      ),
    );
  }
}
