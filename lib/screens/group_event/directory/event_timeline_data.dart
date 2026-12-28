import 'dart:async';

import 'package:chessever2/screens/group_event/directory/event_directory_models.dart';
import 'package:chessever2/screens/group_event/directory/event_directory_reader.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';

/// Whole days since 1970-01-01 of a UTC calendar date.
int timelineDay(DateTime day) => DateTime.utc(
  day.year,
  day.month,
  day.day,
).difference(DateTime.utc(1970)).inDays;

DateTime timelineDate(int day) => DateTime.utc(1970).add(Duration(days: day));

int timelineMonthOfDay(int day) {
  final date = timelineDate(day);
  return date.year * 12 + date.month - 1;
}

/// Where the calendar stands on a tab: the day at the left edge, with the
/// part of it that is cut off, and the first and last whole day in view.
///
/// The tabs are three neighbouring stretches of one line. Current has today
/// at a quarter of the width; Upcoming starts with the day after Current's
/// last whole one, Past ends with the day before Current's first whole one.
({double left, int first, int last}) timelineStretch(
  EventPeriod period, {
  required int today,
  required double width,
  required double dayWidth,
}) {
  // A hair of tolerance, so a column that just fits counts as whole.
  const hair = 1e-6;
  final days = width / dayWidth;
  final current = today - days / 4;
  final firstWhole = (current - hair).ceil();
  final lastWhole = (current + days + hair).floor() - 1;
  final left = switch (period) {
    EventPeriod.past => firstWhole - days,
    EventPeriod.current => current,
    EventPeriod.upcoming => lastWhole + 1.0,
  };
  return (
    left: left,
    first: (left - hair).ceil(),
    last: (left + days + hair).floor() - 1,
  );
}

const int kLongRunningEventDays = 30;

enum EventTimelineGroup {
  major('Major Events'),
  chesscom('Chess.com'),
  longRunning('Long-Running'),
  other('More Events');

  const EventTimelineGroup(this.label);
  final String label;
}

class EventTimelineEntry {
  const EventTimelineEntry({
    required this.card,
    required this.group,
    required this.firstDay,
    required this.lastDay,
  });

  final EventCardData card;
  final EventTimelineGroup group;
  final int firstDay;
  final int lastDay;

  (String, String?) get key => (card.slug, card.edition);
}

class EventTimelineState {
  const EventTimelineState({
    required this.entries,
    required this.loading,
    required this.failed,
  });

  final Map<EventTimelineGroup, List<EventTimelineEntry>> entries;
  final bool loading;
  final bool failed;
}

typedef _UnitKey = ({
  EventDirectoryFilter filter,
  EventPeriod status,
  int? month,
});

enum _UnitStatus { queued, running, done, failed }

class _Unit {
  _Unit(this.key);
  final _UnitKey key;
  _UnitStatus status = _UnitStatus.queued;
  int nextPage = 0;
  int pagesFetched = 0;
  bool everStarted = false;
  bool released = false;
  final List<EventTimelineEntry> held = [];
}

const _emptyEntries = <EventTimelineGroup, List<EventTimelineEntry>>{
  EventTimelineGroup.major: <EventTimelineEntry>[],
  EventTimelineGroup.chesscom: <EventTimelineEntry>[],
  EventTimelineGroup.longRunning: <EventTimelineEntry>[],
  EventTimelineGroup.other: <EventTimelineEntry>[],
};

class EventTimelineController extends StateNotifier<EventTimelineState> {
  EventTimelineController(this._reader)
    : super(
        const EventTimelineState(
          entries: _emptyEntries,
          loading: false,
          failed: false,
        ),
      ) {
    _lastEntries = _entriesView;
  }

  static const _maxPages = 20;
  static const _maxInFlight = 3;

  final EventDirectoryReader _reader;
  bool _disposed = false;
  bool _hasShown = false;
  int _firstMonth = 0;
  int _lastMonth = 0;
  bool _includeOther = false;
  int _currentMonth = timelineMonthOfDay(timelineDay(DateTime.now().toUtc()));

