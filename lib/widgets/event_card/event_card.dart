import 'dart:async';
import 'dart:math' as math;

import 'package:chessever2/providers/event_favorite_players_provider.dart';
import 'package:chessever2/providers/favorite_events_provider.dart';
import 'package:chessever2/screens/group_event/model/tour_event_card_model.dart';
import 'package:chessever2/screens/gamebase/event_view/gamebase_virtual_event_id.dart';
import 'package:chessever2/screens/my_space/models/space_shortcut.dart';
import 'package:chessever2/screens/group_event/providers/live_group_broadcast_id_provider.dart';
import 'package:chessever2/theme/app_colors.dart';
import 'package:chessever2/widgets/hub_tile.dart' show kHubTileInk;
import 'package:chessever2/theme/app_theme.dart';
import 'package:chessever2/utils/app_typography.dart';
import 'package:chessever2/utils/haptic_feedback_service.dart';
import 'package:chessever2/utils/event_location.dart';
import 'package:chessever2/utils/owned_stream.dart';
import 'package:chessever2/utils/responsive_helper.dart';
import 'package:chessever2/utils/svg_asset.dart';
import 'package:chessever2/utils/time_utils.dart';
import 'package:chessever2/widgets/app_button.dart';
import 'package:chessever2/widgets/card_context_menu.dart';
import 'package:chessever2/widgets/event_card/event_context_menu.dart';
import 'package:chessever2/widgets/event_card/event_image_provider.dart';
import 'package:chessever2/widgets/event_card/event_next_round_provider.dart';
import 'package:chessever2/widgets/heroine/no_padding_fade_shuttle_builder.dart';
import 'package:chessever2/widgets/live_tag.dart';
import 'package:chessever2/widgets/svg_widget.dart';
import 'package:chessever2/widgets/whole_narrow_picture.dart';
import 'package:chessever2/widgets/time_control_glyph.dart';
import 'package:country_flags/country_flags.dart';
import 'package:flutter/gestures.dart' show LongPressDownDetails;
import 'package:chessever2/widgets/retrying_network_image.dart';
import 'package:flutter/material.dart';
import 'package:chessever2/widgets/card_plate_layout.dart';
import 'package:heroine/heroine.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:skeletonizer/skeletonizer.dart';

enum EventFavoritePlayersSource { automatic, cacheOnly }

class EventCard extends ConsumerWidget {
  final GroupEventCardModel tourEventCardModel;
  final VoidCallback? onTap;
  final bool showHeartIndicator;
  final EventFavoritePlayersSource favoritePlayersSource;

  /// Overrides the right-side star affordance for surfaces that use EventCard
  /// as a section header rather than an event-favorite entry point.
  final Widget? trailingWidget;

  /// The save target when the display model is a profile fallback or a
  /// snapshot of an existing pin. Its identity must match the destination.
  final SpaceShortcut? spaceDraft;

  /// Optional suffix to make hero tag unique when same event appears in multiple lists
  final String? heroTagSuffix;

  /// Forces the phone (compact) layout regardless of tablet detection.
  /// The tablet layout uses `Stack(fit: StackFit.expand)` which needs a
  /// bounded height — passing this card into a SliverList (e.g. as a section
  /// header) leaves height unbounded and crashes layout. Call sites that
  /// embed the card inside a vertical list must set this to true.
  final bool forceCompactLayout;

  /// Artwork above details for a half-row My Space card.
  final bool stacked;

  const EventCard({
    required this.tourEventCardModel,
    this.onTap,
    this.showHeartIndicator = false,
    this.favoritePlayersSource = EventFavoritePlayersSource.automatic,
    this.trailingWidget,
    this.spaceDraft,
    this.heroTagSuffix,
    this.forceCompactLayout = false,
    this.stacked = false,
    super.key,
  });

  /// A tablet card's height: the picture whole (2:1, as covers are drawn),
  /// then room for a two-line title, the metadata and the countdown at the
  /// reader's text size.
  static double gridMainAxisExtent(BuildContext context, double cardWidth) {
    final scaler = MediaQuery.textScalerOf(context);
    final titleHeight = scaler.scale(15.sp) * 1.3 * 2;
    final metadataHeight = math.max(44.0, scaler.scale(12.f) * 1.3);
    final countdownHeight = scaler.scale(11.sp) * 1.4 + 9.sp;
    return cardWidth / 2 +
        20.sp +
        titleHeight +
        2.h +
        metadataHeight +
        countdownHeight;
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    if (onTap == null) {
      return _buildCard(context, ref);
    }

    // The long-press sits inside the press-scale: the menu measures the card
    // as it is painted, mid-squeeze, and the lifted copy rises from exactly
    // that size instead of jumping back to rest first.
    return TappableScale(
      onTap: () {
        HapticFeedbackService.cardTap();
        onTap!();
      },
      child: EventMenuTrigger(
        model: tourEventCardModel,
        spaceDraft: spaceDraft,
        onOpen: onTap!,
        previewBuilder: (size) => SizedBox.fromSize(
          size: size,
          // A second, inert copy of this card: no gestures (onTap null)
          // and no Heroine (a suffix switches the hero off), so the
          // menu's copy can never fly or claim this card's hero tag.
          child: EventCard(
            tourEventCardModel: tourEventCardModel,
            showHeartIndicator: showHeartIndicator,
            favoritePlayersSource: favoritePlayersSource,
            trailingWidget: trailingWidget,
            heroTagSuffix: '${heroTagSuffix ?? 'card'}-menu',
            forceCompactLayout: forceCompactLayout,
            stacked: stacked,
          ),
        ),
        child: _buildCard(context, ref),
      ),
    );
  }

  Widget _buildCard(BuildContext context, WidgetRef ref) {
    return (ResponsiveHelper.isTablet && !forceCompactLayout && !stacked)
        ? _buildTabletGridCard(context, ref)
        : _buildPhoneCard(context, ref);
  }

