import 'dart:async';

import 'package:chessever2/providers/auth_state_provider.dart';
import 'package:chessever2/screens/chessboard/chess_board_screen_new.dart';
import 'package:chessever2/screens/chessboard/provider/chess_board_screen_provider_new.dart';
import 'package:chessever2/screens/collections/collection_gate.dart';
import 'package:chessever2/screens/collections/collections_data.dart';
import 'package:chessever2/screens/feed/models/feed_collection.dart';
import 'package:chessever2/screens/feed/providers/board_feed_client.dart';
import 'package:chessever2/screens/tour_detail/games_tour/models/games_tour_model.dart';
import 'package:chessever2/services/rewarded_premium/rewarded_access_provider.dart';
import 'package:chessever2/utils/own_route.dart';
import 'package:chessever2/widgets/app_snack.dart';
import 'package:chessever2/widgets/paywall/past_game_access.dart';
import 'package:flutter/material.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';

bool _collectionNeedsAccess(Collection collection) =>
    collectionGateFor(collection) != CollectionGate.open;

/// The way in [collectionGateFor] names: the Premium chooser, or the buy
/// popup for a collection sold separately.
Future<bool> _requestCollectionAccess(
  BuildContext context,
  Collection collection,
) => requestCollectionAccess(context, collection);

/// Check the same entitlement as the game opener for player-name taps on a
/// published preview, without requesting playable games or their PGNs.
Future<bool> ensureCollectionPreviewPlayerAccess(
  BuildContext context,
  WidgetRef ref,
  Collection preview,
) async {
  if (!context.mounted) return false;
  if (preview.mode == CollectionMode.free && !preview.lockedForPurchase) {
    return true;
  }
  final repository = ref.read(collectionsRepositoryProvider);
  final owner = ref.read(currentUserProvider)?.id;
  bool stillCurrent() =>
      context.mounted && ref.read(currentUserProvider)?.id == owner;
  final release = repository.holdFreshAccess(preview.slug);
  try {
    final detail = await repository.fetchCollection(preview.slug);
    if (!context.mounted || !stillCurrent()) return false;
    if (!_collectionNeedsAccess(detail)) return true;
    return await _requestCollectionAccess(context, detail) && stillCurrent();
  } catch (_) {
    if (context.mounted && stillCurrent()) {
      showAppSnack(context, 'Could not check collection access. Try again.');
    }
    return false;
  } finally {
    release();
  }
}

/// A preview is never board input. Resolve protected content through the
/// collection endpoint, after the current server verdict / shared access gate.
/// Apply the visible ID sequence to the authorized response so board swiping
/// cannot escape a search, opening or player scope.
///
/// [onCopyLevels] hears each authorized game's copy level by game id
/// (contract section 10): the card's own, else the collection's, else full.
Future<List<GamesTourModel>?> resolvePlayableCollectionGames({
  required CollectionsRepository repository,
  required String slug,
  required List<String>? visibleIds,
  ValueChanged<Collection>? onResolved,
  ValueChanged<Map<String, CollectionCopyLevel>>? onCopyLevels,
  required Future<bool> Function(Collection collection) requestAccess,
  required bool Function() stillCurrent,
}) async {
  final release = repository.holdFreshAccess(slug);
  try {
    final detail = await repository.fetchCollection(slug);
    if (!stillCurrent()) return null;
    var asked = false;
    if (_collectionNeedsAccess(detail)) {
      asked = true;
      if (!await requestAccess(detail) || !stillCurrent()) return null;
    }
    // The server authenticates this separately, including stale local Premium
    // and expired sessions. No unprotected /game or saved-copy fallback.
    var verdict = detail;
    List<CollectionGame> authorized;
    try {
      authorized = await repository.fetchPlayableGames(slug);
    } on CollectionsRequestException catch (error) {
      // A collection sold separately that the row did not say was (a Feed
      // row, an older verdict): the server's refusal routes to the buy
      // popup, once, and the read runs again after a purchase.
      if (!error.isPurchaseGate || asked) rethrow;
      final locked = detail.withVerdict(
        contentLocked: true,
        lockReason: kCollectionLockPurchaseRequired,
      );
      asked = true;
      if (!await requestAccess(locked) || !stillCurrent()) return null;
      authorized = await repository.fetchPlayableGames(slug);
      verdict = locked;
    }
    if (!stillCurrent()) return null;
    if (asked) {
      // What the reader may copy and save now: the detail read before the
      // chooser does not know the purchase or the Premium it just made.
      try {
        final fresh = await repository.fetchCollection(slug);
        verdict = verdict.withVerdict(
          copyRules: fresh.copyRules,
          canCopy: fresh.canCopy,
          canSave: fresh.canSave,
        );
      } catch (_) {
        // The earlier answer stands; without one the board keeps the game in.
      }
      if (!stillCurrent()) return null;
    }
    // The verdict the games were opened under: a collection the server
    // proved sold separately stays marked so ([collectionSoldSeparately]).
    onResolved?.call(verdict);
    onCopyLevels?.call(
      collectionGameCopyLevels([
        for (final game in authorized) game.card,
      ], verdict),
    );
    if (visibleIds == null) return [for (final game in authorized) game.game];
    final byId = {for (final game in authorized) game.id: game.game};
    if (visibleIds.any((id) => !byId.containsKey(id))) {
      throw const FormatException('Collection changed; refresh the game list.');
    }
    return [for (final id in visibleIds) byId[id]!];
  } finally {
    release();
  }
}