  final Map<_UnitKey, _Unit> _units = {};
  final List<_UnitKey> _queue = [];
  final Set<_UnitKey> _running = {};
  final Map<EventTimelineGroup, Map<(String, String?), EventTimelineEntry>>
  _maps = {
    for (final group in EventTimelineGroup.values)
      group: <(String, String?), EventTimelineEntry>{},
  };
  final Map<EventTimelineGroup, List<EventTimelineEntry>> _lists = {
    for (final group in EventTimelineGroup.values) group: _emptyEntries[group]!,
  };
  final Map<
    (String, String?),
    ({
      EventDirectoryFilter source,
      EventTimelineGroup group,
      EventTimelineEntry entry,
    })
  >
  _byKey = {};
  final Set<EventTimelineGroup> _dirty = {};
  final Set<(String, String?)> _otherKnown = {};
  Map<EventTimelineGroup, List<EventTimelineEntry>> _entriesView =
      _emptyEntries;
  late Map<EventTimelineGroup, List<EventTimelineEntry>> _lastEntries;
  bool _lastLoading = false;
  bool _lastFailed = false;

  void show({
    required int firstMonth,
    required int lastMonth,
    required bool includeOther,
  }) {
    if (_disposed) return;
    final first = firstMonth <= lastMonth ? firstMonth : lastMonth;
    final last = firstMonth <= lastMonth ? lastMonth : firstMonth;
    _hasShown = true;
    _firstMonth = first;
    _lastMonth = last;
    _includeOther = includeOther;
    _currentMonth = timelineMonthOfDay(timelineDay(DateTime.now().toUtc()));
    final wanted = _wantedKeys();

    _queue.removeWhere((key) {
      if (wanted.contains(key)) return false;
      final unit = _units[key];
      if (unit != null && unit.status == _UnitStatus.queued) {
        if (!unit.everStarted) {
          _units.remove(key);
        } else {
          unit.status = _UnitStatus.failed;
        }
      }
      return true;
    });

    for (final key in wanted) {
      if (_units.containsKey(key)) continue;
      final unit = _Unit(key);
      _units[key] = unit;
      _queue.add(key);
    }

    _sortQueue();
    _pump();
    _emit();
  }

  void retry() {
    if (_disposed || !_hasShown) return;
    var added = false;
    for (final unit in _units.values) {
      if (unit.status != _UnitStatus.failed || !_isWanted(unit)) continue;
      unit.status = _UnitStatus.queued;
      if (!_queue.contains(unit.key)) _queue.add(unit.key);
      added = true;
    }
    if (!added) return;
    _sortQueue();
    _pump();
    _emit();
  }

  @override
  void dispose() {
    _disposed = true;
    _queue.clear();
    _units.clear();
    _running.clear();
    _byKey.clear();
    super.dispose();
  }

  Set<_UnitKey> _wantedKeys() {
    final filters = <EventDirectoryFilter>[
      EventDirectoryFilter.all,
      EventDirectoryFilter.chesscom,
      if (_includeOther) EventDirectoryFilter.fide,
    ];
    final keys = <_UnitKey>{
      for (final filter in filters)
        (filter: filter, status: EventPeriod.current, month: null),
    };
    for (var month = _firstMonth; month <= _lastMonth; month++) {
      final statuses = <EventPeriod>[
        if (month <= _currentMonth) EventPeriod.past,
        if (month >= _currentMonth) EventPeriod.upcoming,
      ];
      for (final status in statuses) {
        for (final filter in filters) {
          keys.add((filter: filter, status: status, month: month));
        }
      }
    }
    return keys;
  }

  bool _isWanted(_Unit unit) {
    if (!_hasShown) return false;
    final key = unit.key;
    if (key.filter == EventDirectoryFilter.fide && !_includeOther) {
      return false;
    }
    if (key.status == EventPeriod.current) return true;
    final month = key.month;
    if (month == null || month < _firstMonth || month > _lastMonth) {
      return false;
    }
    if (key.status == EventPeriod.past && month > _currentMonth) return false;
    if (key.status == EventPeriod.upcoming && month < _currentMonth) {
      return false;
    }
    return true;
  }

  int _filterRank(EventDirectoryFilter filter) => switch (filter) {
    EventDirectoryFilter.all => 0,
    EventDirectoryFilter.chesscom => 1,
    EventDirectoryFilter.fide => 2,
  };

  int _statusRank(EventPeriod status) => status == EventPeriod.upcoming ? 1 : 0;

