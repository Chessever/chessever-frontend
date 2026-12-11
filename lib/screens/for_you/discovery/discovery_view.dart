import 'dart:math' as math;

import 'package:chessever2/screens/collections/collections_screen.dart';
import 'package:chessever2/screens/feed/feed_screen.dart';
import 'package:chessever2/screens/for_you/discovery/discovery_share.dart';
import 'package:chessever2/screens/feed/news/feed_news.dart';
import 'package:chessever2/screens/feed/widgets/feed_tile_board.dart';
import 'package:chessever2/screens/for_you/discovery/likes_screen.dart';
import 'package:chessever2/screens/for_you/discovery/news_screen.dart';
import 'package:chessever2/screens/for_you/discovery/providers/discovery_providers.dart';
import 'package:chessever2/screens/for_you/discovery/providers/reports_provider.dart';
import 'package:chessever2/screens/for_you/discovery/reports_screen.dart';
// Head to Head is hidden for this version (see the last HubTileRow).
// import 'package:chessever2/screens/for_you/discovery/versus/versus_screen.dart';
import 'package:chessever2/screens/for_you/discovery/widgets/todays_miniatures_section.dart';
import 'package:chessever2/screens/group_event/group_event_screen.dart'
    show openEventsScreen;
import 'package:chessever2/theme/app_colors.dart';
import 'package:chessever2/utils/responsive_helper.dart';
import 'package:chessever2/widgets/hub_context_art.dart';
import 'package:chessever2/widgets/hub_tile.dart';
import 'package:chessever2/widgets/hub_tile_captions.dart';
import 'package:chessever2/widgets/ink_fab.dart' show InkFabStack;
import 'package:flutter/material.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:chessever2/services/analytics/telemetry.dart';
import 'package:chessever2/services/analytics/telemetry_events.dart';

/// Discovery is a set of destinations in four paired rows, Versus and Events
/// the last. Each destination owns its loading, empty and retry states, and
/// stays available if its preview fails.
enum DiscoverySection { tiles, likes, news, reports, miniatures }

class DiscoveryView extends ConsumerStatefulWidget {
  const DiscoveryView({super.key, this.scrollController});
  final ScrollController? scrollController;

  @override
  ConsumerState<DiscoveryView> createState() => _DiscoveryViewState();
}

class _DiscoveryViewState extends ConsumerState<DiscoveryView> {
  @override
  void initState() {
    super.initState();
    // Read without listening: warm one page, but allow its cache to expire
    // while Discovery is mounted. Reports reuses this same in-flight read.
    ref.read(reportsFirstPageProvider);
  }

