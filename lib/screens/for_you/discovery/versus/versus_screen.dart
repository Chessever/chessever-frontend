import 'dart:async';

import 'package:chessever2/screens/collections/event_view_shell.dart';
import 'package:chessever2/screens/for_you/discovery/versus/versus_matchup.dart';
import 'package:chessever2/screens/for_you/discovery/versus/versus_models.dart';
import 'package:chessever2/screens/for_you/discovery/versus/versus_pickers.dart';
import 'package:chessever2/screens/for_you/discovery/versus/versus_provider.dart';
import 'package:chessever2/screens/for_you/discovery/widgets/discovery_common.dart';
import 'package:chessever2/screens/for_you/discovery/widgets/discovery_game_cards.dart';
import 'package:chessever2/screens/for_you/discovery/models/discovery_models.dart'
    show discoveryShortEventName;
import 'package:chessever2/screens/tour_detail/games_tour/models/games_tour_model.dart';
import 'package:chessever2/screens/tour_detail/games_tour/providers/games_list_view_mode_provider.dart';
import 'package:chessever2/screens/tour_detail/games_tour/widgets/game_card_wrapper/live_game_card_provider.dart'
    show liveBatchKeysForGames;
import 'package:chessever2/services/rewarded_premium/rewarded_access_provider.dart';
import 'package:chessever2/widgets/paywall/premium_paywall_sheet.dart';
import 'package:chessever2/widgets/time_control_glyph.dart';
import 'package:chessever2/theme/app_colors.dart';
import 'package:chessever2/utils/haptic_feedback_service.dart';
import 'package:chessever2/utils/responsive_helper.dart';
import 'package:chessever2/utils/scroll_cache.dart';
import 'package:chessever2/widgets/alert_dialog/alert_modal.dart'
    show showSmoothConfirmDialog;
import 'package:chessever2/widgets/hub_tile.dart' show hubGutter;
import 'package:chessever2/widgets/ink_fab.dart' show InkFab;
import 'package:chessever2/widgets/quick_list_toggles.dart';
import 'package:chessever2/widgets/game_filter/game_filter_dialog.dart';
import 'package:chessever2/widgets/game_filter/game_filter_model.dart';
import 'package:chessever2/widgets/search_mode/search_mode.dart';
import 'package:flutter/material.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Head to Head (Versus in code): the score of two players, with the games
/// behind that score listed below it.
class VersusScreen extends ConsumerStatefulWidget {
  const VersusScreen({super.key, this.featured});

  /// Discovery's matchup of the day. Its score is free for everyone; any
  /// other pair, and opening a game, stay Premium.
  final VersusPair? featured;

  /// Opens on [featured] already picked, or on two empty sides.
  static Future<void> open(BuildContext context, {VersusPair? featured}) {
    HapticFeedbackService.cardTap();
    return Navigator.of(
      context,
    ).push(MaterialPageRoute<void>(builder: (_) => page(featured: featured)));
  }

  /// The page with a matchup, filters and search of its own, so every visit
  /// starts clean: one opened while the last is still sliding away, or from
  /// a link over a Head to Head already open, shares nothing with it.
  static Widget page({VersusPair? featured}) => ProviderScope(
    overrides: [
      versusSideProvider(0).overrideWith((ref) => featured?.a),
      versusSideProvider(1).overrideWith((ref) => featured?.b),
      versusFilterProvider.overrideWith((ref) => GameFilter()),
      versusQueryProvider.overrideWith((ref) => ''),
    ],
    child: VersusScreen(featured: featured),
  );

  @override
  ConsumerState<VersusScreen> createState() => _VersusScreenState();
}

class _VersusScreenState extends ConsumerState<VersusScreen> {
  /// The app's one search mode, as on an event's Games tab: the floating
  /// button's glass becomes the field in the header's place, over the same
  /// tab, narrowing the score and the games as the reader types.
  final SearchModeController _search = SearchModeController();

