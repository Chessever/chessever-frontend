import 'dart:math' as math;

import 'package:chessever2/providers/country_dropdown_provider.dart';
import 'package:chessever2/providers/favorite_players_provider.dart';
import 'package:chessever2/screens/standings/providers/player_utils_provider.dart'
    show storedFavoriteFor;
import 'package:chessever2/repository/favorites/models/favorite_player.dart';
import 'package:chessever2/screens/favorites/story/favorite_story.dart'
    show StoryPlayer, storyPlace;
import 'package:chessever2/screens/favorites/story/story_face.dart'
    show largePlayerPhotoUrl;
import 'package:chessever2/screens/favorites/tabs/favorites_players_tab.dart'
    show playerPhotoProvider;
import 'package:chessever2/screens/group_event/widget/empty_widget.dart';
import 'package:chessever2/screens/standings/performance/performance_event.dart';
import 'package:chessever2/screens/standings/performance/performance_event_provider.dart';
import 'package:chessever2/screens/standings/performance/performance_look.dart';
import 'package:chessever2/screens/standings/performance/performance_story.dart'
    show performancePoints;
import 'package:chessever2/screens/standings/player_standing_model.dart';
import 'package:chessever2/screens/standings/steps/standings_podium.dart';
import 'package:chessever2/screens/standings/steps/standings_steps.dart';
import 'package:chessever2/screens/tour_detail/player_tour/player_tour_screen_provider.dart'
    show filterStandingsByQuery;
import 'package:chessever2/screens/tour_detail/what_to_watch/what_to_watch.dart';
import 'package:chessever2/screens/tour_detail/what_to_watch/what_to_watch_bar.dart';
import 'package:chessever2/screens/tour_detail/widgets/event_games_list_end.dart';
import 'package:chessever2/theme/app_colors.dart';
import 'package:chessever2/utils/app_typography.dart';
import 'package:chessever2/utils/haptic_feedback_service.dart';
import 'package:chessever2/utils/responsive_helper.dart';
import 'package:chessever2/utils/text_scale.dart';
import 'package:chessever2/widgets/federation_flag.dart';
import 'package:chessever2/widgets/retrying_network_image.dart';
import 'package:flutter/material.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';

/// Whose rows the Standings tab of a tour is down to: favorites, countrymen,
/// or everybody (null). The share sheet opens on the same players.
final standingsFilterProvider = StateProvider.autoDispose
    .family<WatchFilter?, String>((ref, tourId) => null);

/// The rows of the reader's favorite players.
Set<StandingsStepRow> favoriteStandingsRows(
  StandingsSteps table,
  List<FavoritePlayer> favorites,
) => {
  if (favorites.isNotEmpty)
    for (final row in table.rows)
      if (storedFavoriteFor(
            favorites,
            fideId: row.player.fideId?.toString(),
            name: row.player.name,
            countryCode: row.player.countryCode,
          ) !=
          null)
        row,
};

/// The rows of the reader's countrymen. [country] is an ISO2 code.
Set<StandingsStepRow> countrymenStandingsRows(
  StandingsSteps table,
  String country,
) => {
  if (country.isNotEmpty)
    for (final row in table.rows)
      if (row.country == country) row,
};

/// The Standings tab of an individual event: the first three with their
/// photos, then one step for every score. A big field starts with its first
/// steps open; the lower ones are a wall of flags that a tap turns into
/// names.
class StandingsStepsView extends ConsumerStatefulWidget {
  const StandingsStepsView({
    super.key,
    required this.tourId,
    required this.table,
    required this.isSection,
    required this.controller,
    required this.query,
    required this.favorites,
    required this.onOpen,
    required this.onMenu,
  });

  final String tourId;
  final StandingsSteps table;

  /// Only one of the event's tables: the event's places are not its places.
  final bool isSection;
  final ScrollController controller;
  final String query;
  final List<FavoritePlayer> favorites;

