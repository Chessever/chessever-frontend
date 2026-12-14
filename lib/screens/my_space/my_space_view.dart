import 'dart:async';
import 'dart:math' as math;

import 'package:chessever2/screens/my_space/actions/space_component_share.dart';

import 'package:chessever2/screens/my_space/actions/space_remove_confirmation.dart';
// import 'package:chessever2/providers/favorite_events_provider.dart';
// import 'package:chessever2/providers/for_you_games_provider.dart';
import 'package:chessever2/repository/liked_games/liked_games_provider.dart';
// import 'package:chessever2/screens/for_you/open_for_you_event.dart';
import 'package:chessever2/screens/my_space/actions/space_edit_actions.dart';
import 'package:chessever2/screens/my_likes/my_likes_screen.dart';
import 'package:chessever2/screens/collections/collection_plate_row.dart';
import 'package:chessever2/screens/my_space/models/space_shortcut.dart';
import 'package:chessever2/screens/my_space/my_prep_screen.dart';
import 'package:chessever2/screens/my_prep/my_prep_home_screen.dart';
import 'package:chessever2/screens/my_prep/models/prep_models.dart';
import 'package:chessever2/screens/my_prep/prep_space_shortcut.dart';
import 'package:chessever2/screens/my_prep/providers/prep_providers.dart';
import 'package:chessever2/screens/my_prep/widgets/import_progress.dart';
import 'package:chessever2/screens/my_prep/widgets/prep_watch_star.dart';
import 'package:chessever2/services/import_jobs/import_jobs_provider.dart';
import 'package:chessever2/screens/my_space/my_repertoire_screen.dart';
import 'package:chessever2/screens/library/library_screen.dart';
import 'package:chessever2/screens/library/widgets/library_context_menu.dart'
    show LibraryMenuAction;
import 'package:chessever2/widgets/hub_context_art.dart';
// import 'package:chessever2/screens/my_space/providers/space_auto_provider.dart';
import 'package:chessever2/screens/my_space/providers/space_edit_mode_provider.dart';
import 'package:chessever2/screens/my_space/providers/space_auto_provider.dart'
    show spaceHiddenAutoKeysProvider;
import 'package:chessever2/screens/my_space/providers/space_home_layout_provider.dart';
import 'package:chessever2/screens/my_space/providers/space_home_card_size_provider.dart';
import 'package:chessever2/screens/my_space/providers/space_hub_providers.dart';
import 'package:chessever2/screens/my_space/providers/space_shortcuts_provider.dart';
import 'package:chessever2/screens/my_space/widgets/repertoire_profile_identity.dart';
import 'package:chessever2/screens/my_space/widgets/repertoire_star.dart';
import 'package:chessever2/screens/my_space/widgets/space_database.dart';
import 'package:chessever2/screens/my_space/widgets/space_edit_grid.dart';
import 'package:chessever2/screens/my_space/widgets/space_edit_tutorial.dart';
import 'package:chessever2/theme/app_colors.dart';
import 'package:chessever2/utils/haptic_feedback_service.dart';
import 'package:chessever2/utils/responsive_helper.dart';
import 'package:chessever2/widgets/card_context_menu.dart';

// import 'package:chessever2/widgets/event_card/event_card.dart';
// import 'package:chessever2/widgets/event_card/event_context_menu.dart'
//     show eventSpaceDraft;
import 'package:chessever2/widgets/event_card/smart_event_card.dart';
import 'package:chessever2/screens/my_space/widgets/space_personal_shortcut.dart';
import 'package:chessever2/screens/my_space/widgets/space_home_portraits.dart';
import 'package:chessever2/widgets/hub_tile.dart';
// import 'package:chessever2/widgets/hub_tile_art.dart';
import 'package:chessever2/widgets/hub_tile_captions.dart';
import 'package:chessever2/widgets/skeleton_widget.dart';
import 'package:chessever2/widgets/discovery_dot.dart';
import 'package:chessever2/widgets/ink_fab.dart';
import 'package:chessever2/widgets/scroll_chrome.dart';
import 'package:chessever2/screens/my_space/actions/space_telemetry.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';

/// How many live events a new user is offered to save.
const int kMySpaceSuggestions = 3;

