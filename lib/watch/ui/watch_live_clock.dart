import 'dart:async';
import 'package:flutter/widgets.dart';
import 'package:flutter_watchos/flutter_watchos.dart';
import '../../repository/supabase/game/games.dart';
import '../core/watch_models.dart';

/// Relay clocks are seconds at lastMoveTime; only the side to move spends
/// time between updates. Missing anchors stay reported values, never guesses.
int? watchRemainingSeconds(
  Games game, {
  required bool white,
  required DateTime now,
}) {
  final player = game.players?.elementAtOrNull(white ? 0 : 1);
  final reported =
      (white ? game.lastClockWhite : game.lastClockBlack) ??
      (player != null && player.clock > 0 ? player.clock ~/ 100 : null);
  if (reported == null) return null;
  final anchor = game.lastMoveTime;
  final running =
      watchGameIsPlaying(game) &&
      game.fen != null &&
      watchWhiteToMove(game.fen) == white &&
      anchor != null;
  final elapsed = running
      ? now.difference(anchor).inSeconds.clamp(0, 1 << 31)
      : 0;
  return (reported - elapsed).clamp(0, 1 << 31);
}

/// Rebuild just a clock (or its detail row), never the chessboard at 1 Hz.
/// Covered, inactive and Always On routes own no countdown timer.
class WatchLiveClock extends StatefulWidget {
  const WatchLiveClock({
    super.key,
    required this.game,
    required this.white,
    required this.builder,
    this.now = DateTime.now,
  });
  final Games game;
  final bool white;
  final Widget Function(int? seconds) builder;
  final DateTime Function() now;

  @override
  State<WatchLiveClock> createState() => _WatchLiveClockState();
}

class _WatchLiveClockState extends State<WatchLiveClock>
    with WidgetsBindingObserver {
  Timer? _timer;
  bool _foreground = true;
  bool _visible = false;
  late DateTime _time;

  @override
  void initState() {
    super.initState();
    _time = widget.now();
    _foreground =
        WidgetsBinding.instance.lifecycleState == null ||
        WidgetsBinding.instance.lifecycleState == AppLifecycleState.resumed;
    WidgetsBinding.instance.addObserver(this);
    WatchAlwaysOn.state.addListener(_displayChanged);
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _visible =
        TickerMode.valuesOf(context).enabled &&
        (ModalRoute.isCurrentOf(context) ?? true);
    _time = widget.now();
    _sync();
  }

  @override
  void didUpdateWidget(WatchLiveClock oldWidget) {
    super.didUpdateWidget(oldWidget);
    _time = widget.now();
    _sync();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    _foreground = state == AppLifecycleState.resumed;
    _displayChanged();
  }

  void _displayChanged() {
    _sync();
    setState(() => _time = widget.now());
  }

  void _sync() {
    final game = widget.game;
    final run =
        _foreground &&
        _visible &&
        !WatchAlwaysOn.isActive &&
        watchGameIsPlaying(game) &&
        game.lastMoveTime != null &&
        game.fen != null &&
        watchWhiteToMove(game.fen) == widget.white &&
        (watchRemainingSeconds(game, white: widget.white, now: widget.now()) ??
                0) >
            0;
    if (!run) {
      _timer?.cancel();
      _timer = null;
    } else {
      _timer ??= Timer.periodic(const Duration(seconds: 1), (_) {
        setState(() => _time = widget.now());
        _sync();
      });
    }
  }

  @override
  Widget build(BuildContext context) => widget.builder(
    watchRemainingSeconds(widget.game, white: widget.white, now: _time),
  );

  @override
  void dispose() {
    _timer?.cancel();
    WatchAlwaysOn.state.removeListener(_displayChanged);
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }
}
