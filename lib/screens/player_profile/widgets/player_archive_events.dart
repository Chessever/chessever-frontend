import 'package:chessever2/screens/chessboard/chess_board_screen_new.dart';
import 'package:chessever2/screens/chessboard/provider/chess_board_screen_provider_new.dart';
import 'package:chessever2/screens/library/widgets/add_to_folder_sheet.dart';
import 'package:chessever2/screens/library/widgets/gamebase_search_game_card.dart';
import 'package:chessever2/screens/my_prep/models/prep_models.dart';
import 'package:chessever2/screens/my_prep/prep_access.dart';
import 'package:chessever2/screens/my_prep/providers/prep_providers.dart';
import 'package:chessever2/screens/my_prep/services/prep_analysis.dart';
import 'package:chessever2/screens/my_prep/tabs/prep_games_tab.dart';
import 'package:chessever2/screens/my_prep/widgets/prep_filters.dart';
import 'package:chessever2/screens/player_profile/utils/player_profile_event_groups.dart';
import 'package:chessever2/screens/player_profile/widgets/player_profile_sources.dart';
import 'package:chessever2/screens/tour_detail/games_tour/models/games_tour_model.dart';
import 'package:chessever2/services/game_tree/game_tree_service.dart';
import 'package:chessever2/theme/app_colors.dart';
import 'package:chessever2/utils/app_typography.dart';
import 'package:chessever2/utils/responsive_helper.dart';
import 'package:flutter/material.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';

class PlayerArchiveEvents extends ConsumerStatefulWidget {
  const PlayerArchiveEvents({
    super.key,
    required this.pool,
    required this.controller,
    required this.fideId,
    required this.playerName,
  });

  final PlayerPrepPool pool;
  final ScrollController controller;
  final int? fideId;
  final String playerName;

  @override
  ConsumerState<PlayerArchiveEvents> createState() =>
      _PlayerArchiveEventsState();
}

class _PlayerArchiveEventsState extends ConsumerState<PlayerArchiveEvents> {
  // The Events tab keys this widget by profile and pool, so folds stay scoped.
  final _expanded = <DateTime?>{};

