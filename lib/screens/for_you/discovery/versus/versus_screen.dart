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
import 'package:chessever2/widgets/time_control_glyph.dart';
import 'package:chessever2/theme/app_colors.dart';
import 'package:chessever2/utils/app_typography.dart';
import 'package:chessever2/utils/haptic_feedback_service.dart';
import 'package:chessever2/utils/responsive_helper.dart';
import 'package:chessever2/widgets/federation_flag.dart';
import 'package:chessever2/widgets/hub_tile.dart' show hubGutter;
import 'package:chessever2/widgets/quick_list_toggles.dart';
import 'package:flutter/material.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:intl/intl.dart';

/// Head to Head (Versus in code): the score of two players, or of two countries, over
/// every broadcast game between them, with those games under it. Laid out
/// as the other Discovery destinations: About, then one tab per kind of
/// matchup, each a picker over its score and its games.
class VersusScreen extends ConsumerWidget {
  const VersusScreen({super.key, this.initialKind = VersusKind.players});

  final VersusKind initialKind;

  static Future<void> open(BuildContext context) {
    HapticFeedbackService.cardTap();
    return Navigator.of(
      context,
    ).push(MaterialPageRoute<void>(builder: (_) => const VersusScreen()));
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) => EventViewShell(
    dotScope: 'versus.tab',
    title: 'Head to Head',
    titleIcon: const Icon(Icons.compare_arrows_rounded),
    tabs: const ['About', 'Players', 'Countries'],
    initialTab: initialKind == VersusKind.players ? 1 : 2,
    actions: [
      // Every Games list's own board-view button, as on Reports.
      SizedBox(
        width: kMinInteractiveDimension,
        child: Center(
          child: Semantics(
            container: true,
            child: BoardViewToggleButton(
              onTap: () => ref.read(gamesListViewModeSwitcher).toggleViewMode(),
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

  void _swap() {
    HapticFeedbackService.selection();
    final a = _side(0).state;
    _side(0).state = _side(1).state;
    _side(1).state = a;
  }

  @override
  Widget build(BuildContext context) {
    super.build(context);
    final a = ref.watch(versusSideProvider((widget.kind, 0)));
    final b = ref.watch(versusSideProvider((widget.kind, 1)));
    final pair = a != null && b != null ? VersusPair(a, b) : null;
    final result = pair == null ? null : ref.watch(versusResultProvider(pair));
    final players = widget.kind == VersusKind.players;

    final value = result?.valueOrNull;
    final slivers = <Widget>[
      SliverToBoxAdapter(
        child: Padding(
          padding: EdgeInsets.fromLTRB(hubGutter, 8.h, hubGutter, 12.h),
          child: _MatchupCard(
            kind: widget.kind,
            a: a,
            b: b,
            result: value,
            loading: pair != null && result!.isLoading && value == null,
            onPick: _pick,
            onSwap: a != null || b != null ? _swap : null,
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
              games: value.games,
              scopePrefix: 'versus:${pair.a.id}:${pair.b.id}',
            );
            slivers.add(
              DiscoveryGameList(
                key: ValueKey('versus_games_${pair.a.id}_${pair.b.id}'),
                sliver: true,
                games: value.games,
                labelFor: (i) => versusGameMeta(value.games[i]),
                rowLabelFor: (i) => versusGameMeta(value.games[i]),
                liveBatchKeyFor: (i) => batches[value.games[i].gameId],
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
/// total score between them and the win / draw / loss bar under it. A tap
/// on a side changes it, the arrows under the score swap them. The split by
/// FIDE list and by colour stays folded under Details: most readers want the
/// total only.
class _MatchupCard extends StatefulWidget {
  const _MatchupCard({
    required this.kind,
    required this.a,
    required this.b,
    required this.result,
    required this.loading,
    required this.onPick,
    required this.onSwap,
  });

  final VersusKind kind;
  final VersusSide? a;
  final VersusSide? b;
  final VersusResult? result;
  final bool loading;
  final ValueChanged<int> onPick;
  final VoidCallback? onSwap;

  @override
  State<_MatchupCard> createState() => _MatchupCardState();
}

class _MatchupCardState extends State<_MatchupCard> {
  bool _details = false;

  static const _poolNames = {
    'standard': 'Classical',
    'rapid': 'Rapid',
    'blitz': 'Blitz',
  };

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final a = widget.a;
    final b = widget.b;
    final result = widget.result;
    final total = result?.score.total;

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
            style: discoveryType(context, DiscoveryType.display),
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
            padding: EdgeInsets.fromLTRB(4.w, 4.h, 4.w, 0),
            child: Row(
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
                  constraints: BoxConstraints(maxWidth: 132.w, minWidth: 64.w),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      middle,
                      Semantics(
                        button: widget.onSwap != null,
                        label: 'Swap sides',
                        excludeSemantics: true,
                        child: IconButton(
                          key: const ValueKey('versus_swap'),
                          onPressed: widget.onSwap,
                          visualDensity: VisualDensity.compact,
                          icon: Icon(
                            Icons.swap_horiz_rounded,
                            size: 20,
                            color: colors.textTertiary,
                          ),
                        ),
                      ),
                    ],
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
          if (total != null && result != null && a != null) ...[
            Padding(
              padding: EdgeInsets.fromLTRB(16.w, 2.h, 16.w, 0),
              child: _TallyBar(tally: total),
            ),
            Padding(
              padding: EdgeInsets.fromLTRB(16.w, 4.h, 16.w, 0),
              child: _TallyLegend(tally: total),
            ),
            if (total.games > 0) ...[
              InkWell(
                key: const ValueKey('versus_details'),
                borderRadius: const BorderRadius.vertical(
                  bottom: Radius.circular(16),
                ),
                onTap: () {
                  HapticFeedbackService.selection();
                  setState(() => _details = !_details);
                },
                child: ConstrainedBox(
                  constraints: const BoxConstraints(minHeight: 36),
                  child: Padding(
                    padding: EdgeInsets.symmetric(horizontal: 16.w),
                    child: Row(
                      children: [
                        Expanded(
                          child: Text(
                            _gamesLine(result),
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
                        Text(
                          _details ? 'Hide' : 'Details',
                          style: discoveryType(
                            context,
                            DiscoveryType.meta,
                            color: colors.textSecondary,
                          ),
                        ),
                        SizedBox(width: 2.w),
                        AnimatedRotation(
                          turns: _details ? 0.5 : 0,
                          duration: const Duration(milliseconds: 200),
                          child: Icon(
                            Icons.expand_more_rounded,
                            size: 16,
                            color: colors.textSecondary,
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
              AnimatedSize(
                duration: const Duration(milliseconds: 220),
                curve: Curves.easeOutCubic,
                alignment: Alignment.topCenter,
                child: _details
                    ? Padding(
                        padding: EdgeInsets.fromLTRB(16.w, 0, 16.w, 10.h),
                        child: Column(
                          children: [
                            Divider(height: 1, color: colors.divider),
                            SizedBox(height: 4.h),
                            _TallyTable(
                              rows: [
                                for (final pool in versusPools)
                                  if (result.score.byPool[pool]
                                      case final tally?)
                                    (_poolNames[pool]!, tally),
                                (
                                  '${_short(a)} with White',
                                  result.score.aAsWhite,
                                ),
                                (
                                  '${_short(a)} with Black',
                                  result.score.aAsBlack,
                                ),
                              ],
                            ),
                            if (_caveat(result) case final caveat?)
                              Padding(
                                padding: EdgeInsets.only(top: 6.h),
                                child: Align(
                                  alignment: AlignmentDirectional.centerStart,
                                  child: Text(
                                    caveat,
                                    style: discoveryType(
                                      context,
                                      DiscoveryType.meta,
                                      color: colors.textTertiary,
                                    ),
                                  ),
                                ),
                              ),
                          ],
                        ),
                      )
                    : const SizedBox(width: double.infinity),
              ),
            ] else
              SizedBox(height: 12.h),
          ] else
            SizedBox(height: 4.h),
        ],
      ),
    );
  }

  /// "98 games", "2,920 games".
  static String _gamesLine(VersusResult result) {
    final scored = result.score.total.games;
    return '${NumberFormat.decimalPattern().format(scored)} '
        '${scored == 1 ? 'game' : 'games'}';
  }

  /// What the total leaves out, said once, inside Details: games in play
  /// or forfeited, and games past the read limit.
  static String? _caveat(VersusResult result) {
    final number = NumberFormat.decimalPattern();
    final left = result.games.length - result.score.total.games;
    final parts = [
      if (left > 0)
        '${number.format(left)} ${left == 1 ? 'game' : 'games'} in play or '
            'unplayed, not counted.',
      if (result.capped)
        'Counted over the latest ${number.format(result.games.length)} games.',
    ];
    return parts.isEmpty ? null : parts.join(' ');
  }

  /// "Carlsen" of "Carlsen, Magnus"; a country's own name.
  static String _short(VersusSide side) => side.kind == VersusKind.players
      ? side.name.split(',').first.trim()
      : side.name;
}

/// One side of the card: flag, name and one quiet line, laid toward its own
/// edge. A tap changes it.
class _Side extends StatelessWidget {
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

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final side = this.side;
    final players = kind == VersusKind.players;
    final placeholder = players ? 'Choose player' : 'Choose country';
    final align = end ? CrossAxisAlignment.end : CrossAxisAlignment.start;
    final textAlign = end ? TextAlign.right : TextAlign.left;

    final String name;
    final String? line;
    if (side == null) {
      name = placeholder;
      line = null;
    } else if (players) {
      // "Carlsen" over "GM · 2804": the surname alone fits beside the
      // score (a titled "GM Nakamura" ellipsized), the flag says the
      // federation, and the title rides with the rating.
      name = side.name.split(',').first.trim();
      final title = side.title?.trim();
      final rating = side.rating != null && side.rating! > 0
          ? '${side.rating}'
          : null;
      final parts = [if (title != null && title.isNotEmpty) title, ?rating];
      line = parts.isEmpty ? null : parts.join(' · ');
    } else {
      name = side.name;
      line = null;
    }

    final mark = side == null
        ? Icon(Icons.add_rounded, size: 20, color: colors.iconSecondary)
        // Fixed, as the game cards' flags: width-scaled, a landscape flag
        // outgrew the name under it.
        : FederationFlag(
            federation: side.federation,
            width: 24,
            height: 16,
            borderRadius: BorderRadius.circular(2),
          );

    return Semantics(
      button: true,
      label: side == null ? placeholder : 'Change ${side.label}',
      excludeSemantics: true,
      child: InkWell(
        borderRadius: BorderRadius.circular(12),
        onTap: onTap,
        child: ConstrainedBox(
          constraints: const BoxConstraints(minHeight: 64),
          child: Padding(
            padding: EdgeInsets.symmetric(horizontal: 12.w, vertical: 10.h),
            child: Column(
              mainAxisAlignment: MainAxisAlignment.center,
              crossAxisAlignment: align,
              children: [
                mark,
                SizedBox(height: 6.h),
                Text(
                  name,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  textAlign: textAlign,
                  style: side == null
                      ? discoveryType(
                          context,
                          DiscoveryType.label,
                          color: colors.textSecondary,
                        )
                      : discoveryType(context, DiscoveryType.body),
                ),
                if (line != null && line.isNotEmpty)
                  Text(
                    line,
                    maxLines: 1,
                    textAlign: textAlign,
                    style: discoveryType(
                      context,
                      DiscoveryType.meta,
                      color: colors.textTertiary,
                      tabular: true,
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

/// Side A's wins, the draws and side B's wins, as one bar.
class _TallyBar extends StatelessWidget {
  const _TallyBar({required this.tally});

  final VersusTally tally;

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    // Side A's wins in full ink, side B's a step down, the draws quietest
    // between them: three tones that stay apart in both themes.
    final parts = [
      for (final (count, color) in [
        (tally.aWins, colors.textPrimary),
        (tally.draws, colors.textPrimary.withValues(alpha: 0.22)),
        (tally.bWins, colors.textPrimary.withValues(alpha: 0.55)),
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
    final figure = discoveryType(
      context,
      DiscoveryType.meta,
      color: colors.textPrimary,
      weight: FontWeight.w600,
      tabular: true,
    );
    final word = discoveryType(
      context,
      DiscoveryType.meta,
      color: colors.textTertiary,
    );
    final number = NumberFormat.decimalPattern();
    // "1,049 wins": the count reads first, its word recedes.
    Widget part(int n, String one, TextAlign align) => Text.rich(
      TextSpan(
        children: [
          TextSpan(text: number.format(n), style: figure),
          TextSpan(text: n == 1 ? ' $one' : ' ${one}s', style: word),
        ],
      ),
      textAlign: align,
      maxLines: 1,
    );
    return Row(
      children: [
        Expanded(child: part(tally.aWins, 'win', TextAlign.left)),
        Expanded(child: part(tally.draws, 'draw', TextAlign.center)),
        Expanded(child: part(tally.bWins, 'win', TextAlign.right)),
      ],
    );
  }
}

/// "Rapid   +3 =2 -1   4–2".
/// The Details rows as one table, so the record and score columns line up
/// and take their natural width: a half-point score never wraps.
class _TallyTable extends StatelessWidget {
  const _TallyTable({required this.rows});

  final List<(String, VersusTally)> rows;

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final rowPad = EdgeInsets.symmetric(vertical: 6.h);
    return Table(
      columnWidths: const {
        0: FlexColumnWidth(),
        1: IntrinsicColumnWidth(),
        2: IntrinsicColumnWidth(),
      },
      defaultVerticalAlignment: TableCellVerticalAlignment.middle,
      children: [
        for (final (label, tally) in rows)
          TableRow(
            children: [
              Padding(
                padding: rowPad,
                child: Text(
                  label,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: discoveryType(
                    context,
                    DiscoveryType.label,
                    color: colors.textSecondary,
                  ),
                ),
              ),
              Padding(
                padding: const EdgeInsetsDirectional.only(start: 12, end: 16),
                child: Text(
                  '+${tally.aWins} =${tally.draws} −${tally.bWins}',
                  maxLines: 1,
                  softWrap: false,
                  textAlign: TextAlign.right,
                  style: discoveryType(
                    context,
                    DiscoveryType.meta,
                    color: colors.textTertiary,
                    tabular: true,
                  ),
                ),
              ),
              Text(
                '${versusPoints(tally.aPoints)}–${versusPoints(tally.bPoints)}',
                maxLines: 1,
                softWrap: false,
                textAlign: TextAlign.right,
                style: discoveryType(
                  context,
                  DiscoveryType.label,
                  weight: FontWeight.w600,
                  tabular: true,
                ),
              ),
            ],
          ),
      ],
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
          'each other over every broadcast game ChessEver has between them, '
          'with the games under it.',
          style: body,
        ),
        SizedBox(height: 20.h),
        Text(
          'Details splits the score by FIDE list (classical, rapid, blitz) '
          'and by the colour the left side had. Swap the sides with the '
          'arrows under the score.',
          style: body,
        ),
        SizedBox(height: 20.h),
        Text(
          'Finished games played over the board count. Games still in play '
          'are listed but not scored yet, and forfeits and results with no '
          'move are left out. Two countries can meet thousands of times; '
          'their score is over the latest 3,000 games.',
          style: body,
        ),
      ],
    );
  }
}