  @override
  Widget build(BuildContext context) {
    final feed = ref.watch(feedTilePreviewProvider).valueOrNull;
    return RefreshIndicator(
      color: context.colors.textPrimary,
      backgroundColor: context.colors.surface,
      onRefresh: () async {
        refreshDiscovery(ref);
        ref.invalidate(discoveryAnalyzedGamesProvider);
        ref.invalidate(discoveryReviewCurveProvider);
        ref.invalidate(feedTilePreviewProvider);
        ref.invalidate(reportsFirstPageProvider);
        if (ref.exists(feedNewsProvider)) ref.invalidate(feedNewsProvider);
        ref.read(reportsFirstPageProvider);
      },
      child: ListView(
        controller: widget.scrollController,
        physics: const AlwaysScrollableScrollPhysics(
          parent: BouncingScrollPhysics(),
        ),
        // The home dock floats over the page's foot ([MediaQuery.paddingOf]
        // is its slot), Home's Search button over it: the last row ends
        // clear of both ([InkFabStack.reach] holds the home indicator's
        // inset, the dock's share of the slot comes on top).
        padding: EdgeInsets.only(
          top: 16.sp,
          bottom:
              24.sp +
              InkFabStack.reach(context) +
              math.max(
                0.0,
                MediaQuery.paddingOf(context).bottom -
                    MediaQuery.viewPaddingOf(context).bottom,
              ),
        ),
        children: [
          Align(
            alignment: Alignment.topCenter,
            child: ConstrainedBox(
              constraints: BoxConstraints(
                maxWidth: ResponsiveHelper.contentMaxWidth,
              ),
              child: Padding(
                padding: EdgeInsets.symmetric(horizontal: hubGutter),
                child: Column(
                  children: [
                    // Collections leads Discovery: the catalog's books and
                    // collections, one tap from Discovery as from Search. It
                    // has no dock slot, so it opens as a page of its own
                    // over Home, with its back.
                    HubTileRow(
                      left: DiscoveryTileShare(
                        component: DiscoveryShareDestination.collections,
                        child: HubTile(
                          key: const ValueKey('discovery_collections_tile'),
                          dotId: 'discovery.tile.collections',
                          title: 'Collections',
                          caption: 'Curated games and books',
                          artwork: const HubSceneBackdrop(
                            scene: HubScene.collections,
                          ),
                          onTap: () => _openTile(
                            'collections',
                            0,
                            () => CollectionsScreen.open(context),
                          ),
                        ),
                      ),
                      right: DiscoveryTileShare(
                        component: DiscoveryShareDestination.likes,
                        child: HubTile(
                          key: const ValueKey('discovery_likes_tile'),
                          dotId: 'discovery.tile.likes',
                          title: 'Likes',
                          caption: 'Community favorites',
                          artwork: const HubSceneBackdrop(
                            scene: HubScene.mostLiked,
                          ),
                          onTap: () => _openTile(
                            'likes',
                            1,
                            () => LikesScreen.open(context),
                          ),
                        ),
                      ),
                    ),
                    HubTileRow(
                      left: DiscoveryTileShare(
                        component: DiscoveryShareDestination.news,
                        child: HubTile(
                          key: const ValueKey('discovery_news_tile'),
                          dotId: 'discovery.tile.news',
                          title: 'News',
                          caption: 'Latest headlines',
                          artwork: const HubSceneBackdrop(scene: HubScene.news),
                          onTap: () => _openTile(
                            'news',
                            2,
                            () => NewsScreen.open(context),
                          ),
                        ),
                      ),
                      right: DiscoveryTileShare(
                        component: DiscoveryShareDestination.feed,
                        child: HubTile(
                          key: const ValueKey('discovery_feed_tile'),
                          dotId: 'discovery.tile.feed',
                          title: 'Feed',
                          caption: hubFeedCaption(feed),
                          artwork: const HubSceneBackdrop(scene: HubScene.feed),
                          onTap: () => _openTile(
                            'feed',
                            3,
                            () => FeedScreen.open(context),
                          ),
                        ),
                      ),
                    ),
                    HubTileRow(
                      left: DiscoveryTileShare(
                        component: DiscoveryShareDestination.reports,
                        child: HubTile(
                          key: const ValueKey('discovery_reports_tile'),
                          dotId: 'discovery.tile.reports',
                          title: 'Reports',
                          caption: 'Games with analysis',
                          artwork: const HubSceneBackdrop(
                            scene: HubScene.reports,
                          ),
                          onTap: () => _openTile(
                            'reports',
                            4,
                            () => ReportsScreen.open(context),
                          ),
                        ),
                      ),
                      right: DiscoveryTileShare(
                        component: DiscoveryShareDestination.miniatures,
                        child: HubTile(
                          key: const ValueKey('discovery_miniatures_tile'),
                          dotId: 'discovery.tile.miniatures',
                          title: 'Miniatures',
                          caption: '25 moves or fewer',
                          artwork: const HubSceneBackdrop(
                            scene: HubScene.miniatures,
                          ),
                          onTap: () => _openTile(
                            'miniatures',
                            5,
                            () => TodaysMiniaturesSection.open(context),
                          ),
                        ),
                      ),
                    ),
                    // Versus and Events close the hub. Events keeps the
                    // right column, under Likes, Feed and Miniatures. It
                    // opens the dock's Events section, never a second copy
                    // pushed over Home (a pushed page only with no dock
                    // under Discovery). Neither has hold-to-share: neither
                    // has a page on the web yet
                    // (test/app_share_url_contract_test.dart).
                    //
                    // Head to Head is hidden for this version: Events takes
                    // the left slot and the right stays empty. To restore,
                    // uncomment the tile, put it back as `left`, move Events
                    // to `right`, and re-enable the VersusScreen import.
                    HubTileRow(
                      // left: HubTile(
                      //   key: const ValueKey('discovery_versus_tile'),
                      //   dotId: 'discovery.tile.versus',
                      //   title: 'Head to Head',
                      //   caption: 'Players and countries',
                      //   artwork: const HubSceneBackdrop(scene: HubScene.versus),
                      //   onTap: () => VersusScreen.open(context),
                      // ),
                      right: const SizedBox.shrink(),
                      left: HubTile(
                        key: const ValueKey('discovery_events_tile'),
                        dotId: 'discovery.tile.events',
                        title: 'Events',
                        caption: 'Current, upcoming and past',
                        artwork: const HubSceneBackdrop(scene: HubScene.events),
                        onTap: () => _openTile(
                          'events',
                          6,
                          () => openEventsScreen(
                            context,
                            navigationType: 'discovery',
                          ),
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

/// A Discovery tile was tapped: `Content Card Opened` (tile, position), then
/// the tile's own action.
void _openTile(String tile, int position, void Function() open) {
  Telemetry.log(TelemetryEvents.contentCardOpened, {
    'card_type': 'tile',
    'list': 'discovery',
    'tile': tile,
    'position': position,
  });
  open();
}
