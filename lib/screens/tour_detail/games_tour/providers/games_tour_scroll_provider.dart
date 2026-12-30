import 'dart:async';

import 'package:chessever2/screens/chessboard/provider/game_pgn_stream_provider.dart';
import 'package:chessever2/screens/tour_detail/games_tour/providers/games_app_bar_provider.dart';
import 'package:chessever2/screens/tour_detail/games_tour/providers/games_tour_grouped_provider.dart';
import 'package:chessever2/screens/tour_detail/games_tour/providers/games_tour_provider.dart';
import 'package:chessever2/screens/tour_detail/games_tour/providers/games_tour_screen_mode_provider.dart';
import 'package:chessever2/screens/tour_detail/games_tour/providers/games_tour_screen_provider.dart';
import 'package:chessever2/screens/tour_detail/games_tour/providers/games_tour_flattened_layout.dart';
import 'package:chessever2/screens/tour_detail/games_tour/providers/games_tour_list_presentation_provider.dart';
import 'package:chessever2/screens/tour_detail/games_tour/providers/match_expansion_provider.dart';
import 'package:chessever2/screens/tour_detail/games_tour/providers/round_expansion_provider.dart';
import 'package:chessever2/screens/tour_detail/games_tour/widgets/game_card_wrapper/live_game_card_provider.dart';
import 'package:chessever2/screens/tour_detail/games_tour/widgets/games_tour_content_provider.dart';
import 'package:chessever2/screens/tour_detail/games_tour/widgets/search_list_resume.dart';
import 'package:chessever2/screens/tour_detail/what_to_watch/what_to_watch_place.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:scrollable_positioned_list/scrollable_positioned_list.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/scheduler.dart';
import 'package:flutter/widgets.dart';
import 'package:chessever2/screens/tour_detail/games_tour/providers/games_list_view_mode_provider.dart';
import 'package:chessever2/screens/tour_detail/games_tour/models/games_app_bar_view_model.dart';
import 'package:chessever2/screens/tour_detail/games_tour/models/games_tour_model.dart';

const String kDefaultGamesTourScrollScopeId = 'global_scroll_scope';
String? _activeGamesTourScrollScopeId;

/// Scope identifier to allow multiple tournament detail screens to coexist
/// without sharing the same ScrollablePositionedList controller.
final gamesTourScrollScopeProvider = Provider<String>(
  (_) => kDefaultGamesTourScrollScopeId,
);

String resolveGamesTourScrollScope(Ref ref) {
  final scopedId = ref.read(gamesTourScrollScopeProvider);
  if (scopedId != kDefaultGamesTourScrollScopeId) {
    return scopedId;
  }
  return _activeGamesTourScrollScopeId ?? scopedId;
}

void markGamesTourScrollScopeActive(String scopeId) {
  if (scopeId == kDefaultGamesTourScrollScopeId) return;
  _activeGamesTourScrollScopeId = scopeId;
}

void clearGamesTourScrollScopeActive(String scopeId) {
  if (_activeGamesTourScrollScopeId == scopeId) {
    _activeGamesTourScrollScopeId = null;
  }
}

/// True while the tournament games list is actively moving.
///
/// Game-card engine fallbacks use this to stay cache-only during scroll and
/// resume low-priority Stockfish work after the list has settled.
final gamesTourIsScrollingProvider = StateProvider.autoDispose
    .family<bool, String>((ref, scopeId) => false);

final gamesTourScrollProvider = StateNotifierProvider.autoDispose
    .family<_GamesTourScrollProvider, ItemScrollController, String>(
      (ref, scopeId) => _GamesTourScrollProvider(ref, scopeId),
    );

class GamesTourScrollActivityDetector extends ConsumerStatefulWidget {
  const GamesTourScrollActivityDetector({
    required this.scopeId,
    required this.child,
    super.key,
  });

  final String scopeId;
  final Widget child;

  @override
  ConsumerState<GamesTourScrollActivityDetector> createState() =>
      _GamesTourScrollActivityDetectorState();
}

