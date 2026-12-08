import 'dart:async';

/// Keeps a Repertoire feed current while it is on screen: about every
/// [interval] ([intervalFor] the feed's largest day), at once when the feed
/// is seen again after a while (the app resumed, a covering route popped),
/// and just after the UTC day turns.
///
/// It runs only between [setVisible] true and false: hidden or disposed, no
/// timer is left. One refresh runs at a time, and the next is counted from
/// the end of the last, so a slow network never stacks requests.
class RepertoireFeedRefresher {
  RepertoireFeedRefresher({
    required this.onRefresh,
    this.onDayChanged,
    this.interval = quietInterval,
    this.now = DateTime.now,
  }) {
    final started = now();
    // The feed loads itself when it is first shown: that read is this one's
    // first refresh.
    _lastRefresh = started;
    _day = _utcDay(started);
  }

  /// Reads the feed again. Its failures are its own to keep: the next tick
  /// asks again either way.
  final Future<void> Function() onRefresh;

  /// Called before the refresh that first runs on a new UTC day, for what
  /// reads the calendar without reading the feed (a Today header).
  final void Function()? onDayChanged;

  /// The time between two refreshes. A change counts from the next one
  /// armed: set it from the refresh itself to time the one after.
  Duration interval;

  /// The interval of a feed whose days are small.
  static const Duration quietInterval = Duration(seconds: 30);

  /// The interval once a day the feed reads holds [busyDayRows] rows or
  /// more: each refresh reads that much again.
  static const Duration busyInterval = Duration(seconds: 60);

  static const int busyDayRows = 300;

  /// The interval for a feed whose largest day read holds [dayRows] rows.
  static Duration intervalFor(int dayRows) =>
      dayRows >= busyDayRows ? busyInterval : quietInterval;

  /// The clock, replaced in tests.
  final DateTime Function() now;

  /// Seen again this soon after a refresh, the feed waits for its timer.
  static const Duration seenAgainAfter = Duration(seconds: 5);

  /// How long past midnight the day's first refresh waits, so the server's
  /// clock has turned too.
  static const Duration afterMidnight = Duration(seconds: 2);

  Timer? _timer;
  bool _visible = false;
  bool _disposed = false;
  bool _refreshing = false;
  late DateTime _lastRefresh;
  late DateTime _day;

  bool get isRunning => _timer != null || _refreshing;

  void setVisible(bool visible) {
    if (_disposed || _visible == visible) return;
    _visible = visible;
    _timer?.cancel();
    _timer = null;
    if (!visible) return;
    final seen = now();
    final due =
        seen.difference(_lastRefresh) >= seenAgainAfter ||
        _utcDay(seen) != _day;
    // Never inside the caller's own turn: a widget reports that it is seen
    // while it is being built.
    _arm(due ? Duration.zero : _untilNext());
  }

  void dispose() {
    _disposed = true;
    _visible = false;
    _timer?.cancel();
    _timer = null;
  }

  /// The interval, cut short when the UTC day turns before it is over.
  Duration _untilNext() {
    final utc = now().toUtc();
    final midnight = DateTime.utc(utc.year, utc.month, utc.day + 1);
    final untilNewDay = midnight.difference(utc) + afterMidnight;
    return untilNewDay < interval ? untilNewDay : interval;
  }

  void _arm(Duration delay) {
    _timer?.cancel();
    _timer = null;
    if (_disposed || !_visible || _refreshing) return;
    _timer = Timer(delay, () {
      _timer = null;
      unawaited(_refresh());
    });
  }

  Future<void> _refresh() async {
    if (_disposed || !_visible || _refreshing) return;
    _refreshing = true;
    final started = now();
    _lastRefresh = started;
    final day = _utcDay(started);
    if (day != _day) {
      _day = day;
      onDayChanged?.call();
    }
    try {
      await onRefresh();
    } catch (_) {
      // The feed keeps what it shows; the next tick asks again.
    } finally {
      _refreshing = false;
      _arm(_untilNext());
    }
  }

  static DateTime _utcDay(DateTime time) {
    final utc = time.toUtc();
    return DateTime.utc(utc.year, utc.month, utc.day);
  }
}