Future<void> openCollectionGame(
  BuildContext context,
  WidgetRef ref, {
  required String slug,
  required List<GamesTourModel> previews,
  required int index,
}) async {
  if (index < 0 || index >= previews.length) return;
  await _openCollection(
    context,
    ref,
    slug: slug,
    previews: previews,
    index: index,
  );
}

Future<CollectionCheckpoint?> openFeedCollectionGame(
  BuildContext context,
  WidgetRef ref, {
  required Collection collection,
  required String featuredGameId,
  required CollectionCheckpoint? checkpoint,
  VoidCallback? onOpened,
}) async {
  final client = BoardFeedClient.forCurrentUser();
  final userId = ref.read(currentUserProvider)?.id;
  // A checkpoint can resume the selected game without changing which game opens.
  if (checkpoint?.gameId != featuredGameId) checkpoint = null;
  if (client != null) {
    try {
      final latest = await client.loadCollectionProgress(collection.id);
      if (latest?.gameId == featuredGameId) checkpoint = latest;
    } catch (_) {
      // The feed card already supplies the last known position.
    }
  }
  if (!context.mounted || ref.read(currentUserProvider)?.id != userId) {
    return null;
  }
  return _openCollection(
    context,
    ref,
    slug: collection.slug,
    featuredGameId: featuredGameId,
    checkpoint: checkpoint,
    onOpened: onOpened,
  );
}