/// Opens My Prep: the reader's games, opponents and favorite players.
Future<void> openMyPrep(BuildContext context) {
  HapticFeedbackService.cardTap();
  return MyPrepScreen.open(context);
}

/// The My Space tab: My Prep and Library tiles, a permanent My Likes card
/// and the saved compact cards, in one arrangement the reader owns ([+],
/// Edit). Edit happens in place: the page does not move as it starts, every
/// card (the page's own included) can be held and dropped anywhere, rows
/// hold at most two, and only saved cards can be removed.
///
/// Works signed out too: the shortcuts provider keeps a device-local list
/// for guests.
class MySpaceView extends ConsumerStatefulWidget {
  const MySpaceView({super.key, this.scrollController});

  final ScrollController? scrollController;

  @override
  ConsumerState<MySpaceView> createState() => _MySpaceViewState();
}

class _MySpaceViewState extends ConsumerState<MySpaceView> {
  final _pageScroll = ScrollController();
  final Set<String> _selected = {};

  /// The chrome Edit holds in view, while it does: a lifted card's
  /// autoscroll is the page moving itself, never the reader reading on, so
  /// it must not send the bars away or bring them back under the card.
  ScrollChromeController? _heldChrome;

  /// Holds the section's chrome while Edit is on, and lets go when it ends.
  /// Written only on a change, so a page that holds the chrome for its own
  /// reasons (a search with the keyboard up) is never let go of from here.
  void _holdChrome(bool editing) {
    if (editing == (_heldChrome != null)) return;
    if (editing) {
      final chrome = ScrollChromeScope.maybeOf(context);
      if (chrome == null) return;
      chrome.held = true;
      _heldChrome = chrome;
    } else {
      _heldChrome?.held = false;
      _heldChrome = null;
    }
  }

  @override
  void dispose() {
    _heldChrome?.held = false;
    _heldChrome = null;
    _pageScroll.dispose();
    super.dispose();
  }

  void _setEditing(bool value) {
    HapticFeedbackService.buttonPress();
    if (value && !ref.read(spaceEditModeProvider)) {
      logMySpaceEdited('edit_mode_entered');
    }
    ref.read(spaceEditModeProvider.notifier).state = value;
  }

  void _toggle(String key) {
    setState(() {
      if (!_selected.remove(key)) _selected.add(key);
    });
  }

  /// A drop: the pins take their new order in the store, and the page's own
  /// cards their new places among them.
  void _reorder(String key, List<String> order) {
    logMySpaceEdited('reorder', tileType: 'home');
    ref.read(spaceHomeLayoutProvider.notifier).placeFrom(order);
    if (spaceHomeIsFixed(key)) return;
    unawaited(
      ref.read(spaceShortcutsProvider.notifier).moveWithinVisible(key, [
        for (final k in order)
          if (!spaceHomeIsFixed(k)) k,
      ]),
    );
  }

  /// Edit's save (the add button's check) removes what was selected, with
  /// one Undo; the order was already saved as it was dropped. Cancelling a
  /// smart event's confirmation puts the reader back in Edit, the selection
  /// as it was.
  Future<void> _removeSelected(Set<String> keys) async {
    if (keys.isEmpty) return;
    final pins =
        ref.read(spaceShortcutsProvider).valueOrNull ?? const <SpaceShortcut>[];
    final smartEvents = pins
        .where(
          (s) => keys.contains(s.key) && s.kind == SpaceShortcutKind.smartEvent,
        )
        .toList();
    if (smartEvents.isNotEmpty &&
        !await confirmSpaceSmartEventRemoval(context, smartEvents)) {
      if (!mounted) return;
      ref.read(spaceEditModeProvider.notifier).state = true;
      setState(() => _selected.addAll(keys));
      return;
    }
    if (!mounted) return;
    await spaceRemovePinsSelected(context: context, ref: ref, keys: keys);
  }

  Future<void> _refresh() async {
    HapticFeedbackService.medium();
    ref.invalidate(spaceEventBroadcastsProvider);
    ref.invalidate(spaceLiveEventGamesProvider);
    ref.invalidate(spacePlayersLiveGamesProvider);
    ref.read(spaceLiveFirstLatchProvider.notifier).state = null;
  }