class _GamesTourScrollActivityDetectorState
    extends ConsumerState<GamesTourScrollActivityDetector> {
  static const Duration _idleDelay = Duration(milliseconds: 180);

  Timer? _idleTimer;
  bool _liveCardsPausedForScroll = false;
  late final StateController<Set<String>> _liveGameCardsPauseReasons;

  // A detector owns its pause reason. Including the State identity prevents a
  // detector that is being unmounted from clearing a replacement detector's
  // pause reason for the same scroll scope.
  String _pauseReasonFor(String scopeId) =>
      'games_tour_scroll_${scopeId}_$hashCode';

  @override
  void initState() {
    super.initState();
    _liveGameCardsPauseReasons = ref.read(
      liveGameCardsPauseReasonsProvider.notifier,
    );
    markGamesTourScrollScopeActive(widget.scopeId);
  }

  @override
  void didUpdateWidget(covariant GamesTourScrollActivityDetector oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.scopeId == widget.scopeId) return;
    clearGamesTourScrollScopeActive(oldWidget.scopeId);
    markGamesTourScrollScopeActive(widget.scopeId);
    if (_liveCardsPausedForScroll) {
      final oldReason = _pauseReasonFor(oldWidget.scopeId);
      final newReason = _pauseReasonFor(widget.scopeId);
      final notifier = _liveGameCardsPauseReasons;
      Future<void>(() {
        if (!notifier.mounted) return;
        setLiveGameCardsPausedWithNotifier(
          notifier,
          reason: oldReason,
          paused: false,
        );
        if (!mounted || !_liveCardsPausedForScroll) return;
        setLiveGameCardsPausedWithNotifier(
          notifier,
          reason: newReason,
          paused: true,
        );
      });
    }
  }

  bool _handleScrollNotification(ScrollNotification notification) {
    if (notification.metrics.axis != Axis.vertical) return false;

    if (notification is ScrollEndNotification) {
      _scheduleIdle();
      return false;
    }

    if (notification is UserScrollNotification &&
        notification.direction == ScrollDirection.idle) {
      _scheduleIdle();
      return false;
    }

    if (notification is ScrollStartNotification ||
        notification is ScrollUpdateNotification ||
        notification is OverscrollNotification ||
        notification is UserScrollNotification) {
      _markScrollingWhenAllowed();
    }

    return false;
  }

  bool _markPending = false;

  /// [_markScrolling], or right after this frame when the list started
  /// moving inside the frame's own layout, where no provider may change. It
  /// does when the room at its end changes under a reader at the very end
  /// (the search's morph eases it away and back): the list settles onto its
  /// new end from inside that layout.
  void _markScrollingWhenAllowed() {
    final binding = SchedulerBinding.instance;
    if (binding.schedulerPhase != SchedulerPhase.persistentCallbacks) {
      _markScrolling();
      return;
    }
    if (_markPending) return;
    _markPending = true;
    binding.addPostFrameCallback((_) {
      _markPending = false;
      if (mounted) _markScrolling();
    });
  }

  void _markScrolling() {
    final isScrolling = ref.read(gamesTourIsScrollingProvider(widget.scopeId));
    if (!isScrolling) {
      ref.read(gamesTourIsScrollingProvider(widget.scopeId).notifier).state =
          true;
    }
    _setLiveCardsPausedForScroll(true);

    _idleTimer?.cancel();
    _idleTimer = Timer(_idleDelay, _markIdle);
  }

  void _scheduleIdle() {
    _idleTimer?.cancel();
    _idleTimer = Timer(_idleDelay, _markIdle);
  }

  void _markIdle() {
    if (!mounted) return;
    final isScrolling = ref.read(gamesTourIsScrollingProvider(widget.scopeId));
    if (isScrolling) {
      ref.read(gamesTourIsScrollingProvider(widget.scopeId).notifier).state =
          false;
    }
    _setLiveCardsPausedForScroll(false);
  }

  void _setLiveCardsPausedForScroll(bool paused) {
    if (_liveCardsPausedForScroll == paused) return;
    _liveCardsPausedForScroll = paused;
    setLiveGameCardsPausedWithNotifier(
      _liveGameCardsPauseReasons,
      reason: _pauseReasonFor(widget.scopeId),
      paused: paused,
    );
  }

  @override
  void dispose() {
    _idleTimer?.cancel();
    if (_liveCardsPausedForScroll) {
      _liveCardsPausedForScroll = false;
      final reason = _pauseReasonFor(widget.scopeId);
      final notifier = _liveGameCardsPauseReasons;
      Future<void>(() {
        if (!notifier.mounted) return;
        setLiveGameCardsPausedWithNotifier(
          notifier,
          reason: reason,
          paused: false,
        );
      });
    }
    clearGamesTourScrollScopeActive(widget.scopeId);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return NotificationListener<ScrollNotification>(
      onNotification: _handleScrollNotification,
      child: widget.child,
    );
  }
}