  void _sortQueue() {
    final centerTwice = _firstMonth + _lastMonth;
    _queue.sort((a, b) {
      final aCurrent = a.status == EventPeriod.current ? 0 : 1;
      final bCurrent = b.status == EventPeriod.current ? 0 : 1;
      if (aCurrent != bCurrent) return aCurrent.compareTo(bCurrent);
      if (aCurrent == 0) {
        return _filterRank(a.filter).compareTo(_filterRank(b.filter));
      }
      final aDistance = (a.month! * 2 - centerTwice).abs();
      final bDistance = (b.month! * 2 - centerTwice).abs();
      if (aDistance != bDistance) return aDistance.compareTo(bDistance);
      if (a.month != b.month) return a.month!.compareTo(b.month!);
      final byFilter = _filterRank(a.filter).compareTo(_filterRank(b.filter));
      if (byFilter != 0) return byFilter;
      return _statusRank(a.status).compareTo(_statusRank(b.status));
    });
  }

  void _pump() {
    if (_disposed) return;
    while (_running.length < _maxInFlight && _queue.isNotEmpty) {
      final key = _queue.removeAt(0);
      final unit = _units[key];
      if (unit == null || unit.status != _UnitStatus.queued) continue;
      unit.status = _UnitStatus.running;
      unit.everStarted = true;
      _running.add(key);
      unawaited(_fetch(unit));
    }
  }

  Future<void> _fetch(_Unit unit) async {
    while (true) {
      if (_disposed) return;
      if (unit.pagesFetched >= _maxPages) {
        _finish(unit, _UnitStatus.done);
        return;
      }
      final pageNumber = unit.nextPage;
      final EventDirectorySelection request = (
        period: unit.key.status,
        query: '',
        date: null,
        month: unit.key.month == null ? null : _monthKey(unit.key.month!),
        page: pageNumber,
      );
      EventDirectoryPage page;
      try {
        page = await _reader.readFilter(unit.key.filter, request);
      } catch (_) {
        if (_disposed) return;
        _finish(unit, _UnitStatus.failed);
        return;
      }
      if (_disposed) return;
      unit.pagesFetched++;
      _ingestPage(unit, page);
      final next = page.nextPage;
      if (next == null) {
        _finish(unit, _UnitStatus.done);
        return;
      }
      unit.nextPage = next;
      _emit();
    }
  }

  void _finish(_Unit unit, _UnitStatus status) {
    if (_disposed) return;
    unit.status = status;
    _running.remove(unit.key);
    _releaseHoldbacks(unit.key.status, unit.key.month);
    _pump();
    _emit();
  }

  void _releaseHoldbacks(EventPeriod status, int? month) {
    final major =
        _units[(
          filter: EventDirectoryFilter.all,
          status: status,
          month: month,
        )];
    final chesscom =
        _units[(
          filter: EventDirectoryFilter.chesscom,
          status: status,
          month: month,
        )];
    bool terminal(_Unit? unit) =>
        unit == null ||
        unit.status == _UnitStatus.done ||
        unit.status == _UnitStatus.failed;
    if (!terminal(major) || !terminal(chesscom)) return;
    final other =
        _units[(
          filter: EventDirectoryFilter.fide,
          status: status,
          month: month,
        )];
    if (other == null || other.released) return;
    other.released = true;
    if (other.held.isEmpty) return;
    for (final entry in other.held) {
      _publishOther(entry);
    }
    other.held.clear();
  }

  void _ingestPage(_Unit unit, EventDirectoryPage page) {
    final today = timelineDay(DateTime.now().toUtc());
    final group = _groupFor(unit.key.filter);
    for (final cards in page.groups.values) {
      for (final card in cards) {
        final entry = _entryFor(card, group, today);
        if (entry == null) continue;
        if (unit.key.filter == EventDirectoryFilter.fide) {
          _acceptOther(unit, entry);
        } else {
          _publish(unit.key.filter, entry);
        }
      }
    }
  }

  EventTimelineGroup _groupFor(EventDirectoryFilter filter) => switch (filter) {
    EventDirectoryFilter.all => EventTimelineGroup.major,
    EventDirectoryFilter.chesscom => EventTimelineGroup.chesscom,
    EventDirectoryFilter.fide => EventTimelineGroup.other,
  };

