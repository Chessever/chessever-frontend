import 'dart:async';
import 'dart:io';
import 'package:chessever2/screens/library/widgets/archive_game_actions.dart';
import 'package:chessever2/screens/library/widgets/library_game_card.dart';
import 'package:chessever2/screens/library/widgets/swipe_action_card.dart';
import 'package:chessever2/widgets/paywall/pgn_copy_access.dart';
import 'package:chessever2/screens/my_prep/providers/prep_providers.dart';
import 'package:chessever2/screens/my_prep/services/prep_index.dart';
import 'package:chessever2/services/game_tree/game_tree_builder.dart';
import 'package:chessever2/services/game_tree/game_tree_codec.dart';
import 'package:flutter/services.dart';
import 'package:chessever2/screens/chessboard/analysis/chess_game.dart';
import 'package:chessever2/screens/chessboard/chess_board_screen_new.dart';
import 'package:chessever2/screens/chessboard/provider/chess_board_screen_provider_new.dart';
import 'package:chessever2/screens/favorites/widgets/games_list_refetch_line.dart';
import 'package:chessever2/screens/library/widgets/add_to_folder_sheet.dart';
import 'package:chessever2/screens/library/widgets/gamebase_search_game_card.dart';
import 'package:chessever2/screens/library/widgets/import_pgn_to_folder_sheet.dart';
import 'package:chessever2/screens/library/widgets/library_context_menu.dart'
    show LibraryMenuAction, showLibraryContextMenu;
import 'package:chessever2/screens/my_prep/prep_access.dart';
import 'package:chessever2/screens/my_prep/prep_actions.dart';
import 'package:chessever2/screens/my_prep/services/prep_analysis.dart';
import 'package:chessever2/screens/my_prep/widgets/prep_common.dart'
    show prepCount;
import 'package:chessever2/screens/my_prep/widgets/prep_filters.dart';
import 'package:chessever2/screens/player_profile/player_profile_data_source.dart';
import 'package:chessever2/screens/player_profile/provider/player_profile_provider.dart'
    show PlayerEventData;
import 'package:chessever2/screens/player_profile/widgets/player_games_event_section.dart';
import 'package:chessever2/screens/player_profile/widgets/player_games_selection.dart';
import 'package:chessever2/screens/player_profile/widgets/player_games_toolbar.dart';
import 'package:chessever2/screens/tour_detail/games_tour/models/games_tour_model.dart';
import 'package:chessever2/screens/tour_detail/games_tour/providers/games_list_view_mode_provider.dart';
import 'package:chessever2/screens/tour_detail/games_tour/widgets/game_card_wrapper/board_game_card_wrapper_widget.dart';
import 'package:chessever2/screens/tour_detail/games_tour/widgets/game_card_wrapper/grid_game_card_wrapper_widget.dart';
import 'package:chessever2/services/pgn_file_intake_service.dart'
    show chessGameToImportedGamesTourModel;
import 'package:chessever2/theme/app_colors.dart';
import 'package:chessever2/theme/app_theme.dart' show kGreenColor;
import 'package:chessever2/utils/app_typography.dart';
import 'package:chessever2/utils/haptic_feedback_service.dart';
import 'package:chessever2/utils/number_format_utils.dart';
import 'package:chessever2/utils/responsive_helper.dart';
import 'package:chessever2/utils/scroll_cache.dart';
import 'package:chessever2/widgets/app_snack.dart';
import 'package:chessever2/widgets/alert_dialog/alert_modal.dart';
import 'package:chessever2/screens/my_prep/models/prep_models.dart';
import 'package:chessever2/screens/my_prep/widgets/prep_filter_dialog.dart';
import 'package:chessever2/widgets/game_filter/game_filter_model.dart';
import 'package:chessever2/widgets/game_filter/game_filter_dialog.dart';
import 'package:chessever2/widgets/ink_fab.dart' show InkFabStack;
import 'package:chessever2/widgets/list_search_scroll_memory.dart';
import 'package:chessever2/widgets/scroll_to_top_button.dart';
import 'package:chessever2/widgets/quick_list_toggles.dart';
import 'package:chessever2/widgets/search_mode/search_mode.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/gestures.dart' show HitTestResult;
import 'package:flutter/material.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:share_plus/share_plus.dart';

/// One downloaded game as its card and the board read it, built from its
/// PGN. A card on screen holds it; it goes when the card scrolls away.
final prepGameCardProvider = Provider.autoDispose
    .family<GamesTourModel?, ({PrepAnalysis analysis, PrepGame game})>((
      ref,
      key,
    ) {
      final game = key.game;
      try {
        final pgn = key.analysis.pgnOf(game);
        if (pgn == null) return null;
        final model = chessGameToImportedGamesTourModel(
          ChessGame.fromPgn(key.analysis.gameId(game), pgn),
        );
        return model.copyWith(
          // Where a game card reads its event line from, as on a profile.
          tourSlug: game.eventLabel,
          // The index's clock, so the card's coin agrees with the filters.
          timeControl: switch (game.speed) {
            null => model.timeControl,
            PrepTimeControl.ultrabullet ||
            PrepTimeControl.bullet ||
            PrepTimeControl.blitz => 'blitz',
            PrepTimeControl.rapid => 'rapid',
            PrepTimeControl.classical ||
            PrepTimeControl.correspondence => 'standard',
          },
        );
      } catch (_) {
        return null;
      }
    });

/// Lets the screen around a [PrepGamesTab] act on the games it shows: the
/// tab's own line holds the count, filters and layout only, as a profile's
/// does.
class PrepGamesController {
  _PrepGamesTabState? _tab;

  /// How many games the filters and the search leave on screen.
  int get shown => _tab?._visible.length ?? 0;

  /// [shown] as the list last laid it out, to listen to: what acts on the
  /// games listed (a header's menu) follows it and never offers an empty
  /// menu. Null before the list's first build; told after the frame that
  /// built the list, since a header builds before the list under it.
  ValueListenable<int?> get shownCount => _shownCount;
  final ValueNotifier<int?> _shownCount = ValueNotifier<int?>(null);
  final ValueNotifier<({int count, bool narrowed, bool hasGames, bool busy})?>
  selection = ValueNotifier(null);
  bool _selectionPending = false;
  ({int count, bool narrowed, bool hasGames, bool busy})? _reportedSelection;