  @override
  Widget build(BuildContext context) {
    ref.listen(spaceEditModeProvider, (previous, next) {
      if (previous == next) return;
      final picked = Set<String>.of(_selected);
      setState(_selected.clear);
      if (previous == true && !next) unawaited(_removeSelected(picked));
      if (next &&
          (ref.read(spaceCompactDatabaseGroupsProvider)?.isNotEmpty ?? false)) {
        // Teach selection and reordering for the visible products.
        maybeShowSpaceEditTutorial(
          context,
          ref,
          SpaceSection.library,
          home: true,
        );
      }
    });
    final editing = ref.watch(spaceEditModeProvider);
    _holdChrome(editing);
    final places = ref.watch(spaceHomeLayoutProvider);
    final sizes = ref.watch(spaceHomeCardSizesProvider);
    final usePersonalRow =
        listEquals(places, kSpaceHomeDefaultPlaces) &&
        !kSpaceHomePersonalRow.any(sizes.containsKey);
    final hidden = usePersonalRow
        ? ref.watch(spaceHiddenAutoKeysProvider)
        : const <String>{};
    final opponents = usePersonalRow
        ? ref.watch(prepProfilesOfKindProvider(PrepKind.opponent))
        : null;
    final portraits = [
      for (final p in opponents ?? const <PrepProfile>[])
        if (!hidden.contains(prepProfileSpaceDraft(p).key)) p,
    ];
    final portraitIds = {for (final p in portraits) p.id};
    final groups = ref.watch(spaceCompactDatabaseGroupsProvider);
    final mine =
        ref.watch(prepProfilesOfKindProvider(PrepKind.mine)) ??
        const <PrepProfile>[];
    final ownIds = {for (final profile in mine) profile.id};
    final pins = [
      for (final group in groups ?? <SpaceDatabaseGroup>[])
        for (final pin in group.items)
          // Older builds pinned the own profile separately. Keep its stored
          // shortcut for older clients, but do not render a second card here.
          if (pin.kind != SpaceShortcutKind.prepProfile ||
              (!ownIds.contains(pin.targetId) &&
                  prepProfileFromPin(pin)?.kind != PrepKind.mine &&
                  (editing || !portraitIds.contains(pin.targetId))))
            pin,
    ];
    final keys = {for (final pin in pins) pin.key};
    _selected.retainAll(keys);
    final order = spaceHomeOrder([for (final pin in pins) pin.key], places);
    final tablet = ResponsiveHelper.isTablet;

    Widget frame(Widget child) => tablet
        ? Center(
            child: ConstrainedBox(
              constraints: BoxConstraints(
                maxWidth: ResponsiveHelper.contentMaxWidth,
              ),
              child: child,
            ),
          )
        : child;

    // Under the last row, at the air the page has always left there.
    final Widget? footer = groups == null ? const _DatabaseSkeleton() : null;

    final grid = SpaceHomeGrid(
      pins: pins,
      fixed: _fixedCards(context, compactPersonal: usePersonalRow),
      order: order,
      portraits: usePersonalRow
          ? SpaceHomePortraits(
              profiles: portraits,
              padding: hubGutter,
              editing: editing,
            )
          : null,
      editing: editing,
      selected: _selected,
      onToggle: _toggle,
      onReorder: _reorder,
      controller: widget.scrollController ?? _pageScroll,
      top: 16.sp,
      // Keep the last row above My Space's buttons (Search in the corner,
      // the add button over it), which ride over the home dock: the
      // buttons' reach ([InkFabStack.reach], which holds the home
      // indicator's inset) and the dock's share of the slot the shell hands
      // the body as padding beyond it.
      bottom:
          24.sp +
          InkFabStack.reach(context, regularAbove: 1) +
          math.max(
            0.0,
            MediaQuery.paddingOf(context).bottom -
                MediaQuery.viewPaddingOf(context).bottom,
          ),
      footer: footer == null
          ? null
          : Padding(
              padding: EdgeInsets.only(top: 16.sp),
              child: footer,
            ),
    );

    return PopScope(
      canPop: !editing,
      onPopInvokedWithResult: (didPop, _) {
        // Back leaves Edit without removing anything; only the check saves
        // a removal.
        if (!didPop && editing) {
          setState(_selected.clear);
          _setEditing(false);
        }
      },
      child: Stack(
        fit: StackFit.expand,
        children: [
          Positioned.fill(
            child: RefreshIndicator(
              onRefresh: _refresh,
              // Edit holds the page still: a pull there is a reorder's
              // overscroll, not a refresh.
              notificationPredicate: editing
                  ? (_) => false
                  : defaultScrollNotificationPredicate,
              color: context.colors.textPrimary,
              backgroundColor: context.colors.surface,
              child: frame(grid),
            ),
          ),
        ],
      ),
    );
  }