  /// Both are handed the row's own context: a menu rises from it.
  final void Function(BuildContext context, PlayerStandingModel player) onOpen;
  final void Function(
    BuildContext context,
    PlayerStandingModel player, {
    required bool isFavorite,
  })
  onMenu;

  @override
  ConsumerState<StandingsStepsView> createState() => _StandingsStepsViewState();
}

class _StandingsStepsViewState extends ConsumerState<StandingsStepsView>
    with SingleTickerProviderStateMixin {
  /// The steps the reader opened or folded, by score.
  final Map<double?, bool> _open = {};

  /// Where each step starts, from the last layout.
  final Map<double?, double> _tops = {};

  /// The step that was just opened comes in softly.
  double? _justOpened;
  late final AnimationController _coming = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 220),
    value: 1,
  );
  late final Animation<double> _comingIn = CurvedAnimation(
    parent: _coming,
    curve: Curves.easeOut,
  );

  StandingsSteps? _readTable;
  List<FavoritePlayer>? _readFavorites;
  String? _readCountry;
  Set<StandingsStepRow> _mine = const {};
  Set<StandingsStepRow> _countrymen = const {};

  /// The favorites or the country came after the table: the chips' row has
  /// its height from the start, so that nothing moves down for them.
  bool _holdsChips = false;

  @override
  void didUpdateWidget(StandingsStepsView oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.tourId != widget.tourId) {
      _open.clear();
      _tops.clear();
    }
  }

  @override
  void dispose() {
    _coming.dispose();
    super.dispose();
  }

  void _toggle(StandingsStep step, {required bool open}) {
    HapticFeedbackService.selection();
    final top = _tops[step.points];
    final controller = widget.controller;
    // Folded from its middle, the step would drop the reader somewhere below:
    // stay with it.
    if (!open && top != null && controller.hasClients) {
      if (controller.offset > top) controller.jumpTo(top);
    }
    setState(() {
      _open[step.points] = open;
      _justOpened = open ? step.points : null;
    });
    if (open && !MediaQuery.disableAnimationsOf(context)) {
      _coming.forward(from: 0);
    }
  }

  @override
  Widget build(BuildContext context) {
    final table = widget.table;
    final land = ref.watch(countryDropdownProvider);
    final country = land.valueOrNull?.countryCode.toUpperCase() ?? '';
    _holdsChips =
        _holdsChips ||
        !land.hasValue && land.isLoading ||
        ref.watch(
          favoritePlayersProviderNew.select(
            (players) => !players.hasValue && players.isLoading,
          ),
        );
    if (!identical(_readTable, table) ||
        !identical(_readFavorites, widget.favorites)) {
      _mine = favoriteStandingsRows(table, widget.favorites);
    }
    if (!identical(_readTable, table) || _readCountry != country) {
      _countrymen = countrymenStandingsRows(table, country);
    }
    _readTable = table;
    _readFavorites = widget.favorites;
    _readCountry = country;

    final chosen = ref.watch(standingsFilterProvider(widget.tourId));
    final filter = switch (chosen) {
      WatchFilter.favorites when _mine.isNotEmpty => chosen,
      WatchFilter.countrymen when _countrymen.isNotEmpty => chosen,
      _ => null,
    };
    final event = widget.isSection
        ? null
        : ref.watch(performanceEventProvider(widget.tourId)).valueOrNull;

    Widget? list;
    double? listWidth;
    // The steps are a dense table: they take a little of the reader's larger
    // type and keep their columns.
    return CappedTextScale(
      maxScale: 1.2,
      child: LayoutBuilder(
        builder: (context, box) {
          // The page's bar folds away while the list scrolls, and gives it
          // another height on every frame. Only a new width is a new table:
          // the same widget again rebuilds nothing.
          final width = math.min(box.maxWidth, performanceColumn);
          if (list == null || width != listWidth) {
            listWidth = width;
            list = Builder(
              builder: (context) => _list(
                context,
                width: width,
                country: country,
                filter: filter,
                event: event,
              ),
            );
          }
          return list!;
        },
      ),
    );
  }

  Widget _list(
    BuildContext context, {
    required double width,
    required String country,
    required WatchFilter? filter,
    required PerformanceEvent? event,
  }) {
    final table = widget.table;
    final grown = MediaQuery.textScalerOf(context).scale(16) / 16;
    final u = _Units(grown);
    final searching = widget.query.trim().isNotEmpty;
    final whole = filter == null && !searching;
    final found = !searching
        ? null
        : {
            for (final player in filterStandingsByQuery([
              for (final row in table.rows) row.player,
            ], widget.query))
              player,
          };
    bool isIn(StandingsStepRow row) =>
        switch (filter) {
          WatchFilter.favorites => _mine.contains(row),
          WatchFilter.countrymen => _countrymen.contains(row),
          _ => true,
        } &&
        (found == null || found.contains(row.player));
    // A table of the top boards alone ranks nobody.
    final ranks = event == null || event.table.isNotEmpty;
    final podium = whole && table.hasPodium && ranks;
    final onPodium = podium
        ? table.rows.take(3).toSet()
        : const <StandingsStepRow>{};
    final moves = event == null || event.finished
        ? const <StandingsStepRow, int>{}
        : standingsMoves(table, event);

    final steps = <Widget>[];
    // How many names the open steps show before the rest folds.
    final room = podium ? 9 : 12;
    var shown = 0;
    var folded = false;
    for (final step in table.steps) {
      final rows = [
        for (final row in step.rows)
          if (isIn(row) && !onPodium.contains(row)) row,
      ];
      if (rows.isEmpty) continue;
      final folds = table.folds && whole;
      // One flag is as tall as its player's name.
      final alone = rows.length == 1;
      final opens = !folds || alone || !folded && shown + rows.length <= room;
      // Half of a big field may share the first score: its best tiebreaks
      // stand there by name.
      final leads = !opens && shown == 0 ? 10 : 0;
      if (alone) {
        if (!folded) shown++;
      } else if (opens) {
        shown += rows.length;
      } else {
        folded = true;
        shown += leads;
      }
      // Folded by hand, a step is still open under a filter or a search: it
      // has nothing to tap there.
      final open = !folds || alone || (_open[step.points] ?? opens);
      final named = open
          ? rows
          : [
              for (final (index, row) in rows.indexed)
                if (index < leads || _mine.contains(row)) row,
            ];
      final flags = open
          ? const <StandingsStepRow>[]
          : [
              for (final (index, row) in rows.indexed)
                if (index >= leads && !_mine.contains(row)) row,
            ];
      steps.add(
        _StepSliver(
          key: ValueKey(step.points),
          units: u,
          width: width,
          step: step,
          count: folds && !alone ? rows.length : null,
          open: open,
          named: named,
          flags: flags,
          country: country,
          comingIn: _justOpened == step.points && _justOpened != null
              ? _comingIn
              : null,
          onToggle: folds && !alone ? () => _toggle(step, open: !open) : null,
          onLaidOut: (top) => _tops[step.points] = top,
          row: (row) => _StepRow(
            key: ValueKey(
              'standing_${row.player.fideId ?? row.player.gamebasePlayerId ?? row.player.name}',
            ),
            row: row,
            favorite: _mine.contains(row),
            moved: moves[row],
            showTiebreaks: whole && open,
            fullName: searching,
            onTap: _card,
            onLongPress: _menu,
          ),
        ),
      );
    }

    return Center(
      // A tablet leaves the rest of its width empty.
      child: SizedBox(
        width: width,
        child: CustomScrollView(
          key: const PageStorageKey<String>('standings_list'),
          controller: widget.controller,
          primary: false,
          slivers: [
            SliverToBoxAdapter(
              child: _Chips(
                tourId: widget.tourId,
                favorites: _mine.length,
                countrymen: _countrymen.length,
                selected: filter,
                showTiebreak: whole && table.hasTiebreaks,
                holds: _holdsChips,
                onPick: () {
                  if (widget.controller.hasClients) widget.controller.jumpTo(0);
                },
              ),
            ),
            if (podium)
              SliverToBoxAdapter(
                child: Padding(
                  padding: const EdgeInsets.only(bottom: _Units.gap),
                  child: StandingsPodium(
                    rows: table.rows,
                    size: u.podium,
                    photo: (row, height) => _PodiumPhoto(row, height: height),
                    isFavorite: _mine.contains,
                    showTiebreaks: table.hasTiebreaks,
                    onTap: _card,
                    onLongPress: _menu,
                  ),
                ),
              ),
            ...steps,
            if (steps.isEmpty)
              SliverToBoxAdapter(
                child: Padding(
                  padding: EdgeInsets.only(top: 48.h),
                  child: const EmptyWidget(
                    title: 'No players found matching your search',
                  ),
                ),
              ),
            SliverPadding(
              padding: EdgeInsets.only(
                bottom: EventGamesListEnd.tableEnd(context),
              ),
            ),
          ],
        ),
      ),
    );
  }

  void _card(BuildContext context, StandingsStepRow row) =>
      widget.onOpen(context, row.player);

  void _menu(BuildContext context, StandingsStepRow row) =>
      widget.onMenu(context, row.player, isFavorite: _mine.contains(row));
}