  void _reportSelection(
    ({int count, bool narrowed, bool hasGames, bool busy})? next,
  ) {
    _reportedSelection = next;
    if (_disposed || _selectionPending || selection.value == next) return;
    _selectionPending = true;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _selectionPending = false;
      if (!_disposed) selection.value = _reportedSelection;
    });
  }

  Widget selectionBar(
    ({int count, bool narrowed, bool hasGames, bool busy}) state,
  ) => _PrepSelectionBar(
    count: state.count,
    narrowed: state.narrowed,
    onClose: () => _tab?._stopSelecting(),
    onSelectAll: state.hasGames && !state.busy ? () => _tab?._pickAll() : null,
    onClear: state.count > 0 ? () => _tab?._clearPicks() : null,
    onSave: state.count > 0 && !state.busy ? () => _tab?._addPicked() : null,
    onShare: state.count > 0 && !state.busy ? () => _tab?._sharePicked() : null,
    foldAction: () => foldAction,
    onDelete: state.count > 0 && !state.busy
        ? () => _tab?._confirmDeletePicked()
        : null,
  );
  int? _reported;
  bool _reportPending = false;
  bool _disposed = false;

  void _report(int count) {
    _reported = count;
    if (_disposed || _reportPending || _shownCount.value == count) return;
    _reportPending = true;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _reportPending = false;
      if (!_disposed) _shownCount.value = _reported;
    });
  }

  /// Lets go of [shownCount]'s listeners, with the screen that made it.
  void dispose() {
    _disposed = true;
    _shownCount.dispose();
    selection.dispose();
  }

  /// Whether the reader is picking games one by one.
  bool get selecting => _tab?._selecting ?? false;

  Future<void> saveToLibrary() async => _tab?._saveVisible(export: false);
  Future<void> exportPgn() async => _tab?._saveVisible(export: true);

  /// Turns the list into a pick list, as a profile's "Choose games manually".
  void chooseGames() => _tab?._startSelecting();

  /// The Games menu's fold command, if the list is showing group headers.
  LibraryMenuAction? get foldAction => _tab?._foldAction;

  /// The list's filter sheet: the screen's search header opens the same one
  /// as the list's line.
  void openFilters() => _tab?._openListFilters();

  /// Takes the list back to its top. With the search in the screen's header
  /// ([PrepGamesTab.search]) the list has no up arrow, and the status bar
  /// tap only exists on iOS: so a screen that passes the search owes the
  /// reader a gesture that calls this (its Games tab tapped again, its title
  /// tapped), or on Android a long list has no way back up.
  void scrollToTop() => _tab?._scrollToTop();
}

/// A Prep Games list's controls in its screen's search header, as every
/// Games search header ends: the board view, then Filters (counted) on the
/// gutter. While the search is open they stand here, and the list's line
/// keeps only its count.
class PrepGamesSearchControls extends ConsumerWidget {
  const PrepGamesSearchControls({
    super.key,
    required this.filterCount,
    required this.games,
  });

  final int filterCount;
  final PrepGamesController games;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        // The switcher gives the tap feedback.
        BoardViewToggleButton(
          onTap: () => ref.read(gamesListViewModeSwitcher).toggleViewMode(),
        ),
        SearchModeFilterButton(
          key: const ValueKey('prep_search_filters'),
          count: filterCount,
          onTap: games.openFilters,
        ),
      ],
    );
  }
}

/// The menu rows for the games a [PrepGamesTab] shows right now; none while
/// it shows no game.
List<LibraryMenuAction> prepGamesMenu(PrepGamesController? games) {
  final shown = games?.shown ?? 0;
  if (games == null || shown == 0) return const [];
  final these = shown == 1 ? 'this game' : 'these ${prepCount(shown)} games';
  return [
    LibraryMenuAction(
      icon: Icons.library_add_outlined,
      label: 'Save $these to Library',
      onSelected: games.saveToLibrary,
    ),
    if (!games.selecting)
      LibraryMenuAction(
        icon: Icons.checklist_rounded,
        label: 'Choose games to save',
        onSelected: games.chooseGames,
      ),
    LibraryMenuAction(
      icon: Icons.ios_share_rounded,
      label: 'Export $these as PGN',
      onSelected: games.exportPgn,
    ),
    if (games.foldAction case final action?) action,
  ];
}

/// Every downloaded game on a player profile's Games tab: the same search,
/// filter and layout row, event cards and game cards, read from the index.
/// A card is built from its PGN only when it scrolls into view.
class PrepGamesTab extends ConsumerStatefulWidget {
  const PrepGamesTab({
    super.key,
    required this.analysis,
    this.profile,
    required this.games,
    required this.filter,
    required this.onFilterChanged,
    this.controller,
    this.search,
    this.onClearSearch,
    this.filterButtonKey,
    this.busy = false,
    this.selectionInHeader = false,
  });

  final PrepAnalysis analysis;
  final PrepProfile? profile;
  final List<PrepGame> games;
  final PrepFilter filter;
  final ValueChanged<PrepFilter> onFilterChanged;
  final PrepGamesController? controller;

  /// The query, when the screen around the tab types it in its own header
  /// (opened from a floating search button): the list narrows to it as it
  /// is typed. Over the list then floats the line a player profile's Games
  /// tab wears ([PlayerGamesListToolbar]): how many games it holds, what
  /// the filters narrow (with a way to clear them), the layout and the
  /// filters. It is the list's own line, one height whatever it says, so it
  /// stays as the search opens and closes and nothing moves while typing.
  /// Null, the row carries the field, the filters, the layout toggle and
  /// the up arrow itself.
  final ValueListenable<String>? search;

  /// Empties the screen's field ([search]): what "no matches" clears along
  /// with the filters.
  final VoidCallback? onClearSearch;

  /// The list line's Filters, for a screen that carries [search].
  final Key? filterButtonKey;

  /// The games listed are the last ones while the screen reads others (a
  /// newly chosen source's): they stay, under the Games lists' quiet line,
  /// rather than giving way to a message.
  final bool busy;
  final bool selectionInHeader;

  @override
  ConsumerState<PrepGamesTab> createState() => _PrepGamesTabState();
}