  /// The Reset question is up: a second tap does not ask it twice.
  bool _confirmingReset = false;

  @override
  void dispose() {
    _search.dispose();
    super.dispose();
  }

  Future<void> _showFilters() async {
    if (_search.isSearching) _search.focusNode.unfocus();
    HapticFeedbackService.buttonPress();
    final result = await showGameFilterDialog(
      context: context,
      currentFilter: ref.read(versusFilterProvider),
      // Every Versus game is finished or on a board of its own; Color and
      // Format read from the left side, Opening and Year narrow the rest.
      // Chess960 is left out until it is added here or on the card.
      showLiveFilter: false,
      showLevelFilter: false,
      showOpeningFilter: true,
      showChess960Filter: true,
    );
    if (result == null || !mounted) return;
    ref.read(versusFilterProvider.notifier).state = result;
  }

  /// Asks first, then goes back to two empty sides, with nothing filtered or
  /// searched. Discovery's matchup goes too: it only fills the sides as the
  /// page opens. Anything but a yes leaves the page as it was.
  Future<void> _reset() async {
    if (_confirmingReset) return;
    _confirmingReset = true;
    final bool? confirmed;
    try {
      confirmed = await showSmoothConfirmDialog(
        context: context,
        title: 'Reset Head to Head?',
        message: 'This clears both players, your filters and your search.',
        confirmText: 'Reset',
        isDangerous: true,
      );
    } finally {
      _confirmingReset = false;
    }
    if (confirmed != true || !mounted) return;
    _search.close();
    for (final slot in const [0, 1]) {
      ref.read(versusSideProvider(slot).notifier).state = null;
    }
    ref.read(versusFilterProvider.notifier).state = GameFilter();
    ref.read(versusQueryProvider.notifier).state = '';
  }

  @override
  Widget build(BuildContext context) {
    // The frame around the matchup shows a badge and the Reset button, so it
    // watches those two facts and not the choices behind them.
    final badge = ref.watch(
      versusFilterProvider.select((filter) => filter.activeFilterCount),
    );
    final noA = ref.watch(versusSideProvider(0).select((side) => side == null));
    final noB = ref.watch(versusSideProvider(1).select((side) => side == null));
    // Read ahead for the picker, and kept while the page is open.
    ref.listen(versusPickerPlayersProvider, (_, _) {});
    return EventViewShell(
      title: 'Head to Head',
      titleIcon: const Icon(Icons.compare_arrows_rounded),
      // One page, so no tabs over it.
      tabs: const ['Head to Head'],
      tabStripOverride: const SizedBox.shrink(),
      search: EventViewSearch(
        controller: _search,
        label: 'Search games',
        hintText: 'Search event, opening or year',
        textFieldKey: const ValueKey('versus_search'),
        filterKey: const ValueKey('versus_filters'),
        badgeCount: badge,
        debounce: const Duration(milliseconds: 200),
        onQuery: (value) =>
            ref.read(versusQueryProvider.notifier).state = value.trim(),
        onFilters: _showFilters,
        onClose: () => ref.read(versusQueryProvider.notifier).state = '',
        buttonAbove: noA && noB
            ? null
            : InkFab(
                key: const ValueKey('versus_reset'),
                label: 'Reset Head to Head',
                haptic: HapticFeedbackService.selection,
                glyph: (color, size) =>
                    Icon(Icons.restart_alt_rounded, size: size, color: color),
                onTap: _reset,
              ),
      ),
      actions: [
        // Every Games list's own board-view button, as on Reports.
        SizedBox(
          width: kMinInteractiveDimension,
          child: Center(
            child: Semantics(
              container: true,
              child: BoardViewToggleButton(
                onTap: () =>
                    ref.read(gamesListViewModeSwitcher).toggleViewMode(),
              ),
            ),
          ),
        ),
      ],
      pageBuilder: (_, _) => _VersusPage(featured: widget.featured),
    );
  }
}

