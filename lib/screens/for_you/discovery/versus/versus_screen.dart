import 'package:chessever2/screens/collections/event_view_shell.dart';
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
import 'dart:ui' show ImageFilter;

import 'package:cached_network_image/cached_network_image.dart';
import 'package:chessever2/services/rewarded_premium/rewarded_access_provider.dart';
import 'package:chessever2/widgets/paywall/premium_paywall_sheet.dart';
import 'package:chessever2/screens/favorites/tabs/favorites_players_tab.dart'
    show playerPhotoProvider;
import 'package:chessever2/widgets/time_control_glyph.dart';
import 'package:chessever2/theme/app_colors.dart';
import 'package:chessever2/utils/haptic_feedback_service.dart';
import 'package:chessever2/utils/responsive_helper.dart';
import 'package:chessever2/utils/text_scale.dart';
import 'package:chessever2/widgets/federation_flag.dart';
import 'package:chessever2/widgets/hub_tile.dart' show hubGutter;
import 'package:chessever2/widgets/quick_list_toggles.dart';
import 'package:chessever2/widgets/game_filter/game_filter_dialog.dart';
import 'package:chessever2/widgets/game_filter/game_filter_model.dart';
import 'package:chessever2/widgets/search_mode/search_mode.dart';
import 'package:flutter/material.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:intl/intl.dart';

/// Head to Head (Versus in code): the score of two players, or of two countries, with
/// the games behind that score listed below it. Laid out
/// as the other Discovery destinations: one tab per kind of
/// matchup, each a picker over its score and its games.
class VersusScreen extends ConsumerStatefulWidget {
  const VersusScreen({
    super.key,
    this.initialKind = VersusKind.players,
    this.featured,
  });

  final VersusKind initialKind;

  /// Discovery's matchup of the day. Its score is free for everyone; any
  /// other pair, and opening a game, stay Premium.
  final VersusPair? featured;

  /// Opens on [featured] already picked, or on two empty sides.
  static Future<void> open(BuildContext context, {VersusPair? featured}) {
    HapticFeedbackService.cardTap();
    final screen = VersusScreen(featured: featured);
    return Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) => featured == null
            ? screen
            : ProviderScope(
                overrides: [
                  versusSideProvider((
                    VersusKind.players,
                    0,
                  )).overrideWith((ref) => featured.a),
                  versusSideProvider((
                    VersusKind.players,
                    1,
                  )).overrideWith((ref) => featured.b),
                ],
                child: screen,
              ),
      ),
    );
  }

  @override
  ConsumerState<VersusScreen> createState() => _VersusScreenState();
}

class _VersusScreenState extends ConsumerState<VersusScreen> {
  /// The app's one search mode, as on an event's Games tab: the floating
  /// button's glass becomes the field in the header's place, over the same
  /// tab, narrowing the score and the games as the reader types.
  final SearchModeController _search = SearchModeController();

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
      showLiveFilter: false,
      showLevelFilter: false,
      showOpeningFilter: true,
    );
    if (result == null || !mounted) return;
    ref.read(versusFilterProvider.notifier).state = result;
  }

  @override
  Widget build(BuildContext context) {
    final filter = ref.watch(versusFilterProvider);
    ref.watch(versusPickerPlayersProvider);
    return EventViewShell(
      dotScope: 'versus.tab',
      title: 'Head to Head',
      titleIcon: const Icon(Icons.compare_arrows_rounded),
      tabs: const ['Players', 'Countries'],
      initialTab: widget.initialKind == VersusKind.players ? 0 : 1,
      search: EventViewSearch(
        controller: _search,
        label: 'Search games',
        hintText: 'Search event, opening or year',
        textFieldKey: const ValueKey('versus_search'),
        filterKey: const ValueKey('versus_filters'),
        badgeCount: filter.activeFilterCount,
        debounce: const Duration(milliseconds: 200),
        onChanged: (value) =>
            ref.read(versusQueryProvider.notifier).state = value.trim(),
        onFilters: _showFilters,
        onClose: () => ref.read(versusQueryProvider.notifier).state = '',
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
      pageBuilder: (context, index) => switch (index) {
        0 => _VersusPage(
          key: const ValueKey('versus_players_page'),
          kind: VersusKind.players,
          featured: widget.featured,
        ),
        _ => const _VersusPage(
          key: ValueKey('versus_countries_page'),
          kind: VersusKind.countries,
        ),
      },
    );
  }
}