class _PrepGamesTabState extends ConsumerState<PrepGamesTab>
    with AutomaticKeepAliveClientMixin, WidgetsBindingObserver {
  final _scroll = ScrollController();
  final _ownSearch = TextEditingController();
  final _searchFocus = FocusNode();

  /// What the list is narrowed to: the screen's query, or the row's field.
  String get _queryText => widget.search?.value ?? _ownSearch.text;

  /// The query the list last narrowed to.
  String _query = '';

  void _searchChanged() {
    final query = _queryText;
    if (query == _query || !mounted) return;
    setState(() => _query = query);
  }

  final Set<String> _collapsed = {};

  /// Sections folded while a search's hits are listed. Every section opens
  /// with the hits, so none hides behind a fold made before searching; the
  /// folds in [_collapsed] come back with the full list.
  final Set<String> _searchCollapsed = {};
  bool _listedHits = false;
  Set<String> get _folds => _listedHits ? _searchCollapsed : _collapsed;

  final ListSearchScrollMemory _place = ListSearchScrollMemory();

  /// How many games a save or an export is reading; null when idle.
  int? _working;

  /// Picking games to save, and the games picked so far.
  bool _selecting = false;
  final Set<PrepGame> _selected = Set.identity();

  List<PrepGame>? _sortInput;
  List<GameSortCriterion>? _sorts;
  List<PrepGame> _sorted = const [];
  List<PrepGame>? _searchInput;
  String? _searched;
  List<PrepGame> _found = const [];
  List<PrepGame>? _sectionInput;
  List<_Section> _sections = const [];
  final _visibleGames = Set<PrepGame>.identity();
  List<_Section>? _projectedSections;
  GamesListViewMode? _projectedMode;
  int? _projectedColumns;
  Set<String> _projectedFolds = const {};
  (List<_Row>, List<PrepGame>) _projection = (const [], const []);

  @override
  bool get wantKeepAlive => true;

  @override
  void initState() {
    super.initState();
    widget.controller?._tab = this;
    widget.search?.addListener(_searchChanged);
    _query = _queryText;
    WidgetsBinding.instance.addObserver(this);
  }

  @override
  void didUpdateWidget(PrepGamesTab old) {
    super.didUpdateWidget(old);
    if (!identical(old.search, widget.search)) {
      old.search?.removeListener(_searchChanged);
      widget.search?.addListener(_searchChanged);
      _query = _queryText;
    }
    // A fresh read of the index is new games: earlier picks name none of them.
    if (!identical(old.analysis, widget.analysis)) _selected.clear();
    if (identical(old.controller, widget.controller)) return;
    if (identical(old.controller?._tab, this)) {
      old.controller?._tab = null;
      old.controller?._reportSelection(null);
    }
    widget.controller?._tab = this;
  }

  @override
  void dispose() {
    final controller = widget.controller;
    if (identical(controller?._tab, this)) {
      controller?._tab = null;
      controller?._reportSelection(null);
    }
    widget.search?.removeListener(_searchChanged);
    WidgetsBinding.instance.removeObserver(this);
    _scroll.dispose();
    _ownSearch.dispose();
    _searchFocus.dispose();
    super.dispose();
  }

  void _scrollToTop() {
    if (!mounted || !_scroll.hasClients) return;
    if (MediaQuery.disableAnimationsOf(context)) {
      _scroll.jumpTo(0);
      return;
    }
    _scroll.animateTo(
      0,
      duration: const Duration(milliseconds: 400),
      curve: Curves.easeOutCubic,
    );
  }

  /// iOS: a tap on the status bar takes the list back to its top, as on any
  /// list there. The Scaffold's own handling cannot reach this list: it
  /// scrolls the route's primary controller, and the list keeps its own.
  /// Flutter sends the tap on iOS only, so this does not replace the up
  /// arrow the screens with the search in their header gave up; their way
  /// up on every platform is [PrepGamesController.scrollToTop].
  @override
  void handleStatusBarTap() {
    if (_inFront) _scrollToTop();
  }

  /// The list is the one the reader is looking at: on screen and under no
  /// other route or sheet. A profile keeps Games alive behind its other
  /// tabs, and a pushed screen's list stays mounted beneath it; neither is
  /// hit at its own centre.
  bool get _inFront {
    if (!mounted) return false;
    final box = context.findRenderObject();
    if (box is! RenderBox || !box.attached || !box.hasSize) return false;
    final centre = box.localToGlobal(box.size.center(Offset.zero));
    if (!centre.isFinite) return false;
    final hit = HitTestResult();
    WidgetsBinding.instance.hitTestInView(hit, centre, View.of(context).viewId);
    return hit.path.any((entry) => identical(entry.target, box));
  }

  /// The games after the filters, the sort and the search, in list order.
  List<PrepGame> get _visible {
    final sorts = widget.filter.base?.sorts ?? const <GameSortCriterion>[];
    if (!identical(_sortInput, widget.games) || !listEquals(_sorts, sorts)) {
      _sortInput = widget.games;
      _sorts = sorts;
      _sorted = prepSortGames(widget.games, sorts);
    }
    final query = _queryText.trim().toLowerCase();
    if (identical(_searchInput, _sorted) && _searched == query) return _found;
    _searchInput = _sorted;
    _searched = query;
    // Every word must appear somewhere in the game's headers, as on desktop:
    // "carlsen sicilian 2023" narrows by player, opening and year at once.
    final terms = [
      for (final term in query.split(RegExp(r'\s+')))
        if (term.isNotEmpty) term,
    ];
    return _found = terms.isEmpty
        ? _sorted
        : [
            for (final g in _sorted)
              if (_matches(g, terms)) g,
          ];
  }

  static bool _matches(PrepGame g, List<String> terms) {
    final date = g.date;
    final text = [
      g.white,
      g.black,
      ?g.opening,
      ?g.eco,
      ?g.event,
      ?g.eventName,
      ?g.site,
      ?g.timeControlText,
      ?g.url,
      g.result,
      if (g.result == '1/2-1/2') '½-½',
      g.source.label,
      ?g.speed?.labelFor(g.source),
      ?g.whiteElo?.toString(),
      ?g.blackElo?.toString(),
      if (date != null)
        '${date.year}.${date.month.toString().padLeft(2, '0')}.'
            '${date.day.toString().padLeft(2, '0')}',
    ].join('\n').toLowerCase();
    return terms.every(text.contains);
  }

  /// [games] under their events, each event where its first game falls.
  /// A game outside any event joins the run of such games around it; a run
  /// ends where the next event begins, so the list stays in order.
  List<_Section> _sectionsOf(List<PrepGame> games) {
    if (identical(_sectionInput, games)) return _sections;
    _sectionInput = games;
    _visibleGames.clear();
    final events = <String, _Section>{};
    final ids = <String>{};
    final sections = <_Section>[];
    _Section? run;
    for (final game in games) {
      _visibleGames.add(game);
      final key = game.eventKey;
      if (key == null) {
        if (run == null) sections.add(run = _Section('run:${game.rowId}'));
        run.games.add(game);
        continue;
      }
      var section = events[key];
      if (section == null) {
        section = events[key] = _Section(key, title: game.eventTitle);
        sections.add(section);
        run = null;
      }
      section.games.add(game);
      // One card per broadcast: a second event naming the same one is
      // found by its title instead.
      final id = game.eventId;
      if (section.id == null && id != null && ids.add(id)) section.id = id;
    }
    return _sections = sections;
  }

  LibraryMenuAction? get _foldAction {
    // Match the headers in the last layout, including any non-event runs.
    final sections = _sections;
    if (!sections.any((section) => section.title != null)) return null;
    final folds = _folds;
    final allCollapsed = sections.every(
      (section) => folds.contains(section.key),
    );
    return LibraryMenuAction(
      icon: allCollapsed ? Icons.unfold_more : Icons.unfold_less,
      label: allCollapsed ? 'Expand all' : 'Collapse all',
      onSelected: () {
        if (!mounted) return;
        setState(() {
          if (allCollapsed) {
            folds.removeAll(sections.map((section) => section.key));
          } else {
            folds.addAll(sections.map((section) => section.key));
          }
        });
      },
    );
  }

  void _toggle(String key) {
    HapticFeedbackService.selection();
    setState(() {
      final folds = _folds;
      if (!folds.add(key)) folds.remove(key);
    });
  }

  void _clear() {
    HapticFeedbackService.buttonPress();
    if (widget.search == null) {
      _ownSearch.clear();
      _searchFocus.unfocus();
    } else {
      // The field is the screen's, in its search header.
      widget.onClearSearch?.call();
      FocusScope.of(context).unfocus();
    }
    if (widget.filter.isActive) widget.onFilterChanged(const PrepFilter());
    setState(() {});
  }

  /// "No matches"' action, which plays the tap's haptic itself: the
  /// filters when they narrow the list (an open search keeps its words),
  /// else the words.
  void _clearNoMatches() {
    if (widget.filter.activeCount > 0) {
      widget.onFilterChanged(const PrepFilter());
    } else if (widget.search == null) {
      _ownSearch.clear();
      setState(() {});
    } else {
      // The field is the screen's, in its search header.
      widget.onClearSearch?.call();
    }
  }

  /// The line's Clear: only what the filters set; an open search keeps its
  /// words.
  void _clearFilters() {
    HapticFeedbackService.buttonPress();
    widget.onFilterChanged(const PrepFilter());
  }

  /// The line's Filters. The keyboard of a search typed in the screen's
  /// header steps aside for the sheet; the field stays as typed.
  void _openListFilters() {
    FocusManager.instance.primaryFocus?.unfocus();
    _showFilters();
  }

  void _startSelecting([PrepGame? game]) {
    if (_selecting) return;
    HapticFeedbackService.buttonPress();
    setState(() {
      _selecting = true;
      if (game != null) _selected.add(game);
    });
  }

  void _toggleSectionSelection(_Section section) {
    final games = section.games;
    if (games.isEmpty || widget.busy || _working != null) return;
    HapticFeedbackService.selection();
    setState(() {
      _selecting = true;
      if (games.every(_selected.contains)) {
        _selected.removeAll(games);
      } else {
        _selected.addAll(games);
      }
    });
  }

  void _clearPicks() => setState(_selected.clear);

  Future<void> _sharePicked() => _save(_picked, export: true);

  Future<void> _confirmDeletePicked() async {
    final picks = _picked;
    if (picks.isEmpty || !_selecting || widget.busy || _working != null) return;
    final profileId = widget.profile?.id;
    final analysis = widget.analysis;
    if (picks.length > 1) {
      final ok = await showSmoothConfirmDialog(
        context: context,
        title: 'Delete ${picks.length} games from this profile?',
        message:
            'This only affects this device. The original games are not changed.',
        confirmText: 'Delete',
        isDangerous: true,
      );
      if (ok != true ||
          !mounted ||
          !_selecting ||
          widget.profile?.id != profileId ||
          !identical(widget.analysis, analysis) ||
          !listEquals(_picked, picks)) {
        return;
      }
    }
    await _deleteGames(picks);
  }

  Future<void> _deleteGames(List<PrepGame> games) async {
    final profile = widget.profile;
    if (profile == null || games.isEmpty || _working != null || widget.busy) {
      return;
    }
    final snapshot = widget.analysis;
    final available = snapshot.games.toSet();
    if (!available.containsAll(games)) return;
    final revision = ref.read(
      prepDeletionRevisionProvider(profile.id).notifier,
    );
    setState(() => _working = games.length);
    try {
      final keys = <String>{};
      for (final (i, game) in games.indexed) {
        final pgn = snapshot.pgnOf(game);
        if (pgn == null) throw const FormatException('Missing PGN');
        keys.add(gameTreeExclusionKey(scanPgnGame(pgn)));
        if (i % 100 == 99) {
          await Future<void>.delayed(Duration.zero);
          if (!mounted ||
              widget.profile?.id != profile.id ||
              !identical(widget.analysis, snapshot) ||
              widget.busy) {
            return;
          }
        }
      }
      final changed = await PrepIndex.changeExclusions(profile.id, keys);
      if (changed.isEmpty) return;
      if (revision.mounted) revision.state++;
      if (!mounted) return;
      if (_selecting) _stopSelecting();
      showAppSnack(
        context,
        games.length == 1 ? 'Game deleted' : '${games.length} games deleted',
        actionLabel: 'Undo',
        onAction: () => unawaited(_undoDelete(profile.id, changed, revision)),
      );
    } catch (_) {
      if (mounted) {
        showAppSnack(
          context,
          'Could not delete these games.',
          tone: AppSnackTone.danger,
        );
      }
    } finally {
      if (mounted) setState(() => _working = null);
    }
  }

  Future<void> _undoDelete(
    String profileId,
    Set<String> keys,
    StateController<int> revision,
  ) async {
    try {
      await PrepIndex.changeExclusions(profileId, keys, undo: true);
      if (revision.mounted) revision.state++;
    } catch (_) {
      if (mounted) {
        showAppSnack(
          context,
          'Could not undo the deletion.',
          tone: AppSnackTone.danger,
        );
      }
    }
  }

  void _stopSelecting() {
    HapticFeedbackService.buttonPress();
    setState(() {
      _selecting = false;
      _selected.clear();
    });
  }

  void _pick(PrepGame game) {
    if (!_selecting) return;
    HapticFeedbackService.selection();
    setState(() {
      if (!_selected.add(game)) _selected.remove(game);
    });
  }

  /// The picked games the list still shows, in its order.
  List<PrepGame> get _picked => [
    for (final game in _visible)
      if (_selected.contains(game)) game,
  ];

  // Counting picks should not scan the archive or build an export list.
  int get _visiblePickCount {
    var count = 0;
    for (final game in _selected) {
      if (_visibleGames.contains(game)) count++;
    }
    return count;
  }

  void _pickAll() {
    final list = _visible;
    HapticFeedbackService.buttonPress();
    setState(
      () => _selected
        ..clear()
        ..addAll(list),
    );
    if (widget.profile == null) {
      showAppSnack(context, 'Selected ${list.length} filtered games');
    }
  }

  Future<void> _addPicked() async {
    final picked = _picked;
    if (picked.isEmpty) {
      showAppSnack(context, 'Select at least one game');
      return;
    }
    await _save(
      picked,
      export: false,
      label: 'Prep · ${picked.length} selected games',
    );
  }

  Future<void> _showFilters() async {
    HapticFeedbackService.buttonPress();
    final profile = widget.profile;
    if (profile != null) {
      final filter = await showPrepFilterDialog(
        context: context,
        profile: profile,
        currentFilter: widget.filter,
      );
      if (filter != null && mounted) widget.onFilterChanged(filter);
      return;
    }
    // Library source nodes already pin the source.
    final filter = await showGameFilterDialog(
      context: context,
      currentFilter: widget.filter.dialogFilter,
      showLiveFilter: false,
      showSortSection: true,
      allowMultiSort: true,
      showOpeningFilter: true,
      showFinishFilter: true,
      showLevelFilter: false,
      showRatingRange: true,
    );
    if (filter != null && mounted) {
      widget.onFilterChanged(widget.filter.withGameFilter(filter));
    }
  }

  Future<void> _saveVisible({required bool export}) =>
      _save(_visible, export: export);

  /// Hands [list] to a Library folder, or to the share sheet as one PGN.
  Future<void> _save(
    List<PrepGame> list, {
    required bool export,
    String? label,
  }) async {
    if (_working != null || list.isEmpty) return;
    final analysis = widget.analysis;
    final box = context.findRenderObject() as RenderBox?;
    final origin = box == null
        ? null
        : box.localToGlobal(Offset.zero) & box.size;
    setState(() => _working = list.length);
    Directory? temporary;
    try {
      final entries = <(String, String)>[];
      for (final (i, game) in list.indexed) {
        final pgn = analysis.pgnOf(game);
        if (pgn == null) throw const FormatException('Missing PGN');
        entries.add((analysis.gameId(game), pgn));
        // Reading a large local source yields so the busy state stays usable.
        if (i % 100 == 99) {
          await Future<void>.delayed(Duration.zero);
          if (!mounted) return;
        }
      }
      if (export) {
        temporary = await Directory.systemTemp.createTemp(
          'chessever-prep-selection-',
        );
        final file = File('${temporary.path}/filtered-games.pgn');
        await file.writeAsString(
          entries.map((entry) => entry.$2.trim()).join('\n\n'),
        );
        await Share.shareXFiles(
          [XFile(file.path, mimeType: 'application/x-chess-pgn')],
          subject: '${entries.length} prepared games',
          sharePositionOrigin: origin,
        );
      } else {
        final games = await compute(parsePreparedGames, entries);
        if (!mounted) return;
        await showImportPgnToFolderSheet(
          context: context,
          games: games,
          sourceLabel: label ?? 'Prep · ${games.length} filtered games',
        );
      }
    } catch (_) {
      if (mounted) {
        showAppSnack(
          context,
          'Could not save these games. Try again.',
          tone: AppSnackTone.danger,
        );
      }
    } finally {
      if (temporary != null && await temporary.exists()) {
        await temporary.delete(recursive: true);
      }
      if (mounted) setState(() => _working = null);
    }
  }

  GamesTourModel? _card(PrepGame game) =>
      ref.read(prepGameCardProvider((analysis: widget.analysis, game: game)));

  /// Opens [game] on the board among its neighbours in [order], the games
  /// as the list shows them, with Premium or a watched ad.
  Future<void> _open(List<PrepGame> order, PrepGame game) async {
    final index = order.indexOf(game);
    if (index < 0) return;
    if (!await ensurePrepAccess(context, feature: 'prep_games') || !mounted) {
      return;
    }
    // The board swipes through neighbours; a window keeps that instant
    // without building thousands of games up front.
    final start = (index - 25).clamp(0, order.length);
    final end = (index + 26).clamp(0, order.length);
    final models = <GamesTourModel>[];
    int? selected;
    for (var i = start; i < end; i++) {
      final model = _card(order[i]);
      if (model == null) continue;
      if (i == index) selected = models.length;
      models.add(model);
    }
    // Never open a neighbour in place of a game that cannot be read.
    if (selected == null) return;
    final opened = selected;
    ref.read(chessboardViewFromProviderNew.notifier).state =
        ChessboardView.tour;
    Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) => ChessBoardScreenNew(
          currentIndex: opened,
          games: models,
          viewSource: ChessboardView.tour,
          showGamebaseButton: false,
          disableGamebaseOverlayByDefault: true,
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    super.build(context);
    return LayoutBuilder(
      builder: (context, constraints) =>
          _buildContent(context, constraints.maxWidth),
    );
  }

  /// A selection-only frame reuses the descriptors and board navigation
  /// order. The sliver still builds only the cards in/near the viewport.
  (List<_Row>, List<PrepGame>) _projectRows(
    List<_Section> sections,
    GamesListViewMode mode,
    int columns,
    Set<String> folds,
  ) {
    if (identical(_projectedSections, sections) &&
        _projectedMode == mode &&
        _projectedColumns == columns &&
        setEquals(_projectedFolds, folds)) {
      return _projection;
    }
    _projectedSections = sections;
    _projectedMode = mode;
    _projectedColumns = columns;
    _projectedFolds = Set.of(folds);
    final rows = <_Row>[];
    final order = <PrepGame>[];
    // Only a list that has events needs its other games set apart from them.
    final headed = sections.any((s) => s.title != null);
    var hint = mode == GamesListViewMode.gamesCard;
    for (final section in sections) {
      if (headed) {
        rows.add(_HeaderRow(section, first: rows.isEmpty));
        if (folds.contains(section.key)) continue;
      }
      final games = section.games;
      order.addAll(games);
      if (mode == GamesListViewMode.chessBoardGrid) {
        for (var i = 0; i < games.length; i += columns) {
          rows.add(
            _GridRow(
              games.sublist(i, (i + columns).clamp(0, games.length)),
              last: i + columns >= games.length,
            ),
          );
        }
        continue;
      }
      for (final (i, game) in games.indexed) {
        rows.add(_GameRow(game, hint: hint, last: i == games.length - 1));
        hint = false;
      }
    }
    return _projection = (rows, order);
  }

  Widget _buildContent(BuildContext context, double availableWidth) {
    final colors = context.colors;
    final gutter = ResponsiveHelper.adaptive(phone: 16.w, tablet: 24.w);
    final mode = ref.watch(gamesListViewModeProvider);
    final list = _visible;
    widget.controller?._report(list.length);
    final sections = _sectionsOf(list);
    final profile = widget.profile;
    final searching = _queryText.trim().isNotEmpty;
    // The tab's own search row, unless the screen carries the search.
    final ownRow = widget.search == null;
    // Filters or a search leave fewer than every game.
    final narrowed = widget.filter.isActive || searching;
    // The own row's strip counts its search as one more filter. In the
    // screen's header the field itself says what is searched, so the list's
    // line counts the filters only.
    final filterCount =
        widget.filter.activeCount + (ownRow && searching ? 1 : 0);
    final working = _working;
    final picked = _selecting ? _visiblePickCount : 0;
    final profileSelection = _selecting && profile != null;
    final selectionBusy = widget.busy || working != null;
    widget.controller?._reportSelection(
      profileSelection
          ? (
              count: picked,
              narrowed: narrowed,
              hasGames: list.isNotEmpty,
              busy: selectionBusy,
            )
          : null,
    );

    // Every section opens while hits are listed; the reader's folds and
    // place in the full list come back with it.
    if (searching != _listedHits) {
      _listedHits = searching;
      _searchCollapsed.clear();
    }
    _place.follow(_scroll, _queryText);
    final folds = _folds;

    final columns = ResponsiveHelper.columnsForWidth(
      availableWidth - gutter * 2,
      minItemWidth: 180,
      spacing: 12.sp,
      minColumns: 2,
      maxColumns: 4,
    );
    final (rows, order) = _projectRows(sections, mode, columns, folds);

    Widget cell(PrepGame game, _CardKind kind, {bool hint = false}) =>
        _PrepGameCard(
          key: ValueKey('prep_${kind.name}_${game.rowId}'),
          analysis: widget.analysis,
          game: game,
          kind: kind,
          showHint: hint,
          onOpen: () => _open(order, game),
          // While picking, a tap picks the game instead of opening it.
          onPick: _selecting ? () => _pick(game) : null,
          isPicked: _selected.contains(game),
          profileActions: widget.profile != null,
          onSelect: () => _startSelecting(game),
          onDelete: () => _deleteGames([game]),
          onSave: () => _save([game], export: false, label: 'Prep'),
          actionsEnabled: !widget.busy && _working == null,
        );

    // A group's box joins its header once a game is picked, sized to the
    // score pill beside it so the header never grows when it comes.
    Widget? groupSelect(
      _Section section, {
      required String select,
      required String deselect,
    }) {
      if (picked == 0) return null;
      final all = section.games.every(_selected.contains);
      return SizedBox(
        width: 32.w,
        height: 22.h,
        child: IconButton(
          tooltip: all ? deselect : select,
          padding: EdgeInsets.zero,
          iconSize: 20.sp,
          style: IconButton.styleFrom(
            tapTargetSize: MaterialTapTargetSize.shrinkWrap,
          ),
          icon: Icon(
            all
                ? Icons.check_box_outlined
                : section.games.any(_selected.contains)
                ? Icons.indeterminate_check_box_outlined
                : Icons.check_box_outline_blank_rounded,
          ),
          onPressed: selectionBusy
              ? null
              : () => _toggleSectionSelection(section),
        ),
      );
    }

    Widget row(_Row row) => switch (row) {
      _HeaderRow(:final section, :final first) => Padding(
        padding: EdgeInsets.only(top: first ? 8.h : 20.h, bottom: 12.h),
        child: section.title == null
            ? _RunHeader(
                section: section,
                isCollapsed: folds.contains(section.key),
                onToggle: () => _toggle(section.key),
                selectionAction: groupSelect(
                  section,
                  select: 'Select ${section.sources} games',
                  deselect: 'Deselect ${section.sources} games',
                ),
              )
            : PlayerGamesEventSection(
                eventData: section.event,
                dataSource: section.dataSource,
                tourId: section.tourId,
                tourSlug: section.event.tourSlug ?? section.title,
                site: section.event.site,
                gameCount: section.games.length,
                playerScore: section.score,
                isCollapsed: folds.contains(section.key),
                onToggleCollapsed: () => _toggle(section.key),
                selectionAction: groupSelect(
                  section,
                  select: narrowed
                      ? 'Select event results'
                      : 'Select event games',
                  deselect: 'Deselect event games',
                ),
              ),
      ),
      _GridRow(:final games, :final last) => Padding(
        padding: EdgeInsets.only(bottom: last ? 0 : 12.h),
        child: Row(
          children: [
            for (var i = 0; i < columns; i++) ...[
              if (i > 0) SizedBox(width: 12.sp),
              Expanded(
                child: i < games.length
                    ? cell(games[i], _CardKind.grid)
                    : const SizedBox.shrink(),
              ),
            ],
          ],
        ),
      ),
      _GameRow(:final game, :final hint, :final last) => Padding(
        padding: EdgeInsets.only(bottom: last ? 0 : 12.h),
        child: cell(
          game,
          mode == GamesListViewMode.chessBoard
              ? _CardKind.board
              : _CardKind.card,
          hint: hint,
        ),
      ),
    };

    final scroller = CustomScrollView(
      controller: _scroll,
      scrollCacheExtent: kListScrollCacheExtent,
      keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
      physics: const AlwaysScrollableScrollPhysics(
        parent: BouncingScrollPhysics(),
      ),
      slivers: [
        // Shown again on the first scroll up, as a profile's row is. A
        // profile reserves a height for this bar and sets its rows at the
        // bottom of it; the same height is the least this one takes, so the
        // two sit alike in every state. It grows past that when its rows
        // need more (a second line, larger text), so no control is cut off.
        // With the search in the screen's header, its last row is the
        // profile's list line: there in every state, one height, so the
        // list under it never moves as a search or a filter narrows it.
        SliverFloatingHeader(
          child: Container(
            color: colors.background,
            constraints: BoxConstraints(
              minHeight:
                  (ownRow
                      ? PlayerGamesSearchBar.heightOf(context) +
                            10.h +
                            (narrowed
                                ? PlayerGamesActiveFiltersChip.heightOf(context)
                                : 0)
                      : PlayerGamesListToolbar.heightOf(context)) +
                  (_selecting && !profileSelection
                      ? PlayerGamesSelectionToolbar.heightOf(context) +
                            (ownRow ? 0 : 4.h)
                      : 0),
            ),
            child: Column(
              mainAxisAlignment: MainAxisAlignment.end,
              children: [
                if (profileSelection && !widget.selectionInHeader)
                  Padding(
                    padding: EdgeInsets.symmetric(horizontal: gutter),
                    child: _PrepSelectionBar(
                      foldAction: () => _foldAction,
                      count: picked,
                      narrowed: narrowed,
                      onClose: _stopSelecting,
                      onSelectAll: selectionBusy || list.isEmpty
                          ? null
                          : _pickAll,
                      onClear: picked == 0 ? null : _clearPicks,
                      onSave: selectionBusy || picked == 0 ? null : _addPicked,
                      onShare: selectionBusy || picked == 0
                          ? null
                          : _sharePicked,
                      onDelete: selectionBusy || picked == 0
                          ? null
                          : _confirmDeletePicked,
                    ),
                  ),
                if (ownRow && !profileSelection)
                  Padding(
                    padding: EdgeInsets.fromLTRB(gutter, 2.h, gutter, 4.h),
                    child: PlayerGamesSearchBar(
                      controller: _ownSearch,
                      focusNode: _searchFocus,
                      onChanged: (_) => setState(() {}),
                      onClear: () {
                        HapticFeedbackService.buttonPress();
                        _ownSearch.clear();
                        _searchFocus.unfocus();
                        setState(() {});
                      },
                      onFilterTap: _showFilters,
                      onLayoutToggle: () =>
                          ref.read(gamesListViewModeSwitcher).toggleViewMode(),
                      hasQuery: searching,
                      hasActiveFilters: narrowed,
                      activeFilterCount: filterCount,
                    ),
                  ),
                if (_selecting && !profileSelection)
                  Padding(
                    padding: EdgeInsets.fromLTRB(
                      gutter,
                      0,
                      gutter,
                      narrowed || !ownRow ? 4.h : 6.h,
                    ),
                    child: PlayerGamesSelectionToolbar(
                      selectedCount: picked,
                      subtitle: narrowed
                          ? 'Selection follows current filters and search'
                          : 'Tap games manually or use quick select',
                      selectAllLabel: narrowed
                          ? 'Select filtered'
                          : 'Select all (${formatCompactCount(list.length)})',
                      onSelectAll: list.isEmpty ? null : _pickAll,
                      onAddSelected: _addPicked,
                      onClose: _stopSelecting,
                    ),
                  ),
                if (working != null)
                  Padding(
                    padding: EdgeInsets.symmetric(vertical: 4.h),
                    child: Row(
                      mainAxisAlignment: MainAxisAlignment.center,
                      children: [
                        SizedBox.square(
                          dimension: 12.sp,
                          child: CircularProgressIndicator(
                            strokeWidth: 2,
                            color: colors.textSecondary,
                          ),
                        ),
                        SizedBox(width: 8.w),
                        Text(
                          'Preparing $working games…',
                          style: AppTypography.textXsRegular.copyWith(
                            color: colors.textSecondary,
                          ),
                        ),
                      ],
                    ),
                  ),
                if (ownRow && narrowed)
                  Padding(
                    padding: EdgeInsets.symmetric(horizontal: gutter),
                    child: PlayerGamesActiveFiltersChip(
                      activeFilterCount: filterCount,
                      gameCount: list.length,
                      onClear: _clear,
                    ),
                  ),
                if (!ownRow && !profileSelection)
                  PlayerGamesListToolbar(
                    inset: gutter,
                    gameCount: list.length,
                    filterCount: filterCount,
                    filterButtonKey: widget.filterButtonKey,
                    // The screen's search header carries the board view
                    // and Filters while its search is open.
                    controlsInSearchHeader: true,
                    onClearFilters: _clearFilters,
                    onOpenFilters: _openListFilters,
                    // The switcher gives the tap feedback.
                    onToggleLayout: () =>
                        ref.read(gamesListViewModeSwitcher).toggleViewMode(),
                  ),
              ],
            ),
          ),
        ),
        // Where the first row would have been, as every Games list says it.
        if (list.isEmpty)
          SliverToBoxAdapter(
            child: PlayerGamesNoMatches(
              query: _queryText,
              filtered: widget.filter.activeCount > 0,
              onClear: _clearNoMatches,
            ),
          )
        else
          SliverPadding(
            padding: EdgeInsets.symmetric(horizontal: gutter, vertical: 8.h),
            sliver: SliverList(
              delegate: SliverChildBuilderDelegate(
                (context, index) => index < rows.length
                    ? row(rows[index])
                    : Container(
                        padding: EdgeInsets.only(top: 26.h, bottom: 14.h),
                        alignment: Alignment.center,
                        child: Text(
                          'Loaded all ${list.length} games',
                          style: AppTypography.textXsRegular.copyWith(
                            color: context.textInk(0.45),
                          ),
                        ),
                      ),
                childCount: rows.length + 1,
              ),
            ),
          ),
        // Clear of the screen's floating search button at the list's end
        // (its square, and the margin that lifts it over the home
        // indicator); the button's room gives way on the search's own
        // timeline while nothing floats.
        SearchModeListEnd.sliver(
          base: 24.h + MediaQuery.viewPaddingOf(context).bottom,
          buttons: ownRow ? 0 : InkFabStack.extent(),
        ),
      ],
    );

    return Stack(
      children: [
        // Pulling down asks the sources for newer games, as on My Prep.
        if (profile == null)
          scroller
        else
          RefreshIndicator(
            color: colors.textPrimary,
            backgroundColor: colors.surface,
            onRefresh: () => prepRefreshProfile(context, ref, profile.id),
            child: scroller,
          ),
        // A screen that searches from a floating button keeps that corner
        // for it, and takes the list up through the controller instead.
        if (ownRow)
          Positioned(
            bottom: 0,
            right: 0,
            child: ScrollToTopButton(scrollController: _scroll),
          ),
        // Other games are on their way: the Games lists' quiet line, in
        // their gutters, over the list's top.
        Positioned(
          top: 0,
          left: 0,
          right: 0,
          child: GamesListRefetchLine(active: widget.busy),
        ),
      ],
    );
  }
}