class _GamesTourScrollProvider extends StateNotifier<ItemScrollController> {
  _GamesTourScrollProvider(this._ref, this._scopeId)
    : super(_acquireScrollController(_scopeId)) {
    _ref.onDispose(() => _releaseScrollController(_scopeId, state));
    _itemPositionsListener = ItemPositionsListener.create();
    _itemPositionsListener.itemPositions.addListener(_onItemPositionsChanged);

    // Keep the same top item when chessBoard visibility toggles
    _ref.listen<GamesListViewMode>(
      gamesListViewModeProvider,
      (previous, next) => _anchorTopAfterVisibilityChange(),
    );
  }

  final Ref _ref;
  // Scope identifier to keep controllers unique per tournament detail instance
  // ignore: unused_field
  final String _scopeId;
  late ItemPositionsListener _itemPositionsListener;
  Timer? _debounceTimer;
  Timer? _programmaticEndTimer;
  String? _lastVisibleRoundId;
  bool _isProgrammaticScroll = false;

  static final Map<String, ItemScrollController> _controllersByScope =
      <String, ItemScrollController>{};
  static final Map<String, int> _controllerRefCounts = <String, int>{};

  static ItemScrollController _acquireScrollController(String scopeId) {
    _controllerRefCounts[scopeId] = (_controllerRefCounts[scopeId] ?? 0) + 1;
    return _controllersByScope.putIfAbsent(scopeId, ItemScrollController.new);
  }

  static void _releaseScrollController(
    String scopeId,
    ItemScrollController controller,
  ) {
    final nextCount = (_controllerRefCounts[scopeId] ?? 1) - 1;
    if (nextCount > 0) {
      _controllerRefCounts[scopeId] = nextCount;
      return;
    }

    _controllerRefCounts.remove(scopeId);
    if (identical(_controllersByScope[scopeId], controller)) {
      _controllersByScope.remove(scopeId);
    }
  }

  ItemPositionsListener get itemPositionsListener =>
      _itemPositionsListener; // Expose for Riverpod

  /// Expose the scroll controller for external use
  ItemScrollController get scrollController => state;

  String? _lastVisibleGameId;

  bool get _isGroupEvent =>
      _ref.read(gamesTourScreenModeProvider).valueOrNull ==
      GamesTourScreenMode.groupEvent;

  /// The exact round sequence painted by either renderer. Team events lay out
  /// matchup cards instead of boards, but over the same rounds in the same
  /// order, so header indices below stay in step with the screen.
  List<GamesAppBarModel> _getVisibleRounds() =>
      _ref.read(gamesTourDisplayRoundsProvider);

  List<String> get visibleRoundIds =>
      _getVisibleRounds().map((round) => round.id).toList(growable: false);

  int roundHeaderIndex(String roundId) {
    if (!_isGroupEvent) {
      return _ref
              .read(gamesTourListPresentationProvider)
              .layout
              .roundHeaderIndex(roundId) ??
          -1;
    }

    return _ref
            .read(groupEventFlattenedLayoutProvider)
            .roundHeaderIndices[roundId] ??
        -1;
  }

  /// Set flag to prevent scroll listener from updating dropdown during programmatic scroll
  void startProgrammaticScroll({String? targetRoundId}) {
    _programmaticEndTimer?.cancel();
    _programmaticEndTimer = null;
    _isProgrammaticScroll = true;
    if (targetRoundId != null) {
      _lastVisibleRoundId = targetRoundId;
    }
  }

  /// Reset flag after programmatic scroll completes to re-enable scroll sync
  void endProgrammaticScroll() {
    // Add a small delay to ensure the scroll has fully completed
    _programmaticEndTimer?.cancel();
    _programmaticEndTimer = Timer(const Duration(milliseconds: 200), () {
      if (!mounted) return;
      _isProgrammaticScroll = false;
    });
  }

