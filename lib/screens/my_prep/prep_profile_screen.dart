import 'dart:async';

import 'package:chessever2/services/analytics/telemetry.dart';

import 'dart:math' as math;

import 'package:chessever2/services/in_app_messaging/surface.dart';
import 'package:chessever2/screens/my_prep/data/prep_favorites.dart';
import 'package:chessever2/screens/my_prep/models/prep_models.dart';
import 'package:chessever2/screens/my_prep/prep_access.dart';
import 'package:chessever2/screens/my_prep/prep_actions.dart';
import 'package:chessever2/screens/my_prep/providers/prep_providers.dart';
import 'package:chessever2/screens/my_prep/services/prep_analysis.dart';
import 'package:chessever2/screens/my_prep/services/prep_index.dart';
import 'package:chessever2/screens/my_prep/services/prep_repository.dart';
import 'package:chessever2/screens/my_prep/tabs/prep_games_tab.dart';
import 'package:chessever2/screens/my_prep/tabs/prep_trees_tab.dart';
import 'package:chessever2/screens/my_prep/prep_source_actions.dart'
    show prepDetachSource;
import 'package:chessever2/screens/my_prep/prep_sources_screen.dart';
import 'package:chessever2/screens/my_prep/widgets/prep_accounts_menu.dart';
import 'package:chessever2/screens/my_prep/widgets/prep_identity.dart';
import 'package:chessever2/screens/my_prep/tabs/prep_overview_tab.dart';
import 'package:chessever2/screens/my_prep/widgets/import_progress.dart';
import 'package:chessever2/screens/my_prep/widgets/prep_common.dart';
import 'package:chessever2/screens/my_prep/widgets/prep_filters.dart';
import 'package:chessever2/screens/player_profile/player_online_profile_stats.dart'
    show playerOpenedPrepProfiles;
import 'package:chessever2/screens/player_profile/player_profile_screen.dart';
import 'package:chessever2/screens/player_profile/widgets/player_profile_sources.dart';
import 'package:chessever2/services/game_tree/game_tree_service.dart';
import 'package:chessever2/services/rewarded_premium/rewarded_access_provider.dart';
import 'package:chessever2/theme/app_colors.dart';
import 'package:chessever2/theme/app_theme.dart';
import 'package:chessever2/utils/app_typography.dart';
import 'package:chessever2/utils/number_format_utils.dart';
import 'package:chessever2/utils/responsive_helper.dart';
import 'package:chessever2/widgets/app_snack.dart';
import 'package:chessever2/widgets/card_context_menu.dart';
import 'package:chessever2/widgets/generic_loading_widget.dart';
import 'package:chessever2/widgets/ink_fab.dart';
import 'package:chessever2/widgets/scroll_chrome.dart';
import 'package:chessever2/widgets/search_mode/search_mode.dart';
import 'package:chessever2/widgets/segmented_switcher.dart';
import 'package:chessever2/widgets/page_spring.dart';
import 'package:chessever2/widgets/home_top_bar.dart'
    show HomeTopBarMetrics, PageTitle;
import 'package:flutter/material.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:motor/motor.dart';

/// One prepared person: About and Games over every source together or one
/// source alone, and the source trees.
/// Index of Games among a Prep profile's tabs (About, Games, Build Tree).
const prepProfileGamesTab = 1;

class PrepProfileScreen extends ConsumerStatefulWidget {
  const PrepProfileScreen({
    super.key,
    required this.profileId,
    this.accountKey,
    this.newGames,
    this.initialTab = 0,
    this.inMyGames = false,
    this.refreshOnOpen = true,
  });

  final String profileId;

  /// My Games embeds this view and owns the empty state and route.
  final bool inMyGames;

  /// A My Space portrait opens the local profile without refreshing sources.
  final bool refreshOnOpen;

  /// Set when a "new games" push opened the profile: how many new games the
  /// push announced. The profile fetches them and says so.
  final int? newGames;

  /// The tab it opens on: About, or Games ([prepProfileGamesTab]) for a
  /// "new games" push. A tab that needs Premium or an ad asks first, as its
  /// tab does, and stays on About if the reader declines.
  final int initialTab;

  /// The source to open on alone. Without one, and for a profile with a
  /// single source, the profile opens on every source together.
  final String? accountKey;

  static Future<void> open(
    BuildContext context,
    String profileId, {
    String? accountKey,
    bool refreshOnOpen = true,
  }) {
    return Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) => PrepProfileScreen(
          profileId: profileId,
          accountKey: accountKey,
          refreshOnOpen: refreshOnOpen,
        ),
      ),
    );
  }

  @override
  ConsumerState<PrepProfileScreen> createState() => _PrepProfileScreenState();
}