  /// Tablet grid layout: the picture whole on top, the words under it.
  /// Covers carry the event's name themselves, so words laid over one could
  /// not be read against it.
  Widget _buildTabletGridCard(BuildContext context, WidgetRef ref) {
    return Container(
      decoration: BoxDecoration(
        color: context.colors.surface,
        borderRadius: BorderRadius.circular(12.br),
      ),
      foregroundDecoration: context.isLightTheme
          ? BoxDecoration(
              borderRadius: BorderRadius.circular(12.br),
              border: Border.all(
                color: context.colors.divider.withValues(alpha: 0.4),
              ),
            )
          : null,
      clipBehavior: Clip.antiAlias,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          AspectRatio(
            aspectRatio: 2,
            child: _TabletEventBackground(
              event: tourEventCardModel,
              heroTagSuffix: heroTagSuffix,
            ),
          ),
          Expanded(
            child: Padding(
              padding: EdgeInsets.fromLTRB(12.sp, 10.sp, 12.sp, 10.sp),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    tourEventCardModel.title,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: AppTypography.textSmMedium.copyWith(
                      color: context.colors.textPrimary,
                      fontSize: 15.sp,
                      fontWeight: FontWeight.w700,
                      letterSpacing: -0.1,
                      height: 1.3,
                    ),
                  ),
                  SizedBox(height: 2.h),
                  // Event details row
                  Row(
                    children: [
                      Expanded(
                        child: EventMetaLine(
                          dates: _compactDates(tourEventCardModel),
                          timeControlSpan: _timeControlSpan(
                            AppTypography.textXsMedium.copyWith(
                              color: context.colors.textPrimaryMuted,
                            ),
                          ),
                          showLocation: false,
                          location: null,
                          showElo: tourEventCardModel.maxAvgElo > 0,
                          elo: tourEventCardModel.maxAvgElo,
                        ),
                      ),
                      // Right-side action (favorite star by default).
                      trailingWidget ??
                          _StarWidget(
                            tourEventCardModel: tourEventCardModel,
                            showHeartIndicator: showHeartIndicator,
                            favoritePlayersSource: favoritePlayersSource,
                            spaceDraft: spaceDraft,
                          ),
                    ],
                  ),
                  _NextRoundLine(
                    eventId: tourEventCardModel.id,
                    category: tourEventCardModel.tourEventCategory,
                  ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }

  /// Phone layout: Horizontal row with image on left
  Widget _buildPhoneCard(BuildContext context, WidgetRef ref) {
    final imageHeight = _EventImage.phoneImageHeight(context);

    return Container(
      decoration: BoxDecoration(
        color: context.colors.surface,
        borderRadius: BorderRadius.circular(8.br),
        // Light theme adds a faint border + subtle drop shadow so the white
        // card pops off the light-grey scaffold (matches the settings-page
        // _SettingCard look). Dark theme is unchanged.
        border: context.isLightTheme
            ? Border.all(color: context.colors.divider.withValues(alpha: 0.4))
            : null,
        boxShadow: context.isLightTheme
            ? [
                BoxShadow(
                  color: context.colors.shadow,
                  blurRadius: 8,
                  offset: const Offset(0, 1),
                ),
              ]
            : null,
      ),
      padding: EdgeInsets.all(6.sp),
      child: ConstrainedBox(
        constraints: BoxConstraints(minHeight: imageHeight),
        child: CardPlateLayout(
          stacked: stacked,
          plate: _EventImage(
            event: tourEventCardModel,
            heroTagSuffix: heroTagSuffix,
          ),

          // Content in the middle — hard-capped at 4 lines total:
          // title (2) + meta (1) + countdown/LIVE (1). Longer values
          // ellipsize so card height stays uniform across the list.
          details: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisSize: MainAxisSize.min,
            children: [
              CardPlateTitle(
                stacked: stacked,
                child: Text(
                  tourEventCardModel.title,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: AppTypography.textSmMedium.copyWith(
                    color: context.colors.textPrimary,
                    // The type scale, like the meta line under it: the
                    // same 14 on a phone, and on a tablet the compact
                    // card keeps the phone's title-to-meta proportion.
                    fontSize: 14.f,
                    fontWeight: FontWeight.w700,
                    letterSpacing: -0.1,
                    height: 1.2,
                  ),
                ),
              ),

              SizedBox(height: 4.h),

              // Meta (dates · time-control · location/ELO) on a single line.
              EventMetaLine(
                dates: _compactDates(tourEventCardModel),
                timeControlSpan: _timeControlSpan(
                  AppTypography.textXsMedium.copyWith(
                    color: context.colors.textPrimaryMuted,
                  ),
                ),
                showLocation:
                    tourEventCardModel.eventSource ==
                        EventSource.communityEvent &&
                    eventLocationLabel(tourEventCardModel.location) != null,
                location: eventLocationLabel(tourEventCardModel.location),
                showElo:
                    tourEventCardModel.eventSource !=
                        EventSource.communityEvent &&
                    tourEventCardModel.maxAvgElo > 0,
                elo: tourEventCardModel.maxAvgElo,
              ),
              _NextRoundLine(
                eventId: tourEventCardModel.id,
                category: tourEventCardModel.tourEventCategory,
              ),
            ],
          ),

          // Right-side action (favorite star by default). The player Games
          // tab overrides this with a smaller collapse affordance so the
          // title/meta line keeps more breathing room.
          trailing:
              trailingWidget ??
              _StarWidget(
                tourEventCardModel: tourEventCardModel,
                showHeartIndicator: showHeartIndicator,
                favoritePlayersSource: favoritePlayersSource,
                spaceDraft: spaceDraft,
              ),
        ),
      ),
    );
  }

  String _compactDates(GroupEventCardModel model) {
    if (model.startDate != null || model.endDate != null) {
      return TimeUtils.shortDateRange(model.startDate, model.endDate);
    }
    return TimeUtils.shortDates(model.dates);
  }

  /// Inline time-control glyph for the [EventMetaLine] [Text.rich] — lets the
  /// icon participate in ellipsizing so meta always fits one line.
  InlineSpan _timeControlSpan(TextStyle fallbackStyle) {
    final assetPath = TimeControlGlyph.assetForLabel(
      tourEventCardModel.timeControl,
    );

    if (assetPath == null) {
      return TextSpan(
        text: tourEventCardModel.timeControl,
        style: fallbackStyle,
      );
    }

    return WidgetSpan(
      alignment: PlaceholderAlignment.middle,
      child: TimeControlGlyph(assetPath, size: 14.sp),
    );
  }
}

/// Owns an event card's long-press: the card lifts in place into the shared
/// focus menu ([CardContextMenu.open]) with Open, favorite, No Spoilers,
/// Share, Copy PGN and My Space.
///
/// The menu opens the instant the long-press fires; nothing waits on the
/// network, so the press is always answered (haptic, lift, veil) on time.
///
/// The No Spoilers row needs the event's tours, a network lookup. It starts
/// once a finger has rested on the card past any ordinary tap
/// ([_kWarmAfter]), so the answer is usually in hand by the long-press and the
/// row carries its real label. If it is still in flight, the row opens in its
/// default "Turn on" form and settles the tours when chosen
/// ([eventMenuActions]' `pendingTourIds`), so it is never dropped. A scroll
/// never rests, so scrolling a list costs no lookups. Tour ids are kept for
/// the life of this card; No Spoilers states are read live at every open, so
/// the label is never stale.
class EventMenuTrigger extends ConsumerStatefulWidget {
  const EventMenuTrigger({
    super.key,
    required this.model,
    this.spaceDraft,
    required this.onOpen,
    required this.previewBuilder,
    required this.child,
  });

  final GroupEventCardModel model;
  final SpaceShortcut? spaceDraft;
  final VoidCallback onOpen;

  /// The lifted copy of the card, sized to the card as it sits on screen.
  final Widget Function(Size size) previewBuilder;
  final Widget child;

  @override
  ConsumerState<EventMenuTrigger> createState() => EventMenuTriggerState();
}

/// How long a finger must rest before the tour lookup starts: past any
/// ordinary tap (so taps never reach the backend), and still ~220ms ahead of
/// the 500ms long-press deadline, so the answer is usually in hand when the
/// menu opens.
const Duration _kWarmAfter = Duration(milliseconds: 280);

class EventMenuTriggerState extends ConsumerState<EventMenuTrigger> {
  Timer? _warmTimer;

  /// The menu's copy of the card is lifted: the card itself steps out of
  /// sight under it (its room kept), as every card with a focus menu does.
  bool _lifted = false;

  void _setLifted(bool value) {
    if (!mounted || _lifted == value) return;
    setState(() => _lifted = value);
  }

  /// The lookup for [widget.model], in flight or landed. Cleared when it
  /// lands empty (possibly a failure), so the next press asks again.
  Future<List<String>>? _tourIds;

  /// The tours once a lookup has landed with some: what the menu labels the
  /// No Spoilers row from without waiting.
  List<String>? _knownTourIds;

  @override
  void didUpdateWidget(covariant EventMenuTrigger oldWidget) {
    super.didUpdateWidget(oldWidget);
    // A recycled list slot can now hold a different event. An answer still in
    // flight for the old one is ignored when it lands (see [_loadTourIds]).
    if (oldWidget.model.id != widget.model.id) {
      _warmTimer?.cancel();
      _tourIds = null;
      _knownTourIds = null;
    }
  }

  @override
  void dispose() {
    _warmTimer?.cancel();
    super.dispose();
  }

  Future<List<String>> _loadTourIds() {
    final pending = _tourIds;
    if (pending != null) return pending;
    late final Future<List<String>> future;
    future = loadEventMenuTourIds(ref, widget.model)
        // Belt and braces: the loader never throws, but a stored failed
        // future would break every later press on this card.
        .catchError((Object _) => const <String>[])
        .then((ids) {
          // Only this card's current lookup may write back.
          if (mounted && identical(_tourIds, future)) {
            if (ids.isEmpty) {
              _tourIds = null;
            } else {
              _knownTourIds = ids;
            }
          }
          return ids;
        });
    _tourIds = future;
    return future;
  }

  void _onPressDown(LongPressDownDetails _) {
    _warmTimer?.cancel();
    if (!hasBroadcastActions(widget.model) || _knownTourIds != null) return;
    _warmTimer = Timer(_kWarmAfter, () {
      if (mounted) _loadTourIds();
    });
  }

  void _onPressCancel() => _warmTimer?.cancel();

  void _openMenu(LongPressStartDetails details) {
    _warmTimer?.cancel();
    final box = context.findRenderObject();
    if (box is! RenderBox || !box.hasSize) return;
    final model = widget.model;
    final knownTourIds = _knownTourIds;
    // Tours not in hand yet keep loading behind the open menu (a screen
    // reader's long-press starts the lookup here); the No Spoilers row
    // settles them if it is chosen first.
    final pendingTourIds = hasBroadcastActions(model) && knownTourIds == null
        ? _loadTourIds()
        : null;
    unawaited(
      CardContextMenu.open(
        context,
        actions: (menuContext) => eventMenuActions(
          context: menuContext,
          ref: ref,
          model: model,
          tourIds: knownTourIds ?? const <String>[],
          pendingTourIds: pendingTourIds,
          onOpen: widget.onOpen,
          spaceDraft: widget.spaceDraft,
        ),
        preview: widget.previewBuilder(box.size),
        onPreviewTap: widget.onOpen,
        onPreviewLiftChanged: _setLifted,
        // A press on the card's right half opens the menu against that edge.
        // A screen reader's long-press action reports no position.
        origin: details.globalPosition == Offset.zero
            ? null
            : details.globalPosition,
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onLongPressDown: _onPressDown,
      onLongPressCancel: _onPressCancel,
      onLongPressStart: _openMenu,
      // Installed for good, so hiding never remounts the card.
      child: Visibility.maintain(visible: !_lifted, child: widget.child),
    );
  }
}

/// Single-line meta row (dates · time-control · location/ELO). Dates (and
/// location when present) may ellipsize under width pressure; avg Elo is kept
/// outside that overflow so trailing digits never clip on long cross-month
/// ranges.
@visibleForTesting
class EventMetaLine extends StatelessWidget {
  const EventMetaLine({
    super.key,
    required this.dates,
    required this.timeControlSpan,
    required this.showLocation,
    required this.location,
    required this.showElo,
    required this.elo,
  });

  final String dates;
  final InlineSpan timeControlSpan;
  final bool showLocation;
  final String? location;
  final bool showElo;
  final int elo;

  @override
  Widget build(BuildContext context) {
    final baseColor = context.colors.textPrimaryMuted;
    final style = AppTypography.textXsMedium.copyWith(color: baseColor);

    // When Elo is shown, pin it outside the flexible/ellipsizing prefix so
    // long multi-month date strings cannot eat the trailing digits.
    if (showElo) {
      final prefix = <InlineSpan>[];
      if (dates.isNotEmpty) {
        prefix.add(TextSpan(text: dates));
      }
      // Layout is the shipped one, deliberately: dot, glyph and the
      // dot + Elo tail are separate paragraphs. Merging them into one line
      // box moved the title, glyph, dots and the LIVE/next-round line by
      // ~1px, which the no-layout-shift rule forbids.
      final row = Row(
        children: [
          Flexible(
            child: Text.rich(
              TextSpan(style: style, children: prefix),
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              softWrap: false,
              // A cut date measures to its ellipsis, not to the room it was
              // given, so the dot after it keeps its even margins. A date
              // that fits measures the same either way: nothing moves.
              textWidthBasis: TextWidthBasis.longestLine,
            ),
          ),
          if (dates.isNotEmpty)
            Text.rich(TextSpan(style: style, children: [_dotSpan(baseColor)])),
          Text.rich(TextSpan(style: style, children: [timeControlSpan])),
          Text.rich(
            TextSpan(
              style: style,
              children: [
                _dotSpan(baseColor),
                TextSpan(text: 'Ø $elo'),
              ],
            ),
          ),
        ],
      );
      if (MediaQuery.textScalerOf(context).scale(12) <= 12) return row;
      // Enlarged text has less room, and a date of last year is long ("Dec 26
      // - 30, 2026"): cut, the line lost its glyph. It is drawn smaller
      // instead, as much as it needs. Default-size paragraphs keep their
      // original baselines; Elo stays right after what was written in both
      // cases, never pushed to the card's edge.
      return FittedBox(
        fit: BoxFit.scaleDown,
        alignment: AlignmentDirectional.centerStart,
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Text.rich(
              TextSpan(
                style: style,
                children: [
                  ...prefix,
                  if (dates.isNotEmpty) _dotSpan(baseColor),
                  timeControlSpan,
                ],
              ),
              maxLines: 1,
              softWrap: false,
            ),
            Text.rich(
              TextSpan(
                style: style,
                children: [
                  _dotSpan(baseColor),
                  TextSpan(text: 'Ø $elo'),
                ],
              ),
            ),
          ],
        ),
      );
    }

    final spans = <InlineSpan>[];
    if (dates.isNotEmpty) {
      spans.add(TextSpan(text: dates));
      spans.add(_dotSpan(baseColor));
    }
    spans.add(timeControlSpan);
    if (showLocation) {
      spans.add(_dotSpan(baseColor));
      spans.add(
        WidgetSpan(
          alignment: PlaceholderAlignment.middle,
          child: Icon(
            Icons.location_on_outlined,
            size: 12.sp,
            color: baseColor,
          ),
        ),
      );
      spans.add(WidgetSpan(child: SizedBox(width: 2.w)));
      spans.add(TextSpan(text: location!));
    }

    return Text.rich(
      TextSpan(style: style, children: spans),
      maxLines: 1,
      overflow: TextOverflow.ellipsis,
    );
  }

  InlineSpan _dotSpan(Color color) {
    return WidgetSpan(
      alignment: PlaceholderAlignment.middle,
      child: Container(
        // Narrow, so a phone shows both dates whole.
        margin: EdgeInsets.symmetric(horizontal: 4.w),
        height: 3.sp,
        width: 3.sp,
        decoration: BoxDecoration(shape: BoxShape.circle, color: color),
      ),
    );
  }
}

// Event Image Widget with cached network image or country flag for community events
class _EventImage extends ConsumerWidget {
  final GroupEventCardModel event;
  final String? heroTagSuffix;