  /// What stands at the top of the board list now; null at its very top.
  GamesListPlace? get place => _isGroupEvent
      ? null
      : gamesListPlaceAt(
          _ref.read(gamesTourListPresentationProvider).layout,
          ListResumePoint.capture(_itemPositionsListener),
        );

  /// Puts the list where [find] says, or at its top, as a filter over the
  /// boards (what to watch) comes, changes or goes. The top is there in the
  /// frame that brings the new rows. A place further down can lie past the
  /// rows the list has now, so it is looked for once they are laid out.
  void jumpForFilter([
    ListResumePoint? Function(GamesTourFlattenedLayout layout)? find,
  ]) {
    void jump(ListResumePoint? to) {
      if (!state.isAttached) return;
      state.jumpTo(index: to?.index ?? 0, alignment: to?.alignment ?? 0);
    }

    startProgrammaticScroll();
    final binding = SchedulerBinding.instance;
    final jumpsNow =
        find == null && binding.schedulerPhase == SchedulerPhase.idle;
    if (jumpsNow) jump(null);
    binding.addPostFrameCallback((_) {
      if (!mounted) return;
      final layout = _ref.read(gamesTourListPresentationProvider).layout;
      final to = find?.call(layout);
      if (!jumpsNow) jump(to);
      // Nobody scrolled there, so nothing else tells the round menu.
      if (layout.roundIdAt(to?.index ?? 0) case final roundId?) {
        _lastVisibleRoundId = roundId;
        _notifyRoundChange(roundId, jumped: true);
      }
    });
    endProgrammaticScroll();
  }

  void _onItemPositionsChanged() {
    // Skip updates during programmatic scroll
    if (_isProgrammaticScroll) return;

    _debounceTimer?.cancel();
    _debounceTimer = Timer(const Duration(milliseconds: 50), () {
      // The rows may have changed under the positions it waited with.
      if (!mounted || _isProgrammaticScroll) return;
      final positions = _itemPositionsListener.itemPositions.value;
      if (positions.isEmpty) return;

      // Find the topmost visible item (considering items that are at least partially visible).
      final topItem = positions
          .where((pos) => pos.itemLeadingEdge < 0.3)
          .firstOrNull;
      if (topItem == null) return;

      final gameId = _getGameIdFromItemIndex(topItem.index);
      if (gameId != null && gameId != _lastVisibleGameId) {
        _lastVisibleGameId = gameId;
      }

      final visibleRoundId = _getRoundIdFromItemIndex(topItem.index);
      if (visibleRoundId != null && visibleRoundId != _lastVisibleRoundId) {
        _lastVisibleRoundId = visibleRoundId;
        _notifyRoundChange(visibleRoundId);
      }
    });
  }

  String? _getGameIdFromItemIndex(int itemIndex) {
    if (_isGroupEvent) return null;
    return _ref
        .read(gamesTourListPresentationProvider)
        .layout
        .firstGameIdAt(itemIndex);
  }

