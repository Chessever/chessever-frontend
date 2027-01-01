import 'dart:io' show File;

import 'package:chessever2/e2e/e2e_ids.dart';
import 'package:chessever2/screens/standings/performance/performance_event.dart';
import 'package:chessever2/screens/standings/performance/performance_event_provider.dart';
import 'package:chessever2/screens/standings/performance/performance_list.dart';
import 'package:chessever2/screens/standings/performance/performance_look.dart';
import 'package:chessever2/screens/standings/performance/performance_path.dart';
import 'package:chessever2/screens/standings/performance/performance_shelf.dart';
import 'package:chessever2/screens/standings/performance/performance_stages.dart';
import 'package:chessever2/screens/standings/performance/performance_story.dart';
import 'package:chessever2/screens/standings/performance/performance_top.dart';
import 'package:chessever2/screens/standings/performance/performance_tower_view.dart';
import 'package:chessever2/screens/tour_detail/about/results_cover.dart';
import 'package:chessever2/screens/tour_detail/games_tour/models/games_tour_model.dart'
    show PlayerCard;
import 'package:chessever2/screens/tour_detail/games_tour/providers/event_no_spoilers_provider.dart';
import 'package:chessever2/theme/app_colors.dart';
import 'package:chessever2/utils/app_typography.dart';
import 'package:chessever2/utils/consultation_pairs.dart';
import 'package:chessever2/utils/responsive_helper.dart';
import 'package:chessever2/widgets/screenshot_share_nudge.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_hooks/flutter_hooks.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';

/// Builds the bar over the card. [ground] is what the page scrolls under and
/// [solid] notifies when it has without rebuilding the card body.
typedef PerformanceBarBuilder =
    Widget Function(
      BuildContext context, {
      required Color ground,
      required ValueListenable<bool> solid,
      required String? eventTitle,
      required bool reserveEventLine,
      required bool reserveShareSlot,
      required Future<void> Function()? onShare,
    });

/// A player's performance in one event: the result in the color of the
/// place, and one tab for each question a reader asks of it.
class PerformanceCard extends HookConsumerWidget {
  const PerformanceCard({
    super.key,
    required this.eventKey,
    required this.tell,
    this.tellPart,
    this.storyKey,
    this.partStoryKey,
    required this.tab,
    required this.actions,
    required this.initials,
    required this.bar,
    required this.ratings,
    required this.stageOf,
    required this.rowMenu,
    required this.onShare,
    required this.loadingGames,
    this.maybeLoading = false,
    this.eventTitle,
    this.fallbackTitle,
    this.pair,
    this.photoFile,
    this.estimate = false,
    this.nudge = false,
    this.activePage,
    this.pageIndex,
    this.scrollController,
  });

  /// See [performanceEventProvider].
  final String eventKey;
  final PerformanceStory Function(PerformanceEvent? event) tell;

  /// The same for the one time control the reader has picked, else null. The
  /// result, the stage and the place stay the whole event's.
  final PerformanceStory Function(PerformanceEvent? event)? tellPart;

  /// Structural keys for memoizing [PerformanceStory] instances across
  /// rebuilds that do not change the underlying player/game data.
  final Object? storyKey;
  final Object? partStoryKey;

  /// The open tab, shared by all the cards that are swiped through.
  final ValueNotifier<PerformanceTab?> tab;
  final PerformanceActions actions;
  final String initials;
  final PerformanceBarBuilder bar;
  final Widget ratings;
  final String? Function(PerformanceGame game) stageOf;
  final Widget Function(PerformanceGame game, Widget row, WidgetBuilder lifted)
  rowMenu;
  final Future<void> Function(
    PerformanceStory story,
    PerformanceTab tab,
    PerformanceGame? game,
    String? eventTitle,
  )
  onShare;
  final bool loadingGames;

  /// There are no games, but the page may not know its event yet. Once the
  /// event has been read, no games means no games.
  final bool maybeLoading;

  /// The event's name while its own row is still being read.
  final String? eventTitle;

  /// Said when neither the page nor the event's own row has a name.
  final String? fallbackTitle;
  final ConsultationPair? pair;
  final File? photoFile;

  /// The numbers add up several time controls.
  final bool estimate;

  /// Whether a screenshot of this card offers its picture.
  final bool nudge;

  /// Optional active page notifier from [ScoreCardScreen] so screenshot nudge
  /// activation updates on swipe without rebuilding [PerformanceCard].
  final ValueListenable<int>? activePage;
  final int? pageIndex;
  final ScrollController? scrollController;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final read = ref.watch(performanceEventProvider(eventKey));
    // What was known stays while it is read again.
    final kept = useRef<(String, PerformanceEvent)?>(null);
    if (read.valueOrNull case final event?) kept.value = (eventKey, event);
    final event = kept.value?.$1 == eventKey ? kept.value!.$2 : null;
    final waiting =
        loadingGames ||
        (event == null &&
            (read.isLoading ||
                (maybeLoading &&
                    (eventKey.isEmpty || !(read.hasValue || read.hasError)))));