  const _EventImage({required this.event, this.heroTagSuffix});

  /// Fixed phone image sizing avoids LayoutBuilder/intrinsic sizing conflicts
  /// inside scrolling lists while keeping the image visually dominant.
  static double phoneImageWidth(BuildContext context) {
    double baseWidth = 120.w;
    if (MediaQuery.sizeOf(context).width < 360) {
      baseWidth = baseWidth.clamp(84.0, 108.0);
    }
    // A tablet sets this card in half its width: the words keep the larger
    // share.
    if (ResponsiveHelper.isTablet) baseWidth = 88.w;
    return baseWidth;
  }

  static double phoneImageHeight(BuildContext context) {
    // Covers are drawn twice as wide as they are high; a squarer box cut the
    // event's name off both ends.
    return phoneImageWidth(context) / 2;
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    // Include suffix to prevent duplicate hero tags when same event appears in multiple lists
    final suffix = heroTagSuffix != null ? '-$heroTagSuffix' : '';
    final heroTag = 'event-image-${event.id}$suffix';
    final isCommunity = event.eventSource == EventSource.communityEvent;
    final shouldUseHero = heroTagSuffix == null;

    if (isCommunity) {
      final countryCode = _extractCountryCode(ref, event.location);
      final coverSlug = chessComEventTourSlug(event.location);
      final flag = _FlagEventImage(
        countryCode: countryCode,
        fallbackTitle: event.title,
        coverUrl: coverSlug == null
            ? null
            : ref.watch(onlineEventCoverProvider(coverSlug)).valueOrNull,
      );
      if (!shouldUseHero) return flag;
      return Heroine(
        tag: heroTag,
        flightShuttleBuilder: const NoPaddingFadeShuttleBuilder(),
        child: flag,
      );
    }

    final imageAsync = ref.watch(eventImageProvider(event.id));

    final imageWidth = phoneImageWidth(context);
    final imageHeight = phoneImageHeight(context);
    final cacheWidth = (imageWidth * MediaQuery.devicePixelRatioOf(context))
        .toInt();

    final image = SizedBox(
      width: imageWidth,
      height: imageHeight,
      child: Container(
        decoration: BoxDecoration(
          color: context.colors.surfaceRecessed,
          borderRadius: BorderRadius.circular(6.br),
          // Subtle 1px image outline so the photo edge reads cleanly on the
          // white card in light theme. Pure black-at-0.1 is the convention
          // (avoid tinted neutrals — they look like dirt at the edge).
          // Dark theme keeps no border to preserve the original look.
          border: context.isLightTheme
              ? Border.all(color: Colors.black.withValues(alpha: 0.1))
              : null,
        ),
        clipBehavior: Clip.antiAlias,
        child: imageAsync.when(
          data: (imageData) {
            if (imageData.hasImage) {
              return RetryingNetworkImage(
                imageUrl: imageData.imageUrl!,
                memCacheWidth: cacheWidth,
                imageBuilder: WholeNarrowPicture.builder(cacheWidth),
                // The shimmer repaints every frame while the thumbnail loads;
                // its own layer keeps that from re-recording the whole card.
                placeholder: (context) => RepaintBoundary(
                  child: Skeletonizer(
                    enabled: true,
                    effect: ShimmerEffect(
                      baseColor: context.colors.surfaceRecessed,
                      highlightColor: context.colors.divider,
                      duration: Duration(seconds: 1),
                    ),
                    child: Container(color: context.colors.surfaceRecessed),
                  ),
                ),
                errorWidget: (context) =>
                    _buildFallbackFlag(context, imageData.fallbackCountryCode),
              );
            }
            return _buildFallbackFlag(context, imageData.fallbackCountryCode);
          },
          loading: () => RepaintBoundary(
            child: Skeletonizer(
              enabled: true,
              effect: ShimmerEffect(
                baseColor: context.colors.skeleton,
                highlightColor: context.colors.divider,
                duration: const Duration(seconds: 1),
              ),
              child: Container(color: context.colors.surfaceRecessed),
            ),
          ),
          error: (_, __) => EventFallbackArtwork(title: event.title),
        ),
      ),
    );

    if (!shouldUseHero) return image;

    return Heroine(
      tag: heroTag,
      flightShuttleBuilder: const NoPaddingFadeShuttleBuilder(),
      child: image,
    );
  }

