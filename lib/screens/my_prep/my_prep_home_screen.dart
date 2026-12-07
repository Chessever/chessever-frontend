import 'dart:async';

import 'package:chessever2/repository/local_storage/local_storage_repository.dart';
import 'package:chessever2/services/in_app_messaging/surface.dart';
import 'package:chessever2/providers/favorite_players_provider.dart';
import 'package:chessever2/repository/favorites/models/favorite_player.dart';
import 'package:chessever2/repository/supabase/chess_player/chess_player_repository.dart'
    show ChessPlayer;
import 'package:chessever2/screens/my_prep/data/prep_favorites.dart';
import 'package:chessever2/screens/my_prep/models/prep_models.dart';
import 'package:chessever2/screens/my_prep/prep_actions.dart';
import 'package:chessever2/screens/my_prep/prep_profile_screen.dart';
import 'package:chessever2/screens/my_prep/prep_source_actions.dart'
    show prepImportSource;
import 'package:chessever2/screens/my_prep/prep_sources_screen.dart';
import 'package:chessever2/screens/my_prep/providers/prep_favorites_provider.dart';
import 'package:chessever2/screens/my_prep/providers/prep_known_accounts_provider.dart';
import 'package:chessever2/screens/my_prep/providers/prep_providers.dart';
import 'package:chessever2/screens/my_prep/widgets/prep_common.dart';
import 'package:chessever2/screens/my_prep/widgets/prep_open_profile_button.dart';
import 'package:chessever2/screens/my_prep/widgets/prep_profile_card.dart';
import 'package:chessever2/theme/app_colors.dart';
import 'package:chessever2/utils/app_typography.dart';
import 'package:chessever2/utils/favorite_player_identity.dart'
    show favoriteCountryCode;
import 'package:chessever2/utils/haptic_feedback_service.dart';
import 'package:chessever2/utils/responsive_helper.dart';
import 'package:chessever2/widgets/card_context_menu.dart'
    show CardActionButton;
import 'package:chessever2/widgets/dismiss_keyboard.dart';
import 'package:chessever2/widgets/generic_loading_widget.dart';
import 'package:chessever2/widgets/home_top_bar.dart' show PageTitle;
import 'package:chessever2/widgets/ink_fab.dart' show InkFabStack;
import 'package:chessever2/widgets/page_spring.dart';
import 'package:chessever2/widgets/popover_add_fab.dart';
import 'package:chessever2/widgets/scroll_chrome.dart';
import 'package:chessever2/widgets/search/search_cancel_button.dart';
import 'package:chessever2/widgets/search/search_clear_button.dart';
import 'package:chessever2/widgets/segmented_switcher.dart';
import 'package:chessever2/widgets/skeleton_widget.dart';
import 'package:chessever2/screens/my_prep/services/prep_watch.dart';
import 'package:chessever2/screens/my_prep/widgets/prep_watch_star.dart';
import 'package:flutter/material.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:motor/motor.dart';

/// Prep for opponents, or My Games for the reader’s own accounts. Both
/// use the same profile and source controls: database and online sources,
/// and imported PGNs.
///
/// The top bar and the tabs scroll away with the lists and come back as
/// they scroll up; the add button slides away with them.
class MyPrepHomeScreen extends ConsumerStatefulWidget {
  const MyPrepHomeScreen({super.key, this.initialTab = profilesTab})
    : isMyGames = false;

  const MyPrepHomeScreen.myGames({super.key})
    : initialTab = profilesTab,
      isMyGames = true;

  final int initialTab;
  final bool isMyGames;

  static const int profilesTab = 0;
  static const int playersTab = 1;
  static const List<String> tabs = ['Profiles', 'Players'];

  @override
  ConsumerState<MyPrepHomeScreen> createState() => _MyPrepHomeScreenState();
}