/// The places won and lost in the round being played, or in the last one.
Map<StandingsStepRow, int> standingsMoves(
  StandingsSteps table,
  PerformanceEvent event,
) {
  // Since the round began, or in the last one when none is on.
  final back = event.roundIsOn ? 1 : 2;
  return {
    for (final row in table.rows)
      if (event.entryOf(row.player.name, row.player.fideId)?.placeAfter
          case final places? when places.length >= back)
        if (places[places.length - back] - row.place case final moved
            when moved != 0)
          row: moved,
  };
}

/// The view's measures. Rows and lines have fixed heights, so a field of a
/// thousand is laid out without building it.
class _Units {
  _Units(this.grown);

  /// How much larger than usual the reader's type is.
  final double grown;

  /// Between two steps, and between the podium's blocks.
  static const gap = 3.0;

  double get scoreWidth => 82.sp * grown;
  double get edge => 16.sp;
  double get end => 14.sp;
  double get row => 40.sp * grown;

  /// Above and under a step's rows.
  double get pad => 4.sp;
  double get flagWidth => 22.sp;
  double get flagHeight => 16.sp;
  double get flagGap => 5.sp;
  double get line => flagHeight + 6.sp;

  double scoreHeight({required bool counted}) =>
      (counted ? 66.sp : 48.sp) * grown;

