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
import 'package:cached_network_image/cached_network_image.dart';
import 'package:chessever2/screens/favorites/tabs/favorites_players_tab.dart'
    show playerPhotoProvider;
import 'package:chessever2/theme/app_theme.dart' show kLightYellowColor;
import 'package:chessever2/widgets/time_control_glyph.dart';
import 'package:chessever2/theme/app_colors.dart';
import 'package:chessever2/utils/app_typography.dart';
import 'package:chessever2/utils/haptic_feedback_service.dart';
import 'package:chessever2/utils/responsive_helper.dart';
import 'package:chessever2/widgets/federation_flag.dart';
import 'package:chessever2/widgets/hub_tile.dart' show hubGutter;
import 'package:chessever2/widgets/quick_list_toggles.dart';
import 'package:chessever2/widgets/game_filter/game_filter_dialog.dart';
import 'package:chessever2/widgets/game_filter/game_filter_model.dart';
import 'package:chessever2/widgets/search_mode/search_mode.dart';
import 'package:flutter/material.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:intl/intl.dart';

/// Head to Head (Versus in code): the score of two players, or of two countries, over
/// every broadcast game between them, with those games under it. Laid out
/// as the other Discovery destinations: About, then one tab per kind of
/// matchup, each a picker over its score and its games.
class VersusScreen extends ConsumerStatefulWidget {
  const VersusScreen({super.key, this.initialKind = VersusKind.players});

  final VersusKind initialKind;