/// One kind of matchup: its two sides, then their score and games.
class _VersusPage extends ConsumerStatefulWidget {
  const _VersusPage({super.key, required this.kind, this.featured});

  final VersusKind kind;
  final VersusPair? featured;

  @override
  ConsumerState<_VersusPage> createState() => _VersusPageState();
}

class _VersusPageState extends ConsumerState<_VersusPage>
    with AutomaticKeepAliveClientMixin<_VersusPage> {
  @override
  bool get wantKeepAlive => true;

  StateController<VersusSide?> _side(int slot) =>
      ref.read(versusSideProvider((widget.kind, slot)).notifier);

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

  Future<void> _pick(int slot) async {
    final other = ref.read(versusSideProvider((widget.kind, 1 - slot)));
    final side = await pickVersusSide(
      context,
      kind: widget.kind,
      exclude: other,
    );
    if (side == null || !mounted) return;
    _side(slot).state = side;
    // The second side completes the pair: ask at once, over the blur.
    final a = ref.read(versusSideProvider((widget.kind, 0)));
    final b = ref.read(versusSideProvider((widget.kind, 1)));
    if (a != null && b != null && _lockedFor(VersusPair(a, b))) {
      await WidgetsBinding.instance.endOfFrame;
      if (mounted) await _unlock();
    }
  }

  void _refreshPair(VersusPair pair) {
    if (pair.a.kind == VersusKind.countries) {
      ref.invalidate(versusCountryBroadcastProvider(pair));
    }
    ref.invalidate(versusResultProvider(pair));
  }

  void _clearNarrowing() {
    HapticFeedbackService.selection();
    ref.read(versusFilterProvider.notifier).state = GameFilter();
    ref.read(versusQueryProvider.notifier).state = '';
    SearchModeScope.maybeOf(context)?.controller.text.clear();
  }

  @override
  Widget build(BuildContext context) {
    super.build(context);
    final a = ref.watch(versusSideProvider((widget.kind, 0)));
    final b = ref.watch(versusSideProvider((widget.kind, 1)));
    final pair = a != null && b != null ? VersusPair(a, b) : null;
    final result = pair == null ? null : ref.watch(versusResultProvider(pair));
    final players = widget.kind == VersusKind.players;
    ref.watch(featureAccessStateProvider.select((s) => s.isSubscribed));
    final locked = _lockedFor(pair);

    final narrowing = VersusNarrowing(
      filter: ref.watch(versusFilterProvider),
      query: ref.watch(versusQueryProvider),
    );
    final loaded = result?.valueOrNull;
    final shown = loaded?.narrowed(pair!, narrowing);
    final slivers = <Widget>[
      SliverToBoxAdapter(
        child: Padding(
          padding: EdgeInsets.fromLTRB(hubGutter, 8.h, hubGutter, 12.h),
          child: _MatchupCard(
            kind: widget.kind,
            a: a,
            b: b,
            result: loaded,
            score: shown?.score,
            narrowed: !narrowing.isNone,
            onClearNarrowing: narrowing.isNone ? null : _clearNarrowing,
            loading: pair != null && result!.isLoading && loaded == null,
            locked: locked,
            onPick: _pick,
          ),
        ),
      ),
    ];

    if (locked) {
      final preview = loaded?.games.take(6).toList() ?? const [];
      slivers.add(
        SliverToBoxAdapter(
          child: Column(
            key: const ValueKey('versus_locked'),
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              DiscoveryUpgradeLine(
                label: 'Unlock Head to Head',
                onTap: _unlock,
              ),
              SizedBox(height: 8.h),
              // The games under the lock, blurred and out of reach.
              _LockBlur(
                locked: true,
                child: preview.isEmpty
                    ? const DiscoveryGameListSkeleton(count: 6)
                    : DiscoveryGameList(games: preview),
              ),
            ],
          ),
        ),
      );
    } else if (pair == null) {
      slivers.add(
        SliverToBoxAdapter(
          child: DiscoveryNotice(
            text: players
                ? 'Choose two players to see their score against each other.'
                : 'Choose two countries to see their score against each other.',
          ),
        ),
      );
    } else {
      final missing = loaded?.missingCountrySource;
      if (missing != null) {
        slivers.add(
          SliverToBoxAdapter(
            child: DiscoveryNotice(
              text: missing == MissingCountrySource.archive
                  ? 'Showing broadcast games. The archive is unavailable.'
                  : 'Showing archive games. Broadcasts are unavailable.',
              actionLabel: 'Retry',
              onAction: () => _refreshPair(pair),
            ),
          ),
        );
      }
      switch (result!) {
        case AsyncData(:final value)
            when shown!.games.isEmpty &&
                (value.games.isNotEmpty ||
                    (!narrowing.isNone && value.score.total.games > 0)):
          slivers.add(
            SliverToBoxAdapter(
              child: DiscoveryNotice(
                text: 'No games match.',
                actionLabel: 'Clear search and filters',
                onAction: _clearNarrowing,
              ),
            ),
          );
        case AsyncData(:final value):
          if (value.games.isEmpty && missing != null) break;
          if (value.games.isEmpty) {
            slivers.add(
              SliverToBoxAdapter(
                child: DiscoveryNotice(
                  text: players
                      ? 'No games found between these players.'
                      : 'No games found between these countries.',
                ),
              ),
            );
          } else {
            // Games in play stream on one channel for the page.
            final grid =
                ref.watch(gamesListViewModeProvider) ==
                GamesListViewMode.chessBoardGrid;
            final batches = liveBatchKeysForGames(
              games: shown!.games,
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
            if (value.hasMore) {
              slivers.add(
                SliverToBoxAdapter(
                  child: _MoreCountryGames(
                    key: ValueKey((pair, narrowing.query, narrowing.filter)),
                    onMore: () => ref
                        .read(versusResultProvider(pair).notifier)
                        .loadMore(),
                  ),
                ),
              );
            }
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
            const SliverToBoxAdapter(
              child: DiscoveryGameListSkeleton(count: 6),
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
    // Room under the last card for the floating search button.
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
        physics: const AlwaysScrollableScrollPhysics(
          parent: BouncingScrollPhysics(),
        ),
        slivers: slivers,
      ),
    );
  }
}

class _MoreCountryGames extends StatefulWidget {
  const _MoreCountryGames({super.key, required this.onMore});
  final Future<void> Function() onMore;
  @override
  State<_MoreCountryGames> createState() => _MoreCountryGamesState();
}

class _MoreCountryGamesState extends State<_MoreCountryGames> {
  bool _loading = false;
  bool _failed = false;

  Future<void> _load() async {
    setState(() {
      _loading = true;
      _failed = false;
    });
    try {
      await widget.onMore();
    } catch (_) {
      _failed = true;
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  @override
  Widget build(BuildContext context) => Center(
    child: TextButton(
      onPressed: _loading ? null : _load,
      child: Text(
        _loading
            ? 'Loading…'
            : _failed
            ? 'Retry loading games'
            : 'Load more games',
      ),
    ),
  );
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

/// The matchup in one card: side A on the left, side B on the right, the
/// total score centred between them and the win / draw / loss bar under
/// it. Each side is a field: empty, it says "Add player" in Discovery's
/// action ink; filled, it says "Change". The split by format and by colour
/// stays folded under Details: most readers want the total only.
class _MatchupCard extends StatefulWidget {
  const _MatchupCard({
    required this.kind,
    required this.a,
    required this.b,
    required this.result,
    required this.score,
    this.locked = false,
    required this.narrowed,
    required this.onClearNarrowing,
    required this.loading,
    required this.onPick,
  });

  final VersusKind kind;
  final VersusSide? a;
  final VersusSide? b;
  final VersusResult? result;

  /// [result]'s score as the search and filters narrow it.
  final VersusScore? score;

  /// A full pair without Premium: the sides stay tappable, the score and
  /// tally are blurred.
  final bool locked;

  /// Whether a search or a filter narrows [score].
  final bool narrowed;
  final VoidCallback? onClearNarrowing;
  final bool loading;
  final ValueChanged<int> onPick;

  @override
  State<_MatchupCard> createState() => _MatchupCardState();
}

class _MatchupCardState extends State<_MatchupCard> {
  bool _details = false;

  static const _poolNames = {
    'standard': 'Classical',
    'rapid': 'Rapid',
    'blitz': 'Blitz',
    'freestyle': 'Freestyle',
  };

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final a = widget.a;
    final b = widget.b;
    final result = widget.result;
    final score = widget.score;
    final total = score?.total;

    final Widget middle;
    if (total != null && a != null && b != null) {
      middle = Semantics(
        label:
            '${a.label} ${versusPoints(total.aPoints)}, '
            '${b.label} ${versusPoints(total.bPoints)}',
        excludeSemantics: true,
        child: FittedBox(
          fit: BoxFit.scaleDown,
          // Side A's points in the teal of its wins, side B's in the red
          // of theirs, as the bar and the legend under them.
          child: Text.rich(
            TextSpan(
              style: discoveryType(
                context,
                DiscoveryType.display,
                tabular: true,
              ),
              children: [
                TextSpan(
                  text: versusPoints(total.aPoints),
                  style: TextStyle(color: _tallyInks(context).aWin),
                ),
                const TextSpan(text: ' – '),
                TextSpan(
                  text: versusPoints(total.bPoints),
                  style: TextStyle(color: _tallyInks(context).bWin),
                ),
              ],
            ),
            key: const ValueKey('versus_total'),
            maxLines: 1,
            textAlign: TextAlign.center,
          ),
        ),
      );
    } else if (widget.loading) {
      middle = SizedBox.square(
        dimension: 18,
        child: CircularProgressIndicator(
          strokeWidth: 2,
          color: colors.textSecondary,
        ),
      );
    } else {
      middle = Text(
        'vs',
        style: discoveryType(
          context,
          DiscoveryType.label,
          color: colors.textTertiary,
        ),
      );
    }

    return Container(
      key: const ValueKey('versus_score_card'),
      decoration: BoxDecoration(
        color: colors.surface,
        borderRadius: BorderRadius.circular(16),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Padding(
            padding: EdgeInsets.fromLTRB(12.w, 12.h, 12.w, 0),
            child: IntrinsicHeight(
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Expanded(
                    child: _Side(
                      key: const ValueKey('versus_slot_a'),
                      kind: widget.kind,
                      side: a,
                      onTap: () => widget.onPick(0),
                    ),
                  ),
                  ConstrainedBox(
                    constraints: BoxConstraints(
                      maxWidth: 128.w,
                      minWidth: 48.w,
                    ),
                    child: Padding(
                      padding: EdgeInsets.symmetric(horizontal: 8.w),
                      child: Center(
                        child: _LockBlur(locked: widget.locked, child: middle),
                      ),
                    ),
                  ),
                  Expanded(
                    child: _Side(
                      key: const ValueKey('versus_slot_b'),
                      kind: widget.kind,
                      side: b,
                      onTap: () => widget.onPick(1),
                    ),
                  ),
                ],
              ),
            ),
          ),
          _LockBlur(
            locked: widget.locked,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                if (total != null &&
                    score != null &&
                    result != null &&
                    a != null) ...[
                  Padding(
                    padding: EdgeInsets.fromLTRB(12.w, 12.h, 12.w, 0),
                    child: _TallyBar(tally: total),
                  ),
                  Padding(
                    padding: EdgeInsets.fromLTRB(12.w, 6.h, 12.w, 0),
                    child: _TallyLegend(tally: total),
                  ),
                  if (total.games > 0 || widget.narrowed) ...[
                    // The count, then Clear (while narrowed) and Details as two
                    // targets of their own: neither swallows the other.
                    Padding(
                      padding: EdgeInsets.only(left: 12.w),
                      child: Row(
                        children: [
                          Expanded(
                            child: Text(
                              _gamesLine(
                                total,
                                of: widget.narrowed ? result.score.total : null,
                              ),
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: discoveryType(
                                context,
                                DiscoveryType.meta,
                                color: colors.textTertiary,
                                tabular: true,
                              ),
                            ),
                          ),
                          if (widget.narrowed)
                            _FooterAction(
                              key: const ValueKey('versus_clear_narrowing'),
                              label: 'Clear',
                              semanticsLabel: 'Clear search and filters',
                              onTap: widget.onClearNarrowing,
                            ),
                          _FooterAction(
                            key: const ValueKey('versus_details'),
                            label: _details ? 'Hide' : 'Details',
                            semanticsLabel: _details
                                ? 'Hide details'
                                : 'Details',
                            trailing: AnimatedRotation(
                              turns: _details ? 0.5 : 0,
                              duration: const Duration(milliseconds: 200),
                              child: Icon(
                                Icons.expand_more_rounded,
                                size: 16,
                                color: colors.accentText,
                              ),
                            ),
                            onTap: () {
                              HapticFeedbackService.selection();
                              setState(() => _details = !_details);
                            },
                          ),
                        ],
                      ),
                    ),
                    AnimatedSize(
                      duration: const Duration(milliseconds: 220),
                      curve: Curves.easeOutCubic,
                      alignment: Alignment.topCenter,
                      child: _details
                          ? Padding(
                              padding: EdgeInsets.fromLTRB(12.w, 0, 12.w, 12.h),
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.stretch,
                                children: [
                                  Divider(height: 1, color: colors.divider),
                                  SizedBox(height: 6.h),
                                  _TallyTable(
                                    side: _short(a),
                                    groups: [
                                      [
                                        for (final pool in versusPools)
                                          if (score.byPool[pool]
                                              case final tally?)
                                            (_poolNames[pool]!, tally),
                                      ],
                                      [
                                        ('As White', score.aAsWhite),
                                        ('As Black', score.aAsBlack),
                                      ],
                                    ],
                                  ),
                                ],
                              ),
                            )
                          : const SizedBox(width: double.infinity),
                    ),
                  ] else
                    SizedBox(height: 12.h),
                ] else
                  SizedBox(height: 12.h),
              ],
            ),
          ),
        ],
      ),
    );
  }

  /// "98 games", "2,920 games"; narrowed, "12 of 245 games".
  static String _gamesLine(VersusTally total, {VersusTally? of}) {
    final number = NumberFormat.decimalPattern();
    final scored = total.games;
    if (of != null) {
      return '${number.format(scored)} of ${number.format(of.games)} '
          '${of.games == 1 ? 'game' : 'games'}';
    }
    return '${number.format(scored)} ${scored == 1 ? 'game' : 'games'}';
  }

  /// "Carlsen" of "Carlsen, Magnus"; a country's own name.
  static String _short(VersusSide side) => side.kind == VersusKind.players
      ? side.name.split(',').first.trim()
      : side.name;
}