  StandingsPodiumSize get podium => StandingsPodiumSize(
    photos: [124.sp, 100.sp, 84.sp],
    blocks: [68.sp * grown, 58.sp * grown, 54.sp * grown],
    score: 30.f,
    scores: 23.f,
    name: 15.f,
    names: 13.5.f,
    top: 5.sp,
    edge: edge,
  );
}

class _Chips extends ConsumerWidget {
  const _Chips({
    required this.tourId,
    required this.favorites,
    required this.countrymen,
    required this.selected,
    required this.showTiebreak,
    required this.holds,
    required this.onPick,
  });

  final String tourId;
  final int favorites;
  final int countrymen;
  final WatchFilter? selected;
  final bool showTiebreak;

  /// Keeps the height of a row with chips, whether it has any or not.
  final bool holds;
  final VoidCallback onPick;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final chips = [
      if (favorites > 0) (WatchFilter.favorites, favorites),
      if (countrymen > 0) (WatchFilter.countrymen, countrymen),
    ];
    if (chips.isEmpty && !showTiebreak && !holds) {
      return SizedBox(height: 8.sp);
    }
    return Container(
      constraints: holds ? const BoxConstraints(minHeight: 44) : null,
      padding: EdgeInsets.fromLTRB(16.sp, 0, 14.sp, 0),
      child: Row(
        children: [
          for (final (filter, count) in chips) ...[
            WatchChip(
              key: ValueKey('standings_${filter.name}'),
              filter: filter,
              count: count,
              counted: count == 1 ? 'player' : 'players',
              meaning: watchFilterMeaning(filter, pool: 'standard'),
              selected: filter == selected,
              onTap: () {
                HapticFeedbackService.selection();
                onPick();
                ref.read(standingsFilterProvider(tourId).notifier).state =
                    filter == selected ? null : filter;
              },
            ),
            SizedBox(width: 6.w),
          ],
          const Spacer(),
          if (showTiebreak)
            Padding(
              padding: EdgeInsets.symmetric(vertical: chips.isEmpty ? 8.sp : 0),
              child: Text(
                'Tiebreak',
                style: AppTypography.textXsMedium.copyWith(
                  color: context.colors.textSecondary,
                ),
              ),
            ),
        ],
      ),
    );
  }
}