/// A slice of the list: one event's games, or a run of games outside any.
class _Section {
  _Section(this.key, {this.title});

  final String key;

  /// The event's name; null for a run of games that belong to no event.
  final String? title;
  final List<PrepGame> games = [];

  /// The ChessEver broadcast the event's card opens, when a game names one.
  String? id;

  String get tourId => id ?? title ?? key;

  /// A broadcast is opened by its id; a database event is found by name.
  PlayerProfileDataSource get dataSource => id == null
      ? PlayerProfileDataSource.twic
      : PlayerProfileDataSource.supabase;

  /// The player's points here: a win is one, a draw a half.
  late final double score = games.fold(
    0,
    (sum, g) => switch (g.outcome) {
      PrepOutcome.win => sum + 1,
      PrepOutcome.draw => sum + 0.5,
      _ => sum,
    },
  );

  /// The servers a run's games were played on, in the order they appear.
  late final String sources = {
    for (final g in games) g.source.label,
  }.join(' · ');

  /// What the event's card shows before, or without, a broadcast behind it.
  late final PlayerEventData event = () {
    DateTime? start;
    DateTime? end;
    String? slug;
    String? site;
    var ratings = 0.0;
    var rated = 0;
    final clocks = <PrepTimeControl, int>{};
    for (final g in games) {
      final speed = g.speed;
      if (speed != null) clocks[speed] = (clocks[speed] ?? 0) + 1;
      final from = g.eventDate ?? g.date;
      if (from != null && (start == null || from.isBefore(start))) start = from;
      final to = g.date;
      if (to != null && (end == null || to.isAfter(end))) end = to;
      slug ??= g.eventSlug;
      // A server's link to one game is not where the event was held.
      final place = g.site;
      if (site == null &&
          place != null &&
          (!place.startsWith('http') || place.contains('/broadcast/'))) {
        site = place;
      }
      final average = g.averageElo;
      if (average != null) {
        ratings += average;
        rated++;
      }
    }
    return PlayerEventData(
      tourId: tourId,
      tourName: title ?? '',
      tourSlug: slug,
      broadcastSlug: slug,
      gamesPlayed: games.length,
      score: score,
      startDate: start,
      endDate: end,
      site: site,
      // The clock most of its games were played at, for the card's coin.
      dominantTimeControl: clocks.isEmpty
          ? null
          : clocks.entries.reduce((a, b) => b.value > a.value ? b : a).key.name,
      avgElo: rated == 0 ? null : (ratings / rated).round(),
    );
  }();
}

