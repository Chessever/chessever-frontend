import 'dart:async';

import 'package:chessever2/repository/library/models/library_folder.dart';
import 'package:chessever2/repository/library/models/saved_analysis.dart';
import 'package:chessever2/screens/for_you/discovery/widgets/discovery_common.dart'
    show DiscoveryAction;
import 'package:chessever2/screens/library/providers/gamebase_database_games_provider.dart';
import 'package:chessever2/screens/library/providers/library_folders_provider.dart';
import 'package:chessever2/screens/library/providers/library_search_provider.dart';
import 'package:chessever2/screens/library/utils/load_saved_analysis.dart';
import 'package:chessever2/screens/library/widgets/add_to_folder_sheet.dart';
import 'package:chessever2/screens/library/widgets/book_saved_game_card.dart';
import 'package:chessever2/screens/library/widgets/gamebase_search_game_card.dart';
import 'package:chessever2/screens/my_likes/provider/my_likes_provider.dart'
    show kMyLikesHistoryFeatureId;
import 'package:chessever2/screens/my_space/actions/space_star_pin.dart';
import 'package:chessever2/screens/player_profile/player_profile_data_source.dart';
import 'package:chessever2/screens/search/search_page_results.dart';
import 'package:chessever2/screens/search/search_page_sections.dart';
import 'package:chessever2/screens/search/search_result_opens.dart';
import 'package:chessever2/screens/tour_detail/games_tour/models/games_tour_model.dart';
import 'package:chessever2/services/analytics/telemetry.dart';
import 'package:chessever2/services/analytics/telemetry_events.dart';
import 'package:chessever2/theme/app_colors.dart';
import 'package:chessever2/utils/app_typography.dart';
import 'package:chessever2/utils/responsive_helper.dart';
import 'package:chessever2/utils/user_error_message.dart';
import 'package:chessever2/services/rewarded_premium/rewarded_access_provider.dart';
import 'package:chessever2/widgets/paywall/premium_game_access.dart';
import 'package:flutter/material.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';

/// What the Library's field finds, databases first:
///
/// * Your databases: those the words name ([named], as they are typed), then
///   the user's saved games, each saying which database it is in;
/// * ChessEver database: the master games, as its own page lists them;
/// * nothing in either: what Search finds for the same words, so an event or
///   a player typed here is never a dead end.
class LibrarySearchPage extends ConsumerStatefulWidget {
  const LibrarySearchPage({
    super.key,
    required this.query,
    required this.named,
  });

  /// The field's words. Games are asked for once they settle.
  final String query;

  /// The cards of the databases and folders [query] names.
  final List<Widget> named;

  @override
  ConsumerState<LibrarySearchPage> createState() => _LibrarySearchPageState();
}

class _LibrarySearchPageState extends ConsumerState<LibrarySearchPage> {
  final _scroll = ScrollController();

  /// The words games were last asked for; empty until the first ones settle.
  String _settled = '';
  Timer? _settling;
  bool _opening = false;
  String? _logged;

  @override
  void initState() {
    super.initState();
    _scroll.addListener(_onScroll);
    _settle();
  }