  EventTimelineEntry? _entryFor(
    EventCardData card,
    EventTimelineGroup group,
    int today,
  ) {
    final first =
        eventDirectoryCalendarDay(card.start) ??
        eventDirectoryCalendarDay(card.startsAt) ??
        eventDirectoryCalendarDay(card.end);
    if (first == null) return null;
    final firstDay = timelineDay(first);
    final end = eventDirectoryCalendarDay(card.end);
    var lastDay = end == null ? firstDay : timelineDay(end);
    if (lastDay < firstDay) lastDay = firstDay;
    if (card.state == 'live' && lastDay < today) {
      lastDay = today;
    }
    final longRunning =
        card.pinnedAt == null && lastDay - firstDay + 1 > kLongRunningEventDays;
    return EventTimelineEntry(
      card: card,
      group: longRunning ? EventTimelineGroup.longRunning : group,
      firstDay: firstDay,
      lastDay: lastDay,
    );
  }

  bool _higherKnown((String, String?) key) {
    final existing = _byKey[key];
    return existing != null && existing.source != EventDirectoryFilter.fide;
  }

  bool _isRicher(EventTimelineEntry next, EventTimelineEntry prev) {
    int score(EventTimelineEntry e) =>
        (e.card.pinnedAt != null ? 8 : 0) +
        (e.card.state == 'live' ? 4 : 0) +
        (e.card.state == 'current' ? 2 : 0) +
        (e.card.maxAvgElo > 0 ? 1 : 0);
    final nextScore = score(next);
    final prevScore = score(prev);
    if (nextScore != prevScore) return nextScore > prevScore;
    return next.card.maxAvgElo > prev.card.maxAvgElo;
  }

  void _publish(EventDirectoryFilter source, EventTimelineEntry entry) {
    final key = entry.key;
    final existing = _byKey[key];
    if (existing != null) {
      final existingRank = _filterRank(existing.source);
      final rank = _filterRank(source);
      if (rank > existingRank) return;
      if (rank == existingRank && !_isRicher(entry, existing.entry)) return;
      if (_maps[existing.group]!.remove(key) != null) {
        _dirty.add(existing.group);
      }
    }
    _byKey[key] = (source: source, group: entry.group, entry: entry);
    _maps[entry.group]![key] = entry;
    _dirty.add(entry.group);
  }

  void _acceptOther(_Unit unit, EventTimelineEntry entry) {
    final key = entry.key;
    if (_higherKnown(key)) return;
    if (!_otherKnown.add(key)) return;
    if (unit.released) {
      _publishOther(entry);
    } else {
      unit.held.add(entry);
    }
  }

  void _publishOther(EventTimelineEntry entry) {
    if (_higherKnown(entry.key)) return;
    _publish(EventDirectoryFilter.fide, entry);
  }

  void _flushDirty() {
    if (_dirty.isEmpty) return;
    for (final group in _dirty) {
      final values = _maps[group]!.values.toList()..sort(_compareEntries);
      _lists[group] = List<EventTimelineEntry>.unmodifiable(values);
    }
    _dirty.clear();
    _entriesView =
        Map<EventTimelineGroup, List<EventTimelineEntry>>.unmodifiable({
          for (final group in EventTimelineGroup.values) group: _lists[group]!,
        });
  }

  int _compareEntries(EventTimelineEntry a, EventTimelineEntry b) {
    final aPin = a.card.pinnedAt;
    final bPin = b.card.pinnedAt;
    if (aPin != null && bPin != null) {
      final byPin = bPin.compareTo(aPin);
      if (byPin != 0) return byPin;
    } else if (aPin != null) {
      return -1;
    } else if (bPin != null) {
      return 1;
    }
    final aLive = a.card.state == 'live';
    final bLive = b.card.state == 'live';
    if (aLive != bLive) return aLive ? -1 : 1;
    final byElo = b.card.maxAvgElo.compareTo(a.card.maxAvgElo);
    if (byElo != 0) return byElo;
    final aCalendar = a.card.slug.startsWith('calendar~');
    final bCalendar = b.card.slug.startsWith('calendar~');
    if (aCalendar != bCalendar) return aCalendar ? 1 : -1;
    final byLength = (b.lastDay - b.firstDay).compareTo(a.lastDay - a.firstDay);
    if (byLength != 0) return byLength;
    final byFirst = a.firstDay.compareTo(b.firstDay);
    if (byFirst != 0) return byFirst;
    final byTitle = a.card.title.compareTo(b.card.title);
    if (byTitle != 0) return byTitle;
    final bySlug = a.card.slug.compareTo(b.card.slug);
    if (bySlug != 0) return bySlug;
    return (a.card.edition ?? '').compareTo(b.card.edition ?? '');
  }