  Widget _buildFallbackFlag(BuildContext context, String? countryCode) =>
      EventPlaceholderArtwork(title: event.title, countryCode: countryCode);

  // An online event (a chess.com or Lichess URL, "Online") has no country:
  // never read a round number in its URL as one (Trello: 3+0 Thursday).
  String? _extractCountryCode(WidgetRef ref, String? location) =>
      eventLocationCountryCode(location);
}

class _FlagEventImage extends StatelessWidget {
  const _FlagEventImage({
    required this.countryCode,
    required this.fallbackTitle,
    this.coverUrl,
  });

  final String? countryCode;
  final String fallbackTitle;

  /// The event's own cover, when one is known (an online event matched to
  /// its relayed tour). Wins over the flag; the flag or artwork stays under
  /// it while it loads and if it fails.
  final String? coverUrl;

  @override
  Widget build(BuildContext context) {
    final imageWidth = _EventImage.phoneImageWidth(context);
    final imageHeight = _EventImage.phoneImageHeight(context);
    final cover = coverUrl;
    final coverWidth = (imageWidth * MediaQuery.devicePixelRatioOf(context))
        .toInt();

    return RepaintBoundary(
      child: SizedBox(
        width: imageWidth,
        height: imageHeight,
        child: ClipRRect(
          borderRadius: BorderRadius.circular(6.br),
          child: Stack(
            fit: StackFit.expand,
            children: [
              Container(
                decoration: BoxDecoration(gradient: _thumbnailGround(context)),
              ),
              if (countryCode != null)
                CountryFlag.fromCountryCode(
                  countryCode!,
                  theme: ImageTheme(
                    height: double.infinity,
                    width: double.infinity,
                  ),
                ),
              Positioned.fill(
                child: DecoratedBox(
                  decoration: BoxDecoration(gradient: _thumbnailScrim(context)),
                ),
              ),
              if (countryCode == null)
                EventFallbackArtwork(title: fallbackTitle),
              if (cover != null)
                RetryingNetworkImage(
                  imageUrl: cover,
                  memCacheWidth: coverWidth,
                  imageBuilder: WholeNarrowPicture.builder(coverWidth),
                  errorWidget: (context) => const SizedBox.shrink(),
                ),
            ],
          ),
        ),
      ),
    );
  }
}

/// Dark ground under a flag (phone thumbnail and tablet background): the
/// shipped dark-mode colours, unchanged.
const List<Color> _kDarkFlagGround = [Color(0xFF1F1C2C), Color(0xFF2C5364)];

/// Ground behind a phone thumbnail's flag: the shipped ground in dark, a
/// recessed mint step on paper so a flag-less card is not a dark hole.
LinearGradient _thumbnailGround(BuildContext context) {
  final colors = context.colors;
  return LinearGradient(
    colors: context.isLightTheme
        ? [colors.surfaceRecessed, colors.background]
        : _kDarkFlagGround,
    begin: Alignment.topLeft,
    end: Alignment.bottomRight,
  );
}

/// Dim over a phone thumbnail's flag. Nothing is written on it, so paper
/// only needs a whisper of ink to seat the flag; the black 0.35–0.6 wash
/// turned every flag muddy on the light card.
LinearGradient _thumbnailScrim(BuildContext context) {
  final ink = context.colors.textPrimary;
  return LinearGradient(
    colors: context.isLightTheme
        ? [ink.withValues(alpha: 0.04), ink.withValues(alpha: 0.12)]
        : [
            Colors.black.withValues(alpha: 0.35),
            Colors.black.withValues(alpha: 0.6),
          ],
    begin: Alignment.topCenter,
    end: Alignment.bottomCenter,
  );
}

/// What stands where an event's picture would: the flag of the country it is
/// played in, else its initials ([EventFallbackArtwork]).
class EventPlaceholderArtwork extends StatelessWidget {
  const EventPlaceholderArtwork({
    super.key,
    required this.title,
    required this.countryCode,
  });