  @override
  void didUpdateWidget(covariant LibrarySearchPage oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.query == oldWidget.query) return;
    _settling?.cancel();
    if (widget.query == _settled) return;
    _settle();
  }

  void _settle() {
    _settling = Timer(const Duration(milliseconds: 350), () {
      if (!mounted) return;
      setState(() => _settled = widget.query);
      if (_scroll.hasClients) _scroll.jumpTo(0);
    });
  }

  @override
  void dispose() {
    _settling?.cancel();
    _scroll.dispose();
    super.dispose();
  }

  void _onScroll() {
    if (_settled.isEmpty || _scroll.position.extentAfter > 400) return;
    // Asked for once at a time, and only while there are more.
    ref.read(libraryChessEverMatchesProvider(_settled).notifier).loadNextPage();
  }

  void _searchAgain() {
    ref.invalidate(librarySavedMatchesProvider(_settled));
    ref.invalidate(libraryChessEverMatchesProvider(_settled));
  }

  /// One `Search Performed` per settled query, when the ChessEver database
  /// has answered. The words are never sent.
  void _log(
    DatabaseGamesPaginationState? _,
    DatabaseGamesPaginationState matches,
  ) {
    final query = _settled;
    if (matches.isLoading || _logged == query) return;
    _logged = query;
    final saved = ref
        .read(librarySavedMatchesProvider(query))
        .valueOrNull
        ?.games
        .length;
    Telemetry.log(TelemetryEvents.searchPerformed, {
      'search_surface': 'library',
      'query_length': query.length,
      'results_count': matches.games.length + (saved ?? 0),
      'saved_games_count': saved,
      'has_error': matches.error != null,
    });
  }

  @override
  Widget build(BuildContext context) {
    if (_settled.isEmpty) {
      if (widget.named.isEmpty) return const SearchPageSpinner();
      return CustomScrollView(
        keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
        slivers: [_yours(const LibrarySavedMatches())],
      );
    }
    final savedRead = ref.watch(librarySavedMatchesProvider(_settled));
    final chessEver = ref.watch(libraryChessEverMatchesProvider(_settled));
    ref.listen(libraryChessEverMatchesProvider(_settled), _log);

    final saved = savedRead.valueOrNull ?? const LibrarySavedMatches();
    // Said beside the ChessEver games, or the user's own would seem not to be.
    final savedFailed = savedRead.hasError && saved.games.isEmpty;
    // A game the user has saved is theirs above, not listed twice.
    final savedIds = {for (final game in saved.games) game.sourceGameId};
    final games = [
      for (final game in chessEver.games)
        if (!savedIds.contains(game.gameId)) game,
    ];

    if (widget.named.isEmpty && saved.games.isEmpty && games.isEmpty) {
      if (savedRead.isLoading || chessEver.isLoading) {
        return const SearchPageSpinner();
      }
      final error = savedRead.error ?? chessEver.error;
      if (error != null) {
        return SearchFailed(
          message: userFacingError(error),
          onRetry: _searchAgain,
        );
      }
      return _RestOfChessEver(query: _settled);
    }

    return CustomScrollView(
      key: const ValueKey('library_search_results'),
      controller: _scroll,
      keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
      slivers: [
        if (widget.named.isNotEmpty || saved.games.isNotEmpty || savedFailed)
          _yours(saved, failed: savedFailed),
        if (games.isNotEmpty || chessEver.isLoading || chessEver.error != null)
          SearchSection(
            title: 'ChessEver database',
            body: _chessEver(games, chessEver),
          ),
        // Clear of the floating dock the page scrolls under.
        SliverToBoxAdapter(
          child: SizedBox(height: 24.h + MediaQuery.paddingOf(context).bottom),
        ),
      ],
    );
  }

  Widget _yours(LibrarySavedMatches saved, {bool failed = false}) {
    final folders =
        ref.watch(libraryFoldersStreamProvider).valueOrNull ??
        const <LibraryFolder>[];
    final names = {for (final f in folders) f.id: f.displayName};
    final named = widget.named;
    return SearchSection(
      title: 'Your databases',
      body: SliverMainAxisGroup(
        slivers: [
          _cards(
            count: named.length + saved.games.length,
            card: (index) => index < named.length
                ? named[index]
                : _savedGame(saved.games, index - named.length, names),
          ),
          if (failed)
            SliverToBoxAdapter(
              child: Align(
                alignment: AlignmentDirectional.centerStart,
                child: DiscoveryAction(
                  label: "Couldn't load your games. Try again",
                  wraps: true,
                  onTap: () =>
                      ref.invalidate(librarySavedMatchesProvider(_settled)),
                ),
              ),
            ),
          if (saved.hasMore)
            SliverToBoxAdapter(
              child: Align(
                alignment: AlignmentDirectional.centerStart,
                child: DiscoveryAction(
                  key: const ValueKey('library-search-saved-more'),
                  label: 'Show more',
                  semanticsLabel: 'Show more of your games',
                  onTap: saved.isLoadingMore
                      ? null
                      : ref
                            .read(
                              librarySavedMatchesProvider(_settled).notifier,
                            )
                            .loadMore,
                ),
              ),
            ),
        ],
      ),
    );
  }

  Widget _savedGame(
    List<SavedAnalysis> games,
    int index,
    Map<String, String> names,
  ) {
    final game = games[index];
    return BookSavedGameCard(
      key: ValueKey('library-search-saved-${game.id}'),
      analysis: game,
      databaseName: names[game.folderId] ?? 'your Library',
      onTap: () => _openSaved(games, game),
      beforeContentAction: () async => await _openable([game], game) != null,
      onChanged: () => ref.invalidate(librarySavedMatchesProvider(_settled)),
    );
  }

  Future<void> _openSaved(List<SavedAnalysis> games, SavedAnalysis game) async {
    if (_opening) return;
    _opening = true;
    try {
      final listed = await _openable(games, game);
      if (listed == null || !mounted) return;
      await loadSavedAnalysisWithSwiping(context, listed, listed.indexOf(game));
    } finally {
      _opening = false;
    }
  }

  /// The [games] a tap on [game] may swipe through, or null when it may not
  /// open. A like asks for Premium here as it does in My Likes; a swipe from
  /// another game does not reach one.
  Future<List<SavedAnalysis>?> _openable(
    List<SavedAnalysis> games,
    SavedAnalysis game,
  ) async {
    final likes = {
      for (final folder
          in ref.read(libraryFoldersStreamProvider).valueOrNull ??
              const <LibraryFolder>[])
        if (folder.isLikedGames) folder.id,
    };
    if (ref.read(premiumAccessProvider)) return games;
    if (!likes.contains(game.folderId)) {
      return [
        for (final g in games)
          if (!likes.contains(g.folderId)) g,
      ];
    }
    final allowed = await ensurePremiumGameAccess(
      context,
      featureId: kMyLikesHistoryFeatureId,
      returnTo: 'library/search',
    );
    return allowed ? games : null;
  }

  Widget _chessEver(
    List<GamesTourModel> games,
    DatabaseGamesPaginationState read,
  ) {
    return SliverMainAxisGroup(
      slivers: [
        if (games.isNotEmpty)
          _cards(
            count: games.length,
            card: (index) => GamebaseSearchGameCard(
              key: ValueKey('library-search-game-${games[index].gameId}'),
              game: games[index],
              allGames: games,
              gameIndex: index,
              animationIndex: index,
              onAdd: () =>
                  showAddToFolderSheet(context: context, game: games[index]),
              showSwipeHint: index == 0,
              playerProfileDataSource: PlayerProfileDataSource.twic,
            ),
          ),
        if (read.isLoading)
          const SliverToBoxAdapter(child: SearchPageSpinner())
        else if (read.error != null)
          SliverToBoxAdapter(
            child: Align(
              alignment: AlignmentDirectional.centerStart,
              child: DiscoveryAction(
                label: "Couldn't load games. Try again",
                wraps: true,
                // More games failed: the ones on screen stay.
                onTap: games.isEmpty
                    ? _searchAgain
                    : ref
                          .read(
                            libraryChessEverMatchesProvider(_settled).notifier,
                          )
                          .loadNextPage,
              ),
            ),
          ),
      ],
    );
  }

  Widget _cards({required int count, required Widget Function(int) card}) =>
      SliverList.separated(
        itemCount: count,
        separatorBuilder: (_, _) => SizedBox(height: searchCardGap),
        itemBuilder: (_, index) => card(index),
      );
}