  @override
  Widget build(BuildContext context) {
    final pool = widget.pool;
    final provider = pool.analysis;
    if (provider == null) {
      final source = pool.account?.source;
      final id = widget.fideId;
      return _message(
        title: 'No games downloaded for this source',
        action: id != null && source != null && source != PrepSource.manual
            ? PlayerPoolDownload(
                fideId: id,
                name: widget.playerName,
                pool: pool,
              )
            : null,
      );
    }
    void retry() {
      if (pool.combined) {
        ref.invalidate(
          prepSourceAnalysisProvider((
            profileId: pool.profile!.id,
            accountKey: null,
          )),
        );
      }
      ref.invalidate(provider);
    }

    final result = ref.watch(provider);
    if (result.isLoading) {
      return _message(
        title: 'Reading downloaded games…',
        action: const LinearProgressIndicator(),
      );
    }
    final analysis = result.valueOrNull;
    if (result.hasError || analysis == null) {
      return _message(
        title: 'Could not read downloaded games',
        action: TextButton(onPressed: retry, child: const Text('Retry')),
      );
    }
    // The shared Prep provider can return partial rows to its tree after an
    // explicit cancel. Do not publish those rows as this archive's groups.
    if (GameTreeService.cancelRequested(analysis.profileId)) {
      return _message(
        title: 'Game indexing was interrupted',
        action: TextButton(
          onPressed: retry,
          child: const Text('Finish indexing'),
        ),
      );
    }
    if (analysis.games.isEmpty) {
      return _message(title: 'No indexed games in this source');
    }
    final groups = ref.watch(_archiveGroups(analysis));
    final dates = MaterialLocalizations.of(context);
    void open(String title, List<PrepGame> games) async {
      if (!await ensurePrepAccess(context, feature: 'prep_games') ||
          !context.mounted) {
        return;
      }
      await Navigator.of(context).push<void>(
        MaterialPageRoute<void>(
          builder: (_) => _ArchiveGroupGames(
            title: title,
            profilePool: pool,
            analysis: analysis,
            games: games,
          ),
        ),
      );
    }

    final tournaments = groups.tournaments;
    final unidentified = groups.unidentified;
    // Only expanded games have list entries. Cards and PGNs are lazy even
    // inside those sections because they share the Events scroll view.
    final days = <({DateTime? date, List<PrepGame> games, PrepGame? game})>[];
    void addDay(DateTime? date, List<PrepGame> games) {
      days.add((date: date, games: games, game: null));
      if (_expanded.contains(date)) {
        for (final game in games) {
          days.add((date: date, games: games, game: game));
        }
      }
    }

    for (final day in groups.playDays) {
      addDay(day.date, day.games);
    }
    if (groups.undatedOnline.isNotEmpty) {
      addDay(null, groups.undatedOnline);
    }

    final dayHeader = tournaments.length + 2;
    final dayEnd = dayHeader + (days.isEmpty ? 0 : 1 + days.length);
    final itemCount = dayEnd + (unidentified.isEmpty ? 0 : 1);
    return ListView.builder(
      key: PageStorageKey('archive-events:${pool.profile?.id}:${pool.id}'),
      controller: widget.controller,
      padding: const EdgeInsets.fromLTRB(16, 8, 16, 16),
      itemCount: itemCount,
      itemBuilder: (context, index) {
        if (index == 0) {
          return Padding(
            padding: const EdgeInsets.fromLTRB(4, 8, 4, 12),
            child: Text(pool.scopeLabel),
          );
        }
        if (index == 1) {
          return _heading(
            context,
            tournaments.isEmpty
                ? 'No named tournaments'
                : 'Tournaments (${tournaments.length})',
          );
        }
        if (index < dayHeader) {
          final group = tournaments[index - 2];
          return _row(
            group.title,
            group.games,
            Icons.emoji_events_outlined,
            open,
          );
        }
        if (days.isNotEmpty && index == dayHeader) {
          return _heading(context, 'Play days');
        }
        if (index < dayEnd) {
          final day = days[index - dayHeader - 1];
          if (day.game case final game?) {
            return _PlayDayGame(
              key: ValueKey(analysis.gameId(game)),
              analysis: analysis,
              game: game,
              onOpen: () => _openDayGame(analysis, day.games, game),
            );
          }
          final date = day.date;
          return _PlayDayHeader(
            key: ValueKey(date),
            dateLabel: date == null
                ? 'Games with no recorded date'
                : dates.formatFullDate(date),
            gameCount: day.games.length,
            isExpanded: _expanded.contains(date),
            onToggle: () => _toggleDay(date),
          );
        }
        return _row(
          'Games without an identified event',
          unidentified,
          Icons.sports_esports_outlined,
          open,
        );
      },
    );
  }

  Future<void> _toggleDay(DateTime? date) async {
    if (_expanded.contains(date)) {
      setState(() => _expanded.remove(date));
      return;
    }
    // The former day route gated its game list; expanding it inline should
    // not expose the cards (and their PGN actions) without the same access.
    if (!await ensurePrepAccess(context, feature: 'prep_games') || !mounted) {
      return;
    }
    setState(() => _expanded.add(date));
  }

  Future<void> _openDayGame(
    PrepAnalysis analysis,
    List<PrepGame> dayGames,
    PrepGame game,
  ) async {
    if (!await ensurePrepAccess(context, feature: 'prep_games') || !mounted) {
      return;
    }
    // Prep's board swipes through nearby games, scoped to this day and pool.
    final index = dayGames.indexOf(game);
    final start = (index - 25).clamp(0, dayGames.length);
    final end = (index + 26).clamp(0, dayGames.length);
    final models = <GamesTourModel>[];
    int? selected;
    for (var i = start; i < end; i++) {
      final model = ref.read(
        prepGameCardProvider((analysis: analysis, game: dayGames[i])),
      );
      if (model == null) continue;
      if (i == index) selected = models.length;
      models.add(model);
    }
    if (selected == null) return;
    final selectedIndex = selected;
    ref.read(chessboardViewFromProviderNew.notifier).state =
        ChessboardView.tour;
    await Navigator.of(context).push<void>(
      MaterialPageRoute<void>(
        builder: (_) => ChessBoardScreenNew(
          currentIndex: selectedIndex,
          games: models,
          viewSource: ChessboardView.tour,
          showGamebaseButton: false,
          disableGamebaseOverlayByDefault: true,
        ),
      ),
    );
  }

  Widget _message({required String title, Widget? action}) => ListView(
    controller: widget.controller,
    padding: const EdgeInsets.all(16),
    children: [
      Text(title),
      if (action != null) ...[
        const SizedBox(height: 8),
        Align(alignment: Alignment.centerLeft, child: action),
      ],
    ],
  );