/// A footer action of the card in Discovery's action ink, 44 tall.
class _FooterAction extends StatelessWidget {
  const _FooterAction({
    super.key,
    required this.label,
    required this.semanticsLabel,
    required this.onTap,
    this.trailing,
  });

  final String label;
  final String semanticsLabel;
  final VoidCallback? onTap;
  final Widget? trailing;

  @override
  Widget build(BuildContext context) => Semantics(
    button: true,
    label: semanticsLabel,
    excludeSemantics: true,
    child: InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(8),
      child: ConstrainedBox(
        constraints: const BoxConstraints(minHeight: 44, minWidth: 44),
        child: Padding(
          padding: EdgeInsets.symmetric(horizontal: 12.w),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(
                label,
                style: discoveryType(
                  context,
                  DiscoveryType.meta,
                  color: context.colors.accentText,
                  weight: FontWeight.w600,
                ),
              ),
              if (trailing != null) ...[SizedBox(width: 2.w), trailing!],
            ],
          ),
        ),
      ),
    ),
  );
}

/// A side's full portrait or flag, with its label below the artwork.
class _Side extends ConsumerWidget {
  const _Side({
    super.key,
    required this.kind,
    required this.side,
    required this.onTap,
  });

  final VersusKind kind;
  final VersusSide? side;
  final VoidCallback onTap;