  // Ensure the item anchored at the top remains the same after layout changes
  void _anchorTopAfterVisibilityChange() {
    if (_lastVisibleGameId == null) return;

    final targetIndex = _getItemIndexForGameId(_lastVisibleGameId!);
    if (targetIndex == null) return;

    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || !state.isAttached) return;
      state.jumpTo(index: targetIndex, alignment: 0.1);
    });
  }

  int? _getItemIndexForGameId(String gameId) {
    if (_isGroupEvent) return null;
    return _ref
        .read(gamesTourListPresentationProvider)
        .layout
        .itemIndexForGameId(gameId);
  }

  /// Names [roundId] in the round menu. A round picked by hand keeps its name
  /// there while the list is scrolled, but not once a filter [jumped] away.
  void _notifyRoundChange(String roundId, {bool jumped = false}) {
    final gamesAppBarAsync = _ref.read(gamesAppBarProvider);
    final gamesAppBarData = gamesAppBarAsync.valueOrNull;
    if (gamesAppBarData == null) return;

    final currentSelected = gamesAppBarData.selectedId;
    // A round still to come can be in the list only because it was picked.
    final wasUserSelected =
        gamesAppBarData.userSelectedId &&
        !(jumped &&
            gamesAppBarData.gamesAppBarModels.any(
              (round) =>
                  round.id == currentSelected &&
                  round.roundStatus != RoundStatus.upcoming,
            ));

    // Only update if round actually changed and it wasn't a user selection
    if (currentSelected != roundId && !wasUserSelected) {
      final targetRound = gamesAppBarData.gamesAppBarModels
          .where((round) => round.id == roundId)
          .firstOrNull;
      if (targetRound != null) {
        _ref.read(gamesAppBarProvider.notifier).selectSilently(targetRound);
      }
    }
  }

  String? _getRoundIdFromItemIndex(int itemIndex) {
    if (!_isGroupEvent) {
      return _ref
          .read(gamesTourListPresentationProvider)
          .layout
          .roundIdAt(itemIndex);
    }

    final entries = _ref.read(groupEventFlattenedLayoutProvider).entries;
    if (itemIndex < 0 || itemIndex >= entries.length) return null;
    return entries[itemIndex].roundId;
  }

  @override
  void dispose() {
    _itemPositionsListener.itemPositions.removeListener(
      _onItemPositionsChanged,
    );
    _debounceTimer?.cancel();
    _programmaticEndTimer?.cancel();
    super.dispose();
  }
}

int groupEventRoundListItemCount({
  required bool isExpanded,
  required int matchupCardCount,
}) => 1 + (isExpanded ? matchupCardCount : 0);

/// One lazily rendered row in the flattened team-event [ScrollablePositionedList].
sealed class GroupEventFlattenedEntry {
  const GroupEventFlattenedEntry({required this.roundId});

  final String roundId;
}

class GroupEventRoundHeaderEntry extends GroupEventFlattenedEntry {
  const GroupEventRoundHeaderEntry({
    required super.roundId,
    required this.round,
    required this.roundGames,
    required this.isExpanded,
  });

  final GamesAppBarModel round;
  final List<GamesTourModel> roundGames;
  final bool isExpanded;
}

class GroupEventMatchHeaderEntry extends GroupEventFlattenedEntry {
  const GroupEventMatchHeaderEntry({
    required super.roundId,
    required this.roundTitle,
    required this.games,
    required this.isExpanded,
  });

  final String roundTitle;
  final List<MatchWithComparison> games;
  final bool isExpanded;
}

class GroupEventMatchBoardRowEntry extends GroupEventFlattenedEntry {
  const GroupEventMatchBoardRowEntry({
    required super.roundId,
    required this.match1,
    this.match2,
    required this.isNamedMatch,
    required this.isFirstInMatch,
    required this.isLastInMatch,
  });

  final MatchWithComparison match1;
  final MatchWithComparison? match2;
  final bool isNamedMatch;
  final bool isFirstInMatch;
  final bool isLastInMatch;
}

class GroupEventFlattenedLayout {
  const GroupEventFlattenedLayout({
    required this.isLoading,
    required this.isSearchMode,
    required this.entries,
    required this.roundHeaderIndices,
    required this.orderedGames,
    required this.liveBatchKeyByGameId,
  });

  static const loading = GroupEventFlattenedLayout(
    isLoading: true,
    isSearchMode: false,
    entries: <GroupEventFlattenedEntry>[],
    roundHeaderIndices: <String, int>{},
    orderedGames: <GamesTourModel>[],
    liveBatchKeyByGameId: <String, LiveGamesBatchKey>{},
  );

  final bool isLoading;
  final bool isSearchMode;
  final List<GroupEventFlattenedEntry> entries;
  final Map<String, int> roundHeaderIndices;
  final List<GamesTourModel> orderedGames;
  final Map<String, LiveGamesBatchKey> liveBatchKeyByGameId;
}