/// One score and the players on it. The score stays in view for as long as
/// its players do.
class _StepSliver extends StatelessWidget {
  const _StepSliver({
    super.key,
    required this.units,
    required this.width,
    required this.step,
    required this.count,
    required this.open,
    required this.named,
    required this.flags,
    required this.country,
    required this.comingIn,
    required this.onToggle,
    required this.onLaidOut,
    required this.row,
  });

  final _Units units;
  final double width;
  final StandingsStep step;

  /// Said under the score, when the step can be folded.
  final int? count;
  final bool open;
  final List<StandingsStepRow> named;
  final List<StandingsStepRow> flags;
  final String country;
  final Animation<double>? comingIn;
  final VoidCallback? onToggle;
  final ValueChanged<double> onLaidOut;
  final Widget Function(StandingsStepRow row) row;

  @override
  Widget build(BuildContext context) {
    final u = units;
    final perLine = math.max(
      1,
      ((width - u.scoreWidth - u.end + u.flagGap) / (u.flagWidth + u.flagGap))
          .floor(),
    );
    final lines = (flags.length / perLine).ceil();
    final above = named.isEmpty ? 8.sp : 3.sp;
    final list =
        u.pad * 2 +
        named.length * u.row +
        (lines == 0 ? 0 : above + lines * u.line + 3.sp);
    // Always the taller of the two columns: the group takes the ground's
    // width from it.
    final height = math.max(list, u.scoreHeight(counted: count != null) + .5);

    // Every step stands one breath of ink nearer to the page's own ground.
    final ground = Color.alphaBlend(
      context.colors.textPrimary.withValues(
        alpha: math.max(.03, .15 - step.index * .009),
      ),
      context.colors.background,
    );

    Widget players = SliverMainAxisGroup(
      slivers: [
        SliverPadding(padding: EdgeInsets.only(top: u.pad)),
        if (named.isNotEmpty)
          SliverPadding(
            padding: EdgeInsets.only(right: u.end),
            sliver: SliverFixedExtentList.builder(
              itemExtent: u.row,
              itemCount: named.length,
              itemBuilder: (context, index) => row(named[index]),
            ),
          ),
        if (lines > 0)
          SliverPadding(
            padding: EdgeInsets.only(top: above, bottom: 3.sp),
            sliver: SliverFixedExtentList.builder(
              itemExtent: u.line,
              itemCount: lines,
              itemBuilder: (context, index) => _FlagLine(
                units: u,
                players: flags.sublist(
                  index * perLine,
                  math.min(flags.length, (index + 1) * perLine),
                ),
                country: country,
                label: index == 0
                    ? 'Show the ${flags.length} players '
                          '${step.points == null ? 'without a score' : 'on ${performancePoints(step.points!)} points'}'
                    : null,
                onTap: onToggle,
              ),
            ),
          ),
        SliverPadding(padding: EdgeInsets.only(top: u.pad + height - list)),
      ],
    );
    if (comingIn case final opacity?) {
      players = SliverFadeTransition(opacity: opacity, sliver: players);
    }

    final shown = SliverPadding(
      padding: const EdgeInsets.only(bottom: _Units.gap),
      sliver: DecoratedSliver(
        decoration: BoxDecoration(color: ground),
        sliver: SliverCrossAxisGroup(
          slivers: [
            SliverConstrainedCrossAxis(
              maxExtent: u.scoreWidth,
              sliver: PinnedHeaderSliver(
                child: _Score(
                  units: u,
                  points: step.points,
                  count: count,
                  open: open,
                  onTap: onToggle,
                ),
              ),
            ),
            SliverCrossAxisExpanded(flex: 1, sliver: players),
          ],
        ),
      ),
    );
    final away = SliverPadding(
      padding: EdgeInsets.only(top: height + _Units.gap),
    );
    // A step far from the screen is only as tall as it will be.
    return SliverLayoutBuilder(
      builder: (context, constraints) {
        onLaidOut(constraints.precedingScrollExtent);
        return constraints.remainingCacheExtent <= 0 ||
                constraints.scrollOffset + constraints.cacheOrigin >=
                    height + _Units.gap
            ? away
            : shown;
      },
    );
  }
}