/// The matchup: its two sides, then their score and games.
class _VersusPage extends ConsumerStatefulWidget {
  const _VersusPage({this.featured});

  final VersusPair? featured;

  @override
  ConsumerState<_VersusPage> createState() => _VersusPageState();
}

class _VersusPageState extends ConsumerState<_VersusPage> {
  StateController<VersusSide?> _side(int slot) =>
      ref.read(versusSideProvider(slot).notifier);

  /// Unlocked on this page by the paywall's own answer (a debug build with
  /// no ads lets every guard through without an entitlement).
  bool _unlocked = false;
  bool _asking = false;

  /// Picking sides is free; the score and the games of a full pair are
  /// Premium (a subscription, or a rewarded ad's pass).
  bool _lockedFor(VersusPair? pair) =>
      pair != null && pair != widget.featured && !_hasAccess;

  bool get _hasAccess =>
      _unlocked ||
      ref.read(featureAccessStateProvider.select((s) => s.isSubscribed));

  /// The featured pair shows its games to everyone; opening one is Premium.
  Future<void> _openFeaturedGame(List<GamesTourModel> games, int index) async {
    if (!_hasAccess) {
      await _unlock();
      if (!mounted || !_hasAccess) return;
    }
    openDiscoveryGame(context, ref, games, index);
  }

  /// The "watch an ad or subscribe" choice, the one every Premium feature
  /// asks with. Dismissed, the page stays blurred behind its unlock line.
  Future<void> _unlock() async {
    if (_asking) return;
    _asking = true;
    try {
      final ok = await requirePremiumGuard(
        context,
        ref,
        featureId: 'versus_head_to_head',
        returnTo: discoveryReturnTo('versus'),
      );
      if (ok && mounted) setState(() => _unlocked = true);
    } finally {
      _asking = false;
    }
  }

  /// Shown once in the life of the app, to somebody who has not changed a
  /// player yet: any touch puts it away.
  static const _hintSeenKey = 'versus_change_hint_seen';
  bool _hint = false;
  bool _hintAsked = false;