  /// The page's own cards. Any of them moves
  /// anywhere; none is ever removed.
  Map<String, SpaceEditItem> _fixedCards(
    BuildContext context, {
    required bool compactPersonal,
  }) {
    final sizes = ref.watch(spaceHomeCardSizesProvider);
    final repertoireTitle = ref.watch(repertoireTitleProvider);
    final mine = ref
        .watch(prepProfilesOfKindProvider(PrepKind.mine))
        ?.firstOrNull;
    final editing = ref.watch(spaceEditModeProvider);
    // A running download of My Games is its tile's caption (contract 5.1).
    final gamesCaption = importTileCaption(
      ref.watch(importActiveJobsProvider),
      mine: true,
      fallback: 'Games you played',
    );
    bool small(String key) =>
        spaceHomeCardSizeFor(key, sizes) == SpaceHomeCardSize.small;
    void resize(String key) {
      HapticFeedbackService.selection();
      logMySpaceEdited('resize', tileType: key);
      final cards = ref.read(spaceHomeCardSizesProvider.notifier);
      if (compactPersonal && kSpaceHomePersonalRow.contains(key)) {
        cards.setSize(key, SpaceHomeCardSize.fullRow);
      } else {
        cards.toggle(key);
      }
    }

    void openGames(BuildContext context) => Navigator.of(context).push<void>(
      MaterialPageRoute(builder: (_) => const MyPrepHomeScreen.myGames()),
    );
    const gamesKey = ValueKey('my_space_my_games_card');
    const repertoireKey = ValueKey('my_space_repertoire_card');
    const likesKey = ValueKey('my_space_likes_card');

    return {
      kSpaceHomeMyPrep: SpaceEditItem(
        key: kSpaceHomeMyPrep,
        label: 'Prep',
        selectable: false,
        wide: !small(kSpaceHomeMyPrep),
        onResize: () => resize(kSpaceHomeMyPrep),
        radius: 14.br,
        builder: (_, _) => const _MyPrepTile(),
      ),
      kSpaceHomeLibrary: SpaceEditItem(
        key: kSpaceHomeLibrary,
        label: 'Library',
        selectable: false,
        wide: !small(kSpaceHomeLibrary),
        onResize: () => resize(kSpaceHomeLibrary),
        radius: 14.br,
        builder: (_, _) => const _LibraryTile(),
      ),
      kSpaceHomeLikes: SpaceEditItem(
        key: kSpaceHomeLikes,
        label: 'Likes',
        selectable: false,
        wide: !small(kSpaceHomeLikes),
        onResize: () => resize(kSpaceHomeLikes),
        builder: (_, _) => _MyLikesCard(
          key: likesKey,
          small: small(kSpaceHomeLikes),
          compact: compactPersonal && !small(kSpaceHomeLikes),
        ),
      ),
      kSpaceHomeMyGames: SpaceEditItem(
        key: kSpaceHomeMyGames,
        label: 'My Games',
        selectable: false,
        wide: !compactPersonal && !small(kSpaceHomeMyGames),
        onResize: () => resize(kSpaceHomeMyGames),
        radius: compactPersonal ? 14.br : 8.br,
        builder: (tileContext, _) => compactPersonal
            ? SpacePersonalShortcut(
                key: gamesKey,
                kind: SpacePersonalKind.games,
                caption: gamesCaption,
                onTap: () => openGames(tileContext),
              )
            : SmartEventCard(
                key: gamesKey,
                tierLabel: 'My Games',
                titleSuffix: '',
                showMeta: false,
                editing: editing,
                caption: gamesCaption,
                minElo: 0,
                liveCount: 0,
                avgElo: 0,
                stacked: small(kSpaceHomeMyGames),
                star: mine == null || mine.accounts.isEmpty
                    ? null
                    : PrepWatchStar(profileId: mine.id),
                plateContent: RepertoireProfilePhoto(
                  fallbackUrl: mine?.avatarUrl,
                ),
                onTap: () => openGames(tileContext),
              ),
      ),
      kSpaceHomeRepertoire: SpaceEditItem(
        key: kSpaceHomeRepertoire,
        label: repertoireTitle,
        selectable: false,
        wide: !compactPersonal && !small(kSpaceHomeRepertoire),
        onResize: () => resize(kSpaceHomeRepertoire),
        radius: compactPersonal ? 14.br : 8.br,
        builder: (tileContext, _) {
          void open() => MyRepertoireScreen.open(tileContext);
          // Holds into the focus menu like the page's other cards. Open only:
          // a repertoire is private, and no link leads to it.
          return CardContextMenu(
            onPreviewTap: open,
            actions: (_) => [
              LibraryMenuAction(
                icon: Icons.open_in_new_rounded,
                label: 'Open Repertoire',
                onSelected: open,
              ),
            ],
            child: compactPersonal
                ? SpacePersonalShortcut(
                    key: repertoireKey,
                    kind: SpacePersonalKind.repertoire,
                    onTap: () {
                      HapticFeedbackService.cardTap();
                      open();
                    },
                  )
                : SmartEventCard(
                    key: repertoireKey,
                    tierLabel: repertoireTitle,
                    titleSuffix: '',
                    showMeta: false,
                    star: RepertoireStar(title: repertoireTitle),
                    editing: editing,
                    caption: 'Follow your openings',
                    minElo: 0,
                    liveCount: 0,
                    avgElo: 0,
                    stacked: small(kSpaceHomeRepertoire),
                    plateContent: const RepertoireProfilePhoto(),
                    onTap: open,
                  ),
          );
        },
      ),
    };
  }
}