Future<CollectionCheckpoint?> _openCollection(
  BuildContext context,
  WidgetRef ref, {
  required String slug,
  List<GamesTourModel>? previews,
  int index = 0,
  String? featuredGameId,
  CollectionCheckpoint? checkpoint,
  VoidCallback? onOpened,
}) async {
  final owner = ref.read(currentUserProvider)?.id;
  bool current() =>
      context.mounted && ref.read(currentUserProvider)?.id == owner;
  try {
    Collection? detail;
    Map<String, CollectionCopyLevel>? copyLevels;
    final games = await resolvePlayableCollectionGames(
      repository: ref.read(collectionsRepositoryProvider),
      slug: slug,
      visibleIds: previews == null
          ? null
          : [for (final game in previews) game.gameId],
      onResolved: (resolved) => detail = resolved,
      onCopyLevels: (levels) => copyLevels = levels,
      requestAccess: (collection) =>
          _requestCollectionAccess(context, collection),
      stillCurrent: current,
    );
    if (games == null ||
        !context.mounted ||
        !isPageOnTop(context) ||
        !current()) {
      return null;
    }
    if (games.isEmpty) {
      showAppSnack(
        context,
        'No playable games are available in this collection.',
      );
      return null;
    }
    if (featuredGameId != null) {
      final featuredIndex = games.indexWhere(
        (game) => game.gameId == featuredGameId,
      );
      if (featuredIndex < 0) {
        showAppSnack(context, 'This game is no longer in the collection.');
        return null;
      }
      index = featuredIndex;
    }
    if (checkpoint != null) {
      final resumeIndex = games.indexWhere(
        (game) => game.gameId == checkpoint!.gameId,
      );
      if (resumeIndex >= 0) {
        index = resumeIndex;
      } else {
        showAppSnack(
          context,
          'That game is no longer in this collection. Opening an available game.',
        );
        checkpoint = null;
      }
    }
    // A collection sold separately whose games the server just handed over
    // is the reader's own: no past-event gate (Premium's), and the whole
    // book on the board.
    final resolved = detail;
    final bought = resolved != null && collectionSoldSeparately(resolved);
    if (!bought &&
        (!await ensurePastGameAccess(
              context,
              game: games[index],
              publishedEventGame: true,
            ) ||
            !context.mounted ||
            !current())) {
      return null;
    }
    final navigation = gameNavigationForAccess(
      games: games,
      index: index,
      premium: bought || ref.read(premiumAccessProvider),
      publishedEventGame: true,
    );
    ref.read(chessboardViewFromProviderNew.notifier).state =
        ChessboardView.tour;
    final client = BoardFeedClient.forCurrentUser();
    final id = detail?.id;
    final writer = client != null && id != null && id.isNotEmpty
        ? _CollectionProgressWriter(client, id, checkpoint)
        : null;
    try {
      onOpened?.call();
      await Navigator.of(context).push(
        MaterialPageRoute<void>(
          builder: (_) => ChessBoardScreenNew(
            currentIndex: navigation.index,
            games: navigation.games,
            viewSource: ChessboardView.tour,
            showGamebaseButton: false,
            disableGamebaseOverlayByDefault: true,
            allowGameExport: false,
            // The server's answers for this reader (copy rules, Trello
            // #1457), through the §12 effective gate: a restricted PGN
            // stays closed even when an older server answered canCopy
            // true, and save never goes beyond copy.
            allowGameCopy: resolved?.effectiveCanCopy ?? false,
            allowGameSave: resolved?.effectiveCanSave ?? false,
            // What a copy of each game holds, read again on every swipe.
            gameCopyLevels: copyLevels,
            initialMoveIndexByGameId: checkpoint == null
                ? null
                : {checkpoint.gameId: checkpoint.moveIndex},
            onStudyPositionChanged: writer?.record,
          ),
        ),
      );
    } finally {
      await writer?.finish();
    }
    return writer?.saved;
  } catch (error) {
    if (!context.mounted || !current()) return null;
    showAppSnack(
      context,
      error is CollectionsRequestException &&
              (error.isPremiumGate || error.isPurchaseGate)
          ? "Couldn't confirm access to this game. Please try again."
          : "Couldn't open this game. Please try again.",
      tone: AppSnackTone.danger,
    );
    return null;
  }
}

class _CollectionProgressWriter {
  _CollectionProgressWriter(this.client, this.id, this._position);

  final BoardFeedClient client;
  final String id;
  CollectionCheckpoint? _position;
  CollectionCheckpoint? saved;
  ({CollectionCheckpoint position, DateTime observedAt})? _pending;
  Timer? _timer;
  Future<void>? _inFlight;

  void record(String gameId, int moveIndex) {
    final position = (gameId: gameId, moveIndex: moveIndex);
    if (_position == position) return;
    _position = position;
    _pending = (position: position, observedAt: DateTime.now());
    _timer?.cancel();
    _timer = Timer(
      const Duration(milliseconds: 700),
      () => unawaited(_flush()),
    );
  }

  Future<void> _flush() async {
    if (_inFlight case final running?) await running;
    final pending = _pending;
    if (pending == null) return;
    _pending = null;
    final write = _write(pending);
    _inFlight = write;
    await write;
    if (identical(_inFlight, write)) _inFlight = null;
  }

  Future<void> _write(
    ({CollectionCheckpoint position, DateTime observedAt}) pending,
  ) async {
    try {
      saved = await client.saveCollectionProgress(
        id,
        pending.position,
        pending.observedAt,
      );
    } catch (_) {
      _pending ??= pending;
    }
  }

  Future<void> finish() async {
    _timer?.cancel();
    await _flush();
  }
}
