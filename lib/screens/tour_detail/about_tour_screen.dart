import 'package:chessever2/repository/supabase/event_hub/event_rules_repository.dart';
import 'package:chessever2/repository/supabase/tour/tour.dart';
import 'package:chessever2/screens/collections/collection_bindings.dart';
import 'package:chessever2/screens/group_event/model/about_tour_model.dart';
import 'package:chessever2/screens/tour_detail/about/event_page.dart';
import 'package:chessever2/screens/tour_detail/about/event_page_provider.dart';
import 'package:chessever2/screens/tour_detail/about/event_pieces.dart';
import 'package:chessever2/screens/tour_detail/about/event_plan.dart'
    show clockInWords;
import 'package:chessever2/screens/tour_detail/about/event_plan_view.dart'
    show EventRulePoints;
import 'package:chessever2/screens/tour_detail/about/event_rules.dart';
import 'package:chessever2/screens/tour_detail/about/event_story.dart'
    show EventMoment;
import 'package:chessever2/screens/tour_detail/combined/combined_games_provider.dart'
    show combinedRoundsKey, combinedRoundsProvider;
import 'package:chessever2/screens/tour_detail/games_tour/providers/event_no_spoilers_provider.dart';
import 'package:chessever2/screens/tour_detail/player_tour/player_tour_screen_provider.dart'
    show standingsToursFor;
import 'package:chessever2/screens/tour_detail/provider/tour_detail_mode_provider.dart';
import 'package:chessever2/screens/tour_detail/provider/tour_detail_screen_provider.dart';
import 'package:chessever2/theme/app_colors.dart';
import 'package:chessever2/utils/app_typography.dart';
import 'package:chessever2/utils/location_service_provider.dart';
import 'package:chessever2/utils/png_asset.dart';
import 'package:chessever2/utils/responsive_helper.dart';
import 'package:chessever2/utils/svg_asset.dart';
import 'package:chessever2/utils/switcher_layers.dart';
import 'package:chessever2/utils/url_launcher_provider.dart';
import 'package:chessever2/widgets/heroine/no_padding_fade_shuttle_builder.dart';
import 'package:chessever2/widgets/logo_pattern_fallback.dart';
import 'package:chessever2/widgets/scroll_to_top_bus.dart';
import 'package:chessever2/widgets/skeleton_widget.dart';
import 'package:chessever2/widgets/svg_widget.dart';
import 'package:country_flags/country_flags.dart';
import 'package:chessever2/widgets/retrying_network_image.dart';
import 'package:chessever2/widgets/whole_narrow_picture.dart';
import 'package:chessever2/utils/event_location.dart';
import 'package:chessever2/widgets/event_card/event_card.dart'
    show EventPlaceholderArtwork;
import 'package:chessever2/widgets/event_card/event_image_provider.dart'
    show eventFallbackCountryCode;
import 'package:flutter/material.dart';
import 'package:heroine/heroine.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:skeletonizer/skeletonizer.dart';

/// Who brings this event's games in and the page that says so, or null while
/// it is not known. "Lichess" is only said of an event that comes from there.
({String brand, String url})? _poweredBy(WidgetRef ref, AboutTourModel about) {
  final url = about.tourUrl.trim();
  if (url.isEmpty || about.isNotFromLichess) return null;
  final brand = ref.watch(selectedBroadcastWriterBrandProvider);
  return brand == 'Lichess' ? (brand: brand!, url: url) : null;
}

/// The About tab: the event as one picture, or its facts where there is
/// nothing to draw it from (a team event, an archive event, several
/// categories at once).
class AboutTourScreen extends ConsumerStatefulWidget {
  const AboutTourScreen({super.key, this.onOpenTab});

  /// Brings another tab of the event forward.
  final ValueChanged<TournamentDetailScreenMode>? onOpenTab;

  @override
  ConsumerState<AboutTourScreen> createState() => _AboutTourScreenState();
}