    final whole = useMemoized(() => tell(event), [event, storyKey ?? tell]);
    final story = useMemoized(() => tellPart?.call(event) ?? whole, [
      event,
      whole,
      tellPart == null ? null : (partStoryKey ?? tellPart),
    ]);
    bool isWhole(PerformanceTab tab) =>
        tab == PerformanceTab.stage || tab == PerformanceTab.place;
    PerformanceStory of(PerformanceTab tab) => isWhole(tab) ? whole : story;
    final tabs = [
      for (final tab in PerformanceTab.values)
        if (of(tab).tabs.contains(tab)) tab,
    ];
    final own = useScrollController();
    final controller = scrollController ?? own;
    final solid = useMemoized(() => ValueNotifier<bool>(false));
    useEffect(() => solid.dispose, [solid]);
    useEffect(() {
      void follow() {
        if (!controller.hasClients || controller.positions.isEmpty) return;
        final next = controller.positions.last.pixels > 24.sp;
        if (solid.value != next) solid.value = next;
      }

      controller.addListener(follow);
      return () => controller.removeListener(follow);
    }, [controller, solid]);

    final hero = useMemoized(GlobalKey.new);
    final chosen = useValueListenable(tab);
    final open = tabs.contains(chosen) ? chosen! : tabs.first;
    final shown = useRef<String?>(null);
    void select(PerformanceTab next) {
      tab.value = next;
      // The new tab starts at its own top, right under the tabs.
      final height = hero.currentContext?.size?.height;
      if (height != null &&
          controller.hasClients &&
          controller.positions.isNotEmpty &&
          controller.positions.last.pixels > height) {
        controller.jumpTo(height);
      }
    }

    final title = event?.name ?? eventTitle ?? (waiting ? null : fallbackTitle);
    final sharing = useRef(false);
    final canShare = story.games.any((game) => game.score != null);
    Future<void> share([PerformanceGame? game]) async {
      // The picture takes a moment: a second tap must not open a second one.
      if (sharing.value) return;
      var picture = open;
      if (game == null && open == PerformanceTab.games) {
        game =
            story.shelf
                .where((game) => game.game.gameId == shown.value)
                .firstOrNull ??
            story.shelf.firstOrNull;
      }
      if (game?.score == null) {
        game = null;
        if (open == PerformanceTab.games) picture = tabs.first;
      } else {
        picture = PerformanceTab.games;
      }
      sharing.value = true;
      try {
        await onShare(of(picture), picture, game, title);
      } finally {
        sharing.value = false;
      }
    }

    final doing = PerformanceActions(
      openGame: actions.openGame,
      openOpponent: actions.openOpponent,
      shareGame: share,
      profiles: actions.profiles,
      nextPlayer: actions.nextPlayer,
      nextPlayerName: actions.nextPlayerName,
      nextPlayerFederation: actions.nextPlayerFederation,
    );
    final tone = waiting ? PerformanceTone.none : whole.tone;
    final ground = tone.tint(context, context.colors.background, .09);
    final now = DateTime.now();

    // No Spoilers, as on the event's own pages.
    final covered = ref.watch(eventResultsCoveredProvider(eventKey));
    if (covered != false && (waiting || canShare)) {
      return Scaffold(
        key: e2eKey(E2eIds.scorecardRoot),
        backgroundColor: context.colors.background,
        body: CustomScrollView(
          controller: controller,
          slivers: [
            bar(
              context,
              ground: context.colors.background,
              solid: solid,
              eventTitle: title,
              reserveEventLine: waiting,
              reserveShareSlot: false,
              onShare: null,
            ),
            if (covered == true)
              SliverFillRemaining(
                child: PlayerResultsCover(
                  tourIds: eventKey.split(','),
                  title: title ?? '',
                  players: [
                    PlayerCard(
                      name: whole.player,
                      federation: whole.federation,
                      title: whole.playerTitle ?? '',
                      rating: whole.rating,
                      countryCode: whole.federation,
                      team: whole.team,
                      fideId: whole.fideId,
                    ),
                  ],
                ),
              ),
          ],
        ),
      );
    }