// ------------------------------------------------------------------ tiles

// Each of the page's own cards holds into the focus menu every card uses
// (Open, Share), and opens on a tap with the cards' one press and haptic.

class _MyPrepTile extends ConsumerWidget {
  const _MyPrepTile();

  @override
  Widget build(BuildContext context, WidgetRef ref) => SpaceComponentShare(
    component: SpaceComponent.prep,
    onOpen: () => MyPrepScreen.open(context),
    child: HubTile(
      key: const ValueKey('my_space_my_prep_tile'),
      dotId: 'my_space.tile.my_prep',
      title: 'Prep',
      caption: importTileCaption(
        ref.watch(importActiveJobsProvider),
        mine: false,
        fallback: 'Profiles and players',
      ),
      artwork: const HubSeatedSceneBackdrop(scene: HubScene.myPrep),
      onTap: () => openMyPrep(context),
    ),
  );
}

/// Permanent archive entry, sharing the saved cards' horizontal event frame.
class _MyLikesCard extends ConsumerWidget {
  const _MyLikesCard({super.key, this.small = false, this.compact = false});

  final bool small;
  final bool compact;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final caption = hubLikesCaption(
      ref.watch(likedGamesProvider.select(likesSummary)),
    );
    return SpaceComponentShare(
      component: SpaceComponent.likes,
      onOpen: () => _open(context),
      child: DiscoveryDotAnchor(
        id: 'my_space.tile.my_likes',
        offset: const Offset(-12, 12),
        // The card opens a page, so a bubble would point at nothing.
        message: DiscoveryDotMessage.snack,
        child: _card(context, caption),
      ),
    );
  }

  static void _open(BuildContext context) => Navigator.of(
    context,
  ).push(MaterialPageRoute<void>(builder: (_) => const MyLikesScreen()));

  Widget _card(BuildContext context, String caption) {
    return CollectionPlateRow(
      stacked: small,
      // The heart the Library's My Likes card wears, at the size it wears
      // it there, so the destination has one mark on both pages.
      plateSize: compact ? Size(108.w, 62.sp) : null,
      plate: Center(child: LikesHeartMark(size: compact ? 52.sp : 64.0.h)),
      title: 'Likes',
      // On the default home the title and its count say it; the tiles
      // above carry no third line either.
      meta: compact ? null : 'Your saved games',
      tally: caption,
      semanticsLabel: 'Likes, your saved games, $caption',
      onTap: () {
        HapticFeedbackService.cardTap();
        _open(context);
      },
    );
  }
}

/// Library is the private workspace; publishing is an explicit action inside it.
class _LibraryTile extends StatelessWidget {
  const _LibraryTile();