class _AboutTourScreenState extends ConsumerState<AboutTourScreen>
    with AutomaticKeepAliveClientMixin {
  EventPageData? _shown;
  String? _keptRoundsKey;

  @override
  bool get wantKeepAlive => true;

  @override
  Widget build(BuildContext context) {
    super.build(context);
    final tour = ref.watch(
      tourDetailScreenProvider.select(
        (state) => state.valueOrNull?.aboutTourModel,
      ),
    );
    final spoilers = tour == null || tour.id.isEmpty
        ? null
        : ref.watch(eventNoSpoilersProvider(tour.id));
    if (_shown?.tour?.id != tour?.id) {
      _shown = null;
      _keptRoundsKey = null;
    }
    // Never flash stale unhidden standings/results while No Spoilers is on
    // or still loading after switching back to About.
    final staleUnhidden =
        _shown != null &&
        !_shown!.hidden &&
        !_shown!.plain &&
        _shown!.moment != EventMoment.soon &&
        _shown!.moment != EventMoment.before &&
        (spoilers?.isLoading == true || spoilers?.enabled == true);
    if (staleUnhidden) _shown = null;
    // Behind another tab the page keeps what it last showed, and follows the
    // event again once it is in front.
    if (ref.watch(selectedTourModeProvider) ==
        TournamentDetailScreenMode.about) {
      final tours = ref.watch(
        tourDetailScreenProvider.select((state) => state.valueOrNull?.tours),
      );
      if (tour != null && tours != null) {
        final related = standingsToursFor(
          tours,
          tourId: tour.id,
          tourName: tour.name,
        );
        if (related.isNotEmpty) {
          _keptRoundsKey = combinedRoundsKey([
            for (final model in related) model.tour.id,
          ]);
        }
      }
      _shown = ref.watch(eventPageProvider) ?? _shown;
    }
    // Keep combinedRoundsProvider alive for the lifetime of this event route
    // so Games <-> About tab switches never re-fetch rounds.
    if (_keptRoundsKey case final key?) {
      ref.listen(combinedRoundsProvider(key), (_, _) {});
    }
    final data = _shown;
    final Widget page;
    if (data == null) {
      page = _LoadingEventPage(name: tour?.name ?? '');
    } else if (data.plain) {
      page = const EventFactsPage();
    } else {
      page = EventPage(
        key: ValueKey(data.tour?.id),
        data: data,
        onOpenTab: (mode) => widget.onOpenTab?.call(mode),
      );
    }
    return AnimatedSwitcher(
      duration: MediaQuery.disableAnimationsOf(context)
          ? Duration.zero
          : const Duration(milliseconds: 220),
      layoutBuilder: (current, previous) => Stack(
        fit: StackFit.expand,
        children: switcherLayers(current, previous),
      ),
      child: page,
    );
  }
}

/// The page's own shape while the event loads.
class _LoadingEventPage extends StatelessWidget {
  const _LoadingEventPage({required this.name});

  final String name;

  @override
  Widget build(BuildContext context) => SkeletonWidget(
    child: EventPageFrame(
      title: name.isEmpty ? 'The name of the event' : name,
      words: const (
        'Who leads the event',
        'How far it has come and what happens next in it.',
      ),
      onDetails: () {},
      ground: ColoredBox(color: context.colors.skeleton),
      caption: const ('', ''),
      foot: const SizedBox(height: 50),
    ),
  );
}

/// The facts of an event, one under another.
class EventFactsPage extends ConsumerStatefulWidget {
  const EventFactsPage({super.key});

  @override
  ConsumerState<EventFactsPage> createState() => _EventFactsPageState();
}