  void _emit() {
    if (_disposed) return;
    _flushDirty();
    var loading = false;
    var failed = false;
    for (final unit in _units.values) {
      if (!_isWanted(unit)) continue;
      if (unit.status == _UnitStatus.queued ||
          unit.status == _UnitStatus.running) {
        loading = true;
      }
      if (unit.status == _UnitStatus.failed) failed = true;
    }
    if (loading == _lastLoading &&
        failed == _lastFailed &&
        identical(_entriesView, _lastEntries)) {
      return;
    }
    _lastLoading = loading;
    _lastFailed = failed;
    _lastEntries = _entriesView;
    state = EventTimelineState(
      entries: _entriesView,
      loading: loading,
      failed: failed,
    );
  }

  String _monthKey(int month) {
    final year = month ~/ 12;
    final m = month % 12 + 1;
    return '${year.toString().padLeft(4, '0')}-${m.toString().padLeft(2, '0')}';
  }
}

final eventTimelineProvider =
    StateNotifierProvider.autoDispose<
      EventTimelineController,
      EventTimelineState
    >((ref) {
      // A look at the list and back must not read every month again.
      final link = ref.keepAlive();
      Timer? expiry;
      ref.onCancel(
        () => expiry = Timer(const Duration(minutes: 5), link.close),
      );
      ref.onResume(() => expiry?.cancel());
      ref.onDispose(() => expiry?.cancel());
      return EventTimelineController(ref.read(eventDirectoryReaderProvider));
    });

/// Lane numbers which never move once given.
class EventTimelineLanes {
  final Map<(String, String?), int> _lanes = {};
  final List<List<({double left, double right})>> _intervals = [];

  int get laneCount => _intervals.length;

  int laneOf(EventTimelineEntry entry) => _lanes[entry.key] ?? 0;

  /// Gives each new entry the lowest lane with no overlap in x; earlier ones
  /// keep theirs.
  void add(
    Iterable<EventTimelineEntry> entries, {
    required ({double left, double right}) Function(EventTimelineEntry)
    extentOf,
  }) {
    for (final entry in entries) {
      final key = entry.key;
      if (_lanes.containsKey(key)) continue;
      final extent = extentOf(entry);
      var lane = 0;
      while (lane < _intervals.length && !_fits(_intervals[lane], extent)) {
        lane++;
      }
      if (lane == _intervals.length) _intervals.add([]);
      _insert(_intervals[lane], extent);
      _lanes[key] = lane;
    }
  }

  void clear() {
    _lanes.clear();
    _intervals.clear();
  }

  static bool _overlaps(
    ({double left, double right}) a,
    ({double left, double right}) b,
  ) => a.left < b.right && b.left < a.right;

  static bool _fits(
    List<({double left, double right})> lane,
    ({double left, double right}) extent,
  ) {
    if (lane.isEmpty) return true;
    var lo = 0;
    var hi = lane.length;
    while (lo < hi) {
      final mid = (lo + hi) >> 1;
      if (lane[mid].left < extent.left) {
        lo = mid + 1;
      } else {
        hi = mid;
      }
    }
    final lower = lo;
    lo = lower;
    hi = lane.length;
    while (lo < hi) {
      final mid = (lo + hi) >> 1;
      if (lane[mid].left <= extent.left) {
        lo = mid + 1;
      } else {
        hi = mid;
      }
    }
    final upper = lo;
    if (lower > 0 && _overlaps(lane[lower - 1], extent)) return false;
    if (upper > lower && _overlaps(lane[upper - 1], extent)) return false;
    if (upper < lane.length && _overlaps(lane[upper], extent)) return false;
    return true;
  }

  static void _insert(
    List<({double left, double right})> lane,
    ({double left, double right}) extent,
  ) {
    var lo = 0;
    var hi = lane.length;
    while (lo < hi) {
      final mid = (lo + hi) >> 1;
      final current = lane[mid];
      final compare = current.left != extent.left
          ? current.left.compareTo(extent.left)
          : current.right.compareTo(extent.right);
      if (compare <= 0) {
        lo = mid + 1;
      } else {
        hi = mid;
      }
    }
    lane.insert(lo, extent);
  }
}