sealed class _Row {
  const _Row();
}

class _HeaderRow extends _Row {
  const _HeaderRow(this.section, {required this.first});
  final _Section section;
  final bool first;
}

class _GameRow extends _Row {
  const _GameRow(this.game, {required this.hint, required this.last});
  final PrepGame game;
  final bool hint;
  final bool last;
}

class _GridRow extends _Row {
  const _GridRow(this.games, {required this.last});
  final List<PrepGame> games;
  final bool last;
}

enum _CardKind { card, board, grid }

enum _PrepSelectionAction { selectAll, clear, save }

class _PrepSelectionBar extends StatelessWidget {
  const _PrepSelectionBar({
    required this.count,
    required this.narrowed,
    required this.onClose,
    this.onSelectAll,
    this.onClear,
    this.onSave,
    this.onShare,
    this.onDelete,
    this.foldAction,
  });
  final int count;
  final bool narrowed;
  final VoidCallback onClose;
  final VoidCallback? onSelectAll, onClear, onSave, onShare, onDelete;
  final LibraryMenuAction? Function()? foldAction;

  @override
  Widget build(BuildContext context) => Row(
    children: [
      IconButton(
        tooltip: 'Exit selection',
        icon: const Icon(Icons.close_rounded),
        onPressed: onClose,
      ),
      Expanded(
        child: Text(
          '$count selected',
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: AppTypography.textSmMedium.copyWith(
            color: context.colors.textPrimary,
          ),
        ),
      ),
      IconButton(
        tooltip: 'Share PGN',
        icon: const Icon(Icons.ios_share_rounded),
        onPressed: onShare,
      ),
      IconButton(
        tooltip: 'Delete',
        icon: const Icon(Icons.delete_outline_rounded),
        onPressed: onDelete,
      ),
      PopupMenuButton<_PrepSelectionAction>(
        tooltip: 'Selection options',
        icon: const Icon(Icons.more_vert_rounded),
        onSelected: (action) => switch (action) {
          _PrepSelectionAction.selectAll => onSelectAll?.call(),
          _PrepSelectionAction.clear => onClear?.call(),
          _PrepSelectionAction.save => onSave?.call(),
        },
        itemBuilder: (_) => [
          PopupMenuItem(
            value: _PrepSelectionAction.selectAll,
            enabled: onSelectAll != null,
            child: Text(narrowed ? 'Select all results' : 'Select all'),
          ),
          PopupMenuItem(
            value: _PrepSelectionAction.clear,
            enabled: onClear != null,
            child: const Text('Deselect all'),
          ),
          PopupMenuItem(
            value: _PrepSelectionAction.save,
            enabled: onSave != null,
            child: const Text('Save to Library'),
          ),
          if (foldAction?.call() case final action?)
            PopupMenuItem(
              onTap: () => action.onSelected(),
              child: Row(
                children: [
                  Icon(action.icon, size: 20),
                  const SizedBox(width: 12),
                  Text(action.label),
                ],
              ),
            ),
        ],
      ),
    ],
  );
}