class _Score extends StatelessWidget {
  const _Score({
    required this.units,
    required this.points,
    required this.count,
    required this.open,
    required this.onTap,
  });

  final _Units units;
  final double? points;
  final int? count;
  final bool open;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final score = points == null ? '–' : performancePoints(points!);
    final count = this.count;
    return Semantics(
      header: true,
      button: onTap != null,
      expanded: onTap == null ? null : open,
      label:
          '$score ${points == 1 ? 'point' : 'points'}'
          '${count == null ? '' : ', $count players'}',
      excludeSemantics: true,
      onTap: onTap,
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: onTap,
        child: Container(
          height: units.scoreHeight(counted: count != null),
          padding: EdgeInsets.fromLTRB(units.edge, 8.sp, 8.sp, 0),
          alignment: Alignment.topLeft,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              FittedBox(
                fit: BoxFit.scaleDown,
                alignment: Alignment.centerLeft,
                child: Text(
                  score,
                  maxLines: 1,
                  softWrap: false,
                  style: AppTypography.textXlBold.copyWith(
                    fontSize: 29.f,
                    height: 1.08,
                    letterSpacing: -.8,
                    color: context.colors.textPrimary,
                    fontFeatures: const [FontFeature.tabularFigures()],
                  ),
                ),
              ),
              if (count != null)
                Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(
                      '$count',
                      style: AppTypography.textXsMedium.copyWith(
                        fontSize: 12.5.f,
                        height: 1.35,
                        color: context.colors.textSecondary,
                      ),
                    ),
                    Icon(
                      open
                          ? Icons.keyboard_arrow_up_rounded
                          : Icons.keyboard_arrow_down_rounded,
                      size: 17.ic,
                      color: context.colors.textSecondary,
                    ),
                  ],
                ),
            ],
          ),
        ),
      ),
    );
  }
}

/// One line of the wall: the flags of players whose names wait for a tap.
class _FlagLine extends StatelessWidget {
  const _FlagLine({
    required this.units,
    required this.players,
    required this.country,
    required this.label,
    required this.onTap,
  });