class _EventFactsPageState extends ConsumerState<EventFactsPage>
    with ScrollToTopListenerMixin {
  final ScrollController _scrollController = ScrollController();

  @override
  void onScrollToTopRequested() {
    animateScrollControllerToTop(_scrollController);
  }

  @override
  void dispose() {
    _scrollController.dispose();
    super.dispose();
  }

  ShimmerEffect _skeletonEffect(BuildContext context) {
    return ShimmerEffect(
      baseColor: context.colors.skeleton,
      highlightColor: context.colors.divider,
      duration: const Duration(seconds: 1),
    );
  }

  static const AboutTourModel _fallbackAboutModel = AboutTourModel(
    id: 'Chessever',
    slug: '',
    name: 'Chessever',
    description: 'Chessever',
    imageUrl: '',
    players: [],
    timeControl: 'Chessever',
    date: 'Chessever',
    location: 'US',
    websiteUrl: 'https://www.chessever.com/',
    standingsUrl: '',
    tourUrl: '',
  );

  late String _heroTag;
  bool _hasStableHeroTag = false;

  @override
  void initState() {
    super.initState();
    final selectedGroupId = ref.read(selectedBroadcastModelProvider)?.id;
    _hasStableHeroTag = selectedGroupId?.isNotEmpty ?? false;
    _heroTag = _buildHeroTag(selectedGroupId);
  }

  String _buildHeroTag(String? id) {
    final resolvedId = (id?.isNotEmpty ?? false) ? id : 'placeholder';
    return 'event-image-$resolvedId';
  }

  void _maybeUpdateHeroTagFromAbout(AboutTourModel about) {
    if (_hasStableHeroTag) {
      return;
    }

    final fallbackId = about.groupBroadcastId?.isNotEmpty == true
        ? about.groupBroadcastId
        : about.id.isNotEmpty
        ? about.id
        : null;

    if (fallbackId == null) {
      return;
    }

    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || _hasStableHeroTag) {
        return;
      }
      setState(() {
        _heroTag = _buildHeroTag(fallbackId);
        _hasStableHeroTag = true;
      });
    });
  }

  @override
  Widget build(BuildContext context) {
    final tourDetailAsync = ref.watch(tourDetailScreenProvider);

    tourDetailAsync.whenOrNull(
      data: (data) => _maybeUpdateHeroTagFromAbout(data.aboutTourModel),
    );

    final aboutModel = tourDetailAsync.when(
      data: (data) => data.aboutTourModel,
      loading: () => _fallbackAboutModel,
      error: (_, __) => _fallbackAboutModel,
    );

    final isSkeleton = tourDetailAsync.maybeWhen(
      data: (_) => false,
      orElse: () => true,
    );

    final locationService = ref.read(locationServiceProvider);
    final isOnlineLocation = locationService.isOnlinePlatform(
      aboutModel.location,
    );
    final countryCode = isOnlineLocation
        ? ''
        : eventLocationCountryCode(aboutModel.location) ?? '';
    final locationTitle = isOnlineLocation ? 'Online' : 'Location';
    final locationDescription = isOnlineLocation
        ? locationService.prettifyPlatformName(aboutModel.location)
        : aboutModel.location;
    final Widget? locationLeading = isOnlineLocation
        ? Icon(
            Icons.language_rounded,
            size: 14.sp,
            color: context.colors.textPrimaryMuted,
          )
        : (countryCode.isNotEmpty
              ? CountryFlag.fromCountryCode(
                  countryCode,
                  theme: ImageTheme(width: 16.w, height: 12.h),
                )
              : null);

    final format = [
      for (final model
          in tourDetailAsync.valueOrNull?.tours ?? const <TourModel>[])
        if (model.tour.id == aboutModel.id) model.tour.info.format?.trim() ?? '',
    ].firstOrNull ?? '';
    final written = isSkeleton
        ? null
        : ref
              .watch(
                eventRulesProvider((
                  event: aboutModel.groupBroadcastId,
                  tour: aboutModel.id,
                )),
              )
              .valueOrNull;
    final rules = [
      // The clock has its own place on this page; the rounds have none.
      for (final rule in rulesInPoints(
        written ?? '',
        tour: aboutModel.name,
        shapeToo: true,
      ))
        if (rule.topic != RuleTopic.clock) rule,
    ];

    var ratedPlayers = aboutModel.players
        .where((p) => p.rating != null)
        .toList();
    if (ratedPlayers.isNotEmpty) {
      ratedPlayers.sort((a, b) => b.rating!.compareTo(a.rating!));
      ratedPlayers = ratedPlayers.take(4).toList();
    }

    final domain = aboutModel.extractDomain();

    final horizontalPadding = ResponsiveHelper.adaptive(
      phone: 20.sp,
      tablet: 32.sp,
    );

    return Scaffold(
      bottomNavigationBar: _buildBottomBar(
        context,
        domain,
        isSkeleton,
        aboutModel,
      ),
      // From the top: a short page must not float in the middle.
      body: Align(
        alignment: Alignment.topCenter,
        child: ConstrainedBox(
          constraints: BoxConstraints(
            maxWidth: ResponsiveHelper.contentMaxWidth,
          ),
          child: Container(
            margin: EdgeInsets.symmetric(horizontal: horizontalPadding),
            child: SingleChildScrollView(
              controller: _scrollController,
              padding: EdgeInsets.zero,
              child: Column(
                mainAxisAlignment: MainAxisAlignment.start,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  SizedBox(height: 16.h),
                  Heroine(
                    tag: _heroTag,
                    flightShuttleBuilder: const NoPaddingFadeShuttleBuilder(),
                    child: ClipRRect(
                      borderRadius: BorderRadius.only(
                        topLeft: Radius.circular(12.br),
                        topRight: Radius.circular(12.br),
                      ),
                      // Covers are drawn twice as wide as they are high, as the
                      // event card shows them; a squarer box cut the name off.
                      child: AspectRatio(
                        aspectRatio: 2,
                        child: _buildHeroChild(context, aboutModel, isSkeleton),
                      ),
                    ),
                  ),
                  SizedBox(height: 12.h),
                  Skeletonizer(
                    enabled: isSkeleton,
                    ignoreContainers: true,
                    effect: _skeletonEffect(context),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          aboutModel.name,
                          style: AppTypography.textLgBold.copyWith(
                            color: context.colors.textPrimary,
                          ),
                        ),
                        SizedBox(height: 12.h),
                        if (isSkeleton ||
                            aboutModel.description.trim().isNotEmpty) ...[
                          Text(
                            aboutModel.description,
                            style: AppTypography.textSmMedium.copyWith(
                              color: context.colors.textPrimaryMuted,
                            ),
                          ),
                          SizedBox(height: 12.h),
                        ],
                        // Before an event its field is often not published yet.
                        if (isSkeleton || ratedPlayers.isNotEmpty) ...[
                          TournamentAboutField(
                            title: 'Players',
                            description: ratedPlayers
                                .map((e) => e.displayName)
                                .join(', '),
                          ),
                          SizedBox(height: 12),
                        ],
                        if (format.isNotEmpty) ...[
                          TournamentAboutField(
                            title: 'Format',
                            description: format,
                          ),
                          SizedBox(height: 12.h),
                        ],
                        TournamentAboutField(
                          title: 'Time Control',
                          description: clockInWords(aboutModel.timeControl),
                        ),
                        SizedBox(height: 12.h),
                        TournamentAboutField(
                          title: 'Date',
                          description: aboutModel.date,
                        ),
                        SizedBox(height: 12.h),
                        _CountryFlag(
                          title: locationTitle,
                          flag: locationLeading,
                          description: locationDescription,
                        ),
                        if (rules.isNotEmpty) ...[
                          SizedBox(height: 20.h),
                          Text(
                            'How it works',
                            style: AppTypography.textXsMedium.copyWith(
                              color: context.colors.textPrimaryMuted,
                            ),
                          ),
                          SizedBox(height: 12.h),
                          EventRulePoints(rules),
                        ],
                        // The books the team bound to this event, each with
                        // its note, under "Book" or "Books" as they number;
                        // nothing at all for an event without.
                        if (!isSkeleton)
                          CollectionBooksSection(
                            anchors: collectionAnchorsForEvent(
                              broadcast: ref.watch(
                                selectedBroadcastModelProvider,
                              ),
                              tours: [
                                for (final t
                                    in tourDetailAsync.valueOrNull?.tours ??
                                        const <TourModel>[])
                                  t.tour,
                              ],
                            ),
                            titleStyle: AppTypography.textXsMedium.copyWith(
                              color: context.colors.textPrimaryMuted,
                            ),
                            topGap: 20.h,
                            titleGap: 8,
                          ),
                        if (aboutModel.tourUrl.trim().isNotEmpty ||
                            isSkeleton) ...[
                          SizedBox(height: 12.h),
                          Builder(
                            builder: (context) {
                              final by = isSkeleton
                                  ? null
                                  : _poweredBy(ref, aboutModel);
                              // Its place is kept until the answer is here.
                              return Visibility.maintain(
                                visible: isSkeleton || by != null,
                                child: _InlineLinkRow(
                                  prefix: 'Powered by:',
                                  linkLabel: by?.brand ?? 'ChessEver',
                                  onTap: by == null
                                      ? null
                                      : () => ref
                                            .read(urlLauncherProvider)
                                            .launchCustomUrl(by.url),
                                ),
                              );
                            },
                          ),
                        ],
                        SizedBox(
                          height: MediaQuery.viewPaddingOf(context).bottom,
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildHeroChild(
    BuildContext context,
    AboutTourModel aboutModel,
    bool isSkeleton,
  ) {
    if (!isSkeleton && aboutModel.imageUrl.isNotEmpty) {
      final cacheWidth =
          (MediaQuery.sizeOf(context).width *
                  MediaQuery.devicePixelRatioOf(context))
              .toInt();
      return RetryingNetworkImage(
        imageUrl: aboutModel.imageUrl,
        memCacheWidth: cacheWidth,
        imageBuilder: WholeNarrowPicture.builder(cacheWidth),
        placeholder: (_) => _buildHeroPlaceholder(),
        errorWidget: (_) => _buildHeroError(aboutModel),
      );
    }

    return isSkeleton ? _buildHeroPlaceholder() : _buildHeroError(aboutModel);
  }

  Widget _buildHeroPlaceholder() {
    return Container(
      height: 240.h,
      color: context.colors.surface,
      alignment: Alignment.center,
      child: Image.asset(
        PngAsset.premiumIcon,
        height: 100.h,
        fit: BoxFit.contain,
        cacheHeight: (100 * MediaQuery.devicePixelRatioOf(context)).toInt(),
      ),
    );
  }

  /// No picture, or one that does not load: the host country's flag, as on
  /// the event's card, else the app's own pattern.
  Widget _buildHeroError(AboutTourModel aboutModel) {
    final country = eventFallbackCountryCode(
      locations: [aboutModel.location],
      players: aboutModel.players,
    );
    return SizedBox(
      height: 240.h,
      width: double.infinity,
      child: country == null
          ? const LogoPatternFallback()
          : EventPlaceholderArtwork(
              title: aboutModel.name,
              countryCode: country,
            ),
    );
  }

  Widget _buildBottomBar(
    BuildContext context,
    String domain,
    bool isSkeleton,
    AboutTourModel aboutModel,
  ) {
    final websiteUrl = aboutModel.websiteUrl.trim();
    final standingsUrl = aboutModel.standingsUrl.trim();
    final hasWebsite = websiteUrl.isNotEmpty;
    final hasStandings = standingsUrl.isNotEmpty;

    if (!isSkeleton && !hasWebsite && !hasStandings) {
      return const SizedBox.shrink();
    }

    return Skeletonizer(
      enabled: isSkeleton,
      ignoreContainers: true,
      effect: _skeletonEffect(context),
      child: Container(
        padding: EdgeInsets.only(
          bottom: MediaQuery.viewPaddingOf(context).bottom,
        ),
        child: Row(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            if (hasWebsite || isSkeleton)
              Flexible(
                child: GestureDetector(
                  onTap: isSkeleton
                      ? null
                      : () => ref
                            .read(urlLauncherProvider)
                            .launchCustomUrl(websiteUrl),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      SvgWidget(
                        SvgAsset.websiteIcon,
                        height: 12.h,
                        width: 12.h,
                        colorFilter: context.isLightTheme
                            ? ColorFilter.mode(
                                context.colors.accentText,
                                BlendMode.srcIn,
                              )
                            : null,
                      ),
                      SizedBox(width: 4.w),
                      Flexible(
                        child: Text(
                          domain.isEmpty ? 'Chessever' : domain,
                          maxLines: 1,
                          style: AppTypography.textXsMedium.copyWith(
                            color: context.colors.accentText,
                            overflow: TextOverflow.ellipsis,
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            if ((hasWebsite && hasStandings) || isSkeleton)
              SizedBox(width: 24.w),
            if (hasStandings || isSkeleton)
              GestureDetector(
                onTap: isSkeleton
                    ? null
                    : () => ref
                          .read(urlLauncherProvider)
                          .launchCustomUrl(standingsUrl),
                child: Text(
                  'Official Standings',
                  style: AppTypography.textXsMedium.copyWith(
                    color: context.colors.accentText,
                    decoration: TextDecoration.underline,
                    decorationColor: context.colors.accentText,
                  ),
                ),
              ),
          ],
        ),
      ),
    );
  }
}

class TournamentAboutField extends StatelessWidget {
  const TournamentAboutField({
    super.key,
    required this.title,
    required this.description,
    this.icon,
  });

  final String title;
  final String description;
  final IconData? icon;

  @override
  Widget build(BuildContext context) {
    final content = Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          title,
          style: AppTypography.textXsMedium.copyWith(
            color: context.colors.textPrimaryMuted,
          ),
        ),
        SizedBox(height: 8),
        Text(
          description,
          style: AppTypography.textXsMedium.copyWith(
            color: context.colors.textPrimary,
          ),
        ),
      ],
    );
    if (icon == null) return content;
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Icon(icon, size: 18.sp, color: context.colors.textSecondary),
        SizedBox(width: 12.sp),
        Expanded(child: content),
      ],
    );
  }
}

class _InlineLinkRow extends StatelessWidget {
  const _InlineLinkRow({
    required this.prefix,
    required this.linkLabel,
    this.onTap,
  });

  final String prefix;
  final String linkLabel;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Wrap(
          crossAxisAlignment: WrapCrossAlignment.center,
          children: [
            Text(
              '$prefix ',
              style: AppTypography.textXsMedium.copyWith(
                color: context.colors.textPrimary,
              ),
            ),
            GestureDetector(
              onTap: onTap,
              child: Text(
                linkLabel,
                style: AppTypography.textXsMedium.copyWith(
                  color: context.colors.accentText,
                  decoration: TextDecoration.underline,
                  decorationColor: context.colors.accentText,
                ),
              ),
            ),
          ],
        ),
      ],
    );
  }
}

class _CountryFlag extends StatelessWidget {
  const _CountryFlag({
    required this.title,
    required this.flag,
    required this.description,
  });

  final String title;
  final Widget? flag;
  final String description;

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          title,
          style: AppTypography.textXsMedium.copyWith(
            color: context.colors.textPrimaryMuted,
          ),
        ),
        SizedBox(height: 8.w),
        Row(
          mainAxisAlignment: MainAxisAlignment.start,
          children: [
            if (flag != null) ...[flag!, SizedBox(width: 4.w)],
            Flexible(
              child: Text(
                description,
                maxLines: 1,
                style: AppTypography.textXsMedium.copyWith(
                  color: context.colors.textPrimary,
                ),
              ),
            ),
          ],
        ),
      ],
    );
  }
}