    final card = Scaffold(
      key: e2eKey(E2eIds.scorecardRoot),
      backgroundColor: context.colors.background,
      // The color of the result runs under the status bar, so the page has
      // no top inset of its own: the bar brings it.
      body: Stack(
        children: [
          Positioned(
            left: 0,
            right: 0,
            top: 0,
            child: PerformanceGlow(tone: tone, controller: controller),
          ),
          LayoutBuilder(
            builder: (context, constraints) {
              final availableWidth = constraints.maxWidth;
              return CustomScrollView(
                controller: controller,
                slivers: [
              bar(
                context,
                ground: ground,
                solid: solid,
                eventTitle: title,
                reserveEventLine: waiting,
                reserveShareSlot: waiting,
                onShare: canShare ? share : null,
              ),
              SliverToBoxAdapter(
                child: Center(
                  key: hero,
                  child: ConstrainedBox(
                    constraints: const BoxConstraints(
                      maxWidth: performanceColumn,
                    ),
                    child: PerformanceHero(
                      story: whole,
                      initials: initials,
                      pair: pair,
                      photoFile: photoFile,
                      loading: waiting,
                      onTap: pair == null
                          ? actions.profiles.firstOrNull?.$2
                          : null,
                    ),
                  ),
                ),
              ),
              if (waiting) ...[
                SliverPersistentHeader(
                  pinned: true,
                  delegate: PerformanceTabsPlaceholderHeader(
                    extent: PerformanceTabsHeader.extentFor(context),
                    under: ground,
                  ),
                ),
                const SliverFillRemaining(
                  hasScrollBody: false,
                  child: Center(child: CircularProgressIndicator()),
                ),
              ] else if (whole.games.isEmpty)
                SliverToBoxAdapter(
                  child: _NoGames(
                    actions: doing,
                    // The table can know a result whose games it does not.
                    hasScore: whole.score != null && !whole.notBegun,
                  ),
                )
              else ...[
                // One tab with a dash in it is no choice.
                if (whole.notBegun && tabs.length == 1)
                  SliverToBoxAdapter(child: SizedBox(height: 14.sp))
                else
                  SliverPersistentHeader(
                    pinned: true,
                    delegate: PerformanceTabsHeader(
                      tabs: tabs,
                      tone: tone,
                      of: of,
                      tab: open,
                      onSelect: select,
                      extent: PerformanceTabsHeader.extentFor(context),
                      estimate: estimate,
                      under: ground,
                    ),
                  ),
                ...switch (open) {
                  PerformanceTab.rating => [
                    SliverToBoxAdapter(
                      child: Center(
                        child: ConstrainedBox(
                          constraints: const BoxConstraints(
                            maxWidth: performanceColumn,
                          ),
                          child: ratings,
                        ),
                      ),
                    ),
                    PerformanceList(
                      story: story,
                      actions: doing,
                      stageOf: stageOf,
                      menu: rowMenu,
                    ),
                    SliverToBoxAdapter(child: PerformanceLinks(actions: doing)),
                  ],
                  PerformanceTab.place => [
                    PerformancePath(
                      story: whole,
                      actions: doing,
                      now: now,
                      availableWidth: availableWidth,
                    ),
                  ],
                  PerformanceTab.stage => [
                    SliverToBoxAdapter(
                      child: PerformanceStages(
                        story: whole,
                        actions: doing,
                        now: now,
                      ),
                    ),
                  ],
                  PerformanceTab.games => [
                    PerformanceShelf(
                      story: story,
                      actions: doing,
                      initialShown: shown.value,
                      onShow: (id) => shown.value = id,
                    ),
                  ],
                  PerformanceTab.performance => [
                    PerformanceTowerView(
                      story: story,
                      actions: doing,
                      availableWidth: availableWidth,
                    ),
                  ],
                },
              ],
              SliverToBoxAdapter(
                child: SizedBox(
                  height: 24.sp + MediaQuery.paddingOf(context).bottom,
                ),
              ),
            ],
              );
            },
          ),
        ],
      ),
    );

    final scrollHost = scrollController != null
        ? card
        : PrimaryScrollController(controller: own, child: card);
    if (activePage != null && pageIndex != null) {
      return ValueListenableBuilder<int>(
        valueListenable: activePage!,
        builder: (context, current, child) => ScreenshotShareNudge(
          enabled: nudge && canShare && current == pageIndex,
          onShare: share,
          child: child!,
        ),
        child: scrollHost,
      );
    }
    return ScreenshotShareNudge(
      enabled: nudge && canShare,
      onShare: share,
      // A tap on the status bar scrolls this page, not the one beside it.
      child: scrollHost,
    );
  }
}

class _NoGames extends StatelessWidget {
  const _NoGames({required this.actions, required this.hasScore});

  final PerformanceActions actions;
  final bool hasScore;

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    return Column(
      children: [
        SizedBox(height: 90.sp),
        Text(
          hasScore
              ? 'The games are not in ChessEver'
              : 'No games in this tournament yet',
          textAlign: TextAlign.center,
          style: AppTypography.textMdBold.copyWith(color: colors.textPrimary),
        ),
        SizedBox(height: 6.sp),
        Text(
          hasScore
              ? 'Only the result of this event is known'
              : 'They appear here once they are played',
          textAlign: TextAlign.center,
          style: AppTypography.textSmMedium.copyWith(
            color: colors.textSecondary,
          ),
        ),
        SizedBox(height: 90.sp),
        PerformanceLinks(actions: actions),
      ],
    );
  }
}