  final String title;

  /// ISO alpha-2, or null when nothing says where the event is.
  final String? countryCode;

  @override
  Widget build(BuildContext context) {
    final code = countryCode ?? '';
    if (code.isEmpty) return EventFallbackArtwork(title: title);
    return RepaintBoundary(
      child: Stack(
        fit: StackFit.expand,
        children: [
          DecoratedBox(
            decoration: BoxDecoration(gradient: _thumbnailGround(context)),
          ),
          CountryFlag.fromCountryCode(
            code,
            theme: const ImageTheme(
              height: double.infinity,
              width: double.infinity,
            ),
          ),
          Positioned.fill(
            child: DecoratedBox(
              decoration: BoxDecoration(gradient: _thumbnailScrim(context)),
            ),
          ),
        ],
      ),
    );
  }
}

/// What an event card shows when its event has no photo and no flag: the
/// event's initials set straight on a neutral plate, the one a smart event's
/// combination sits on ([kHubTileInk] in dark, the recessed surface on
/// paper, a hairline in its own colour), so the two read as one list.
/// Public so a row naming an event the app cannot resolve (a liked game's
/// archive event) draws the same face.
class EventFallbackArtwork extends StatelessWidget {
  const EventFallbackArtwork({
    super.key,
    required this.title,
    this.overImage = false,
  });