  static Future<void> open(BuildContext context) {
    HapticFeedbackService.cardTap();
    return Navigator.of(
      context,
    ).push(MaterialPageRoute<void>(builder: (_) => const VersusScreen()));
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
    return EventViewShell(
      dotScope: 'versus.tab',
      title: 'Head to Head',
      titleIcon: const Icon(Icons.compare_arrows_rounded),
      tabs: const ['About', 'Players', 'Countries'],
      initialTab: widget.initialKind == VersusKind.players ? 1 : 2,
      search: EventViewSearch(
        controller: _search,
        label: 'Search games',
        hintText: 'Search event, opening or year',
        textFieldKey: const ValueKey('versus_search'),
        filterKey: const ValueKey('versus_filters'),
        tabs: const {1, 2},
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
        0 => const _VersusAbout(),
        1 => const _VersusPage(
          key: ValueKey('versus_players_page'),
          kind: VersusKind.players,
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
  const _VersusPage({super.key, required this.kind});

  final VersusKind kind;

  @override
  ConsumerState<_VersusPage> createState() => _VersusPageState();
}

class _VersusPageState extends ConsumerState<_VersusPage>
    with AutomaticKeepAliveClientMixin<_VersusPage> {
  @override
  bool get wantKeepAlive => true;

  StateController<VersusSide?> _side(int slot) =>
      ref.read(versusSideProvider((widget.kind, slot)).notifier);

  Future<void> _pick(int slot) async {
    final other = ref.read(versusSideProvider((widget.kind, 1 - slot)));
    final side = await pickVersusSide(
      context,
      kind: widget.kind,
      exclude: other,
    );
    if (side == null || !mounted) return;
    _side(slot).state = side;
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
            onPick: _pick,
          ),
        ),
      ),
    ];

    if (pair == null) {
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
      switch (result!) {
        case AsyncData(:final value)
            when shown!.games.isEmpty && value.games.isNotEmpty:
          slivers.add(
            SliverToBoxAdapter(
              child: DiscoveryNotice(
                text: 'No broadcast games match.',
                actionLabel: 'Clear search and filters',
                onAction: _clearNarrowing,
              ),
            ),
          );
        case AsyncData(:final value):
          if (value.games.isEmpty) {
            slivers.add(
              SliverToBoxAdapter(
                child: DiscoveryNotice(
                  text: players
                      ? 'These players have no broadcast games against each other yet.'
                      : 'No broadcast games between these countries yet.',
                ),
              ),
            );
          } else {
            // Games in play stream on one channel for the page.
            final batches = liveBatchKeysForGames(
              games: shown!.games,
              scopePrefix: 'versus:${pair.a.id}:${pair.b.id}',
            );
            slivers.add(
              DiscoveryGameList(
                key: ValueKey('versus_games_${pair.a.id}_${pair.b.id}'),
                sliver: true,
                games: shown.games,
                labelFor: (i) => versusGameMeta(shown.games[i]),
                rowLabelFor: (i) => versusGameMeta(shown.games[i]),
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
                onAction: () => ref.invalidate(versusResultProvider(pair)),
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
        ref.invalidate(versusResultProvider(pair));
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

/// The line over a Versus card: the time-control glyph, the event and the
/// day it was played ("Norway Chess 2026 · 3 Jun 2026").
@visibleForTesting
Widget versusGameMeta(GamesTourModel game) {
  final event = discoveryShortEventName(game.sectionName);
  final day = game.dateStart ?? game.gameDay ?? game.lastMoveTime;
  final date = day == null ? null : DateFormat('d MMM y').format(day.toLocal());
  return DiscoveryCardMeta(
    timeControlAsset: TimeControlGlyph.assetForLabel(game.timeControl),
    parts: [
      if (event != null) DiscoveryMetaPart.text(event),
      if (date != null) DiscoveryMetaPart.text(date),
    ],
    semanticsLabel: [?event, ?date].join(', '),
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
          child: Text(
            '${versusPoints(total.aPoints)} – ${versusPoints(total.bPoints)}',
            key: const ValueKey('versus_total'),
            maxLines: 1,
            textAlign: TextAlign.center,
            style: discoveryType(context, DiscoveryType.display, tabular: true),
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
                      end: false,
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
                      child: Center(child: middle),
                    ),
                  ),
                  Expanded(
                    child: _Side(
                      key: const ValueKey('versus_slot_b'),
                      kind: widget.kind,
                      side: b,
                      end: true,
                      onTap: () => widget.onPick(1),
                    ),
                  ),
                ],
              ),
            ),
          ),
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
                      semanticsLabel: _details ? 'Hide details' : 'Details',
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
                                    if (score.byPool[pool] case final tally?)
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

/// One side of the card, a tile the whole of which changes it. Filled, the
/// player's photo fills it (their flag until the photo arrives, or when
/// there is none), a country's flag fills it, and the name, title and
/// rating sit on a shade along its foot. Empty, a plus and "Add player".
class _Side extends ConsumerWidget {
  const _Side({
    super.key,
    required this.kind,
    required this.side,
    required this.end,
    required this.onTap,
  });

  final VersusKind kind;
  final VersusSide? side;

  /// Side B: laid toward the right edge.
  final bool end;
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
      content = ColoredBox(
        color: colors.surfaceRecessed,
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Container(
              width: 32,
              height: 32,
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                color: colors.brand.withValues(alpha: 0.16),
              ),
              child: Icon(
                Icons.add_rounded,
                size: 20,
                color: colors.accentText,
              ),
            ),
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
        ),
      );
    } else {
      final photo = players
          ? ref.watch(playerPhotoProvider(side.fideId)).valueOrNull
          : null;
      final hasFlag = FederationFlag.hasVisibleFlag(side.federation);
      final name = players ? side.name.split(',').first.trim() : side.name;
      final title = players ? side.title?.trim() : null;
      final rating = players && side.rating != null && side.rating! > 0
          ? '${side.rating}'
          : null;
      final hasTitle = title != null && title.isNotEmpty;
      final align = end ? CrossAxisAlignment.end : CrossAxisAlignment.start;
      final textAlign = end ? TextAlign.right : TextAlign.left;
      // White on the shade in both themes; the title keeps the board row's
      // title ink of the dark theme, the one that reads on a dark shade.
      const ink = Colors.white;

      final flagFill = hasFlag
          ? LayoutBuilder(
              builder: (context, box) => FederationFlag(
                federation: side.federation,
                width: box.maxWidth,
                height: box.maxHeight,
                borderRadius: BorderRadius.zero,
              ),
            )
          : ColoredBox(color: colors.surfaceRecessed);

      content = Stack(
        fit: StackFit.expand,
        children: [
          flagFill,
          if (photo != null && photo.isNotEmpty)
            CachedNetworkImage(
              imageUrl: photo,
              fit: BoxFit.cover,
              alignment: Alignment.topCenter,
              fadeInDuration: const Duration(milliseconds: 180),
              placeholder: (_, _) => const SizedBox.shrink(),
              errorWidget: (_, _, _) => const SizedBox.shrink(),
            ),
          // The shade the words sit on, darker toward the foot.
          const DecoratedBox(
            decoration: BoxDecoration(
              gradient: LinearGradient(
                begin: Alignment.topCenter,
                end: Alignment.bottomCenter,
                stops: [0.0, 0.45, 1.0],
                colors: [
                  Color(0x14000000),
                  Color(0x40000000),
                  Color(0xD9000000),
                ],
              ),
            ),
          ),
          Padding(
            padding: EdgeInsets.fromLTRB(10.w, 8.h, 10.w, 8.h),
            child: Column(
              mainAxisAlignment: MainAxisAlignment.end,
              crossAxisAlignment: align,
              children: [
                Text(
                  name,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  textAlign: textAlign,
                  style: discoveryType(
                    context,
                    DiscoveryType.body,
                    color: ink,
                    weight: FontWeight.w700,
                  ),
                ),
                if (hasTitle || rating != null)
                  Text.rich(
                    TextSpan(
                      children: [
                        if (hasTitle)
                          TextSpan(
                            text: title,
                            style: discoveryType(
                              context,
                              DiscoveryType.meta,
                              color: kLightYellowColor,
                              weight: FontWeight.w700,
                            ),
                          ),
                        if (hasTitle && rating != null)
                          const TextSpan(text: ' '),
                        if (rating != null)
                          TextSpan(
                            text: rating,
                            style: discoveryType(
                              context,
                              DiscoveryType.meta,
                              color: ink.withValues(alpha: 0.78),
                              weight: FontWeight.w600,
                              tabular: true,
                            ),
                          ),
                      ],
                    ),
                    maxLines: 1,
                    textAlign: textAlign,
                  ),
              ],
            ),
          ),
        ],
      );
    }

    return Semantics(
      button: true,
      label: side == null ? placeholder : 'Change ${side.label}',
      excludeSemantics: true,
      child: SizedBox(
        height: _height,
        child: ClipRRect(
          borderRadius: BorderRadius.circular(12),
          child: Material(
            type: MaterialType.transparency,
            child: Stack(
              fit: StackFit.expand,
              children: [
                content,
                Positioned.fill(child: InkWell(onTap: onTap)),
              ],
            ),
          ),
        ),
      ),
    );
  }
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

class _VersusAbout extends StatelessWidget {
  const _VersusAbout();

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final body = AppTypography.textSmRegular.copyWith(
      color: colors.textSecondary,
    );
    return ListView(
      padding: EdgeInsets.fromLTRB(hubGutter, 20.h, hubGutter, 32.h),
      children: [
        Text(
          'How it works',
          style: AppTypography.textLgMedium.copyWith(color: colors.textPrimary),
        ),
        SizedBox(height: 12.h),
        Text(
          'Pick two players, or two countries, to see their score against '
          'each other. Tap a side to change it.',
          style: body,
        ),
        SizedBox(height: 20.h),
        Text(
          'Two players are scored over every game in the ChessEver archive, '
          'back to 1994 and online games included, with their broadcast '
          'games under the score. Two countries are scored over ChessEver '
          'broadcasts.',
          style: body,
        ),
        SizedBox(height: 20.h),
        Text(
          'Details splits the score by format and by the colour the left '
          'side had. Classical counts over-the-board games only, and '
          'Freestyle (Chess960) is its own line. Games still in play are not '
          'scored yet, and forfeits are left out. Two countries can meet '
          'thousands of times; their score is over the latest 3,000 games.',
          style: body,
        ),
      ],
    );
  }
}