  static const _height = 112.0;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final colors = context.colors;
    final side = this.side;
    final players = kind == VersusKind.players;
    final placeholder = players ? 'Add player' : 'Add country';

    final Widget content;
    if (side == null) {
      content = Column(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          Icon(Icons.add_rounded, size: 24, color: colors.accentText),
          SizedBox(height: 8.h),
          Text(
            placeholder,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            textAlign: TextAlign.center,
            style: discoveryType(
              context,
              DiscoveryType.label,
              color: colors.accentText,
              weight: FontWeight.w600,
            ),
          ),
        ],
      );
    } else {
      final photo = players
          ? ref.watch(playerPhotoProvider(side.fideId)).valueOrNull
          : null;
      final name = players ? side.name.split(',').first.trim() : side.name;
      final title = players ? side.title?.trim() : null;
      final rating = players && side.rating != null && side.rating! > 0
          ? '${side.rating}'
          : null;
      final details = [
        if (title != null && title.isNotEmpty) title,
        ?rating,
      ].join(' ');
      final flag = FederationFlag.contained(federation: side.federation);
      final art = photo == null || photo.isEmpty
          ? flag
          : CachedNetworkImage(
              imageUrl: photo,
              fit: BoxFit.contain,
              fadeInDuration: const Duration(milliseconds: 180),
              placeholder: (_, _) => flag,
              errorWidget: (_, _, _) => flag,
            );

      content = Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Expanded(
            child: Padding(
              padding: EdgeInsets.symmetric(horizontal: 6.w),
              child: art,
            ),
          ),
          SizedBox(height: 6.h),
          Text(
            name,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            textAlign: TextAlign.center,
            style: discoveryType(
              context,
              DiscoveryType.body,
              weight: FontWeight.w700,
            ),
          ),
          if (details.isNotEmpty)
            Text(
              details,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              textAlign: TextAlign.center,
              style: discoveryType(
                context,
                DiscoveryType.meta,
                color: colors.textSecondary,
                weight: FontWeight.w600,
                tabular: true,
              ),
            ),
        ],
      );
    }

    return Semantics(
      button: true,
      label: side == null ? placeholder : 'Change ${side.label}',
      excludeSemantics: true,
      onTap: onTap,
      child: SizedBox(
        height: context.textExtent(_height),
        child: Material(
          color: colors.surfaceRecessed,
          borderRadius: BorderRadius.circular(12),
          clipBehavior: Clip.antiAlias,
          child: InkWell(
            onTap: onTap,
            child: Padding(
              padding: EdgeInsets.symmetric(horizontal: 8.w, vertical: 8.h),
              child: content,
            ),
          ),
        ),
      ),
    );
  }
}