/// Nothing in the databases: the app-wide search on the same words, drawn as
/// Search draws it and opening what Search opens.
class _RestOfChessEver extends ConsumerStatefulWidget {
  const _RestOfChessEver({required this.query});

  final String query;

  @override
  ConsumerState<_RestOfChessEver> createState() => _RestOfChessEverState();
}

class _RestOfChessEverState extends ConsumerState<_RestOfChessEver> {
  final _scroll = ScrollController();
  late final _picks = SearchPicks(
    event: (event) => openSearchedEvent(context, ref, event),
    player: (player) => openSearchedPlayer(context, player),
    opening: (opening) => openSearchedOpening(context, opening),
    smartEvent: (request) => openSearchedSmartEvent(context, request),
  );

  @override
  void dispose() {
    _scroll.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    // The results scroll on the primary controller.
    return PrimaryScrollController(
      controller: _scroll,
      // A star keeps its event in My Space, as it does in Search.
      child: SpaceStarPins(
        child: SearchPageResultsLoader(
          query: widget.query,
          picks: _picks,
          surface: 'library_fallback',
          lead: const SliverToBoxAdapter(child: _NothingInDatabases()),
        ),
      ),
    );
  }
}

class _NothingInDatabases extends StatelessWidget {
  const _NothingInDatabases();

  @override
  Widget build(BuildContext context) {
    return Container(
      margin: EdgeInsets.fromLTRB(
        searchPageGutter,
        4.sp,
        searchPageGutter,
        searchSectionGap,
      ),
      padding: EdgeInsets.symmetric(horizontal: 14.sp, vertical: 12.sp),
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(12.br),
        border: Border.all(color: context.colors.divider),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            'Nothing in the databases',
            style: AppTypography.textSmMedium.copyWith(
              color: context.colors.textPrimary,
            ),
          ),
          SizedBox(height: 2.sp),
          Text(
            'Here is what the rest of ChessEver has.',
            style: AppTypography.textSmRegular.copyWith(
              color: context.colors.textSecondary,
            ),
          ),
        ],
      ),
    );
  }
}