class _PrepProfileScreenState extends ConsumerState<PrepProfileScreen>
    with SingleTickerProviderStateMixin {
  static const _tabs = ['About', 'Games', 'Build Tree'];

  /// The top bar and the tabs, pushed away by the pages' scrolls and back
  /// as they scroll up (X style).
  late final ScrollChromeController _chrome = ScrollChromeController(
    vsync: this,
  );

  /// Games' full-page search: the search button's glass becomes the field
  /// in the header's place, over the same list, narrowing as the reader
  /// types. Back from it clears what was typed; the filters stay, counted on
  /// the list's own line (and on the search header's Filters while it is
  /// open).
  final SearchModeController _search = SearchModeController();

  /// What Games is narrowed to, as typed: '' the moment the search closes.
  final ValueNotifier<String> _query = ValueNotifier('');

  void _onSearchMode() {
    if (mounted) setState(() {});
  }

  void _onGamesSelection() {
    if (mounted && _tab == 1 && _gamesController.selection.value != null) {
      _chrome.show();
    }
  }

  /// What each tab asks Premium or a watched ad for. Prep's About summary
  /// is free; detailed statistics and My Games stats use [_kStatistics].
  static const _tabFeatures = [null, 'prep_games', 'build_tree'];
  static const _kStatistics = 'prep_statistics';
  int _tab = 0;
  late final PageController _pages = PageController(initialPage: _tab);
  final _gamesController = PrepGamesController();
  PrepFilter _filter = const PrepFilter();
  bool _checkedFreshness = false;

  /// The sources read, or null for every source together. One source is
  /// read from its own index; several (My Games' account menu ticks them)
  /// from every source's, narrowed to theirs.
  Set<String>? _picked;
  bool _openedOnAccount = false;

  /// The accounts the profile held at the last build: one added since is
  /// said, and joins the accounts read.
  Set<String>? _knownAccounts;

  /// The one source read alone, or null for several or every source.
  String? get _account => _picked?.length == 1 ? _picked!.single : null;

  /// The games About last had statistics for, and the source they are from
  /// (empty for every source together). They stay on screen while another
  /// source's games are read, so choosing a source moves nothing.
  PrepAnalysis? _shown;
  String? _shownKey;
  Set<String>? _shownPicked;

  /// What Games last listed: the read it came from and the games it showed.
  /// While a newly chosen source's games are read they stay on screen, the
  /// same list under the Games lists' quiet line, so choosing a source never
  /// empties Games into a message, remounts it or loses its place.
  ({PrepAnalysis analysis, List<PrepGame> games})? _listed;

  /// Whether the Games tab names how many games About's choices leave. A
  /// choice on About raises it; opening Games, where they are, lowers it.
  bool _cue = false;

  /// How many games About's statistics are narrowed to.
  int _matching = 0;

  // A large account is tens of thousands of games: filter and score them
  // once per change, not on every rebuild a sync's progress line causes.
  List<PrepGame>? _filterInput;
  PrepFilter? _filterUsed;
  List<PrepGame> _filterOutput = const [];
  PrepFacets? _facets;
  PrepFilter? _statsFilter;
  PrepStats? _stats;
  String? _statsRating;

  /// What the games About last read say of each source's clocks, read once
  /// per games list: the ratings the identity falls back on.
  List<PrepGame>? _ratedFrom;
  Map<String, Map<PrepTimeControl, int>> _gameRatings = const {};

  Map<String, Map<PrepTimeControl, int>> _gameRatingsOf(List<PrepGame> games) {
    if (!identical(games, _ratedFrom)) {
      _ratedFrom = games;
      _gameRatings = prepGameRatings(games);
    }
    return _gameRatings;
  }

  /// [_filter] as About reads it, within the sources its statistics are of.
  PrepFilter? _aboutFrom;
  String? _aboutKey;
  PrepFilter _aboutFilter = const PrepFilter();

  List<PrepGame> _filtered(List<PrepGame> games) {
    if (!identical(games, _filterInput) || _filterUsed != _filter) {
      _filterInput = games;
      _filterUsed = _filter;
      _filterOutput = _filter.apply(games);
    }
    return _filterOutput;
  }

  /// About's numbers for [games] narrowed by [filter]. The games are read
  /// into columns once; a choice then only counts them again. [rating] is
  /// the file of the source whose scale the rating figures of several
  /// sources read together follow.
  PrepStats _statsOf(
    List<PrepGame> games,
    PrepFilter filter, {
    required String? rating,
  }) {
    var facets = _facets;
    if (facets == null || !identical(games, facets.games)) {
      facets = _facets = PrepFacets(games);
      _stats = null;
    }
    if (_stats == null ||
        !identical(filter, _statsFilter) ||
        _statsRating != rating) {
      _statsFilter = filter;
      _statsRating = rating;
      _stats = filter.stats(facets, ratingAccount: rating);
    }
    return _stats!;
  }

  /// [_filter] within [account], or every source's games for null: the same
  /// instance until either changes, so what is counted from it is kept.
  PrepFilter _aboutWithin(PrepProfile profile, Set<String>? picked) {
    final key = _pickedKey(picked);
    if (!identical(_aboutFrom, _filter) || _aboutKey != key) {
      _aboutFrom = _filter;
      _aboutKey = key;
      _aboutFilter = _within(_filter, profile, picked);
    }
    return _aboutFilter;
  }

  /// Names a selection of sources: '' for every source.
  static String _pickedKey(Set<String>? picked) =>
      picked == null ? '' : (picked.toList()..sort()).join('\n');

  /// Takes a choice made on About. It stays on About, which narrows to it;
  /// Games follows, and its tab says how many games that is. Narrowing is
  /// reading the statistics, so it asks for access; giving the last choice
  /// up never does.
  Future<void> _choose(PrepFilter filter) async {
    if (filter.narrows &&
        !await ensurePrepAccess(context, feature: _kStatistics)) {
      return;
    }
    if (!mounted) return;
    setState(() {
      _filter = filter;
      _cue = true;
    });
  }

  /// Opens About's statistics panels, or null once they may simply open.
  Future<bool> Function()? _unlockStatistics(bool unlocked) =>
      unlocked ? null : () => ensurePrepAccess(context, feature: _kStatistics);

  @override
  void dispose() {
    _pages.dispose();
    _search
      ..removeListener(_onSearchMode)
      ..dispose();
    _query.dispose();
    _gamesController.selection.removeListener(_onGamesSelection);
    _gamesController.dispose();
    _chrome.dispose();
    super.dispose();
  }

  /// Reads one source alone, or every source together for null. Games
  /// follows, so a source's profile shows that source's games; its other
  /// filters stay as they were.
  void _chooseAccount(PrepProfile profile, String? key) =>
      _pick(profile, key == null ? null : {key});

  /// Reads the sources [picked] (every source for null). Games follows.
  void _pick(PrepProfile profile, Set<String>? picked) {
    _picked = prepNormalizePicked(profile, picked);
    _filter = _within(_filter, profile, _picked);
  }

  /// The sources a Games filter reads, as My Games' title names them: one
  /// account, several, a site's accounts, or null for every source.
  static Set<String>? _pickedBy(PrepProfile profile, PrepFilter filter) {
    if (filter.accountKey case final key?) return {key};
    final files = filter.accountFiles;
    final source = filter.source;
    if (files == null && source == null) return null;
    return {
      for (final a in profile.accounts)
        if (files != null
            ? files.contains(PrepRepository.gamesFileName(a))
            : a.source == source)
          a.key,
    };
  }

  /// [filter] narrowed to the games of the sources [picked], or widened to
  /// every source's for null.
  static PrepFilter _within(
    PrepFilter filter,
    PrepProfile profile,
    Set<String>? picked,
  ) {
    final accounts = picked == null
        ? const <PrepAccount>[]
        : profile.accounts.where((a) => picked.contains(a.key)).toList();
    final one = accounts.length == 1 ? accounts.single : null;
    return filter.copyWith(
      source: one?.source,
      accountKey: one?.key,
      accountFile: one == null ? null : PrepRepository.gamesFileName(one),
      accountFiles: accounts.length > 1
          ? {for (final a in accounts) PrepRepository.gamesFileName(a)}
          : null,
    );
  }

  /// Accounts added to My Games since the last build: said in a snack, and
  /// read with the others when only some are read, so a new one is never
  /// left out of sight.
  void _noticeAdded(PrepProfile profile) {
    final keys = {for (final a in profile.accounts) a.key};
    final known = _knownAccounts;
    _knownAccounts = keys;
    if (known == null) return;
    final added = [
      for (final a in prepAccountsInOrder(profile))
        if (!known.contains(a.key)) a,
    ];
    if (added.isEmpty) return;
    if (_picked case final picked?) {
      _pick(profile, {...picked, for (final a in added) a.key});
    }
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      final first = added.first;
      showAppSnack(
        context,
        added.length == 1
            ? '${prepAccountName(first)} (${first.source.label}) added. '
                  'Downloading its games.'
            : '${added.length} ${prepSourceNoun(profile, plural: true)} '
                  'added. Downloading their games.',
        tone: AppSnackTone.success,
      );
    });
  }

  @override
  void initState() {
    super.initState();
    _search.addListener(_onSearchMode);
    _gamesController.selection.addListener(_onGamesSelection);
    final wanted = widget.initialTab.clamp(0, _tabs.length - 1);
    if (wanted == 0) return;
    // A FIDE profile opens as the player's own profile, whose Games tab
    // asks for access itself; this hidden one must not ask too.
    final profile = ref.read(prepProfileProvider(widget.profileId));
    if (_handOffFideId(profile) != null || _usesSharedAccountProfile(profile)) {
      return;
    }
    if (_tabFeatures[wanted] == null || hasPrepAccess(ref)) {
      _tab = wanted;
      return;
    }
    // Without access, opening on a gated tab asks the way its tab does.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) unawaited(_select(wanted));
    });
  }

  /// Whether this route shows the profile as the shared player profile,
  /// decided the first time the profile is read and kept for the route's
  /// life: adding or removing a source while it is open must not swap the
  /// screen (and lose its tab, pool and snack) under the reader.
  bool? _sharedAccountProfile;

  bool _usesSharedAccountProfile(PrepProfile? profile) {
    if (profile == null) return _sharedAccountProfile ?? false;
    return _sharedAccountProfile ??=
        widget.inMyGames ||
        ((int.tryParse(profile.fideId ?? '') ?? 0) <= 0 &&
            (profile.accounts.any(
                  (source) => source.source == PrepSource.manual,
                ) ||
                (profile.accounts.length == 1 &&
                    profile.accounts.single.source.online)));
  }

  /// The FIDE id under which [profile] opens as the player's own profile,
  /// or null when it opens here. Build Tree stays here.
  int? _handOffFideId(PrepProfile? profile) {
    final id = int.tryParse(profile?.fideId ?? '');
    return id != null && id > 0 && widget.initialTab != 2 ? id : null;
  }

  /// `prep_about`, `prep_games`, `prep_build_tree` as the visible screen.
  DateTime? _tabTappedAt;

  void _logTab(int index, String method) {
    if (index < 0 || index >= _tabs.length) return;
    // A tap springs the pager through the pages between; not swipes.
    if (method == 'tap') {
      _tabTappedAt = DateTime.now();
    } else if (_tabTappedAt != null &&
        DateTime.now().difference(_tabTappedAt!) <
            const Duration(milliseconds: 900)) {
      return;
    }
    final tab = _tabs[index].toLowerCase().replaceAll(' ', '_');
    Telemetry.screenTab(context, 'prep_$tab', method: method);
  }

  void _pageChanged(int index) {
    if (index == _tab) return;
    _logTab(index, 'swipe');
    _chrome.show();
    setState(() {
      _tab = index;
      if (index == 1) _cue = false;
    });
  }

  Future<void> _select(int index) async {
    if (index == _tab && !_pages.headsElsewhere(index)) {
      // Games tapped again takes its list back to the top: with the search
      // in the header the list keeps no up arrow of its own.
      if (index == 1) _gamesController.scrollToTop();
      return;
    }
    final feature = _tabFeatures[index];
    if (feature != null && !hasPrepAccess(ref)) {
      // The tabs stay on the current one while access is asked for.
      setState(() {});
      if (!await ensurePrepAccess(context, feature: feature)) return;
      if (!mounted) return;
    }
    setState(() {
      _tab = index;
      if (index == 1) _cue = false;
    });
    _logTab(index, 'tap');
    // Another tab opens with its header in place.
    _chrome.show();
    _pages.springTo(index, context: context);
  }

  /// Opening a profile brings stale games and the sources' details up to
  /// date in the background.
  void _checkFreshness(PrepProfile profile) {
    if (_checkedFreshness || !widget.refreshOnOpen) return;
    _checkedFreshness = true;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      // Ratings, titles and photos as the sources have them today.
      prepReadDetails(ref, profile);
      final added = widget.newGames;
      if (added == null || added < 1) {
        ref.read(prepSyncProvider.notifier).refreshStale([profile]);
        return;
      }
      showAppSnack(
        context,
        added == 1
            ? '${profile.name} played 1 new game.'
            : '${profile.name} played $added new games.',
      );
      unawaited(_fetchNewGames(profile));
    });
  }

  /// The push's games are newer than a daily freshness rule would fetch:
  /// every downloaded online source checks now, one after another.
  Future<void> _fetchNewGames(PrepProfile profile) async {
    final sync = ref.read(prepSyncProvider.notifier);
    for (final account in profile.accounts) {
      if (!account.source.online || account.lastSyncAtMs == null) continue;
      if (!mounted) return;
      await sync.syncAccount(profile.id, account, background: true);
    }
  }

  /// [filter] is About's own. While another source's games are read there
  /// is nothing yet to choose among, so the ratings wait as the statistics
  /// do.
  Widget _identity(
    PrepProfile profile,
    PrepFilter filter, {
    required bool waiting,
    required bool statsLocked,
  }) => PrepIdentity(
    profile: profile,
    accountKey: _account,
    gameRatings: _gameRatingsOf(_shown?.games ?? const []),
    fideId: kPrepFavorites
        .where((f) => f.id == profile.favoriteId)
        .firstOrNull
        ?.fideId,
    chosen: filter.speed,
    onRating: waiting || statsLocked
        ? null
        : (speed) => _choose(filter.toggleSpeed(speed)),
  );

  /// About for the source being read. Its identity and heading are there in
  /// every state, and statistics give way only to other statistics: while a
  /// newly chosen source's games are read, the ones on screen wait faint
  /// under a heading that says so.
  Widget _about(
    PrepProfile profile,
    PrepAccount? account,
    AutoDisposeFutureProvider<PrepAnalysis> provider,
    int? indexing, {
    required bool unlocked,
  }) {
    final analysis = ref.watch(provider);
    // A refresh keeps what it had on screen; only a first read waits.
    final reading =
        analysis.isLoading && !analysis.isRefreshing && !analysis.isReloading;
    final failed = !reading && analysis.hasError;
    final fresh = reading || failed ? null : analysis.requireValue;
    var arriving = false;
    if (fresh != null && fresh.games.isNotEmpty) {
      final key = _pickedKey(_picked);
      arriving = _shown != null && _shownKey != key;
      _shown = fresh;
      _shownKey = key;
      _shownPicked = _picked;
    } else if (!reading) {
      // Nothing to show, or a failure: neither is kept for the next source.
      _shown = null;
      _shownKey = null;
      _shownPicked = null;
    }
    final shown = _shown;
    final stale = reading && shown != null;
    // Read together, the sources' rating figures follow the one whose
    // ratings head the page: the database player's, else the first source's.
    final main = profile.databaseAccount ?? profile.accounts.firstOrNull;
    final progress = indexing == null
        ? 'Reading games…'
        : 'Indexing games · $indexing%';
    // What About narrows to stays within the source its statistics are
    // from, and so does what Games then lists.
    final filter = _aboutWithin(
      profile,
      _shown == null ? _picked : _shownPicked,
    );
    final statsLocked = profile.kind == PrepKind.mine && !unlocked;
    final stats = shown == null || statsLocked
        ? null
        : _statsOf(
            shown.games,
            filter,
            rating: main == null ? null : PrepRepository.gamesFileName(main),
          );
    _matching = stats?.matching ?? 0;
    final message = reading
        ? Padding(
            padding: EdgeInsets.symmetric(vertical: 24.h),
            child: PrepMessage(
              title: progress,
              body: 'Your downloaded games are being indexed.',
              busy: true,
            ),
          )
        : failed
        ? PrepMessage(
            title: 'Could not read these games',
            body: 'Try reading the downloaded games again.',
            actionLabel: 'Retry',
            onAction: () => ref.invalidate(provider),
          )
        : shown == null
        ? Padding(
            padding: EdgeInsets.only(top: 24.h),
            child: _NoGames(profile: profile, account: account),
          )
        : null;
    return PrepOverviewTab(
      profile: profile,
      stats: stats,
      total: shown?.games.length,
      stale: stale,
      arriving: arriving,
      filter: filter,
      header: _identity(
        profile,
        filter,
        waiting: stale,
        statsLocked: statsLocked,
      ),
      // With one source there is nothing to switch, so only statistics
      // carry a heading.
      heading: shown == null && profile.accounts.length < 2
          ? null
          : PrepPerformanceHeader(
              profile: profile,
              accountKey: _account,
              progress: stale ? progress : null,
              summary: prepPickedSummary(profile, _picked),
              // Every profile picks its sources from the tabs under its
              // page tabs; About holds no switch of its own.
              onSources: () => PrepSourcesScreen.open(context, profile.id),
            ),
      message: statsLocked
          ? Column(
              children: [
                TextButton.icon(
                  icon: const Icon(Icons.lock_outline_rounded),
                  label: const Text('Stats · Premium'),
                  onPressed: () =>
                      ensurePrepAccess(context, feature: _kStatistics),
                ),
                ?message,
              ],
            )
          : message,
      onSources: () => PrepSourcesScreen.open(context, profile.id),
      onFilterChanged: _choose,
      onUnlockDetails: _unlockStatistics(unlocked),
    );
  }

  @override
  Widget build(BuildContext context) {
    inAppMessageRoutes.identify(
      context,
      widget.inMyGames ? 'my_games' : 'prep',
    );
    final profile = ref.watch(prepProfileProvider(widget.profileId));
    if (profile == null) {
      if (ref.watch(prepProfilesProvider.select((s) => s.isLoading))) {
        return Scaffold(
          backgroundColor: context.colors.background,
          body: const Center(child: CircularProgressIndicator()),
        );
      }
      // Removed from its own menu: leave once this frame settles.
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted && !widget.inMyGames && Navigator.of(context).canPop()) {
          Navigator.of(context).pop();
        }
      });
      return Scaffold(backgroundColor: context.colors.background);
    }
    final fideId = _handOffFideId(profile);
    if (_usesSharedAccountProfile(profile)) {
      _checkFreshness(profile);
      return PlayerProfileScreen(
        key: ValueKey('online-prep-${profile.id}'),
        playerName: profile.name,
        title: profile.title,
        federation: profile.country,
        onlinePrepProfileId: profile.id,
        initialTab: widget.initialTab == prepProfileGamesTab
            ? PlayerProfileTab.games
            : PlayerProfileTab.about,
        initialGamePool: widget.accountKey,
        openPrepTreeInitially: widget.initialTab == 2,
      );
    }
    if (fideId != null) {
      // Ratings, photos and stale games as opening a Prep profile always
      // brought them; the unified profile reads this profile's sources.
      _checkFreshness(profile);
      playerOpenedPrepProfiles[fideId] = profile.id;
      final gamesShortcut = widget.initialTab == prepProfileGamesTab;
      final downloaded = profile.accounts.where((a) => a.gameCount > 0);
      return PlayerProfileScreen(
        fideId: fideId,
        playerName: profile.name,
        initialTab: gamesShortcut ? PlayerProfileTab.games : null,
        initialGamePool:
            widget.accountKey ??
            (gamesShortcut
                ? downloaded.length > 1
                      ? profileCombinedSource
                      : downloaded.firstOrNull?.key
                : null),
      );
    }
    _checkFreshness(profile);
    _noticeAdded(profile);
    if (!_openedOnAccount) {
      _openedOnAccount = true;
      _chooseAccount(profile, widget.accountKey);
    }
    if (_filter.accountKey != null &&
        !profile.accounts.any((a) => a.key == _filter.accountKey)) {
      _filter = _filter.copyWith(
        accountKey: null,
        accountFile: null,
        source: null,
      );
    } else if (_filter.source != null &&
        !profile.accounts.any((a) => a.source == _filter.source)) {
      _filter = _filter.copyWith(source: null);
    }
    // A detached source, or the last one left, reads as every source again;
    // several read go on without one that was detached.
    final picked = prepNormalizePicked(profile, _picked);
    if (_pickedKey(picked) != _pickedKey(_picked)) _pick(profile, picked);
    final account = profile.accounts
        .where((a) => a.key == _account)
        .firstOrNull;
    AutoDisposeFutureProvider<PrepAnalysis> analysisOf(String? accountKey) =>
        accountKey == null
        ? prepAnalysisProvider(profile.id)
        : prepSourceAnalysisProvider((
            profileId: profile.id,
            accountKey: accountKey,
          ));
    // A source's own index reports its progress under its own scope.
    int? indexingOf(String? accountKey) {
      final source = profile.accounts
          .where((a) => a.key == accountKey)
          .firstOrNull;
      final scope = source == null
          ? profile.id
          : PrepIndex.accountScope(profile.id, source);
      return ref.watch(gameTreeStatusProvider.select((s) => s[scope]?.percent));
    }

    final analysisProvider = analysisOf(_filter.accountKey);
    final analysis = ref.watch(analysisProvider);
    final indexing = indexingOf(_filter.accountKey);
    final games = analysis.valueOrNull?.games ?? const <PrepGame>[];
    final unlocked = ref.watch(premiumAccessProvider);
    final labelGamesPremium = profile.kind == PrepKind.mine && !unlocked;
    // Built first: the Games tab names what About's choices come to.
    final about = _about(
      profile,
      account,
      analysisOf(account?.key),
      indexingOf(account?.key),
      unlocked: unlocked,
    );
    final cue = _cue && _tab != 1 && _filter.narrows && _matching > 0
        ? _matching
        : null;

    // A newly chosen source's games are being read for the first time (a
    // read the page has never had, not a refresh): Games keeps the list it
    // showed until they land.
    final held = analysis.isLoading && !analysis.hasValue && !analysis.hasError
        ? _listed
        : null;
    // Games lists the downloaded games (not a message): it has a search.
    final gamesListed =
        held != null ||
        (analysis.hasValue &&
            !analysis.hasError &&
            (games.isNotEmpty || _filter.isActive));
    // The games gave way to a message (a read failed, the last game
    // went): the search goes with them, back to the page. A source still
    // being read keeps it: its games are on their way.
    final gamesGone =
        analysis.hasError ||
        (analysis.hasValue && games.isEmpty && !_filter.isActive);
    if (_search.isSearching && (_tab != 1 || gamesGone)) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) _search.close();
      });
    }

    final bars = SizedBox(
      width: double.infinity,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          _TopBar(
            profile: profile,
            // On Games the menu also acts on the games it shows; their
            // count, filters and layout are on the list's own line.
            games: _tab == 1 ? _gamesController : null,
            onSources: () => PrepSourcesScreen.open(context, profile.id),
          ),
          SizedBox(height: 8.h),
          Padding(
            padding: EdgeInsets.symmetric(
              horizontal: ResponsiveHelper.adaptive(
                phone: 20.sp,
                tablet: 32.sp,
              ),
            ),
            child: SegmentedSwitcher(
              dotScope: 'prep_profile.tab',
              height: prepSegmentHeight(context, wrapLabels: true),
              backgroundColor: context.colors.popup,
              selectedBackgroundColor: context.colors.popup,
              options: _tabs,
              optionLabels: [
                for (final (i, tab) in _tabs.indexed)
                  Text(
                    i == prepProfileGamesTab && labelGamesPremium
                        ? '$tab · Premium'
                        : i == prepProfileGamesTab && cue != null
                        ? '$tab ${formatCompactCount(cue)}'
                        : tab,
                    maxLines: 2,
                    textAlign: TextAlign.center,
                  ),
              ],
              initialSelection: _tab,
              currentSelection: _tab,
              onSelectionChanged: _select,
              notifyOnReselect: true,
            ),
          ),
          // The sources, as a player's profile switches them: All, each
          // source's mark, then Add.
          if (profile.accounts.isNotEmpty) ...[
            SizedBox(height: 8.h),
            // The page tabs' gutter, so both switches start and end on
            // the same edges.
            Padding(
              padding: EdgeInsets.symmetric(
                horizontal: ResponsiveHelper.adaptive(
                  phone: 20.sp,
                  tablet: 32.sp,
                ),
              ),
              child: _SourceTabs(
                profile: profile,
                account: _account,
                onSelect: (key) => setState(() => _chooseAccount(profile, key)),
              ),
            ),
          ],
          SizedBox(height: SearchHeaderMetrics.bottomGap),
        ],
      ),
    );
    // The list's board view and Filters, as every Games search header ends;
    // its line under the header keeps the count.
    final search = SearchModeHeader(
      hintText: 'Search games',
      textFieldKey: const ValueKey('prep_games_search'),
      closeKey: const ValueKey('prep_search_close'),
      trailing: [
        PrepGamesSearchControls(
          filterCount: _filter.activeCount,
          games: _gamesController,
        ),
      ],
    );

    // The one Games list, whichever read it shows: the same widget in every
    // state that lists games, so its folds and place survive a source
    // switch. [shown] is the list still on screen while another read runs;
    // without it the list is the read's own games, filtered. Listed when
    // Games is built, not for every choice made on About before it is
    // opened.
    Widget gamesList(
      PrepAnalysis data, {
      ({PrepAnalysis analysis, List<PrepGame> games})? shown,
    }) => Builder(
      builder: (context) {
        final listed = shown ?? (analysis: data, games: _filtered(data.games));
        _listed = listed;
        return PrepGamesTab(
          profile: profile,
          analysis: listed.analysis,
          games: listed.games,
          filter: _filter,
          controller: _gamesController,
          busy: shown != null || analysis.isLoading,
          selectionInHeader: !_search.isSearching,
          // Typed in the search header.
          search: _query,
          onClearSearch: _search.text.clear,
          onFilterChanged: (f) => setState(() {
            _filter = f;
            // The source tabs name the sources read: a source chosen in
            // Games' filters is read on About and Build Tree too.
            _pick(profile, _pickedBy(profile, f));
          }),
        );
      },
    );
    final Widget gamesPage = held != null
        ? gamesList(held.analysis, shown: held)
        : analysis.when(
            skipLoadingOnReload: true,
            loading: () => PrepMessage(
              title: indexing == null
                  ? 'Reading games…'
                  : 'Indexing games · $indexing%',
              body: 'Your downloaded games are being indexed.',
              busy: true,
            ),
            error: (_, _) {
              // Nothing is kept for the next read once a read fails.
              _listed = null;
              return PrepMessage(
                title: 'Could not read games',
                body: 'Try reading the downloaded games again.',
                actionLabel: 'Retry',
                onAction: () => ref.invalidate(analysisProvider),
              );
            },
            data: (data) {
              if (data.games.isEmpty && !_filter.isActive) {
                _listed = null;
                return _NoGames(profile: profile);
              }
              return gamesList(data);
            },
          );

    return SearchModeHost(
      controller: _search,
      chrome: _chrome,
      // The list narrows on the phone as each letter is typed.
      debounce: Duration.zero,
      onChanged: (query) => _query.value = query,
      child: Scaffold(
        backgroundColor: context.colors.background,
        // Kept while searching: the search's glass flies back into it.
        floatingActionButton: SlidingFabs(
          controller: _chrome,
          child: _tab == 1 && (gamesListed || _search.isSearching)
              // The list has no line of its own, so the button counts the
              // filters on; while searching the search header's Filters
              // count them.
              ? InkFabStack(
                  children: [
                    SearchInkFab(
                      key: const ValueKey('prep_search_fab'),
                      label: 'Search games',
                      badgeCount: _filter.activeCount,
                    ),
                  ],
                )
              : const SizedBox.shrink(),
        ),
        body: Center(
          child: ConstrainedBox(
            constraints: BoxConstraints(
              maxWidth: ResponsiveHelper.contentMaxWidth,
            ),
            child: Column(
              children: [
                CollapsingChrome(
                  controller: _chrome,
                  statusInset: MediaQuery.viewPaddingOf(context).top + 4.h,
                  // The filter line over the pages' top edge marks the list
                  // at any depth, so it never goes under the clock.
                  foldsInset: !_filter.narrows,
                  child: SearchModeHeaderSlot(header: bars, search: search),
                ),
                // The download, above the games and never over them
                // (contract 5.1): the list fills in as sources land.
                ImportJobPanel(
                  profileId: profile.id,
                  padding: EdgeInsets.fromLTRB(
                    ResponsiveHelper.adaptive(phone: 16.sp, tablet: 32.sp),
                    4.h,
                    ResponsiveHelper.adaptive(phone: 16.sp, tablet: 32.sp),
                    8.h,
                  ),
                  onOptions: (_) => PrepSourcesScreen.open(context, profile.id),
                ),
                Expanded(
                  child: ScrollChromeRegion(
                    controller: _chrome,
                    child: Stack(
                      children: [
                        ListenableBuilder(
                          listenable: _search,
                          builder: (context, _) => PagesAtRest(
                            controller: _pages,
                            onRest: _pageChanged,
                            child: PageView(
                              controller: _pages,
                              // Without access the tabs ask before Games or
                              // Build Tree opens, so a swipe cannot slide one
                              // in; searching holds Games, whose search it is.
                              physics: _search.pagePhysics(
                                unlocked
                                    ? null
                                    : const NeverScrollableScrollPhysics(),
                              ),
                              onPageChanged: _pageChanged,
                              children: [
                                about,
                                gamesPage,
                                PrepTreesTab(
                                  profile: profile,
                                  // The sources the source tabs read.
                                  picked: prepNormalizePicked(profile, _picked),
                                  onSources: () =>
                                      PrepSourcesScreen.open(context, profile.id),
                                ),
                              ],
                            ),
                          ),
                        ),
                        // Over the pages' top edge, so it takes no room of
                        // its own under the tabs.
                        // While Games holds its list for another source's
                        // read, the quiet line in its place says so instead.
                        Positioned(
                          top: 0,
                          left: 0,
                          right: 0,
                          child: _FilterLine(
                            active:
                                _filter.narrows && (held == null || _tab != 1),
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// The line a player's profile draws under its tabs while a filter is on.
class _FilterLine extends StatelessWidget {
  const _FilterLine({required this.active});
  final bool active;

  @override
  Widget build(BuildContext context) => IgnorePointer(
    child: ExcludeSemantics(
      child: RepaintBoundary(
        child: SizedBox(
          height: 2.h,
          child: SingleMotionBuilder(
            motion: const CupertinoMotion.snappy(),
            value: active ? 1.0 : 0.0,
            active: !MediaQuery.disableAnimationsOf(context),
            builder: (context, shown, _) {
              if (shown < 0.01) return const SizedBox.shrink();
              final t = shown.clamp(0.0, 1.0);
              return Align(
                alignment: Alignment.topCenter,
                child: Container(
                  height: 2.h * t,
                  decoration: BoxDecoration(
                    gradient: LinearGradient(
                      colors: [
                        kPrimaryColor.withValues(alpha: 0.0),
                        kPrimaryColor.withValues(alpha: 0.8 * t),
                        kPrimaryColor.withValues(alpha: 0.8 * t),
                        kPrimaryColor.withValues(alpha: 0.0),
                      ],
                      stops: const [0.0, 0.2, 0.8, 1.0],
                    ),
                  ),
                ),
              );
            },
          ),
        ),
      ),
    ),
  );
}

/// A profile's sources under its page tabs, the switch a player's profile
/// has: All (with two or more), each source's mark, then Add.
class _SourceTabs extends ConsumerWidget {
  const _SourceTabs({
    required this.profile,
    required this.account,
    required this.onSelect,
  });

  final PrepProfile profile;

  /// The one source read alone, or null for every source.
  final String? account;
  final ValueChanged<String?> onSelect;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final accounts = prepAccountsInOrder(profile);
    final entries = <PrepAccount?>[if (accounts.length > 1) null, ...accounts];
    // The full source for its tooltip and a screen reader; a name only picks
    // the badge of an account whose mark another one shares.
    String label(PrepAccount? a) => a == null
        ? 'All ${prepSourceNoun(profile, plural: true)}'
        : prepSourceSpoken(a);

    final found = entries.indexWhere((a) => a?.key == account);
    return PrepSourceTabs(
      tabs: [for (final a in entries) (source: a?.source, label: label(a))],
      names: [
        for (final a in entries)
          a == null || a.source == PrepSource.chessever
              ? null
              : prepAccountName(a),
      ],
      current: found < 0 ? 0 : found,
      onSelect: (index) => onSelect(entries[index]?.key),
      addLabel: profile.kind == PrepKind.mine ? 'Add account' : 'Add source',
      onAdd: () => prepAddAccountTo(context, ref, profile),
      // My Games' sources are the reader's own: a hold detaches one, as
      // Manage sources does. A Prep player's offers no hold.
      onRemove: profile.kind != PrepKind.mine
          ? null
          : (index) {
              final held = entries[index];
              if (held == null) return null;
              return () async {
                final removed = await prepDetachSource(
                  context,
                  ref,
                  profile,
                  held,
                );
                if (removed && account == held.key) onSelect(null);
              };
            },
    );
  }
}

class _TopBar extends ConsumerWidget {
  const _TopBar({required this.profile, required this.onSources, this.games});
  final PrepProfile profile;
  final VoidCallback onSources;
  final PrepGamesController? games;

  /// Square target for the overflow menu.
  static const double _menuTarget = 44;

  /// The flag, the title in its accent and the name, as one line.
  Widget _identity(BuildContext context, AppColors colors) => Row(
    mainAxisSize: MainAxisSize.min,
    children: [
      PrepFlag(country: profile.country),
      Flexible(
        child: Text.rich(
          TextSpan(
            children: [
              if (profile.title case final title?)
                TextSpan(
                  text: '$title ',
                  style: PageTitle.style(context)
                      .copyWith(color: colors.titleAccent),
                ),
              TextSpan(text: profile.name, style: PageTitle.style(context)),
            ],
          ),
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
        ),
      ),
    ],
  );

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final controller = games;
    if (controller == null) return _normalBar(context, ref);
    return ValueListenableBuilder(
      valueListenable: controller.selection,
      builder: (context, state, _) {
        if (state == null) return _normalBar(context, ref);
        return Padding(
          padding: EdgeInsets.symmetric(
            horizontal: SearchHeaderMetrics.leadingInset,
          ),
          child: controller.selectionBar(state),
        );
      },
    );
  }

  Widget _normalBar(BuildContext context, WidgetRef ref) {
    final colors = context.colors;
    // The menu's glyph ends on the gutter, as a search header's last glyph
    // does; the chevron sits where the search header's does.
    final end = math.max(
      0.0,
      SearchHeaderMetrics.gutter - SearchHeaderMetrics.trailingReach,
    );
    final ends = end + _menuTarget;
    final starts =
        SearchHeaderMetrics.leadingInset + SearchHeaderMetrics.backTarget;
    return Padding(
      padding: EdgeInsetsDirectional.only(
        start: SearchHeaderMetrics.leadingInset,
        end: end,
      ),
      child: Row(
        children: [
          const PageBackButton(),
          // Balances the menu on the right, so the name stays centred on
          // the screen.
          SizedBox(width: math.max(0.0, ends - starts)),
          // Named as every pushed page is ([PageTitle]): the one title
          // voice, a heading, its words growing no further than the bar's.
          // My Games is every account the reader adds, so it is named as
          // itself; a Prep player by their flag, title and name.
          Expanded(
            child: Center(
              child: MediaQuery.withClampedTextScaling(
                maxScaleFactor: HomeTopBarMetrics.maxTextScale,
                child: Semantics(
                  header: true,
                  child: profile.kind == PrepKind.mine
                      ? Text(
                          PrepAccountsTitle.title,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: PageTitle.style(context),
                        )
                      : _identity(context, colors),
                ),
              ),
            ),
          ),
          CardMoreButton(
            vertical: true,
            color: colors.iconPrimary,
            actions: (_) => prepProfileOverflowMenu(
              context,
              ref,
              profile,
              games: games,
              onSources: onSources,
              // The bar holds no star, so the profile's star is here.
              star: prepStarMenuAction(context, profile),
            ),
          ),
        ],
      ),
    );
  }
}

class _NoGames extends ConsumerWidget {
  const _NoGames({required this.profile, this.account});
  final PrepProfile profile;

  /// The one source being read, when it is not all of them.
  final PrepAccount? account;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final accounts = account == null ? profile.accounts : [account!];
    final syncing = ref.watch(
      prepSyncProvider.select((s) => accounts.any((a) => s.containsKey(a.key))),
    );
    final error = accounts.map((a) => a.error).whereType<String>().firstOrNull;
    if (syncing) {
      return const PrepMessage(
        title: 'Downloading games',
        body:
            'The first download of a large account can take a few minutes. '
            'You can leave this screen; it keeps going.',
        busy: true,
      );
    }
    return PrepMessage(
      title: error == null ? 'No games yet' : 'Download failed',
      body:
          error ??
          (profile.accounts.isEmpty
              ? 'Start with ChessEver, Lichess or Chess.com. Add the other sources whenever you like.'
              : 'Download games from your sources, or choose a longer period in download options.'),
      actionLabel: 'Manage sources',
      onAction: () => PrepSourcesScreen.open(context, profile.id),
    );
  }
}

/// A centred message for empty, loading and failed states.
class PrepMessage extends StatelessWidget {
  const PrepMessage({
    super.key,
    required this.title,
    required this.body,
    this.busy = false,
    this.actionLabel,
    this.onAction,
  });

  final String title;
  final String body;
  final bool busy;
  final String? actionLabel;
  final VoidCallback? onAction;

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    return Center(
      child: Padding(
        padding: EdgeInsets.symmetric(horizontal: 32.w),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            if (busy) ...[
              GenericLoadingWidget(size: 32.w),
              SizedBox(height: 16.h),
            ],
            Text(
              title,
              textAlign: TextAlign.center,
              style: AppTypography.textMdBold.copyWith(
                color: colors.textPrimary,
                fontFeatures: busy
                    ? const [FontFeature.tabularFigures()]
                    : null,
              ),
            ),
            SizedBox(height: 6.h),
            Text(
              body,
              textAlign: TextAlign.center,
              style: AppTypography.textSmRegular.copyWith(
                color: colors.textSecondary,
                height: 20 / 14,
              ),
            ),
            if (actionLabel != null) ...[
              SizedBox(height: 16.h),
              TextButton(
                onPressed: onAction,
                child: Text(
                  actionLabel!,
                  style: AppTypography.textSmBold.copyWith(
                    color: colors.accentText,
                  ),
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }
}