  final _Units units;
  final List<StandingsStepRow> players;
  final String country;
  final String? label;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final line = GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: onTap,
      child: Row(
        children: [
          for (final (index, player) in players.indexed) ...[
            if (index > 0) SizedBox(width: units.flagGap),
            DecoratedBox(
              // The reader's own country is framed.
              position: DecorationPosition.foreground,
              decoration: country.isNotEmpty && player.country == country
                  ? BoxDecoration(
                      borderRadius: BorderRadius.circular(2.5),
                      border: Border.all(
                        color: context.colors.textPrimary,
                        width: 2,
                        strokeAlign: BorderSide.strokeAlignOutside,
                      ),
                    )
                  : const BoxDecoration(),
              child: SizedBox(
                width: units.flagWidth,
                height: units.flagHeight,
                child: FederationFlag.hasVisibleFlag(player.player.countryCode)
                    ? FederationFlag(
                        federation: player.player.countryCode,
                        width: units.flagWidth,
                        height: units.flagHeight,
                        borderRadius: BorderRadius.circular(2.5),
                      )
                    // Nobody is left out for a missing country.
                    : DecoratedBox(
                        decoration: BoxDecoration(
                          color: context.colors.textPrimary.withValues(
                            alpha: .18,
                          ),
                          borderRadius: BorderRadius.circular(2.5),
                        ),
                      ),
              ),
            ),
          ],
        ],
      ),
    );
    return label == null
        ? ExcludeSemantics(child: line)
        : Semantics(
            button: true,
            label: label,
            excludeSemantics: true,
            onTap: onTap,
            child: line,
          );
  }
}

/// A player on an open step.
class _StepRow extends StatelessWidget {
  const _StepRow({
    super.key,
    required this.row,
    required this.favorite,
    required this.moved,
    required this.showTiebreaks,
    required this.fullName,
    required this.onTap,
    required this.onLongPress,
  });

  final StandingsStepRow row;
  final bool favorite;

  /// A search also finds first names, so they are shown.
  final bool fullName;

  /// Places up (or down, below zero).
  final int? moved;
  final bool showTiebreaks;
  final void Function(BuildContext context, StandingsStepRow row) onTap;
  final void Function(BuildContext context, StandingsStepRow row) onLongPress;

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final player = row.player;
    final quiet = AppTypography.textXsMedium.copyWith(
      fontSize: 13.f,
      height: 1.2,
      color: colors.textSecondary,
      fontFeatures: const [FontFeature.tabularFigures()],
    );
    final moved = this.moved;
    final up = (moved ?? 0) > 0;
    final full = !fullName
        ? row.name
        : StoryPlayer(
            fideId: player.fideId,
            name: player.name,
            federation: player.countryCode,
          ).fullName;
    return Semantics(
      button: true,
      label: [
        standingsRowLabel(row, favorite: favorite),
        if (moved != null)
          '${up ? 'up' : 'down'} ${moved.abs()} '
              '${moved.abs() == 1 ? 'place' : 'places'}',
      ].join(', '),
      excludeSemantics: true,
      onTap: () => onTap(context, row),
      child: Material(
        type: MaterialType.transparency,
        child: InkWell(
          onTap: () => onTap(context, row),
          onLongPress: () => onLongPress(context, row),
          child: Row(
            children: [
              StandingsPlaceMark(
                row.place,
                width: 31.sp * MediaQuery.textScalerOf(context).scale(1),
                size: 13.f,
              ),
              SizedBox(width: 8.sp),
              if (FederationFlag.hasVisibleFlag(player.countryCode)) ...[
                PerformanceFlag(player.countryCode, height: 14.sp),
                SizedBox(width: 8.sp),
              ],
              Expanded(
                child: Row(
                  children: [
                    Flexible(
                      child: PerformanceName(
                        title: player.title,
                        name: full,
                        candidates: [full, row.name],
                        rating: player.hasRating ? player.score : null,
                        ratingGivesWay: true,
                        minScale: .74,
                        style: AppTypography.textSmSemiBold.copyWith(
                          fontSize: 15.5.f,
                          height: 1.25,
                          color: colors.textPrimary,
                        ),
                      ),
                    ),
                    if (favorite) ...[
                      SizedBox(width: 7.sp),
                      Icon(
                        Icons.favorite_rounded,
                        size: 14.ic,
                        color: colors.danger,
                      ),
                    ],
                    if (moved != null) ...[
                      SizedBox(width: 5.sp),
                      // The glyph is small in its box.
                      SizedBox(
                        width: 13.ic,
                        child: OverflowBox(
                          maxWidth: 24.ic,
                          maxHeight: 24.ic,
                          child: Icon(
                            up
                                ? Icons.arrow_drop_up_rounded
                                : Icons.arrow_drop_down_rounded,
                            size: 24.ic,
                            color: up ? colors.success : colors.danger,
                          ),
                        ),
                      ),
                      Text(
                        '${moved.abs()}',
                        style: quiet.copyWith(
                          fontSize: 12.f,
                          fontWeight: FontWeight.w600,
                          color: up ? colors.success : colors.danger,
                        ),
                      ),
                    ],
                  ],
                ),
              ),
              if (showTiebreaks)
                if (row.tiebreak case final tiebreak?) ...[
                  SizedBox(width: 6.sp),
                  Text(tiebreak, style: quiet),
                  if (row.decider case final decider?) ...[
                    SizedBox(width: 5.sp),
                    Text(
                      decider,
                      style: quiet.copyWith(
                        fontWeight: FontWeight.w600,
                        color: colors.textPrimary,
                      ),
                    ),
                  ],
                ],
            ],
          ),
        ),
      ),
    );
  }
}