  final String title;

  /// Tablet cards write white titles over this artwork under a black scrim,
  /// so there it stays the dark plate in both themes.
  final bool overImage;

  @override
  Widget build(BuildContext context) {
    final paper = context.isLightTheme && !overImage;
    final colors = context.colors;
    final edge = (paper ? Colors.black : Colors.white).withValues(alpha: 0.06);
    return DecoratedBox(
      decoration: BoxDecoration(
        color: paper ? colors.surfaceRecessed : kHubTileInk,
        border: Border.all(color: edge),
      ),
      child: Center(
        child: Text(
          _eventInitials(title),
          maxLines: 1,
          overflow: TextOverflow.clip,
          textScaler: TextScaler.noScaling,
          style: AppTypography.textSmSemiBold.copyWith(
            color: paper
                ? colors.textSecondary
                : Colors.white.withValues(alpha: 0.72),
            fontSize: 18.sp,
            height: 1,
            letterSpacing: 0.6,
            fontFeatures: const [FontFeature.tabularFigures()],
          ),
        ),
      ),
    );
  }

  static final _nonAlnumRegex = RegExp(r'[^A-Za-z0-9]+');
  static final _whitespaceRegex = RegExp(r'\s+');

  static String _eventInitials(String title) {
    final tokens = title
        .split('|')
        .first
        .replaceAll(_nonAlnumRegex, ' ')
        .split(_whitespaceRegex)
        .map((token) => token.trim())
        .where((token) => token.isNotEmpty && int.tryParse(token) == null)
        .toList(growable: false);
    if (tokens.isEmpty) return '?';
    return tokens.take(2).map((token) => token[0].toUpperCase()).join();
  }
}

/// Background image widget for tablet grid layout - fills entire card
class _TabletEventBackground extends ConsumerWidget {
  final GroupEventCardModel event;
  final String? heroTagSuffix;

  const _TabletEventBackground({required this.event, this.heroTagSuffix});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final isCommunity = event.eventSource == EventSource.communityEvent;
    final columnFraction = ResponsiveHelper.isTablet ? 0.5 : 1.0;
    final cacheWidth =
        (MediaQuery.sizeOf(context).width *
                columnFraction *
                MediaQuery.devicePixelRatioOf(context))
            .ceil()
            .clamp(1, 1600);

    if (isCommunity) {
      final countryCode = _extractCountryCode(ref, event.location);
      final coverSlug = chessComEventTourSlug(event.location);
      final cover = coverSlug == null
          ? null
          : ref.watch(onlineEventCoverProvider(coverSlug)).valueOrNull;
      final flag = _buildFlagBackground(
        countryCode,
        fallbackTitle: event.title,
      );
      if (cover == null) return flag;
      return Stack(
        fit: StackFit.expand,
        children: [
          flag,
          RetryingNetworkImage(
            imageUrl: cover,
            memCacheWidth: cacheWidth,
            imageBuilder: WholeNarrowPicture.builder(cacheWidth),
            errorWidget: (context) => const SizedBox.shrink(),
          ),
        ],
      );
    }

    final imageAsync = ref.watch(eventImageProvider(event.id));

    return imageAsync.when(
      data: (imageData) {
        if (imageData.hasImage) {
          return RetryingNetworkImage(
            imageUrl: imageData.imageUrl!,
            memCacheWidth: cacheWidth,
            imageBuilder: WholeNarrowPicture.builder(cacheWidth),
            placeholder: (context) => _buildLoadingBackground(context),
            errorWidget: (context) => _buildFlagBackground(
              imageData.fallbackCountryCode,
              fallbackTitle: event.title,
            ),
          );
        }
        return _buildFlagBackground(
          imageData.fallbackCountryCode,
          fallbackTitle: event.title,
        );
      },
      loading: () => _buildLoadingBackground(context),
      error: (_, __) =>
          EventFallbackArtwork(title: event.title, overImage: true),
    );
  }

  Widget _buildLoadingBackground(BuildContext context) {
    return Skeletonizer(
      enabled: true,
      // Dark theme keeps the original tuned greys; only light theme swaps to
      // theme-aware tokens so the shimmer doesn't paint as a dark patch.
      effect: context.isLightTheme
          ? ShimmerEffect(
              baseColor: context.colors.skeleton,
              highlightColor: context.colors.divider,
              duration: const Duration(seconds: 1),
            )
          : const ShimmerEffect(
              baseColor: Color(0xFF2A2A2A),
              highlightColor: Color(0xFF3A3A3A),
              duration: Duration(seconds: 1),
            ),
      child: ColoredBox(color: context.colors.surface),
    );
  }

  Widget _buildFlagBackground(
    String? countryCode, {
    required String fallbackTitle,
  }) {
    return RepaintBoundary(
      child: Stack(
        fit: StackFit.expand,
        children: [
          Container(
            decoration: const BoxDecoration(
              gradient: LinearGradient(
                colors: _kDarkFlagGround,
                begin: Alignment.topLeft,
                end: Alignment.bottomRight,
              ),
            ),
          ),
          if (countryCode != null && countryCode.isNotEmpty)
            CountryFlag.fromCountryCode(
              countryCode,
              theme: ImageTheme(
                height: double.infinity,
                width: double.infinity,
              ),
            ),
          if (countryCode == null || countryCode.isEmpty)
            EventFallbackArtwork(title: fallbackTitle, overImage: true),
        ],
      ),
    );
  }

  // An online event (a chess.com or Lichess URL, "Online") has no country:
  // never read a round number in its URL as one (Trello: 3+0 Thursday).
  String? _extractCountryCode(WidgetRef ref, String? location) =>
      eventLocationCountryCode(location);
}

class _StarWidget extends ConsumerWidget {
  const _StarWidget({
    required this.tourEventCardModel,
    required this.showHeartIndicator,
    required this.favoritePlayersSource,
    this.spaceDraft,
  });

