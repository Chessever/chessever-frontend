import 'dart:async';

import 'package:chessever2/repository/library/library_repository.dart';
import 'package:chessever2/repository/library/models/saved_analysis.dart';
import 'package:chessever2/screens/library/providers/gamebase_database_games_provider.dart';
import 'package:chessever2/screens/library/providers/library_auth_provider.dart';
import 'package:chessever2/screens/library/providers/library_cloud_changes_provider.dart';
import 'package:chessever2/screens/library/widgets/library_gamebase_filter_dialog.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';

/// The user's saved games that match a Library search, as far as shown.
class LibrarySavedMatches {
  const LibrarySavedMatches({
    this.games = const [],
    this.hasMore = false,
    this.isLoadingMore = false,
  });

  final List<SavedAnalysis> games;
  final bool hasMore;
  final bool isLoadingMore;
}

/// A Library search over the user's own saved games, wherever they are kept.
/// A few first, so the ChessEver database is never pushed out of sight.
final librarySavedMatchesProvider = AsyncNotifierProvider.autoDispose
    .family<LibrarySavedMatchesNotifier, LibrarySavedMatches, String>(
      LibrarySavedMatchesNotifier.new,
    );

class LibrarySavedMatchesNotifier
    extends AutoDisposeFamilyAsyncNotifier<LibrarySavedMatches, String> {
  static const firstPage = 4;
  static const nextPage = 10;

  int _generation = 0;

  @override
  Future<LibrarySavedMatches> build(String arg) async {
    _generation++;
    ref.onDispose(() => _generation++);
    final userId = ref.watch(libraryFolderAuthenticatedUserIdProvider);
    if (userId == null) return const LibrarySavedMatches();
    // A game saved, moved or removed while its search is open.
    ref.listen(libraryCloudRevisionProvider, (previous, next) {
      if (previous != null &&
          previous.userId == next.userId &&
          previous.revision != next.revision) {
        final shown = state.valueOrNull?.games.length ?? 0;
        unawaited(_read(shown < firstPage ? firstPage : shown));
      }
    });
    return _fetch(firstPage);
  }

  Future<void> loadMore() async {
    final shown = state.valueOrNull;
    if (shown == null || !shown.hasMore || shown.isLoadingMore) return;
    state = AsyncData(
      LibrarySavedMatches(
        games: shown.games,
        hasMore: true,
        isLoadingMore: true,
      ),
    );
    await _read(shown.games.length + nextPage);
  }

  /// Reads the first [count] again; a failure keeps what is on screen.
  Future<void> _read(int count) async {
    final generation = ++_generation;
    try {
      final matches = await _fetch(count);
      if (generation == _generation) state = AsyncData(matches);
    } catch (_) {
      final shown = state.valueOrNull;
      if (generation == _generation && shown != null) {
        state = AsyncData(
          LibrarySavedMatches(games: shown.games, hasMore: shown.hasMore),
        );
      }
    }
  }

  /// One more than [count] is read, to know whether there are more.
  Future<LibrarySavedMatches> _fetch(int count) async {
    final games = await ref
        .read(libraryRepositoryProvider)
        .searchSavedAnalyses(search: arg, limit: count + 1);
    return LibrarySavedMatches(
      games: games.take(count).toList(growable: false),
      hasMore: games.length > count,
    );
  }
}

/// A Library search over the ChessEver database. Its own, apart from
/// [gamebaseDatabaseGamesPaginatedProvider]: that one's words and filters
/// belong to the database's page, which opens over this one.
final libraryChessEverMatchesProvider = StateNotifierProvider.autoDispose
    .family<
      DatabaseGamesPaginationNotifier,
      DatabaseGamesPaginationState,
      String
    >(
      (ref, query) =>
          DatabaseGamesPaginationNotifier(ref, query, GamebaseFilter(), null),
    );
