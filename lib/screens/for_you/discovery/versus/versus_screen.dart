import 'package:chessever2/providers/country_dropdown_provider.dart';
import 'package:chessever2/screens/collections/event_view_shell.dart';
import 'package:chessever2/screens/for_you/discovery/versus/versus_models.dart';
import 'package:chessever2/screens/for_you/discovery/versus/versus_pickers.dart';
import 'package:chessever2/screens/for_you/discovery/versus/versus_provider.dart';
import 'package:chessever2/screens/for_you/discovery/widgets/discovery_common.dart';
import 'package:chessever2/screens/for_you/discovery/widgets/discovery_game_cards.dart';
import 'package:chessever2/screens/tour_detail/games_tour/providers/games_list_view_mode_provider.dart';
import 'package:chessever2/theme/app_colors.dart';
import 'package:chessever2/utils/app_typography.dart';
import 'package:chessever2/utils/country_utils.dart';
import 'package:chessever2/utils/haptic_feedback_service.dart';
import 'package:chessever2/utils/responsive_helper.dart';
import 'package:chessever2/widgets/federation_flag.dart';
import 'package:chessever2/widgets/hub_tile.dart' show hubGutter;
import 'package:chessever2/widgets/quick_list_toggles.dart';
import 'package:flutter/material.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:intl/intl.dart';