/// "1st" on gold, and a plain number from fourth place down.
class StandingsPlaceMark extends StatelessWidget {
  const StandingsPlaceMark(
    this.place, {
    super.key,
    required this.width,
    required this.size,
  });

  final int place;
  final double width;

  /// Of the type.
  final double size;

  @override
  Widget build(BuildContext context) {
    final medal = performancePlaceColors(context, place);
    final style = AppTypography.textXsMedium.copyWith(
      fontSize: size,
      height: 1.2,
      color: medal?.$2 ?? context.colors.textSecondary,
      fontWeight: medal == null ? FontWeight.w500 : FontWeight.w700,
      fontFeatures: const [FontFeature.tabularFigures()],
    );
    return SizedBox(
      width: width,
      child: medal == null
          ? FittedBox(
              fit: BoxFit.scaleDown,
              alignment: Alignment.centerLeft,
              child: Text('$place', maxLines: 1, style: style),
            )
          : DecoratedBox(
              decoration: ShapeDecoration(
                color: medal.$1,
                shape: const StadiumBorder(),
              ),
              child: Padding(
                padding: const EdgeInsets.symmetric(vertical: 2.5),
                child: Text(
                  storyPlace(place),
                  maxLines: 1,
                  softWrap: false,
                  textAlign: TextAlign.center,
                  style: style.copyWith(fontSize: size * .94),
                ),
              ),
            ),
    );
  }
}

/// A podium photo, whole from the top of the head; the flag stands in for a
/// missing one, in the same box.
class _PodiumPhoto extends ConsumerWidget {
  const _PodiumPhoto(this.row, {required this.height});

  final StandingsStepRow row;
  final double height;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final federation = row.player.countryCode;
    final flag = StandingsPhotoFlag(federation, height: 26.sp);
    final photo = ref.watch(playerPhotoProvider(row.player.fideId));
    final quiet = ColoredBox(color: context.colors.skeleton);
    final url = photo.valueOrNull;
    if (url == null || url.isEmpty) return photo.isLoading ? quiet : flag;
    return RetryingNetworkImage(
      imageUrl: largePlayerPhotoUrl(url),
      memCacheWidth: (height * 1.4 * MediaQuery.devicePixelRatioOf(context))
          .round()
          .clamp(160, 640),
      imageBuilder: (context, image) => Image(
        image: image,
        fit: BoxFit.cover,
        alignment: const Alignment(0, -.8),
        width: double.infinity,
        height: height,
        excludeFromSemantics: true,
      ),
      placeholder: (_) => quiet,
      errorWidget: (_) => flag,
    );
  }
}