/// The two totals' inks, for a score drawn outside this page.
({Color a, Color b}) versusScoreInks(BuildContext context) {
  final inks = _tallyInks(context);
  return (a: inks.aWin, b: inks.bWin);
}

/// The three inks of a score: side A's wins in the brand teal, side B's in
/// red, draws neutral between them.
({Color aWin, Color draw, Color bWin}) _tallyInks(BuildContext context) {
  final colors = context.colors;
  return (
    aWin: colors.accentText,
    draw: colors.textPrimary,
    bWin: colors.danger,
  );
}

/// Side A's wins, the draws and side B's wins, as one bar.
class _TallyBar extends StatelessWidget {
  const _TallyBar({required this.tally});

  final VersusTally tally;

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final parts = [
      for (final (count, color) in [
        (tally.aWins, colors.brand),
        (tally.draws, colors.textPrimary.withValues(alpha: 0.22)),
        (tally.bWins, colors.danger),
      ])
        if (count > 0) (count, color),
    ];
    return SizedBox(
      height: 8,
      child: tally.games == 0
          ? DecoratedBox(
              decoration: BoxDecoration(
                color: colors.surfaceRecessed,
                borderRadius: BorderRadius.circular(4),
              ),
            )
          : Row(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                for (var i = 0; i < parts.length; i++) ...[
                  if (i > 0) const SizedBox(width: 2),
                  Expanded(
                    flex: parts[i].$1,
                    child: DecoratedBox(
                      decoration: BoxDecoration(
                        color: parts[i].$2,
                        borderRadius: BorderRadius.circular(4),
                      ),
                    ),
                  ),
                ],
              ],
            ),
    );
  }
}