  static void _open(BuildContext context) => Navigator.of(context).push(
    MaterialPageRoute<void>(
      builder: (_) => const Scaffold(body: LibraryScreen(databasesOnly: true)),
    ),
  );

  @override
  Widget build(BuildContext context) => SpaceComponentShare(
    component: SpaceComponent.library,
    onOpen: () => _open(context),
    child: HubTile(
      key: const ValueKey('my_space_library_tile'),
      dotId: 'my_space.tile.library',
      title: 'Library',
      caption: 'Your databases',
      artwork: const HubSeatedSceneBackdrop(scene: HubScene.library),
      onTap: () {
        HapticFeedbackService.cardTap();
        _open(context);
      },
    ),
  );
}

// Event suggestions are temporarily outside My Space's product scope.
/*
/// A new user's first saves: live and upcoming events from the For You
/// feed (followed ones first), each savable in one tap. Nothing is saved
/// until the user taps.
class _Suggestions extends ConsumerWidget {
  const _Suggestions();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final events = ref.watch(forYouEventsProvider.select((s) => s.events));
    final loading = ref.watch(
      forYouEventsProvider.select((s) => s.isLoading && s.events.isEmpty),
    );
    final favoriteIds = <String>{
      for (final f in ref.watch(favoriteEventsProvider).valueOrNull ?? const [])
        f.eventId,
    };
    final hidden = ref.watch(spaceHiddenAutoKeysProvider);
    final saved = {
      for (final s
          in ref.watch(spaceShortcutsProvider).valueOrNull ??
              const <SpaceShortcut>[])
        s.key,
    };
    final picks = [
      for (final e in spaceCurrentEvents(events, favoriteIds))
        if (!hidden.contains(eventSpaceDraft(e).key) &&
            !saved.contains(eventSpaceDraft(e).key))
          e,
    ].take(kMySpaceSuggestions).toList();

    final gutter = hubGutter;
    final tablet = ResponsiveHelper.isTablet;
    final List<Widget> cards = loading
        ? [for (var i = 0; i < kMySpaceSuggestions; i++) const _EventPlate()]
        : [
            for (final e in picks)
              EventCard(
                key: ValueKey<String>('space_suggest_${e.id}'),
                tourEventCardModel: e,
                forceCompactLayout: true,
                heroTagSuffix: '_myspace_suggest',
                trailingWidget: SpaceSaveToggle(draft: eventSpaceDraft(e)),
                onTap: () => openForYouEvent(
                  context,
                  ref,
                  eventId: e.id,
                  source: ForYouEventSource.mySpace,
                ),
              ),
          ];
    if (cards.isEmpty) return const SizedBox.shrink();
    if (tablet) {
      final rows = <Widget>[];
      for (var i = 0; i < cards.length; i += 2) {
        rows.add(
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Expanded(child: cards[i]),
              SizedBox(width: 16.sp),
              Expanded(
                child: i + 1 < cards.length
                    ? cards[i + 1]
                    : const SizedBox.shrink(),
              ),
            ],
          ),
        );
      }
      cards
        ..clear()
        ..addAll(rows);
    }
    return Padding(
      padding: EdgeInsets.symmetric(horizontal: gutter),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          for (var i = 0; i < cards.length; i++) ...[
            if (i > 0) SizedBox(height: 12.sp),
            cards[i],
          ],
        ],
      ),
    );
  }
}

*/

/// The compact event card's footprint, for a card still loading: its 6
/// padding around a 108 x 86.4 image.
class _EventPlate extends StatelessWidget {
  const _EventPlate();

  @override
  Widget build(BuildContext context) {
    return SkeletonWidget(
      ignoreContainers: true,
      child: Container(
        height: 108.w * 4 / 5 + 12.sp,
        decoration: BoxDecoration(
          color: context.colors.surfaceRecessed,
          borderRadius: BorderRadius.circular(8.br),
        ),
      ),
    );
  }
}

class _DatabaseSkeleton extends StatelessWidget {
  const _DatabaseSkeleton();

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: EdgeInsets.symmetric(horizontal: hubGutter),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          SizedBox(height: 44.w),
          const _EventPlate(),
          SizedBox(height: 12.sp),
          const _EventPlate(),
        ],
      ),
    );
  }
}
