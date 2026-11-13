import 'dart:async';
import 'package:flutter/widgets.dart';
import 'package:flutter_watchos/flutter_watchos.dart';
import '../core/watch_repository.dart';

/// A route owns its subscriptions only while it can be read. Rejoining after
/// wrist-down or navigation emits a join event to repair missed changes.
class WatchRealtimeScope extends StatefulWidget {
  const WatchRealtimeScope({
    super.key,
    required this.subscribe,
    required this.onChange,
    required this.child,
    this.sourceKey,
  });
  final Stream<WatchChange> Function() subscribe;
  final void Function(WatchChange) onChange;
  final Object? sourceKey;
  final Widget child;
  @override
  State<WatchRealtimeScope> createState() => _WatchRealtimeScopeState();
}

class _WatchRealtimeScopeState extends State<WatchRealtimeScope>
    with WidgetsBindingObserver {
  StreamSubscription<WatchChange>? _subscription;
  bool _visible = false;
  bool _foreground = true;
  @override
  void initState() {
    super.initState();
    _foreground =
        WidgetsBinding.instance.lifecycleState == null ||
        WidgetsBinding.instance.lifecycleState == AppLifecycleState.resumed;
    WidgetsBinding.instance.addObserver(this);
    WatchAlwaysOn.state.addListener(_sync);
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _visible =
        TickerMode.valuesOf(context).enabled &&
        (ModalRoute.isCurrentOf(context) ?? true);
    _sync();
  }

  @override
  void didUpdateWidget(WatchRealtimeScope oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.sourceKey != widget.sourceKey) {
      unawaited(_subscription?.cancel());
      _subscription = null;
      _sync();
    }
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    _foreground = state == AppLifecycleState.resumed;
    _sync();
  }

  void _sync() {
    final active = _visible && _foreground && !WatchAlwaysOn.isActive;
    if (active) {
      _subscription ??= widget.subscribe().listen(
        (change) {
          if (mounted && _visible && _foreground && !WatchAlwaysOn.isActive) {
            widget.onChange(change);
          }
        },
        onError: (Object error) {
          // The SDK reconnects. Keep the last usable content while disconnected.
        },
      );
    } else {
      unawaited(_subscription?.cancel());
      _subscription = null;
    }
  }

  @override
  Widget build(BuildContext context) => widget.child;
  @override
  void dispose() {
    unawaited(_subscription?.cancel());
    WatchAlwaysOn.state.removeListener(_sync);
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }
}
