import 'package:hooks_riverpod/hooks_riverpod.dart';

/// What the board shows when Learn's "Show me" opens it. The reader asked to
/// be shown, so the board's own lesson runs at once, without the visit
/// pacing, daily caps and "seen once" flags its unprompted teachings keep.
enum BoardLearnDemo {
  /// The notation slides over to the Opening Explorer, as a left swipe does.
  explorer,

  /// The board's swipe lesson: the hand drags towards the next game.
  swipeGames,

  /// The board's "Pinch to Resize" lesson.
  pinch,

  /// The board's like lesson (double-tap the same square).
  like,

  /// Nothing moves; the hint alone says where to look.
  hint,
}

/// A Learn visit to the board: the demo, and the line that names the
/// gesture once the demo has run.
class BoardLearnRequest {
  const BoardLearnRequest(this.demo, {this.hint});

  final BoardLearnDemo demo;
  final String? hint;
}

/// The explorer demo's order to one game's notation panel. The serial makes
/// a second "Show me" on the same game a new order.
typedef BoardLearnExplorerOrder = ({String gameId, int serial});

final boardLearnExplorerOrderProvider = StateProvider<BoardLearnExplorerOrder?>(
  (_) => null,
);