/// One game in the list's layout, on the cards a player profile uses.
class _PrepGameCard extends ConsumerWidget {
  const _PrepGameCard({
    super.key,
    required this.analysis,
    required this.game,
    required this.kind,
    required this.showHint,
    required this.onOpen,
    this.onPick,
    this.isPicked = false,
    required this.profileActions,
    required this.actionsEnabled,
    required this.onSelect,
    required this.onDelete,
    required this.onSave,
  });

  final PrepAnalysis analysis;
  final PrepGame game;
  final _CardKind kind;
  final bool showHint;
  final VoidCallback onOpen;

  /// Set while games are being picked to save: a tap picks this one.
  final VoidCallback? onPick;
  final bool isPicked;
  final bool profileActions;
  final bool actionsEnabled;
  final VoidCallback onSelect;
  final Future<void> Function() onDelete;
  final Future<void> Function() onSave;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final model = ref.watch(
      prepGameCardProvider((analysis: analysis, game: game)),
    );
    if (model == null) return const SizedBox.shrink();
    final pick = onPick;
    Widget listCard({VoidCallback? longPress}) => LibraryGameCard(
      game: model,
      eventName: model.tourSlug ?? model.tourId,
      eco: model.eco,
      date: model.lastMoveTime,
      showRound: true,
      onTap: pick ?? onOpen,
      onLongPress: longPress,
    );
    List<LibraryMenuAction> actions() => [
      LibraryMenuAction(
        icon: Icons.checklist_rounded,
        label: 'Select',
        onSelected: onSelect,
      ),
      LibraryMenuAction(
        icon: Icons.library_add_outlined,
        label: 'Save to Library',
        onSelected: onSave,
      ),
      LibraryMenuAction(
        icon: Icons.ios_share_rounded,
        label: 'Share game',
        onSelected: () async {
          if (context.mounted) {
            await shareArchiveGame(context: context, ref: ref, game: model);
          }
        },
      ),
      LibraryMenuAction(
        icon: Icons.copy_rounded,
        label: 'Copy PGN',
        onSelected: () async {
          final pgn = analysis.pgnOf(game);
          if (pgn == null) return;
          // Copying a PGN is Premium, as everywhere else in the app.
          if (!await ensurePgnCopyAccess(context, returnTo: 'my_prep/games') ||
              !context.mounted) {
            return;
          }
          await Clipboard.setData(ClipboardData(text: pgn));
          if (context.mounted) showAppSnack(context, 'PGN copied');
        },
      ),
      LibraryMenuAction(
        icon: Icons.delete_outline_rounded,
        label: 'Delete',
        onSelected: onDelete,
      ),
    ];
    final menuEnabled = profileActions && actionsEnabled && pick == null;
    List<LibraryMenuAction> boardMenu(BuildContext _) =>
        menuEnabled ? actions() : const [];
    Future<void> openListMenu() => showLibraryContextMenu(
      context: context,
      previewBuilder: (_) => listCard(),
      onPreviewTap: onOpen,
      actions: actions(),
    );
    final card = switch (kind) {
      _CardKind.card when profileActions => listCard(
        longPress: menuEnabled ? openListMenu : null,
      ),
      _CardKind.card => GamebaseSearchGameCard(
        game: model,
        allGames: [model],
        gameIndex: 0,
        showRound: true,
        showSwipeHint: showHint,
        showGamebaseButton: false,
        onAdd:
            pick ?? () => showAddToFolderSheet(context: context, game: model),
        onTap: pick ?? onOpen,
      ),
      _CardKind.board => BoardGameCardWrapperWidget(
        game: model,
        orderedGames: [model],
        gameIndex: 0,
        playerProfileDataSource: PlayerProfileDataSource.twic,
        streamEnabled: false,
        onChangedWithLiveGames: (_) => onOpen(),
        pinnedIds: const [],
        onPinToggle: (_) {},
        showPin: false,
        menuActions: profileActions ? boardMenu : null,
        // Keep all Prep actions reachable on short screens without lifting
        // a second full-size board alongside the menu.
        showMenuPreview: !profileActions,
      ),
      _CardKind.grid => GridGameCardWrapperWidget(
        game: model,
        orderedGames: [model],
        gameIndex: 0,
        playerProfileDataSource: PlayerProfileDataSource.twic,
        streamEnabled: false,
        onChangedWithLiveGames: (_) => onOpen(),
        pinnedIds: const [],
        onPinToggle: (_) {},
        showPin: false,
        menuActions: profileActions ? boardMenu : null,
      ),
    };
    if (pick == null) {
      // Only a list row swipes. A board or grid card fills the page, so a
      // swipe there must still turn the profile's tabs; its menu and the
      // selection bar delete and save it. The wrapper stays in the tree
      // while actions pause, so the card is not built again.
      if (!profileActions || kind != _CardKind.card) return card;
      return SwipeActionCard(
        dismissKey: ValueKey('prep_swipe_${analysis.profileId}_${game.rowId}'),
        enabled: actionsEnabled,
        dismissDirection: DismissDirection.startToEnd,
        icon: Icons.library_add_outlined,
        label: 'Add',
        backgroundColor: kGreenColor,
        onAction: onSave,
        onSwipeLeft: onDelete,
        child: card,
      );
    }
    return PlayerGamesSelectableCard(
      card: card,
      isSelected: isPicked,
      // A list card's own tap picks; a board would open itself, so the
      // wrapper takes its gestures.
      onTap: kind == _CardKind.card ? null : pick,
      onMarkTap: pick,
      cornerRadius: kind == _CardKind.grid ? 12 : 14,
    );
  }
}