  /// The card's save target ([EventCard.spaceDraft]): what a star under
  /// `SpaceStarPins` (the Search tab) also keeps in My Space.
  final SpaceShortcut? spaceDraft;

  final GroupEventCardModel tourEventCardModel;
  final bool showHeartIndicator;
  final EventFavoritePlayersSource favoritePlayersSource;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    // Select only this card's starred state so starring another event never
    // rebuilds every visible EventCard star.
    final isStarred = ref.watch(
      favoriteEventsProvider.select(
        (favoritesAsync) => favoritesAsync.maybeWhen(
          data: (events) => eventIsFavorited(events, tourEventCardModel),
          orElse: () => false,
          skipLoadingOnRefresh: true,
          skipLoadingOnReload: true,
        ),
      ),
    );

    final shouldResolveFavoritePlayers =
        !isStarred &&
        (favoritePlayersSource == EventFavoritePlayersSource.automatic ||
            showHeartIndicator);
    final eventFavoritePlayers = shouldResolveFavoritePlayers
        ? _watchEventFavoritePlayers(context, ref)
        : const EventFavoritePlayers.empty();

    // Priority: Star icon (user favorited) always takes precedence
    // Heart icon shows ONLY when NOT starred but has favorite players
    final bool showHeart =
        showHeartIndicator && !isStarred && eventFavoritePlayers.hasFavorites;
    final bool showFilledStar = isStarred;

    // Heart icon is NOT tappable - it's just informational
    if (showHeart) {
      return Padding(
        padding: EdgeInsets.symmetric(horizontal: 5.w),
        child: _HeartIconWithCount(count: eventFavoritePlayers.count),
      );
    }
    return InkWell(
      // Same path as the focus menu's "Add to favorites" row.
      onTap: () => toggleEventFavorite(
        context: context,
        ref: ref,
        model: tourEventCardModel,
        spaceDraft: spaceDraft,
      ),
      child: Padding(
        padding: EdgeInsets.fromLTRB(6.w, 6.h, 2.w, 6.h),
        child: SvgWidget(
          showFilledStar ? SvgAsset.starFilledIcon : SvgAsset.starIcon,
          semanticsLabel: 'Favorite Icon',
          height: 20.h,
          width: 20.w,
          // Filled star is gold; outline star looks fine when re-tinted by
          // the SvgWidget light-mode default. We only need to preserve when
          // showing the filled (yellow) variant.
          preserveOriginalColors: showFilledStar,
        ),
      ),
    );
  }

  EventFavoritePlayers _watchEventFavoritePlayers(
    BuildContext context,
    WidgetRef ref,
  ) {
    final cached = ref.watch(
      eventFavoritePlayersCacheProvider.select(
        (cache) => cache[tourEventCardModel.id],
      ),
    );

    if (cached != null ||
        favoritePlayersSource == EventFavoritePlayersSource.cacheOnly) {
      return cached ?? const EventFavoritePlayers.empty();
    }

    final eventFavoritePlayersAsync = ref.watch(
      eventFavoritePlayersProvider(tourEventCardModel.id),
    );
    ref.listen<AsyncValue<EventFavoritePlayers>>(
      eventFavoritePlayersProvider(tourEventCardModel.id),
      (_, next) {
        final data = next.valueOrNull;
        if (data != null && context.mounted) {
          ref
              .read(eventFavoritePlayersCacheProvider.notifier)
              .updateCache(tourEventCardModel.id, data);
        }
      },
    );

    return eventFavoritePlayersAsync.maybeWhen(
      data: (data) => data,
      orElse: () => const EventFavoritePlayers.empty(),
    );
  }
}

class _HeartIconWithCount extends StatelessWidget {
  const _HeartIconWithCount({required this.count});

  final int count;

  @override
  Widget build(BuildContext context) {
    return Stack(
      alignment: Alignment.center,
      children: [
        // Heart icon — keep the red fill in both themes.
        SvgWidget(
          SvgAsset.favouriteRedIcon,
          semanticsLabel: 'Has Favorite Players',
          height: 20.h,
          width: 20.w,
          preserveOriginalColors: true,
        ),
        // Count text centered in the middle (only show if > 1)
        if (count > 1)
          Text(
            count > 9 ? '9+' : count.toString(),
            style: AppTypography.textXsBold.copyWith(
              color: context.colors.textPrimary,
              fontSize: 10.sp,
              height: 1,
              fontWeight: FontWeight.w900,
              shadows: [
                Shadow(
                  offset: Offset(0.5, 0.5),
                  blurRadius: 1.5,
                  color: kBlackColor.withValues(alpha: 0.7),
                ),
                Shadow(
                  offset: Offset(-0.5, -0.5),
                  blurRadius: 1.5,
                  color: kBlackColor.withValues(alpha: 0.7),
                ),
              ],
            ),
          ),
      ],
    );
  }
}

/// Shared 1Hz ticker for sub-1h round countdowns (which display seconds).
final _eventCountdownSecondTickProvider = StreamProvider.autoDispose<DateTime>((
  ref,
) {
  return ownedStream(
    ref,
    Stream<DateTime>.periodic(
      const Duration(seconds: 1),
      (_) => DateTime.now(),
    ),
  );
});

/// Shared 1-minute ticker for 1h-24h round countdowns (which display Xh Ym).
final _eventCountdownMinuteTickProvider = StreamProvider.autoDispose<DateTime>((
  ref,
) {
  return ownedStream(
    ref,
    Stream<DateTime>.periodic(
      const Duration(minutes: 1),
      (_) => DateTime.now(),
    ),
  );
});

/// Third line of the event card: "Round N · {when}" for the next round, or
/// "Round N · starting soon" once its planned start has passed ([pickNextRound]).
/// Hidden for completed events, community/calendar events, and when there is
/// no next round with a known `starts_at`.
class _NextRoundLine extends ConsumerWidget {
  const _NextRoundLine({required this.eventId, required this.category});

  final String eventId;
  final TourEventCategory category;

  static const Duration _countdownThreshold = Duration(hours: 24);
  static const Duration _secondCountdownThreshold = Duration(hours: 1);

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    if (category == TourEventCategory.completed) {
      return const SizedBox.shrink();
    }
    if (eventId.startsWith('cal_event_') || isVirtualGamebaseId(eventId)) {
      return const SizedBox.shrink();
    }