/// Versus: the head-to-head score of two players, or of two countries, over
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
    title: 'Versus',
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

  @override
  void initState() {
    super.initState();
    // Countries opens on the reader's own country, the one Countrymen
    // shows, so one pick makes a matchup.
    if (widget.kind == VersusKind.countries && _side(0).state == null) {
      final iso2 = ref.read(countryDropdownProvider).valueOrNull?.countryCode;
      if (iso2 != null && iso2.isNotEmpty) {
        final code = CountryUtils.toFideCode(iso2);
        if (CountryUtils.fideCodeToCountryName.containsKey(code)) {
          _side(0).state = VersusSide.country(code);
        }
      }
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

    final slivers = <Widget>[
      SliverToBoxAdapter(
        child: Padding(
          padding: EdgeInsets.fromLTRB(hubGutter, 12.h, hubGutter, 16.h),
          child: _VersusPicker(
            kind: widget.kind,
            a: a,
            b: b,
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
          slivers.add(
            SliverToBoxAdapter(
              child: Padding(
                padding: EdgeInsets.fromLTRB(hubGutter, 0, hubGutter, 20.h),
                child: _VersusScoreCard(pair: pair, result: value),
              ),
            ),
          );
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
            slivers.add(
              DiscoveryGameList(
                key: ValueKey('versus_games_${pair.a.id}_${pair.b.id}'),
                sliver: true,
                games: value.games,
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

/// The two sides, A on the left and B on the right, "vs" between them; a
/// tap on a side changes it, the middle swaps them.
class _VersusPicker extends StatelessWidget {
  const _VersusPicker({
    required this.kind,
    required this.a,
    required this.b,
    required this.onPick,
    required this.onSwap,
  });

  final VersusKind kind;
  final VersusSide? a;
  final VersusSide? b;
  final ValueChanged<int> onPick;
  final VoidCallback? onSwap;

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    return Row(
      children: [
        Expanded(
          child: _SideSlot(
            key: const ValueKey('versus_slot_a'),
            kind: kind,
            side: a,
            onTap: () => onPick(0),
          ),
        ),
        SizedBox(
          width: 48.w,
          child: Semantics(
            button: onSwap != null,
            label: 'Swap sides',
            excludeSemantics: true,
            child: InkWell(
              key: const ValueKey('versus_swap'),
              customBorder: const CircleBorder(),
              onTap: onSwap,
              child: SizedBox(
                height: 48,
                child: Center(
                  child: Text(
                    'vs',
                    style: AppTypography.textMdMedium.copyWith(
                      color: colors.textSecondary,
                    ),
                  ),
                ),
              ),
            ),
          ),
        ),
        Expanded(
          child: _SideSlot(
            key: const ValueKey('versus_slot_b'),
            kind: kind,
            side: b,
            onTap: () => onPick(1),
          ),
        ),
      ],
    );
  }
}

class _SideSlot extends StatelessWidget {
  const _SideSlot({
    super.key,
    required this.kind,
    required this.side,
    required this.onTap,
  });

  final VersusKind kind;
  final VersusSide? side;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final side = this.side;
    final placeholder = kind == VersusKind.players
        ? 'Choose player'
        : 'Choose country';
    final subtitle = side == null
        ? null
        : kind == VersusKind.players
        ? [
            if (side.federation != null && side.federation!.isNotEmpty)
              side.federation!,
            if (side.rating != null && side.rating! > 0) '${side.rating}',
          ].join(' · ')
        : side.id;
    return Semantics(
      button: true,
      label: side == null ? placeholder : 'Change ${side.label}',
      excludeSemantics: true,
      child: Material(
        color: colors.surface,
        borderRadius: BorderRadius.circular(14),
        child: InkWell(
          borderRadius: BorderRadius.circular(14),
          onTap: onTap,
          child: ConstrainedBox(
            constraints: BoxConstraints(minHeight: 84.h),
            child: Padding(
              padding: EdgeInsets.symmetric(horizontal: 12.w, vertical: 12.h),
              child: Column(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  if (side == null)
                    Icon(
                      Icons.add_rounded,
                      size: 22.ic,
                      color: colors.iconSecondary,
                    )
                  else
                    FederationFlag(
                      federation: side.federation,
                      width: 26.w,
                      height: 18.w,
                      borderRadius: BorderRadius.circular(3),
                    ),
                  SizedBox(height: 8.h),
                  Text(
                    side?.label ?? placeholder,
                    maxLines: 2,
                    textAlign: TextAlign.center,
                    overflow: TextOverflow.ellipsis,
                    style: AppTypography.textSmMedium.copyWith(
                      color: side == null
                          ? colors.textSecondary
                          : colors.textPrimary,
                    ),
                  ),
                  if (subtitle != null && subtitle.isNotEmpty) ...[
                    SizedBox(height: 2.h),
                    Text(
                      subtitle,
                      maxLines: 1,
                      style: AppTypography.textXsRegular.copyWith(
                        color: colors.textSecondary,
                        fontFeatures: const [FontFeature.tabularFigures()],
                      ),
                    ),
                  ],
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// The score: points each, the win / draw / loss bar, then the score split
/// by FIDE list and by side A's colour.
class _VersusScoreCard extends StatelessWidget {
  const _VersusScoreCard({required this.pair, required this.result});

  final VersusPair pair;
  final VersusResult result;

  static const _poolNames = {
    'standard': 'Classical',
    'rapid': 'Rapid',
    'blitz': 'Blitz',
  };

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final score = result.score;
    final total = score.total;
    final number = NumberFormat.decimalPattern();
    final figures = const [FontFeature.tabularFigures()];
    final played = result.games.length;
    final note = [
      '${number.format(total.games)} ${total.games == 1 ? 'game' : 'games'} scored',
      if (played > total.games)
        '${number.format(played - total.games)} not scored',
      if (result.capped) 'latest ${number.format(played)} games read',
    ].join(' · ');

    return Container(
      key: const ValueKey('versus_score_card'),
      padding: EdgeInsets.fromLTRB(16.w, 16.h, 16.w, 14.h),
      decoration: BoxDecoration(
        color: colors.surface,
        borderRadius: BorderRadius.circular(16),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Semantics(
            label:
                '${pair.a.label} ${versusPoints(total.aPoints)}, '
                '${pair.b.label} ${versusPoints(total.bPoints)}',
            excludeSemantics: true,
            child: Row(
              children: [
                Expanded(
                  child: Text(
                    versusPoints(total.aPoints),
                    textAlign: TextAlign.right,
                    style: AppTypography.displaySmBold.copyWith(
                      color: colors.textPrimary,
                      fontFeatures: figures,
                    ),
                  ),
                ),
                Padding(
                  padding: EdgeInsets.symmetric(horizontal: 14.w),
                  child: Text(
                    '–',
                    style: AppTypography.displaySmRegular.copyWith(
                      color: colors.textTertiary,
                    ),
                  ),
                ),
                Expanded(
                  child: Text(
                    versusPoints(total.bPoints),
                    style: AppTypography.displaySmBold.copyWith(
                      color: colors.textPrimary,
                      fontFeatures: figures,
                    ),
                  ),
                ),
              ],
            ),
          ),
          SizedBox(height: 12.h),
          _TallyBar(tally: total),
          SizedBox(height: 8.h),
          _TallyLegend(tally: total),
          if (score.byPool.isNotEmpty || total.games > 0) ...[
            SizedBox(height: 14.h),
            Divider(height: 1, color: colors.divider),
            SizedBox(height: 6.h),
            for (final pool in versusPools)
              if (score.byPool[pool] case final tally?)
                _TallyRow(label: _poolNames[pool]!, tally: tally),
            _TallyRow(
              label: '${_short(pair.a)} with White',
              tally: score.aAsWhite,
            ),
            _TallyRow(
              label: '${_short(pair.a)} with Black',
              tally: score.aAsBlack,
            ),
          ],
          SizedBox(height: 10.h),
          Text(
            note,
            style: AppTypography.textXsRegular.copyWith(
              color: colors.textSecondary,
            ),
          ),
        ],
      ),
    );
  }

  /// "Carlsen" of "Carlsen, Magnus"; a country's own name.
  static String _short(VersusSide side) => side.kind == VersusKind.players
      ? side.name.split(',').first.trim()
      : side.name;
}

/// Side A's wins, the draws and side B's wins, as one bar.
class _TallyBar extends StatelessWidget {
  const _TallyBar({required this.tally});

  final VersusTally tally;

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final parts = [
      (tally.aWins, colors.textPrimary),
      (tally.draws, colors.textTertiary),
      (tally.bWins, colors.surfaceInverse.withValues(alpha: 0.45)),
    ];
    return ClipRRect(
      borderRadius: BorderRadius.circular(4),
      child: SizedBox(
        height: 8,
        child: tally.games == 0
            ? ColoredBox(color: colors.surfaceRecessed)
            : Row(
                children: [
                  for (final (count, color) in parts)
                    if (count > 0)
                      Expanded(
                        flex: count,
                        child: ColoredBox(color: color),
                      ),
                ],
              ),
      ),
    );
  }
}

class _TallyLegend extends StatelessWidget {
  const _TallyLegend({required this.tally});

  final VersusTally tally;

  @override
  Widget build(BuildContext context) {
    final style = AppTypography.textXsMedium.copyWith(
      color: context.colors.textSecondary,
      fontFeatures: const [FontFeature.tabularFigures()],
    );
    String plural(int n, String one) => '$n ${n == 1 ? one : '${one}s'}';
    return Row(
      children: [
        Text(plural(tally.aWins, 'win'), style: style),
        const Spacer(),
        Text(plural(tally.draws, 'draw'), style: style),
        const Spacer(),
        Text(plural(tally.bWins, 'win'), style: style),
      ],
    );
  }
}

/// "Rapid   +3 =2 -1   4–2".
class _TallyRow extends StatelessWidget {
  const _TallyRow({required this.label, required this.tally});

  final String label;
  final VersusTally tally;

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final figures = const [FontFeature.tabularFigures()];
    return ConstrainedBox(
      constraints: const BoxConstraints(minHeight: 32),
      child: Row(
        children: [
          Expanded(
            child: Text(
              label,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: AppTypography.textSmRegular.copyWith(
                color: colors.textSecondary,
              ),
            ),
          ),
          Text(
            '+${tally.aWins} =${tally.draws} −${tally.bWins}',
            style: AppTypography.textSmRegular.copyWith(
              color: colors.textSecondary,
              fontFeatures: figures,
            ),
          ),
          SizedBox(
            width: 72.w,
            child: Text(
              '${versusPoints(tally.aPoints)}–${versusPoints(tally.bPoints)}',
              textAlign: TextAlign.right,
              style: AppTypography.textSmMedium.copyWith(
                color: colors.textPrimary,
                fontFeatures: figures,
              ),
            ),
          ),
        ],
      ),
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
          'Head to head',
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
          'The score splits by FIDE list (classical, rapid, blitz) and by the '
          "colour the left side had. Swap the sides with the 'vs' between "
          'them.',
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