  Widget _heading(BuildContext context, String name) => Padding(
    padding: const EdgeInsets.fromLTRB(4, 12, 4, 4),
    child: Text(name, style: Theme.of(context).textTheme.titleSmall),
  );

  Widget _row(
    String title,
    List<PrepGame> games,
    IconData icon,
    void Function(String, List<PrepGame>) onOpen,
  ) => ListTile(
    leading: Icon(icon),
    title: Text(title),
    subtitle: Text('${games.length} ${games.length == 1 ? 'game' : 'games'}'),
    trailing: const Icon(Icons.chevron_right),
    onTap: () => onOpen(title, games),
  );
}

/// Match the date/count row and expansion chevron used in Events.
class _PlayDayHeader extends StatelessWidget {
  const _PlayDayHeader({
    super.key,
    required this.dateLabel,
    required this.gameCount,
    required this.isExpanded,
    required this.onToggle,
  });

  final String dateLabel;
  final int gameCount;
  final bool isExpanded;
  final VoidCallback onToggle;

  @override
  Widget build(BuildContext context) {
    final radius = BorderRadius.circular(12.br);
    final style = AppTypography.textMdMedium.copyWith(
      color: context.colors.textPrimary,
      fontWeight: FontWeight.w600,
      height: 1.2,
    );
    return Padding(
      padding: EdgeInsets.only(top: 8.h),
      child: Semantics(
        expanded: isExpanded,
        child: InkWell(
          onTap: onToggle,
          borderRadius: radius,
          child: Ink(
            padding: EdgeInsets.symmetric(horizontal: 16.sp, vertical: 14.sp),
            decoration: BoxDecoration(
              color: context.colors.surfaceRecessed,
              borderRadius: radius,
              border: Border.all(
                color: context.colors.textPrimary.withValues(alpha: 0.1),
              ),
            ),
            child: Row(
              children: [
                // A long date gives way; the count always shows whole.
                Expanded(
                  child: Row(
                    children: [
                      Flexible(
                        child: Text(
                          dateLabel,
                          style: style,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                        ),
                      ),
                      Text(
                        ' • $gameCount ${gameCount == 1 ? 'game' : 'games'}',
                        style: style,
                        maxLines: 1,
                        softWrap: false,
                      ),
                    ],
                  ),
                ),
                SizedBox(width: 12.w),
                Icon(
                  isExpanded
                      ? Icons.keyboard_arrow_up_rounded
                      : Icons.keyboard_arrow_down_rounded,
                  color: context.textInk(0.5),
                  size: 20.sp,
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _PlayDayGame extends ConsumerWidget {
  const _PlayDayGame({
    super.key,
    required this.analysis,
    required this.game,
    required this.onOpen,
  });

  final PrepAnalysis analysis;
  final PrepGame game;
  final VoidCallback onOpen;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final model = ref.watch(
      prepGameCardProvider((analysis: analysis, game: game)),
    );
    if (model == null) return const SizedBox.shrink();
    return Padding(
      padding: EdgeInsets.only(top: 8.h),
      child: GamebaseSearchGameCard(
        game: model,
        allGames: [model],
        gameIndex: 0,
        showRound: true,
        showGamebaseButton: false,
        onAdd: () => showAddToFolderSheet(context: context, game: model),
        onTap: onOpen,
      ),
    );
  }
}

final _archiveGroups = Provider.autoDispose
    .family<PlayerArchiveEventGroups, PrepAnalysis>(
      (ref, analysis) => groupPlayerArchiveGames(analysis.games),
    );

class _ArchiveGroupGames extends StatefulWidget {
  const _ArchiveGroupGames({
    required this.title,
    required this.profilePool,
    required this.analysis,
    required this.games,
  });

  final String title;
  final PlayerPrepPool profilePool;
  final PrepAnalysis analysis;
  final List<PrepGame> games;

  @override
  State<_ArchiveGroupGames> createState() => _ArchiveGroupGamesState();
}

class _ArchiveGroupGamesState extends State<_ArchiveGroupGames> {
  PrepFilter _filter = const PrepFilter();

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: Text(widget.title)),
    body: SafeArea(
      child: PrepGamesTab(
        profile: widget.profilePool.profile,
        analysis: widget.analysis,
        games: _filter.isActive
            ? widget.games.where(_filter.matches).toList()
            : widget.games,
        filter: _filter,
        onFilterChanged: (filter) => setState(() => _filter = filter),
      ),
    ),
  );
}
