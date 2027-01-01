import 'dart:async';

import 'package:chessever2/screens/chessboard/provider/stockfish_lifecycle_provider.dart';
import 'package:chessever2/screens/chessboard/provider/stockfish_singleton.dart';
import 'package:flutter/foundation.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart' show Provider;

/// The game cards' engine searches, waiting outside the engine's own queue.
///
/// The engine answers a card with a cancelled result whenever the open board
/// needs it or its backlog is full. Here a card keeps its place until it has a
/// real answer or leaves the screen: one search at a time, the newest card
/// still on screen first, and none while [mustWait] says the board needs the
/// engine.
class CardEvalQueue {
  CardEvalQueue({
    required this.search,
    required this.mustWait,
    required this.isForeground,
    this.enabled = true,
    this.retryDelay = const Duration(milliseconds: 250),
  });

  final Future<EnhancedCloudEval> Function(String fen) search;
  final bool Function() mustWait;

  /// Nothing is searched or timed in the background; on resume the card evals
  /// ask again (`stockfishForegroundGenerationProvider`).
  final bool Function() isForeground;

  /// False where the engine never runs (debug builds): every card is answered
  /// with a cancelled result at once, and nothing is retried.
  final bool enabled;
  final Duration retryDelay;

  final List<CardEvalTicket> _waiting = [];
  bool _searching = false;
  bool _disposed = false;
  Timer? _retry;

  CardEvalTicket ticket() => CardEvalTicket._(this);

  void _pump() {
    if (_disposed || _searching || _retry != null || !isForeground()) return;
    final next = _waiting.lastIndexWhere((ticket) => ticket._onScreen);
    if (next < 0) return;
    if (mustWait()) {
      _pumpLater();
      return;
    }
    _searching = true;
    unawaited(_run(_waiting.removeAt(next)));
  }

  void _pumpLater() {
    if (_disposed) return;
    _retry ??= Timer(retryDelay, () {
      _retry = null;
      _pump();
    });
  }

  Future<void> _run(CardEvalTicket ticket) async {
    var dropped = false;
    try {
      final result = await search(ticket._fen);
      dropped = result.isCancelled;
      if (dropped && !ticket._cancelled && !_disposed) {
        _waiting.add(ticket);
      } else {
        ticket._answer.complete(result);
      }
    } catch (error, stack) {
      ticket._answer.completeError(error, stack);
    } finally {
      _searching = false;
    }
    // Whatever dropped the search needs the engine now.
    dropped ? _pumpLater() : _pump();
  }

  void dispose() {
    _disposed = true;
    _retry?.cancel();
    for (final ticket in _waiting) {
      ticket._answer.complete(ticket._nothing);
    }
    _waiting.clear();
  }
}

/// One card's place in the [CardEvalQueue]. Taken before the card's cache and
/// server lookups, so a card that scrolls away during them never searches.
class CardEvalTicket {
  CardEvalTicket._(this._queue);

  final CardEvalQueue _queue;
  final Completer<EnhancedCloudEval> _answer = Completer();
  String _fen = '';
  bool _onScreen = true;
  bool _cancelled = false;

  EnhancedCloudEval get _nothing => EnhancedCloudEval(
    fen: _fen,
    knodes: 0,
    depth: 0,
    pvs: const [],
    isCancelled: true,
  );

  /// The engine's answer for [fen]. Cancelled only after [cancel], or where
  /// the engine never runs.
  Future<EnhancedCloudEval> search(String fen) {
    _fen = fen;
    if (_cancelled || !_queue.enabled || _queue._disposed) {
      return Future.value(_nothing);
    }
    _queue._waiting.add(this);
    _queue._pump();
    return _answer.future;
  }

  /// Nobody shows this card now: it keeps its place but is not searched.
  void pause() => _onScreen = false;

  void resume() {
    _onScreen = true;
    _queue._pump();
  }

  /// The card is gone. A search already running still finishes, for the caches.
  void cancel() {
    _cancelled = true;
    if (_queue._waiting.remove(this)) _answer.complete(_nothing);
  }
}

final cardEvalQueueProvider = Provider<CardEvalQueue>((ref) {
  final engine = StockfishSingleton();
  final queue = CardEvalQueue(
    search: (fen) => engine.evaluatePosition(
      fen,
      depth: cardEvalDepth,
      multiPV: 1,
      isCurrentPosition: false,
      allowCache: true,
    ),
    mustWait: () => engine.boardHoldsCardsBack,
    isForeground: () => engine.appIsForeground,
    enabled: !kDebugMode || kEnableStockfishInDebug,
  );
  // A card kept from before the background asks for nothing new by itself.
  ref.listen(stockfishForegroundGenerationProvider, (_, _) => queue._pump());
  ref.onDispose(queue.dispose);
  return queue;
});

/// How deep the engine searches a card's position.
const int cardEvalDepth = 12;