class _TallyLegend extends StatelessWidget {
  const _TallyLegend({required this.tally});

  final VersusTally tally;

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final inks = _tallyInks(context);
    TextStyle figure(Color color) => discoveryType(
      context,
      DiscoveryType.meta,
      color: color,
      weight: FontWeight.w700,
      tabular: true,
    );
    final word = discoveryType(
      context,
      DiscoveryType.meta,
      color: colors.textTertiary,
    );
    final number = NumberFormat.decimalPattern();
    // "31 wins": the count, in its side's ink, reads first; its word recedes.
    Widget part(int n, String one, Color ink, TextAlign align) => Text.rich(
      TextSpan(
        children: [
          TextSpan(text: number.format(n), style: figure(ink)),
          TextSpan(text: n == 1 ? ' $one' : ' ${one}s', style: word),
        ],
      ),
      textAlign: align,
      maxLines: 1,
    );
    return Row(
      children: [
        Expanded(child: part(tally.aWins, 'win', inks.aWin, TextAlign.left)),
        Expanded(child: part(tally.draws, 'draw', inks.draw, TextAlign.center)),
        Expanded(child: part(tally.bWins, 'win', inks.bWin, TextAlign.right)),
      ],
    );
  }
}

/// The Details split as one table under a header that names side A, so
/// "Won" and "Lost" are read from that side and no figure passes for a
/// rating change: "Carlsen   Won  Drawn  Lost   Score".
class _TallyTable extends StatelessWidget {
  const _TallyTable({required this.side, required this.groups});

