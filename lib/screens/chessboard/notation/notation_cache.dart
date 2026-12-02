import 'package:chessever2/screens/chessboard/analysis/chess_game.dart';
import 'package:chessever2/screens/chessboard/notation/notation_tree.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';

class CachedNotationTree {
  final String signature;
  final NotationTree tree;

  /// The game the tree was built from. A tree is only reused for that exact
  /// game object: [signature] names the moves, not what is written on them.
  final ChessGame? game;

  const CachedNotationTree({
    required this.signature,
    required this.tree,
    this.game,
  });
}

class NotationTreeCacheNotifier
    extends StateNotifier<Map<String, CachedNotationTree>> {
  NotationTreeCacheNotifier() : super(const {});
  static const int _maxEntries = 12;

  CachedNotationTree? lookup(String gameId) => state[gameId];

  void store(String gameId, CachedNotationTree cache) {
    final next = Map<String, CachedNotationTree>.from(state);
    next.remove(gameId);
    next[gameId] = cache;
    while (next.length > _maxEntries) {
      next.remove(next.keys.first);
    }
    state = next;
  }
}

final notationTreeCacheProvider = StateNotifierProvider<
  NotationTreeCacheNotifier,
  Map<String, CachedNotationTree>
>((ref) => NotationTreeCacheNotifier());

/// The tree is keyed by the game object, not only by its moves.
///
/// A live game is written twice per move: the moves, then the same moves with
/// our report's NAGs and evals on them. Both have the same [signature], so a
/// moves-only key kept serving the first write's nodes after the second one
/// landed, and the notation only caught up with the report one move later.
/// The navigator makes a new [ChessGame] for every change to the tree and
/// keeps the same one while the reader only moves through it, so identity is
/// exactly "this tree".
class NotationTreeParams {
  final ChessGame game;
  final String signature;

  const NotationTreeParams({required this.game, required this.signature});

  String get gameId => game.gameId;

  @override
  bool operator ==(Object other) {
    return other is NotationTreeParams &&
        other.gameId == gameId &&
        other.signature == signature &&
        identical(other.game, game);
  }

  @override
  int get hashCode => Object.hash(gameId, signature, identityHashCode(game));
}

final notationTreeProvider = Provider.autoDispose
    .family<NotationTree, NotationTreeParams>((ref, params) {
      // Read, not watch: the store below writes this map after every build,
      // and watching it re-ran every open notation's tree once more per write.
      final cached = ref.read(notationTreeCacheProvider)[params.gameId];
      if (cached != null &&
          cached.signature == params.signature &&
          identical(cached.game, params.game)) {
        return cached.tree;
      }

      final tree = NotationTreeBuilder.build(params.game);
      // Taken now: by the time the microtask runs this provider may already
      // be marked for a rebuild (a game switch), when `ref` may not be read.
      final cacheNotifier = ref.read(notationTreeCacheProvider.notifier);
      Future.microtask(() {
        if (!cacheNotifier.mounted) return;
        cacheNotifier
            .store(
              params.gameId,
              CachedNotationTree(
                signature: params.signature,
                tree: tree,
                game: params.game,
              ),
            );
      });
      return tree;
    });