    // The category prop only re-derives on feed refreshes, so it can lag
    // right as a round starts; the strict live-ids stream is the authority.
    // Never render a stale "starts in X" countdown for an event that is
    // actually live - prefer the LIVE label.
    final isLiveNow =
        category == TourEventCategory.live ||
        ref.watch(
          liveGroupBroadcastIdsProvider.select(
            (liveIds) => liveIds.valueOrNull?.contains(eventId) ?? false,
          ),
        );
    if (isLiveNow) {
      return Padding(
        padding: EdgeInsets.only(top: 5.h),
        child: const LiveTag(),
      );
    }

    final nextRoundAsync = ref.watch(eventNextRoundProvider(eventId));
    final nextRound = nextRoundToShow(nextRoundAsync);
    // Invalidations keep the previous value, so only the very first resolve
    // renders the placeholder skeleton shape below.
    final isInitialLoading =
        nextRoundAsync.isLoading && !nextRoundAsync.hasValue;

    // Once the fetch has settled (or is re-resolving) with no next round,
    // hide the line.
    if (!isInitialLoading && nextRound == null) return const SizedBox.shrink();

    // Placeholder values keep the shimmer skeleton the same shape/size as the
    // eventually-rendered line so the card doesn't reflow when data lands.
    final now = DateTime.now();
    final resolvedStartsAt =
        nextRound?.startsAt ?? now.add(const Duration(hours: 4));
    final remaining = resolvedStartsAt.difference(now);

    final isLate = nextRound?.isLate(now) ?? false;
    final isCountdown = !isLate && remaining < _countdownThreshold;

    // Subscribe to the 1-second ticker only when seconds are shown (<1h);
    // 1h-24h countdowns display Xh Ym and only need 1-minute ticks.
    if (isCountdown && nextRound != null) {
      if (remaining < _secondCountdownThreshold) {
        ref.watch(_eventCountdownSecondTickProvider);
      } else {
        ref.watch(_eventCountdownMinuteTickProvider);
      }
    }

    final label = isLate
        ? lateRoundLabel
        : _formatTrailing(resolvedStartsAt, isCountdown);
    final roundName = (nextRound?.name ?? 'Round 1').trim();
    final showName = roundName.isNotEmpty;

    final textStyle = AppTypography.textXxsMedium.copyWith(
      color: context.colors.textPrimaryMuted,
      fontSize: 11.f,
      letterSpacing: 0.1,
    );

    // "Round 1" and a countdown are drawn a little smaller where the card is
    // narrow: cut, "starts in 29…" says neither minutes nor seconds.
    final fits = isCountdown && roundName.length <= 10;
    // One line of words: the round, then when it is played.
    final words = Text.rich(
      TextSpan(
        // Digits of one width, or the size would follow every second.
        style: fits
            ? textStyle.copyWith(
                fontFeatures: const [FontFeature.tabularFigures()],
              )
            : textStyle,
        children: [
          if (showName) ...[
            TextSpan(
              text: roundName,
              style: const TextStyle(fontWeight: FontWeight.w600),
            ),
            const TextSpan(text: '  ·  '),
          ],
          TextSpan(text: label),
        ],
      ),
      maxLines: 1,
      softWrap: false,
      overflow: TextOverflow.ellipsis,
    );
    final line = Padding(
      padding: EdgeInsets.only(top: 3.h),
      child: fits
          ? FittedBox(
              fit: BoxFit.scaleDown,
              alignment: AlignmentDirectional.centerStart,
              child: words,
            )
          : words,
    );

    if (!isInitialLoading) return line;
    return Skeletonizer(
      enabled: true,
      effect: ShimmerEffect(
        baseColor: context.colors.surfaceRecessed,
        highlightColor: context.colors.divider,
        duration: const Duration(seconds: 1),
      ),
      child: line,
    );
  }

  String _formatTrailing(DateTime startsAt, bool isCountdown) {
    if (isCountdown) {
      final remaining = startsAt.difference(DateTime.now());
      return 'starts in ${_formatCountdown(remaining)}';
    }
    // A day and a time after a round's name need no "starts".
    return _formatAbsolute(startsAt);
  }

  /// Countdown formatter. Shows at most two units so the line stays scannable:
  /// - ≥ 1h → "Xh Ym"    (drop seconds — noise at that scale)
  /// - ≥ 1m → "Xm Ys"
  /// - < 1m → "Ys"
  String _formatCountdown(Duration d) {
    final total = d.inSeconds.clamp(0, 24 * 3600);
    final hours = total ~/ 3600;
    final minutes = (total % 3600) ~/ 60;
    final seconds = total % 60;

    if (hours > 0) {
      return '${hours}h ${minutes}m';
    }
    if (minutes > 0) {
      return '${minutes}m ${seconds}s';
    }
    return '${seconds}s';
  }

  String _formatAbsolute(DateTime startsAt) {
    final now = DateTime.now();
    final today = DateTime(now.year, now.month, now.day);
    final startDay = DateTime(startsAt.year, startsAt.month, startsAt.day);
    final dayDelta = startDay.difference(today).inDays;

    final time = '${_twoDigit(startsAt.hour)}:${_twoDigit(startsAt.minute)}';

    if (dayDelta == 1) return 'tomorrow $time';

    final weekday = _weekdayShort(startsAt.weekday);
    final month = _monthShort(startsAt.month);
    if (startsAt.year == now.year) {
      return '$weekday $month ${startsAt.day}, $time';
    }
    return '$weekday $month ${startsAt.day}, ${startsAt.year}';
  }

  static String _twoDigit(int n) => n.toString().padLeft(2, '0');

  static String _weekdayShort(int weekday) {
    const names = ['Mon', 'Tue', 'Wed', 'Thu', 'Fri', 'Sat', 'Sun'];
    return names[(weekday - 1).clamp(0, 6)];
  }

  static String _monthShort(int month) {
    const names = [
      'Jan',
      'Feb',
      'Mar',
      'Apr',
      'May',
      'Jun',
      'Jul',
      'Aug',
      'Sep',
      'Oct',
      'Nov',
      'Dec',
    ];
    return names[(month - 1).clamp(0, 11)];
  }
}