  /// Side A's short name, the point of view of every row.
  final String side;

  /// Rows in groups (formats, then colours), a gap between groups.
  final List<List<(String, VersusTally)>> groups;

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final inks = _tallyInks(context);
    final head = discoveryType(
      context,
      DiscoveryType.meta,
      color: colors.textTertiary,
    );
    TextStyle figure(Color color) => discoveryType(
      context,
      DiscoveryType.label,
      color: color,
      weight: FontWeight.w600,
      tabular: true,
    );
    final rowPad = EdgeInsets.symmetric(vertical: 6.h);
    const cellPad = EdgeInsetsDirectional.only(start: 14);

    Widget cell(String text, TextStyle style, {bool first = false}) => Padding(
      padding: first ? rowPad : rowPad.add(cellPad),
      child: Text(
        text,
        maxLines: 1,
        softWrap: false,
        overflow: first ? TextOverflow.ellipsis : TextOverflow.visible,
        textAlign: first ? TextAlign.left : TextAlign.right,
        style: style,
      ),
    );

    final rows = <TableRow>[
      TableRow(
        children: [
          cell(side, head, first: true),
          cell('Won', head),
          cell('Drawn', head),
          cell('Lost', head),
          cell('Score', head),
        ],
      ),
    ];
    for (var g = 0; g < groups.length; g++) {
      for (var i = 0; i < groups[g].length; i++) {
        final (label, tally) = groups[g][i];
        final gap = g > 0 && i == 0;
        rows.add(
          TableRow(
            decoration: gap
                ? BoxDecoration(
                    border: Border(top: BorderSide(color: colors.divider)),
                  )
                : null,
            children: [
              cell(
                label,
                discoveryType(
                  context,
                  DiscoveryType.label,
                  color: colors.textSecondary,
                ),
                first: true,
              ),
              cell('${tally.aWins}', figure(inks.aWin)),
              cell('${tally.draws}', figure(inks.draw)),
              cell('${tally.bWins}', figure(inks.bWin)),
              cell(
                '${versusPoints(tally.aPoints)}–${versusPoints(tally.bPoints)}',
                figure(colors.textPrimary),
              ),
            ],
          ),
        );
      }
    }
    return Table(
      columnWidths: const {
        0: FlexColumnWidth(),
        1: IntrinsicColumnWidth(),
        2: IntrinsicColumnWidth(),
        3: IntrinsicColumnWidth(),
        4: IntrinsicColumnWidth(),
      },
      defaultVerticalAlignment: TableCellVerticalAlignment.middle,
      children: rows,
    );
  }
}

/// Premium content under a lock: blurred, out of reach of taps and screen
/// readers. Unlocked, the child as it is.
class _LockBlur extends StatelessWidget {
  const _LockBlur({required this.locked, required this.child});

  final bool locked;
  final Widget child;

  @override
  Widget build(BuildContext context) => locked
      ? ExcludeSemantics(
          child: IgnorePointer(
            child: ImageFiltered(
              imageFilter: ImageFilter.blur(sigmaX: 9, sigmaY: 9),
              child: child,
            ),
          ),
        )
      : child;
}
