import 'dart:async';

import 'package:flutter/widgets.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';

/// Whether live boards, clocks and cards move. The page on top decides (see
/// [LiveStreamHolds]); with no page saying anything, they do.
final shouldStreamProvider = Provider<bool>(
  (ref) => ref.watch(liveStreamHoldsProvider),
);

final liveStreamHoldsProvider = StateNotifierProvider<LiveStreamHolds, bool>(
  (ref) => LiveStreamHolds(),
);

/// The pages that have a say in [shouldStreamProvider], the lowest first.
///
/// A board covers the cards under it, so it pauses them. The game switcher in
/// that board, Head to Head and an event opened from it show live games of
/// their own, so they switch them back on for as long as they are there. Each
/// holds its own [LiveStreamHold] and only ever changes that one: nobody
/// remembers and restores the value of another, so no page can leave the
/// switch off behind it.
class LiveStreamHolds extends StateNotifier<bool> {
  LiveStreamHolds() : super(true);

  final List<LiveStreamHold> _holds = [];

  /// A hold on top of the others. Give it back with [LiveStreamHold.release],
  /// or tie it to a route with [LiveStreamHold.until].
  LiveStreamHold hold({required bool streams}) {
    final hold = LiveStreamHold._(this, streams);
    _holds.add(hold);
    _apply();
    return hold;
  }

  void _apply() {
    if (mounted) state = _holds.isEmpty || _holds.last._streams;
  }
}

class LiveStreamHold {
  LiveStreamHold._(this._owner, this._streams);

  final LiveStreamHolds _owner;
  bool _streams;

  /// Changes what this page wants, where it stands among the others.
  set streams(bool value) {
    _streams = value;
    _owner._apply();
  }

  /// This page is on top again and wants its games live.
  void resume() {
    if (!_owner._holds.remove(this)) return;
    _owner._holds.add(this);
    streams = true;
  }

  /// Safe to call twice, and after the app's providers are gone.
  void release() {
    if (_owner._holds.remove(this)) _owner._apply();
  }

  /// Releases with [route], however it goes: popped, replaced, or taken out
  /// by a link that clears the pages above the first.
  void until(TransitionRoute<dynamic> route) =>
      unawaited(route.completed.whenComplete(release));
}