class _MyPrepHomeScreenState extends ConsumerState<MyPrepHomeScreen>
    with SingleTickerProviderStateMixin {
  late int _tab = widget.initialTab.clamp(0, MyPrepHomeScreen.tabs.length - 1);
  late final PageController _pageController = PageController(initialPage: _tab);
  bool _refreshedOnOpen = false;

  /// The top bar and the tabs, pushed away by the lists' scrolls.
  late final ScrollChromeController _chrome = ScrollChromeController(
    vsync: this,
  );

  /// The profiles whose sources are listed under their card, on Games and
  /// Profiles alike. Kept here, so a list stays as the reader left it after
  /// visiting another tab.
  final _unfolded = <String>{};
  String? _justAddedProfile;

  @override
  void dispose() {
    if (!widget.isMyGames) _pageController.dispose();
    _chrome.dispose();
    super.dispose();
  }

  void _fold(String profileId) => setState(() {
    if (!_unfolded.remove(profileId)) _unfolded.add(profileId);
  });

  void _select(int index) {
    if (index == _tab) return;
    setState(() => _tab = index);
    // Another tab opens with its header in place.
    _chrome.show();
    _pageController.springTo(index, context: context);
  }

  void _openAddedProfile(PrepProfile profile) {
    if (!mounted || ModalRoute.of(context)?.isCurrent != true) return;
    setState(() {
      _tab = MyPrepHomeScreen.profilesTab;
      _justAddedProfile = profile.id;
    });
    _chrome.show();
    _pageController.jumpToPage(MyPrepHomeScreen.profilesTab);
    unawaited(PrepProfileScreen.open(context, profile.id));
  }

  /// Opening Prep brings the opponent profiles’ stale games up to date.
  void _refreshOnce(List<PrepProfile> profiles) {
    if (_refreshedOnOpen) return;
    _refreshedOnOpen = true;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      ref
          .read(prepSyncProvider.notifier)
          .refreshStale(profiles.where((p) => p.kind == PrepKind.opponent));
    });
  }

  /// An empty tab asks for its first player in the page itself, so the
  /// floating button only joins once the reader has added one. Players is
  /// a fixed ranking with nothing to add, so it never has one.
  bool _hasAdd(List<PrepProfile> profiles) {
    return _tab == MyPrepHomeScreen.profilesTab &&
        profiles.any((p) => p.kind == PrepKind.opponent);
  }

  @override
  Widget build(BuildContext context) {
    if (widget.isMyGames) return const _MyGamesHome();
    inAppMessageRoutes.identify(context, 'prep');
    final profiles = ref.watch(prepProfilesProvider).valueOrNull;
    if (profiles != null) _refreshOnce(profiles);
    final gutter = ResponsiveHelper.adaptive(phone: 20.sp, tablet: 32.sp);

    return Scaffold(
      backgroundColor: context.colors.background,
      // The slot always holds the sliding stack, so the button comes and
      // goes with the tab (and the first profile) in place, never through
      // the Scaffold's own scale-and-turn entrance.
      floatingActionButton: SlidingFabs(
        controller: _chrome,
        child: profiles == null || !_hasAdd(profiles)
            ? const SizedBox.shrink()
            : InkFabStack(
                children: [
                  PopoverAddFab<PrepSource>(
                    key: const ValueKey('prep_add_floating'),
                    label: 'Add player',
                    choices: [
                      for (final source in _addSources)
                        PopoverAddChoice(
                          leading: PrepSourceMark(source: source, size: 22),
                          label: source == PrepSource.manual
                              ? 'Import PGN'
                              : source.label,
                          value: source,
                        ),
                    ],
                    onPicked: (source) => source == PrepSource.manual
                        ? _importPgn(context, ref, PrepKind.opponent)
                        : prepAddOpponent(context, ref, source: source),
                  ),
                ],
              ),
      ),
      body: Center(
        child: ConstrainedBox(
          constraints: BoxConstraints(
            maxWidth: ResponsiveHelper.contentMaxWidth,
          ),
          child: Column(
            children: [
              // The status bar's inset stays put: the bars fold up to it,
              // never into it.
              SizedBox(height: MediaQuery.viewPaddingOf(context).top + 4.h),
              CollapsingChrome(
                controller: _chrome,
                child: SizedBox(
                  width: double.infinity,
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      const _AppBar(title: 'Prep'),
                      SizedBox(height: 8.h),
                      Padding(
                        padding: EdgeInsets.symmetric(horizontal: gutter),
                        child: SegmentedSwitcher(
                          dotScope: 'prep.tab',
                          height: prepSegmentHeight(context),
                          options: MyPrepHomeScreen.tabs,
                          initialSelection: _tab,
                          currentSelection: _tab,
                          onSelectionChanged: _select,
                          notifyOnReselect: true,
                        ),
                      ),
                    ],
                  ),
                ),
              ),
              Expanded(
                child: ScrollChromeRegion(
                  controller: _chrome,
                  child: PageView(
                    controller: _pageController,
                    onPageChanged: (index) {
                      if (index == _tab) return;
                      _chrome.show();
                      setState(() => _tab = index);
                    },
                    children: [
                      _OpponentsTab(
                        unfolded: _unfolded,
                        onFold: _fold,
                        justAddedProfile: _justAddedProfile,
                      ),
                      _FavoritesTab(onAdded: _openAddedProfile),
                    ],
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _AppBar extends StatelessWidget {
  const _AppBar({required this.title});

  final String title;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: EdgeInsets.symmetric(horizontal: 16.w),
      child: Row(
        children: [
          IconButton(
            iconSize: 24.ic,
            padding: EdgeInsets.zero,
            tooltip: 'Back',
            onPressed: () => Navigator.of(context).pop(),
            icon: Icon(
              Icons.arrow_back_ios_new_outlined,
              size: 24.ic,
              color: context.colors.textPrimary,
            ),
          ),
          // Named as every pushed page is.
          Expanded(child: Center(child: PageTitle(title))),
          // Balances the back button so the title stays centred.
          const SizedBox(width: kMinInteractiveDimension),
        ],
      ),
    );
  }
}

double get _gutter => ResponsiveHelper.adaptive(phone: 16.w, tablet: 24.w);

/// What My Games and Profiles add from: a player's sources, or a PGN.
const _addSources = [...PrepSource.playerSources, PrepSource.manual];

/// A PGN joins My Games' one profile, or starts a new opponent. Its games
/// stay on this device; [prepImportSource] reads whose they are and keeps
/// to the free limits.
void _importPgn(BuildContext context, WidgetRef ref, PrepKind kind) {
  final mine = kind == PrepKind.mine
      ? ref.read(prepProfilesOfKindProvider(PrepKind.mine))?.firstOrNull
      : null;
  prepImportSource(context, ref, mine, kind: kind);
}

// ------------------------------------------------------------------ my games

final _myGamesAboutSeenProvider = NotifierProvider<_MyGamesAboutSeen, String?>(
  _MyGamesAboutSeen.new,
);

/// Device-local, tied to the profile id rather than the username.
class _MyGamesAboutSeen extends Notifier<String?> {
  static const _key = 'my_games_about_seen_profile_v1';

  @override
  String? build() =>
      SharedPreferencesService.instance.prefsOrNull?.getString(_key);

  void setProfile(String? id) {
    if (state == id) return;
    state = id;
    final prefs = SharedPreferencesService.instance.prefsOrNull;
    if (prefs == null) return;
    unawaited(id == null ? prefs.remove(_key) : prefs.setString(_key, id));
  }
}

class _MyGamesHome extends ConsumerWidget {
  const _MyGamesHome();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final provider = prepProfilesOfKindProvider(PrepKind.mine);
    final mine = ref.watch(provider);
    ref.listen(provider, (previous, next) {
      if (next != null &&
          next.firstOrNull?.accounts.isNotEmpty != true &&
          previous?.firstOrNull?.accounts.isNotEmpty == true) {
        ref.read(_myGamesAboutSeenProvider.notifier).setProfile(null);
      }
    });
    final profile = mine?.firstOrNull;
    if (profile != null && profile.accounts.isNotEmpty) {
      return _MyGamesProfile(key: ValueKey(profile.id), profileId: profile.id);
    }
    inAppMessageRoutes.identify(context, 'my_games');
    return Scaffold(
      backgroundColor: context.colors.background,
      body: Center(
        child: ConstrainedBox(
          constraints: BoxConstraints(
            maxWidth: ResponsiveHelper.contentMaxWidth,
          ),
          child: Column(
            children: [
              SizedBox(height: MediaQuery.viewPaddingOf(context).top + 4.h),
              const _AppBar(title: 'My Games'),
              SizedBox(height: 8.h),
              Expanded(
                child: mine == null
                    ? const _ListSkeleton()
                    : _EmptyState(
                        title: 'Bring your games together',
                        body:
                            'Lichess, Chess.com and ChessEver, in one place.\n'
                            'Accounts are free. Games and stats are Premium.',
                        sources: _addSources,
                        actionLabel: 'Add account',
                        onAction: () => prepAddMine(context, ref),
                        onImport: () => _importPgn(context, ref, PrepKind.mine),
                      ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _MyGamesProfile extends ConsumerStatefulWidget {
  const _MyGamesProfile({super.key, required this.profileId});
  final String profileId;

  @override
  ConsumerState<_MyGamesProfile> createState() => _MyGamesProfileState();
}

class _MyGamesProfileState extends ConsumerState<_MyGamesProfile> {
  late final int _initialTab;

  @override
  void initState() {
    super.initState();
    final id = widget.profileId;
    _initialTab = ref.read(_myGamesAboutSeenProvider) == id
        ? prepProfileGamesTab
        : 0;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted &&
          ref.read(prepProfileProvider(id))?.accounts.isNotEmpty == true) {
        ref.read(_myGamesAboutSeenProvider.notifier).setProfile(id);
      }
    });
  }

  @override
  Widget build(BuildContext context) => PrepProfileScreen(
    profileId: widget.profileId,
    initialTab: _initialTab,
    inMyGames: true,
  );
}

// ------------------------------------------------------------------ opponents

class _OpponentsTab extends ConsumerWidget {
  const _OpponentsTab({
    required this.unfolded,
    required this.onFold,
    this.justAddedProfile,
  });
  final String? justAddedProfile;

  /// The profiles whose sources are listed under their card.
  final Set<String> unfolded;
  final ValueChanged<String> onFold;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final opponents = ref.watch(prepProfilesOfKindProvider(PrepKind.opponent));
    if (opponents == null) return const _ListSkeleton();
    if (opponents.isEmpty) {
      return _EmptyState(
        title: 'Prepare for your next opponent',
        body:
            'Find them in ChessEver or start with a Lichess or Chess.com username. Bring all their sources together in one profile.',
        sources: _addSources,
        actionLabel: 'Add player',
        onAction: () => prepAddOpponent(context, ref),
        onImport: () => _importPgn(context, ref, PrepKind.opponent),
      );
    }
    final added = opponents.where((p) => p.id == justAddedProfile).firstOrNull;
    final visible = added == null
        ? opponents
        : [added, ...opponents.where((p) => p.id != added.id)];
    return ListView.builder(
      key: ValueKey(justAddedProfile),
      physics: const AlwaysScrollableScrollPhysics(
        parent: BouncingScrollPhysics(),
      ),
      // Clear of the floating add button at the list's end.
      padding: EdgeInsets.only(
        top: 8.h,
        bottom: InkFabStack.reach(context) + 24.h,
      ),
      itemCount: visible.length,
      itemBuilder: (context, index) {
        final profile = visible[index];
        return _ProfileRow(
          key: ValueKey(profile.id),
          profile: profile,
          open: unfolded.contains(profile.id),
          onFold: onFold,
        );
      },
    );
  }
}

/// A profile's card, with its sources unfolding beneath it.
class _ProfileRow extends StatelessWidget {
  const _ProfileRow({
    super.key,
    required this.profile,
    required this.open,
    required this.onFold,
  });

  final PrepProfile profile;

  /// Whether the sources are listed. A profile with none never is.
  final bool open;
  final ValueChanged<String> onFold;

  @override
  Widget build(BuildContext context) {
    final open = this.open && profile.accounts.isNotEmpty;
    return Padding(
      padding: EdgeInsets.symmetric(horizontal: _gutter),
      // One rule per profile, under whatever it shows: the card alone, or
      // the card and its sources. Folded, it lies where the card's own
      // rule did.
      child: DecoratedBox(
        position: DecorationPosition.foreground,
        decoration: BoxDecoration(
          border: Border(bottom: BorderSide(color: context.colors.divider)),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            // The card stays every source together; its sources unfold
            // beneath it.
            PrepProfileCard(
              profile: profile,
              fideId: prepFavoriteFide(profile),
              // The same star as the profile's top bar and its My Space
              // card: starring is how the player's pushes are turned on. It
              // takes the more button's slot; the menu stays on a long press.
              action: prepCanStar(profile)
                  ? PrepWatchStar(profileId: profile.id)
                  : null,
              expanded: open,
              onExpand: profile.accounts.isEmpty
                  ? null
                  : () {
                      HapticFeedbackService.selection();
                      onFold(profile.id);
                    },
              onTap: () {
                HapticFeedbackService.cardTap();
                PrepProfileScreen.open(context, profile.id);
              },
            ),
            _ProfileSources(profile: profile, open: open),
          ],
        ),
      ),
    );
  }
}

/// A profile's sources under its card, each on its own source card.
/// Nothing is ruled between the card and them: they are one profile.
class _ProfileSources extends ConsumerWidget {
  const _ProfileSources({required this.profile, required this.open});

  final PrepProfile profile;
  final bool open;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final colors = context.colors;
    return SingleMotionBuilder(
      value: open ? 1.0 : 0.0,
      motion: kPrepToggleMotion,
      active: !MediaQuery.disableAnimationsOf(context),
      builder: (context, t, child) {
        final shown = t.clamp(0.0, 1.0);
        if (shown < 0.002) return const SizedBox(width: double.infinity);
        // At rest nothing clips the list.
        if (shown > 0.998) return child!;
        return ClipRect(
          child: Align(
            alignment: Alignment.topCenter,
            heightFactor: shown,
            child: child,
          ),
        );
      },
      child: Column(
        key: ValueKey('prep_profile_sources_${profile.id}'),
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          SizedBox(height: 4.h),
          for (final source in PrepSource.values)
            for (final account in profile.accounts.where(
              (a) => a.source == source,
            ))
              Padding(
                // Level with the profile's picture on the left; on the right
                // the two more buttons share one column.
                padding: EdgeInsets.fromLTRB(12.w, 0, 8.w, 8.h),
                child: Material(
                  color: colors.surface,
                  borderRadius: BorderRadius.circular(12.br),
                  clipBehavior: Clip.antiAlias,
                  child: PrepAccountRow(profile: profile, account: account),
                ),
              ),
          // One more row of the same list, as the Sources page closes it.
          Padding(
            padding: EdgeInsets.fromLTRB(12.w, 0, 8.w, 8.h),
            child: Material(
              color: colors.surface,
              borderRadius: BorderRadius.circular(12.br),
              clipBehavior: Clip.antiAlias,
              child: InkWell(
                onTap: () => prepAddAccountTo(context, ref, profile),
                child: ConstrainedBox(
                  constraints: const BoxConstraints(minHeight: 48),
                  child: Padding(
                    padding: EdgeInsets.symmetric(
                      horizontal: 16.w,
                      vertical: 10.h,
                    ),
                    child: Row(
                      children: [
                        Expanded(
                          child: Text(
                            'Add source',
                            style: AppTypography.textSmBold.copyWith(
                              color: colors.textPrimary,
                            ),
                          ),
                        ),
                        Icon(
                          Icons.add_rounded,
                          size: 22.sp,
                          color: colors.iconPrimary,
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            ),
          ),
          // The profile's own door, once there is anything to open.
          if (profile.gameCount > 0)
            Padding(
              padding: EdgeInsets.fromLTRB(12.w, 8.h, 8.w, 8.h),
              child: PrepOpenProfileButton(
                key: ValueKey('prep_profile_open_${profile.id}'),
                profileId: profile.id,
              ),
            ),
          SizedBox(height: 4.h),
        ],
      ),
    );
  }
}

// ------------------------------------------------------------------ favorites

class _FavoritesTab extends ConsumerStatefulWidget {
  const _FavoritesTab({required this.onAdded});
  final ValueChanged<PrepProfile> onAdded;

  @override
  ConsumerState<_FavoritesTab> createState() => _FavoritesTabState();
}

class _FavoritesTabState extends ConsumerState<_FavoritesTab> {
  final _search = TextEditingController();

  /// The search field's. Held here rather than by the field, which is the
  /// list's first row and is let go when it scrolls far out of view.
  final _searchFocus = FocusNode();

  /// The player whose ChessEver source is being resolved, and what their
  /// row reads meanwhile.
  ({int fide, String status})? _busy;

  @override
  void dispose() {
    _search.dispose();
    _searchFocus.dispose();
    super.dispose();
  }

  /// One player at a time: a second tap waits for the first to land.
  Future<void> _resolve(
    ChessPlayer player,
    String status,
    Future<void> Function(VoidCallback resolved) run,
  ) async {
    if (_busy != null) return;
    setState(() => _busy = (fide: player.fideid, status: status));
    void resolved() {
      if (mounted && _busy != null) setState(() => _busy = null);
    }

    try {
      await run(resolved);
    } finally {
      resolved();
    }
  }

  // The row stops reading "Opening…" once the add sheet covers it.
  void _open(ChessPlayer player) => _resolve(
    player,
    'Opening…',
    (resolved) => prepOpenFavorite(context, ref, player, onResolved: resolved),
  );

  // The + asks first too: it opens the same sheet, never a download.
  void _add(ChessPlayer player) => _resolve(
    player,
    'Opening…',
    (resolved) => prepAddFavorite(
      context,
      ref,
      player,
      onResolved: resolved,
      onAdded: widget.onAdded,
    ),
  );

  @override
  Widget build(BuildContext context) {
    final loaded = ref.watch(prepProfilesProvider).valueOrNull;
    final profiles = loaded ?? const <PrepProfile>[];
    final ranked = ref.watch(prepRankedPlayersProvider);
    final ranking = ref.read(prepRankedPlayersProvider.notifier);
    const lead = 1;
    final byFide = {
      for (final p in profiles)
        if (prepFavoriteFide(p) case final fide?) fide: p,
    };
    final query = _search.text.trim().toLowerCase();
    final known = ref.watch(prepKnownAccountsNowProvider);
    // The players the reader follows in Favorites lead the list, the newest
    // first, so following one brings them to the top here.
    final followed = <int>{};
    final pinned = [
      for (final favorite
          in ref.watch(favoritePlayersProviderNew).valueOrNull ??
              const <FavoritePlayer>[])
        if (int.tryParse(favorite.fideId ?? '') case final fide?
            when fide > 0 &&
                (query.isEmpty ||
                    favorite.playerName.toLowerCase().contains(query) ||
                    (known['$fide'] ?? const []).any(
                      (handle) => handle.$2.toLowerCase().contains(query),
                    )) &&
                followed.add(fide))
          ChessPlayer(
            fideid: fide,
            name: favorite.playerName,
            title: favorite.metadata['title']?.toString(),
            rating: (favorite.metadata['rating'] as num?)?.toInt(),
            country: favoriteCountryCode(favorite),
          ),
    ];
    // A kept player with no FIDE record follows them, since the ranking
    // cannot place it. Everyone else keeps their ranking slot, added or
    // not, so tapping a row never moves it.
    final custom = [
      for (final profile in profiles)
        if (profile.kind == PrepKind.favorite &&
            prepFavoriteFide(profile) == null &&
            (query.isEmpty ||
                profile.name.toLowerCase().contains(query) ||
                profile.accounts.any(
                  (a) => a.username.toLowerCase().contains(query),
                )))
          profile,
    ];
    final players = [
      ...pinned,
      for (final player in ranked.players)
        if (!followed.contains(player.fideid)) player,
    ];
    return NotificationListener<ScrollNotification>(
      onNotification: (notification) {
        if (notification.metrics.extentAfter < 600) ranking.loadMore();
        return false;
      },
      child: ListView.builder(
        keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
        physics: const AlwaysScrollableScrollPhysics(
          parent: BouncingScrollPhysics(),
        ),
        padding: EdgeInsets.only(
          bottom: MediaQuery.viewPaddingOf(context).bottom + 96.h,
        ),
        itemCount: lead + players.length + custom.length + 1,
        itemBuilder: (context, index) {
          if (index == 0) {
            return Padding(
              padding: EdgeInsets.fromLTRB(_gutter, 16.h, _gutter, 12.h),
              child: _SearchField(
                controller: _search,
                focusNode: _searchFocus,
                onChanged: () {
                  setState(() {});
                  ranking.search(_search.text);
                },
              ),
            );
          }
          // Followed players, then kept ones, then the ranking.
          final slot = index - lead;
          final ahead = slot < pinned.length
              ? 0
              : slot < pinned.length + custom.length
              ? -1
              : custom.length;
          if (ahead < 0) {
            final profile = custom[slot - pinned.length];
            return Padding(
              key: ValueKey(profile.id),
              padding: EdgeInsets.symmetric(horizontal: _gutter),
              child: PrepProfileCard(
                profile: profile,
                action: _OpponentAction(
                  onAdd: () => prepMoveFavoriteToOpponents(
                    context,
                    ref,
                    profile,
                    onAdded: widget.onAdded,
                  ),
                ),
                onTap: () {
                  HapticFeedbackService.cardTap();
                  PrepProfileScreen.open(context, profile.id);
                },
              ),
            );
          }
          if (index == lead + custom.length + players.length) {
            return _RankingFooter(state: ranked, onRetry: ranking.retry);
          }
          final player = players[slot - ahead];
          return Padding(
            key: ValueKey(player.fideid),
            padding: EdgeInsets.symmetric(horizontal: _gutter),
            child: _RankedCard(
              player: player,
              handles: known['${player.fideid}'] ?? const [],
              followed: slot < pinned.length,
              profile: byFide['${player.fideid}'],
              status: _busy?.fide == player.fideid ? _busy!.status : null,
              onTap: () => _open(player),
              onAdd: () => _add(player),
            ),
          );
        },
      ),
    );
  }
}

/// A ranked player in their ranking slot: their own profile once added,
/// otherwise ChessEver plus the Lichess and Chess.com accounts known for
/// them. Both read alike, so adding a player changes only their status and
/// the mark their row ends in.
class _RankedCard extends StatelessWidget {
  const _RankedCard({
    required this.player,
    required this.handles,
    required this.onTap,
    required this.onAdd,
    this.followed = false,
    this.profile,
    this.status,
  });
  final ChessPlayer player;

  /// The Lichess and Chess.com handles known for the player.
  final List<(PrepSource, String)> handles;

  /// Whether the reader follows this player in Favorites.
  final bool followed;
  final PrepProfile? profile;

  /// What the row reads while the player is being resolved.
  final String? status;
  final VoidCallback onTap;
  final VoidCallback onAdd;

  @override
  Widget build(BuildContext context) {
    final fide = '${player.fideid}';
    final profile = this.profile;
    return PrepProfileCard(
      profile:
          profile ??
          PrepProfile(
            id: 'preview-$fide',
            kind: PrepKind.favorite,
            name: player.name,
            createdAtMs: 0,
            accounts: [
              PrepAccount(
                source: PrepSource.chessever,
                username: player.name,
                fideId: fide,
                title: player.title,
                country: player.country,
                ratings: {
                  if (player.rating case final rating?) 'classical': rating,
                },
              ),
              for (final (source, username) in handles)
                PrepAccount(source: source, username: username),
            ],
          ),
      fideId: fide,
      name: player.name,
      preview: profile == null,
      badge: followed ? const _FollowedMark() : null,
      action: _OpponentAction(
        added: switch (profile?.kind) {
          PrepKind.opponent => 'In Profiles',
          PrepKind.mine => 'In Games',
          _ => null,
        },
        onAdd: onAdd,
      ),
      pendingSources: profile != null && prepFavoriteLacksDatabase(profile)
          ? const [PrepSource.chessever]
          : const [],
      status: status,
      onTap: onTap,
    );
  }
}

/// How a Players row ends: a + that takes the whole player to Profiles,
/// or a quiet mark once they are on a list. Both fill one slot, so a row
/// holds still as its player is added.
class _OpponentAction extends StatelessWidget {
  const _OpponentAction({required this.onAdd, this.added});

  /// Where the player already is, read out in place of the +.
  final String? added;
  final VoidCallback onAdd;

  @override
  Widget build(BuildContext context) {
    final added = this.added;
    if (added == null) {
      return CardActionButton(
        icon: Icons.add_rounded,
        tooltip: 'Add to Profiles',
        size: 22.sp,
        color: context.colors.iconPrimary,
        onPressed: onAdd,
      );
    }
    // Not a control: a tap here is the row's own, and opens the player.
    return Semantics(
      label: added,
      child: SizedBox.square(
        dimension: 44,
        child: Center(
          child: Icon(
            Icons.check_rounded,
            size: 20.sp,
            color: context.colors.textTertiary,
          ),
        ),
      ),
    );
  }
}

/// The Favorites heart on a player the reader already follows there. Not a
/// control: a tap here is the row's own.
class _FollowedMark extends StatelessWidget {
  const _FollowedMark();

  /// The heart Favorites itself draws.
  static const _heart = Color(0xFFEF4444);

  @override
  Widget build(BuildContext context) {
    return Semantics(
      label: 'In your favorites',
      child: SizedBox(
        // Narrower than a button: only the + beside it is one.
        width: 28,
        height: 44,
        child: Center(
          child: Icon(Icons.favorite, size: 18.sp, color: _heart),
        ),
      ),
    );
  }
}

class _RankingFooter extends StatelessWidget {
  const _RankingFooter({required this.state, required this.onRetry});
  final PrepRankedPlayers state;
  final VoidCallback onRetry;

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final message = state.failed
        ? 'Could not load players.'
        : !state.loading && state.players.isEmpty
        ? 'No player matches "${state.query}".'
        : null;
    if (message == null) {
      return state.loading
          ? Padding(
              padding: EdgeInsets.symmetric(vertical: 24.h),
              child: GenericLoadingWidget(size: 20.sp, centered: true),
            )
          : const SizedBox.shrink();
    }
    return Padding(
      padding: EdgeInsets.fromLTRB(_gutter, 24.h, _gutter, 0),
      child: Column(
        children: [
          Text(
            message,
            textAlign: TextAlign.center,
            style: AppTypography.textSmRegular.copyWith(
              color: colors.textSecondary,
            ),
          ),
          if (state.failed)
            TextButton(
              onPressed: onRetry,
              child: Text(
                'Retry',
                style: AppTypography.textSmBold.copyWith(
                  color: colors.textPrimary,
                ),
              ),
            ),
        ],
      ),
    );
  }
}

/// The Players search row, in X's order: the field (magnifier, words, and
/// the clear button while it holds any), then Cancel while the field has
/// the cursor or holds words. The clear button only empties the field and
/// keeps the cursor; Cancel empties it and puts the keyboard away.
class _SearchField extends StatelessWidget {
  const _SearchField({
    required this.controller,
    required this.focusNode,
    required this.onChanged,
  });

  final TextEditingController controller;
  final FocusNode focusNode;
  final VoidCallback onChanged;

  void _empty() {
    if (controller.text.isEmpty) return;
    controller.clear();
    onChanged();
  }

  void _clear() {
    _empty();
    if (!focusNode.hasFocus) focusNode.requestFocus();
  }

  void _cancel() {
    _empty();
    dismissSoftwareKeyboard(focusNode: focusNode);
  }

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final height = 40.h;
    final inset = 12.w;
    final magnifier = 18.sp;
    final field = Container(
      height: height,
      decoration: BoxDecoration(
        color: colors.textPrimary.withValues(alpha: 0.06),
        borderRadius: BorderRadius.circular(10.br),
      ),
      child: Row(
        children: [
          SizedBox(width: inset),
          Icon(
            Icons.search_rounded,
            size: magnifier,
            color: colors.iconSecondary,
          ),
          SizedBox(width: 8.w),
          Expanded(
            child: TextField(
              controller: controller,
              focusNode: focusNode,
              onChanged: (_) => onChanged(),
              style: AppTypography.textSmRegular.copyWith(
                color: colors.textPrimary,
              ),
              cursorColor: colors.accentText,
              decoration: InputDecoration(
                hintText: 'Search players',
                hintStyle: AppTypography.textSmRegular.copyWith(
                  color: colors.textSecondary,
                ),
                border: InputBorder.none,
                isDense: true,
                contentPadding: EdgeInsets.zero,
              ),
            ),
          ),
          // Part of the field: pressing it keeps the keyboard up.
          SearchClearButton(
            controller: controller,
            focusNode: focusNode,
            onTap: _clear,
          ),
          // The clear glyph's centre as far in from the end as the
          // magnifier's is from the start, so the two frame the words.
          SizedBox(
            width:
                inset +
                magnifier / 2 -
                SearchClearButton.endInset -
                SearchClearButton.glyph / 2,
          ),
        ],
      ),
    );
    // As tall as the field: Cancel's taller tap never moves the list.
    return SizedBox(
      height: height,
      child: Row(
        children: [
          Expanded(child: field),
          SearchCancelButton(
            controller: controller,
            focusNode: focusNode,
            onCancel: _cancel,
            cancelKey: const ValueKey('prep_players_search_cancel'),
            // The word at the field's own size, as X sets it.
            textStyle: AppTypography.textSmRegular,
          ),
        ],
      ),
    );
  }
}

// ------------------------------------------------------------------ states

class _EmptyState extends StatelessWidget {
  const _EmptyState({
    required this.title,
    required this.body,
    required this.sources,
    required this.actionLabel,
    required this.onAction,
    required this.onImport,
  });

  final String title;
  final String body;
  final List<PrepSource> sources;
  final String actionLabel;
  final VoidCallback onAction;

  /// Starts the tab from a PGN file instead of a username.
  final VoidCallback onImport;

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    return ListView(
      physics: const AlwaysScrollableScrollPhysics(
        parent: BouncingScrollPhysics(),
      ),
      padding: EdgeInsets.fromLTRB(
        _gutter,
        48.h,
        _gutter,
        MediaQuery.viewPaddingOf(context).bottom + 96.h,
      ),
      children: [
        Center(
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              for (final source in sources) ...[
                PrepSourceMark(source: source, size: 48.sp),
                if (source != sources.last) SizedBox(width: 12.w),
              ],
            ],
          ),
        ),
        SizedBox(height: 24.h),
        Text(
          title,
          textAlign: TextAlign.center,
          style: AppTypography.textLgBold.copyWith(color: colors.textPrimary),
        ),
        SizedBox(height: 8.h),
        Text(
          body,
          textAlign: TextAlign.center,
          style: AppTypography.textSmRegular.copyWith(
            color: colors.textSecondary,
            height: 20 / 14,
          ),
        ),
        SizedBox(height: 24.h),
        Center(
          child: _AddButton(label: actionLabel, onPressed: onAction),
        ),
        SizedBox(height: 8.h),
        Center(
          child: TextButton(
            key: const ValueKey('prep_import_empty'),
            onPressed: onImport,
            style: TextButton.styleFrom(
              foregroundColor: colors.textSecondary,
              minimumSize: const Size(44, 44),
              textStyle: AppTypography.textSmMedium,
            ),
            child: const Text('Or import a PGN'),
          ),
        ),
      ],
    );
  }
}

/// A tab's add, in the page while the tab has nothing added yet.
class _AddButton extends StatelessWidget {
  const _AddButton({required this.label, required this.onPressed});

  final String label;
  final VoidCallback onPressed;

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    return ElevatedButton.icon(
      key: const ValueKey('prep_add_empty'),
      onPressed: onPressed,
      style: ElevatedButton.styleFrom(
        backgroundColor: colors.textPrimary,
        foregroundColor: colors.textInverse,
        padding: EdgeInsets.symmetric(horizontal: 20.w, vertical: 14.h),
        minimumSize: const Size(0, 44),
        elevation: 0,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(12.br),
        ),
      ),
      icon: Icon(Icons.add_rounded, size: 18.sp),
      label: Text(label, style: AppTypography.textSmBold),
    );
  }
}

class _ListSkeleton extends StatelessWidget {
  const _ListSkeleton();

  @override
  Widget build(BuildContext context) {
    return SkeletonWidget(
      ignoreContainers: true,
      child: ListView(
        physics: const NeverScrollableScrollPhysics(),
        padding: EdgeInsets.fromLTRB(_gutter, 48.h, _gutter, 0),
        children: [
          for (var i = 0; i < 4; i++)
            Container(
              height: 76.h,
              margin: EdgeInsets.only(bottom: 10.h),
              decoration: BoxDecoration(
                color: context.colors.surfaceRecessed,
                borderRadius: BorderRadius.circular(12.br),
              ),
            ),
        ],
      ),
    );
  }
}