/// Heads a run of games that belong to no event, where the list has event
/// cards to set them apart from: where they were played, how many, the score.
class _RunHeader extends StatelessWidget {
  const _RunHeader({
    required this.section,
    required this.isCollapsed,
    required this.onToggle,
    this.selectionAction,
  });

  final _Section section;
  final bool isCollapsed;
  final VoidCallback onToggle;
  final Widget? selectionAction;

  @override
  Widget build(BuildContext context) {
    final count = section.games.length;
    return Container(
      padding: EdgeInsets.only(left: 12.w),
      decoration: BoxDecoration(
        color: context.colors.surface,
        borderRadius: BorderRadius.circular(8.br),
      ),
      child: Row(
        children: [
          Expanded(
            child: Text.rich(
              TextSpan(
                children: [
                  TextSpan(
                    text: section.sources,
                    style: AppTypography.textSmMedium.copyWith(
                      color: context.colors.textPrimary,
                    ),
                  ),
                  TextSpan(
                    text: '   $count ${count == 1 ? 'game' : 'games'}',
                    style: AppTypography.textXsRegular.copyWith(
                      color: context.textInk(0.5),
                    ),
                  ),
                ],
              ),
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
            ),
          ),
          SizedBox(width: 8.w),
          if (selectionAction case final action?) action,
          PlayerGamesScorePill(gameCount: count, playerScore: section.score),
          PlayerGamesCollapseToggle(
            isCollapsed: isCollapsed,
            onTap: onToggle,
            label: '${section.sources} games',
          ),
        ],
      ),
    );
  }
}

/// Shared folder saving receives exactly the selected games and original PGNs.
List<ChessGame> parsePreparedGames(List<(String, String)> entries) => [
  for (final entry in entries) ChessGame.fromPgn(entry.$1, entry.$2),
];