  @override
  void initState() {
    super.initState();
    // A matchup already loaded when the page opens is told by no listener.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      final featured = widget.featured;
      if (featured == null ||
          ref.read(versusSideProvider(0)) != featured.a ||
          ref.read(versusSideProvider(1)) != featured.b) {
        return;
      }
      if (ref.read(versusResultProvider(featured)).hasValue) {
        unawaited(_maybeHint());
      }
    });
  }

  Future<void> _maybeHint() async {
    if (_hintAsked) return;
    _hintAsked = true;
    final prefs = await SharedPreferences.getInstance();
    if (prefs.getBool(_hintSeenKey) ?? false) return;
    // The page and its score come first.
    await Future<void>.delayed(const Duration(milliseconds: 900));
    // Not under a sheet, and not once they have picked by themselves.
    if (!mounted ||
        !(ModalRoute.of(context)?.isCurrent ?? true) ||
        (prefs.getBool(_hintSeenKey) ?? false)) {
      _hintAsked = false;
      return;
    }
    setState(() => _hint = true);
    unawaited(prefs.setBool(_hintSeenKey, true));
  }

  void _putHintAway() {
    if (_hint && mounted) setState(() => _hint = false);
  }

  Future<void> _pick(int slot) async {
    final other = ref.read(versusSideProvider(1 - slot));
    final side = await pickVersusSide(context, exclude: other);
    if (side == null || !mounted) return;
    _side(slot).state = side;
    unawaited(
      SharedPreferences.getInstance().then(
        (prefs) => prefs.setBool(_hintSeenKey, true),
      ),
    );
    // The second side completes the pair: ask at once, over the blur.
    final a = ref.read(versusSideProvider(0));
    final b = ref.read(versusSideProvider(1));
    if (a != null && b != null && _lockedFor(VersusPair(a, b))) {
      await WidgetsBinding.instance.endOfFrame;
      if (mounted) await _unlock();
    }
  }

  /// [loaded] as [narrowing] leaves it, worked out once for each of them: the
  /// page builds again for the hint, a photo or the lock.
  ({VersusScore score, List<GamesTourModel> games})? _narrowed(
    VersusResult? loaded,
    VersusPair? pair,
    VersusNarrowing narrowing,
  ) {
    if (loaded == null || pair == null) return null;
    if (_shown case final shown?
        when identical(shown.result, loaded) &&
            shown.pair == pair &&
            shown.filter == narrowing.filter &&
            shown.query == narrowing.query) {
      return shown.narrowed;
    }
    final narrowed = loaded.narrowed(pair, narrowing);
    _shown = (
      result: loaded,
      pair: pair,
      filter: narrowing.filter,
      query: narrowing.query,
      narrowed: narrowed,
    );
    return narrowed;
  }

  ({
    VersusResult result,
    VersusPair pair,
    GameFilter filter,
    String query,
    ({VersusScore score, List<GamesTourModel> games}) narrowed,
  })?
  _shown;

  void _refreshPair(VersusPair pair) => invalidateVersusResult(ref, pair);

  void _clearNarrowing() {
    HapticFeedbackService.selection();
    ref.read(versusFilterProvider.notifier).state = GameFilter();
    ref.read(versusQueryProvider.notifier).state = '';
    SearchModeScope.maybeOf(context)?.controller.text.clear();
  }

  @override
  Widget build(BuildContext context) {
    final a = ref.watch(versusSideProvider(0));
    final b = ref.watch(versusSideProvider(1));
    final pair = a != null && b != null ? VersusPair(a, b) : null;
    final result = pair == null ? null : ref.watch(versusResultProvider(pair));
    ref.watch(featureAccessStateProvider.select((s) => s.isSubscribed));
    final locked = _lockedFor(pair);

    final narrowing = VersusNarrowing(
      filter: ref.watch(versusFilterProvider),
      query: ref.watch(versusQueryProvider),
    );
    final loaded = result?.valueOrNull;
    // Two players the reader did not pick: Discovery's matchup of the day.
    if (pair != null && pair == widget.featured) {
      ref.listen(versusResultProvider(pair), (_, next) {
        if (next.hasValue) unawaited(_maybeHint());
      });
    }
    final shown = _narrowed(loaded, pair, narrowing);
    final slivers = <Widget>[
      SliverToBoxAdapter(
        child: Padding(
          padding: EdgeInsets.fromLTRB(hubGutter, 8.h, hubGutter, 12.h),
          child: TapRegion(
            // The hint lets every touch through, so all of them land here.
            onTapInside: (_) => _putHintAway(),
            onTapOutside: (_) => _putHintAway(),
            child: VersusMatchupCard(
              a: a,
              b: b,
              result: loaded,
              score: shown?.score,
              games: shown?.games ?? const [],
              narrowing: narrowing,
              onFilter: (filter) =>
                  ref.read(versusFilterProvider.notifier).state = filter,
              onClearNarrowing: _clearNarrowing,
              loading: pair != null && result!.isLoading && loaded == null,
              locked: locked,
              onUnlock: _unlock,
              onPick: _pick,
              onHintDone: _hint ? _putHintAway : null,
            ),
          ),
        ),
      ),
    ];

    if (locked) {
      final preview = loaded?.games.take(4).toList() ?? const [];
      slivers.add(
        SliverToBoxAdapter(
          // The games under the lock, blurred, out of reach and fading out.
          // They hold still: nobody can read a move through the blur, and
          // each one would blur the lot again.
          child: RepaintBoundary(
            child: ClipRect(
              key: const ValueKey('versus_locked'),
              child: ShaderMask(
                blendMode: BlendMode.dstIn,
                shaderCallback: (bounds) => const LinearGradient(
                  begin: Alignment.topCenter,
                  end: Alignment.bottomCenter,
                  colors: [Color(0x99000000), Color(0x00000000)],
                ).createShader(bounds),
                child: Padding(
                  padding: EdgeInsets.only(top: 12.h),
                  child: VersusLockBlur(
                    locked: true,
                    child: preview.isEmpty
                        ? const DiscoveryGameListSkeleton(count: 4)
                        : DiscoveryGameList(
                            games: preview,
                            streamEnabled: false,
                          ),
                  ),
                ),
              ),
            ),
          ),
        ),
      );
    } else if (pair != null) {
      switch (result!) {
        case AsyncData(:final value)
            when shown!.games.isEmpty &&
                // With nothing narrowed, what is missing is Chess960, and
                // the card says that.
                !narrowing.isNone &&
                value.games.isNotEmpty:
          slivers.add(
            SliverToBoxAdapter(
              child: DiscoveryNotice(
                text: 'No games match.',
                actionLabel: 'Clear search and filters',
                onAction: _clearNarrowing,
              ),
            ),
          );
        case AsyncData():
          // The card itself says when the two sides never met.
          if (shown!.games.isNotEmpty) {
            // Games in play stream on one channel for the page.
            final grid =
                ref.watch(gamesListViewModeProvider) ==
                GamesListViewMode.chessBoardGrid;
            final batches = liveBatchKeysForGames(
              games: shown.games,
              scopePrefix: 'versus:${pair.a.id}:${pair.b.id}',
            );
            slivers.add(
              DiscoveryGameList(
                key: ValueKey('versus_games_${pair.a.id}_${pair.b.id}'),
                sliver: true,
                games: shown.games,
                onOpen: pair == widget.featured ? _openFeaturedGame : null,
                labelFor: grid ? null : (i) => _gameEvent(shown.games[i]),
                rowLabelFor: (i) => _gameEvent(shown.games[i]),
                liveBatchKeyFor: (i) => batches[shown.games[i].gameId],
              ),
            );
          }
        case AsyncError():
          slivers.add(
            SliverToBoxAdapter(
              child: DiscoveryNotice(
                text: "Couldn't load these games",
                actionLabel: 'Retry',
                onAction: () => _refreshPair(pair),
              ),
            ),
          );
        default:
          slivers.add(
            SliverToBoxAdapter(
              child: DiscoveryGameListSkeleton(
                count: 6,
                // The event over every game has its place here too.
                rowLabels: true,
                labels:
                    ref.watch(gamesListViewModeProvider) !=
                    GamesListViewMode.chessBoardGrid,
              ),
            ),
          );
      }
    }

    slivers.add(
      SliverToBoxAdapter(
        child: SizedBox(
          height: 24.sp + MediaQuery.viewPaddingOf(context).bottom,
        ),
      ),
    );
    // Room under the last card for the floating buttons.
    slivers.add(const SliverToBoxAdapter(child: EventViewSearchButtonGap()));

    return RefreshIndicator(
      color: context.colors.textPrimary,
      backgroundColor: context.colors.surface,
      onRefresh: () async {
        if (pair == null) return;
        _refreshPair(pair);
        try {
          await ref.read(versusResultProvider(pair).future);
        } catch (_) {
          // The page shows the failure and its retry.
        }
      },
      child: CustomScrollView(
        scrollCacheExtent: kBoardListScrollCacheExtent,
        physics: const AlwaysScrollableScrollPhysics(
          parent: BouncingScrollPhysics(),
        ),
        slivers: slivers,
      ),
    );
  }
}

/// Wide cards show the event. The two-column grid starts at the players.
Widget _gameEvent(GamesTourModel game) {
  final event = discoveryShortEventName(game.sectionName ?? game.tourSlug);
  return DiscoveryCardMeta(
    timeControlAsset: TimeControlGlyph.assetForLabel(game.timeControl),
    parts: [if (event != null) DiscoveryMetaPart.text(event)],
    semanticsLabel: event ?? '',
  );
}
