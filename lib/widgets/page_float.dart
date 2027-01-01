import 'dart:async';

import 'package:chessever2/main.dart' show routeObserver;
import 'package:flutter/widgets.dart';

/// Ties a list that floats on the [Overlay] to the page it was opened on.
///
/// An overlay entry stands above every page and knows of none. Back left the
/// page and the list hung over the one before it; a link, an alert or the
/// paywall opened the next page under it, which stayed dark until a tap.
/// From here on [onBack] is called instead of leaving the page, and [onLeft]
/// when another page covers it or it goes.
class PageFloat with RouteAware {
  PageFloat(
    BuildContext context, {
    required VoidCallback onBack,
    required this.onLeft,
  }) {
    final route = ModalRoute.of(context);
    if (route == null) return;
    final entry = _entry = LocalHistoryEntry(
      onRemove: () {
        if (_entry == null) return;
        _entry = null;
        onBack();
      },
    );
    route.addLocalHistoryEntry(entry);
    routeObserver.subscribe(this, route);
  }

  final VoidCallback onLeft;
  LocalHistoryEntry? _entry;
  bool _ended = false;

  /// The list is closed.
  void end() {
    _ended = true;
    routeObserver.unsubscribe(this);
    final entry = _entry;
    _entry = null;
    entry?.remove();
  }

  /// The navigator tells of it from the middle of its change, which leaves no
  /// room for another: a moment later, before the next frame.
  void _leave() => scheduleMicrotask(() {
    if (!_ended) onLeft();
  });

  @override
  void didPushNext() => _leave();

  @override
  void didPop() => _leave();
}