/// Pre-computes team matchup grouping, board-switcher order, live batch keys,
/// and flattened list rows off the widget build path so team lists render
/// without nested `shrinkWrap: true` `ListView`s.
final groupEventFlattenedLayoutProvider =
    Provider.autoDispose<GroupEventFlattenedLayout>((ref) {
      final groupedData = ref.watch(gamesTourGroupedProvider);
      if (groupedData.isLoading) {
        return GroupEventFlattenedLayout.loading;
      }
      final visibleRounds = ref.watch(gamesTourDisplayRoundsProvider);
      final isSearchMode = ref.watch(
        gamesTourScreenProvider.select(
          (screen) => screen.valueOrNull?.isSearchMode ?? false,
        ),
      );
      if (visibleRounds.isEmpty) {
        return GroupEventFlattenedLayout(
          isLoading: false,
          isSearchMode: isSearchMode,
          entries: const <GroupEventFlattenedEntry>[],
          roundHeaderIndices: const <String, int>{},
          orderedGames: const <GamesTourModel>[],
          liveBatchKeyByGameId: const <String, LiveGamesBatchKey>{},
        );
      }

      final gamesByRound = groupedData.gamesByRound;
      final viewMode = ref.watch(gamesListViewModeProvider);
      final roundExpansionState = ref.watch(roundExpansionProvider);
      final matchExpansionState = ref.watch(matchExpansionProvider);

      final groupedByRound = <String, Map<String, List<MatchWithComparison>>>{
        for (final round in visibleRounds)
          round.id: groupTeamGamesByMatchup(
            selectedRoundId: round.id,
            games: gamesByRound[round.id] ?? const <GamesTourModel>[],
            fallbackMatchupTitle: pairingTitleFromRoundName(round.name),
          ),
      };
      final orderedGames = <GamesTourModel>[
        for (final round in visibleRounds)
          ...orderedGamesForTeamMatchups(groupedByRound[round.id]!),
      ];
      final liveBatchKeyByGameId = liveBatchKeysForGames(
        games: orderedGames,
        scopePrefix: 'group_event_match',
      );

      final entries = <GroupEventFlattenedEntry>[];
      final roundHeaderIndices = <String, int>{};

      for (final round in visibleRounds) {
        final roundGames = gamesByRound[round.id] ?? const <GamesTourModel>[];
        final grouped = groupedByRound[round.id]!;
        final isRoundExpanded =
            isSearchMode || (roundExpansionState[round.id] ?? true);

        roundHeaderIndices[round.id] = entries.length;
        entries.add(
          GroupEventRoundHeaderEntry(
            roundId: round.id,
            round: round,
            roundGames: roundGames,
            isExpanded: isRoundExpanded,
          ),
        );

        if (!isRoundExpanded) continue;

        for (final MapEntry(key: header, value: gamesForTeam)
            in grouped.entries) {
          final named = isNamedTeamMatchup(header);
          final isMatchExpanded =
              !named || resolveMatchExpansionState(matchExpansionState, header);
          if (named) {
            entries.add(
              GroupEventMatchHeaderEntry(
                roundId: round.id,
                roundTitle: header,
                games: gamesForTeam,
                isExpanded: isMatchExpanded,
              ),
            );
          }
          if (!isMatchExpanded || gamesForTeam.isEmpty) continue;

          if (viewMode == GamesListViewMode.chessBoardGrid) {
            final rowCount = (gamesForTeam.length / 2).ceil();
            for (var row = 0; row < rowCount; row++) {
              final firstIndex = row * 2;
              final secondIndex = firstIndex + 1;
              entries.add(
                GroupEventMatchBoardRowEntry(
                  roundId: round.id,
                  match1: gamesForTeam[firstIndex],
                  match2: secondIndex < gamesForTeam.length
                      ? gamesForTeam[secondIndex]
                      : null,
                  isNamedMatch: named,
                  isFirstInMatch: row == 0,
                  isLastInMatch: row == rowCount - 1,
                ),
              );
            }
          } else {
            for (var i = 0; i < gamesForTeam.length; i++) {
              entries.add(
                GroupEventMatchBoardRowEntry(
                  roundId: round.id,
                  match1: gamesForTeam[i],
                  isNamedMatch: named,
                  isFirstInMatch: i == 0,
                  isLastInMatch: i == gamesForTeam.length - 1,
                ),
              );
            }
          }
        }
      }

      return GroupEventFlattenedLayout(
        isLoading: false,
        isSearchMode: isSearchMode,
        entries: entries,
        roundHeaderIndices: roundHeaderIndices,
        orderedGames: orderedGames,
        liveBatchKeyByGameId: liveBatchKeyByGameId,
      );
    });
