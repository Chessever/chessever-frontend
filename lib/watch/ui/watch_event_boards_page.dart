import 'dart:async';
import 'dart:math' as math;
import 'dart:convert';
import 'package:flutter/cupertino.dart';
import 'package:flutter/foundation.dart' show listEquals;
import 'package:flutter/physics.dart';
import 'package:flutter_watchos/flutter_watchos.dart';
import 'package:sensors_plus/sensors_plus.dart';
import '../../repository/supabase/game/games.dart';
import '../../utils/chess_title_utils.dart';
import '../core/watch_event_layout.dart';
import '../core/watch_models.dart';
import '../core/watch_replay.dart';
import '../core/watch_repository.dart';
import '../core/watch_wrist_flick.dart';
import '../watch_controller.dart';
import 'watch_board.dart';
import 'watch_event_pages.dart';
import 'watch_game_page.dart';
import 'watch_live_clock.dart';
import 'watch_visuals.dart';
import 'watch_widgets.dart';

/// An empty board, drawn under the names of a board whose position has not
/// arrived yet, so the list keeps its height while details load.
const watchEmptyFen = '8/8/8/8/8/8/8/8 w - - 0 1';

/// Everything an event page shows, loaded the way the wrist can afford it.
///
/// One round trip lays the whole event out: every section, every round and
/// every board, without positions. The positions and clocks of a board come
/// separately, by id, as the board nears the screen ([need]), and live ones
/// are pushed in place through Realtime. Layout changes follow round,
/// pairing and result events.
class WatchEventFeed extends ChangeNotifier {
  WatchEventFeed(this._repository, this.event, {DateTime Function()? now})
    : _now = now ?? DateTime.now;
  final WatchRepository _repository;
  WatchEvent event;
  final DateTime Function() _now;

  List<WatchTour> tours = [];
  List<WatchSection> sections = [];
  List<WatchFeedItem> items = [];

  /// Full rows by game id, for the boards that have been near the screen.
  final details = <String, Games>{};
  bool busy = false;
  bool loaded = false;
  String? error;

  final _wanted = <String>[];
  final _requested = <String>{};
  Timer? _flush;
  bool _fetching = false;
  DateTime? _detailFailure;
  bool _disposed = false;
  List<WatchRound> _rounds = [];
  final _boards = <String, Games>{};
  StreamSubscription<WatchChange>? _metadata;
  String? _metadataKey;
  bool _reloadPending = false;
  int _layoutRevision = 0;

  void watchEvent(bool active) {
    final ids = tours.map((t) => t.id).toList()..sort();
    final key = active ? ids.join('|') : null;
    if (_metadataKey == key) return;
    _metadataKey = key;
    unawaited(_metadata?.cancel());
    _metadata = null;
    if (!active || _disposed) return;
    _metadata = _repository
        .watchChanges([
          WatchTable('group_broadcasts', column: 'id', value: event.id),
          WatchTable('tours', column: 'group_broadcast_id', value: event.id),
          if (ids.isNotEmpty) ...[
            WatchTable('rounds', column: 'tour_id', value: ids),
            WatchTable('games', column: 'tour_id', value: ids),
          ],
        ])
        .listen(
          (change) {
            if (_disposed || _metadataKey != key) return;
            if (change.table == 'group_broadcasts' && change.row.isNotEmpty) {
              event = WatchEvent.fromJson(change.row);
            }
            if (change.connected || change.table != 'games') {
              _layoutRevision++;
              unawaited(load());
              return;
            }
            final id = (change.row['id'] ?? change.oldRow['id']) as String?;
            if (id == null) return;
            final before = _boards[id];
            if (change.row.isEmpty) {
              _boards.remove(id);
              details.remove(id);
            } else {
              final game = Games.fromJson(change.row);
              _boards[id] = game;
              if (details.containsKey(id)) details[id] = game;
              if (before != null && _layoutKey(before) == _layoutKey(game)) {
                _changed();
                return;
              }
            }
            _layoutRevision++;
            _rebuild();
            _changed();
          },
          onError: (Object error) {
            // The SDK reconnects and reconciles missed changes after
            // joining; the list keeps its last state meanwhile.
          },
        );
  }

  String _layoutKey(Games game) => jsonEncode([
    game.roundId,
    game.boardNr,
    game.status,
    watchGameHasStarted(game),
    game.players?.map((p) => p.toJson()..remove('clock')).toList(),
  ]);

  void _rebuild() {
    sections = watchEventSections(
      tours: tours,
      rounds: _rounds,
      games: _boards.values.toList(),
      now: _now(),
      eventName: event.name,
    );
    items = watchFeedItems(sections);
  }

  StreamSubscription<Games>? _live;
  List<String> _liveIds = const [];

  /// Only boards actually visible on this route share its one Realtime
  /// subscription. Loaded boards far down the list do not own sockets.
  void watchLive(Iterable<String> gameIds) {
    final ids = gameIds.toSet().take(WatchRepository.pageSize).toList()..sort();
    if (listEquals(ids, _liveIds)) return;
    _liveIds = ids;
    unawaited(_live?.cancel());
    _live = null;
    if (ids.isEmpty || _disposed) return;
    _live = _repository
        .watchGames(ids)
        .listen(
          (game) {
            if (_disposed || !identical(ids, _liveIds)) return;
            details[game.id] = game;
            _changed();
          },
          onError: (Object error) {
            // The SDK reconnects and reconciles missed changes after joining.
          },
        );
  }

  /// The sections' tours, strongest first, each once.
  List<WatchTour> get rankedTours {
    final seen = <String>{};
    return [
      for (final section in sections)
        if (seen.add(section.tour.id)) section.tour,
    ];
  }

  bool get multiSection => rankedTours.length > 1;

  /// The board as the list should draw it: its full row when loaded, else
  /// the layout row (names and status, no position).
  Games gameOf(Games board) => details[board.id] ?? board;

  bool get anyLive =>
      sections.any((s) => s.playing > 0) || details.values.any(watchGameIsLive);

  void _changed() {
    if (!_disposed) notifyListeners();
  }

  Future<void> load() async {
    if (busy) {
      _reloadPending = true;
      return;
    }
    final revision = _layoutRevision;
    busy = true;
    error = null;
    _changed();
    try {
      final currentEvent = await _repository.currentEvent(event.id);
      if (currentEvent != null) event = currentEvent;
      tours = await _repository.tours(event.id);
      final ids = [for (final tour in tours) tour.id];
      final (rounds, boards) = await (
        _repository.eventRounds(ids),
        _repository.eventBoards(ids),
      ).wait;
      if (_disposed) return;
      if (revision != _layoutRevision) {
        _reloadPending = true;
        return;
      }
      _rounds = rounds;
      _boards
        ..clear()
        ..addEntries(boards.map((g) => MapEntry(g.id, g)));
      _rebuild();
      final live = _liveIds;
      _requested.removeAll(live);
      _wanted.addAll(live);
      _scheduleFlush();
    } catch (_) {
      error = loaded && items.isNotEmpty
          ? 'Offline · showing the last boards.'
          : 'Could not load boards. Pull to try again.';
    } finally {
      busy = false;
      loaded = true;
      _changed();
      if (!_disposed && _reloadPending) {
        _reloadPending = false;
        unawaited(load());
      }
    }
  }

  Future<void> refresh() => load();

  /// Asks for the full row of [gameId] (position, clocks). Called from the
  /// list as a board is built, which the list does only near the screen.
  void need(String gameId) {
    if (details.containsKey(gameId) || _requested.contains(gameId)) return;
    final failed = _detailFailure;
    if (failed != null &&
        _now().difference(failed) < const Duration(seconds: 8)) {
      return;
    }
    _requested.add(gameId);
    _wanted.add(gameId);
    _scheduleFlush();
  }

  void _scheduleFlush() {
    _flush ??= Timer(const Duration(milliseconds: 40), () {
      _flush = null;
      unawaited(_fetchWanted());
    });
  }

  Future<void> _fetchWanted() async {
    if (_fetching) return;
    _fetching = true;
    try {
      while (_wanted.isNotEmpty && !_disposed) {
        final chunk = _wanted.take(WatchRepository.pageSize).toSet().toList();
        _wanted.removeRange(0, math.min(_wanted.length, chunk.length));
        try {
          final before = {for (final id in chunk) id: details[id]};
          for (final game in await _repository.gamesByIds(chunk)) {
            if (!_disposed && identical(details[game.id], before[game.id])) {
              details[game.id] = game;
            }
          }
          _changed();
        } catch (_) {
          _requested.removeAll(chunk);
          _detailFailure = _now();
          _wanted.clear();
        }
      }
    } finally {
      _fetching = false;
    }
  }

  @override
  void dispose() {
    _disposed = true;
    unawaited(_metadata?.cancel());
    unawaited(_live?.cancel());
    _flush?.cancel();
    super.dispose();
  }
}

/// An event on the wrist as one list: every section, strongest first, every
/// round inside it, latest first, every board as a full board, the way the
/// phone's Combined view lays it out. The event's photograph heads the list.
///
/// The Digital Crown steps one item at a time (a heading, a team match, a
/// board), a wrist flick steps board to board, and a finger scrolls freely.
/// An index by the Crown shows the boards of the round being read and which
/// one is in view; the band under the clock names it. A round heading opens
/// the round wheel to jump anywhere in the event.
class WatchEventBoardsPage extends StatefulWidget {
  const WatchEventBoardsPage({
    super.key,
    required this.controller,
    required this.event,
  });
  final WatchController controller;
  final WatchEvent event;

  /// Test seam: replaces the CoreMotion gyroscope so a recorded flick can be
  /// replayed through the real list off-watch.
  @visibleForTesting
  static Stream<GyroscopeEvent> Function()? debugGyroscope;

  @override
  State<WatchEventBoardsPage> createState() => _WatchEventBoardsPageState();
}

class _WatchEventBoardsPageState extends State<WatchEventBoardsPage>
    with WidgetsBindingObserver {
  late final WatchEventFeed _feed = WatchEventFeed(
    widget.controller.repository,
    widget.event,
  );
  final _scroll = ScrollController();
  final _keys = <String, GlobalKey>{};
  static const _heroKey = 'hero';

  /// The item in the resting slot under the clock: -1 is the event header.
  final _current = ValueNotifier<int>(-1);
  final _dial = WatchReplayDial();
  StreamSubscription<CrownRotationEvent>? _crown;
  final _flick = WatchWristFlick();
  final _flickClock = Stopwatch();
  StreamSubscription<GyroscopeEvent>? _gyro;
  final _hapticClock = Stopwatch()..start();
  int _lastHapticMs = -100;
  bool _foreground = true;
  bool _visible = false;
  bool _covered = false;

  @override
  void initState() {
    super.initState();
    _foreground =
        WidgetsBinding.instance.lifecycleState == null ||
        WidgetsBinding.instance.lifecycleState == AppLifecycleState.resumed;
    WidgetsBinding.instance.addObserver(this);
    WatchAlwaysOn.state.addListener(_syncInputs);
    _feed.addListener(_syncInputs);
    _feed.addListener(_queueMeasure);
    _scroll.addListener(_queueMeasure);
    unawaited(_feed.load());
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _visible =
        TickerMode.valuesOf(context).enabled &&
        (ModalRoute.isCurrentOf(context) ?? true);
    _syncInputs();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    _foreground = state == AppLifecycleState.resumed;
    _syncInputs();
  }

  bool get _reading =>
      mounted &&
      _visible &&
      _foreground &&
      !_covered &&
      !WatchAlwaysOn.isActive;

  /// Starts and stops the Crown, the gyroscope and Realtime subscriptions together,
  /// from one reading of the page's state.
  void _syncInputs() {
    final reading = _reading;
    _feed.watchEvent(reading);
    if (!reading) {
      _feed.watchLive(const []);
    } else {
      _queueMeasure();
    }
    final items = _feed.items;

    // Digital Crown: one detent, one item. Listening takes the Crown off
    // page scrolling, so the finger still scrolls freely.
    final crown = reading && items.isNotEmpty;
    if (crown && _crown == null) {
      _dial.reset();
      _crown = WatchCrown.instance.rotations.listen((event) {
        if (!_reading) return;
        final next = _dial.turn(
          event.delta,
          index: _current.value + 1,
          last: _feed.items.length,
        );
        if (next != _current.value + 1) _goTo(next - 1, haptic: true);
      });
    } else if (!crown && _crown != null) {
      unawaited(_crown!.cancel());
      _crown = null;
      _dial.reset();
    }

    // Wrist flick: the next board, past whatever headings sit between.
    final source = WatchEventBoardsPage.debugGyroscope;
    final flick =
        reading &&
        (FlutterWatchosPlatform.isWatch || source != null) &&
        items.whereType<WatchBoardItem>().length > 1;
    if (flick && _gyro == null) {
      _flick.reset();
      _flickClock
        ..reset()
        ..start();
      _gyro =
          (source?.call() ??
                  gyroscopeEventStream(
                    samplingPeriod: SensorInterval.gameInterval,
                  ))
              .listen(
                (e) {
                  final step = _flick.add(e.x, e.y, e.z, _flickClock.elapsed);
                  if (step != 0) _stepBoard(step);
                },
                onError: (_) => _stopFlick(),
                cancelOnError: true,
              );
    } else if (!flick) {
      _stopFlick();
    }
  }

  void _stopFlick() {
    unawaited(_gyro?.cancel());
    _gyro = null;
    _flickClock.stop();
  }

  double get _resting => WatchStatusBar.heightOf(context) + 4;

  double? _topOf(String id) {
    final viewport = context.findRenderObject();
    final box = _keys[id]?.currentContext?.findRenderObject() as RenderBox?;
    if (viewport == null || box == null || !box.attached) return null;
    return box.localToGlobal(Offset.zero, ancestor: viewport).dy;
  }

  String _idAt(int index) => index < 0 ? _heroKey : _feed.items[index].id;

  bool _measureQueued = false;

  /// Measures once the frame has laid the list out: a scroll notification
  /// arrives before layout, when the boxes still hold their old positions.
  void _queueMeasure() {
    if (_measureQueued) return;
    _measureQueued = true;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _measureQueued = false;
      if (mounted) _measure();
    });
  }

  /// Which item sits in the resting slot. Only built items have a position;
  /// the rest are far off screen and cannot be the one.
  void _measure() {
    final items = _feed.items;
    final liveIds = <String>[];
    final height = MediaQuery.sizeOf(context).height;
    var best = -1;
    var distance = double.infinity;
    for (var i = -1; i < items.length; i++) {
      final top = _topOf(_idAt(i));
      if (top == null) continue;
      final item = i < 0 ? null : items[i];
      if (item case final WatchBoardItem board when _reading) {
        final box =
            _keys[board.id]?.currentContext?.findRenderObject() as RenderBox?;
        if (top < height && top + (box?.size.height ?? 0) > _resting) {
          liveIds.add(board.game.id);
        }
      }
      final d = (top - _resting).abs();
      if (d < distance) {
        distance = d;
        best = i;
      }
    }
    if (best != _current.value) _current.value = best;
    _feed.watchLive(liveIds);
  }

  void _haptic(WatchHapticType type) {
    final now = _hapticClock.elapsedMilliseconds;
    if (now - _lastHapticMs < 70) return;
    _lastHapticMs = now;
    WatchHaptics.play(type);
  }

  /// Rough height of an item that is not built yet, for a first jump that
  /// the next frame corrects (see [_goTo]).
  double _estimate(WatchFeedItem item) {
    final scale = MediaQuery.textScalerOf(context);
    return switch (item) {
      WatchBoardItem() => _tileHeight(context) + 16,
      WatchMatchItem() => scale.scale(96),
      WatchRoundItem() => scale.scale(58),
    };
  }

  /// Brings item [index] (-1: the header) into the resting slot.
  ///
  /// A built item is measured and reached with a short spring. An item far
  /// off screen is reached in two moves: a jump to where it should be, then
  /// a correction once it is built and measured.
  void _goTo(int index, {required bool haptic, int passes = 3}) {
    if (!_scroll.hasClients) return;
    final items = _feed.items;
    final target = index.clamp(-1, items.length - 1);
    if (haptic) {
      _haptic(
        target == _current.value
            ? WatchHapticType.failure
            : target > _current.value
            ? WatchHapticType.directionDown
            : WatchHapticType.directionUp,
      );
    }
    final position = _scroll.position;
    final top = _topOf(_idAt(target));
    if (top != null) {
      final to = (position.pixels + top - _resting).clamp(
        position.minScrollExtent,
        position.maxScrollExtent,
      );
      if (passes < 3 || MediaQuery.disableAnimationsOf(context)) {
        position.jumpTo(to);
      } else {
        unawaited(
          _scroll.animateTo(
            to,
            duration: const Duration(milliseconds: 300),
            curve: const _SpringCurve(),
          ),
        );
      }
      _current.value = target;
      return;
    }
    if (passes == 0 || target < 0) return;
    var estimate = (_topOf(_heroKey) ?? 0) + position.pixels;
    final heroBox =
        _keys[_heroKey]?.currentContext?.findRenderObject() as RenderBox?;
    estimate += heroBox?.size.height ?? 90;
    for (var i = 0; i < target; i++) {
      estimate += _estimate(items[i]);
    }
    position.jumpTo(
      estimate.clamp(position.minScrollExtent, position.maxScrollExtent),
    );
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _goTo(target, haptic: false, passes: passes - 1);
    });
  }

  /// The next board in [direction], past any headings or match cards.
  void _stepBoard(int direction) {
    final items = _feed.items;
    var i = _current.value;
    while (true) {
      i += direction;
      if (i < 0 || i >= items.length) {
        _haptic(WatchHapticType.failure);
        return;
      }
      if (items[i] is WatchBoardItem) break;
    }
    _goTo(i, haptic: true);
  }

  /// Opens a board's game. Every board of the list rides along, so the
  /// game page can swipe between them; the board left on is brought into
  /// the resting slot on the way back.
  Future<void> _openGame(WatchSection section, Games game) async {
    setState(() => _covered = true);
    _syncInputs();
    final boards = [
      for (final item in _feed.items)
        if (item is WatchBoardItem) _feed.gameOf(item.game),
    ];
    final left = await Navigator.of(context).push<String>(
      CupertinoPageRoute<String>(
        builder: (_) => WatchGamePage(
          controller: widget.controller,
          game: _feed.gameOf(game),
          tour: section.tour,
          games: boards,
          tours: _feed.tours,
        ),
      ),
    );
    if (!mounted) return;
    setState(() => _covered = false);
    _syncInputs();
    if (left != null && left != game.id) {
      final index = _feed.items.indexWhere(
        (item) => item is WatchBoardItem && item.game.id == left,
      );
      if (index >= 0) _goTo(index, haptic: false);
    }
  }

  Future<void> _openStandings() async {
    final tours = _feed.rankedTours;
    if (tours.length == 1) {
      return watchPush(
        context,
        watchStandingsPage(widget.controller, tours.single),
      );
    }
    final labels = {
      for (final section in _feed.sections) section.tour.id: section.label,
    };
    watchPush(
      context,
      WatchDataPage<WatchTour>(
        title: 'Standings',
        sourceKey: _feed.event.id,
        updates: () => widget.controller.repository.watchChanges([
          WatchTable(
            'tours',
            column: 'group_broadcast_id',
            value: _feed.event.id,
          ),
        ]),
        load: (_) => widget.controller.repository.tours(_feed.event.id),
        items: (context, currentTours) => [
          for (final tour in currentTours)
            WatchRow(
              label: labels[tour.id] ?? tour.name,
              icon: CupertinoIcons.person_2,
              onTap: () => watchPush(
                context,
                watchStandingsPage(widget.controller, tour),
              ),
            ),
        ],
      ),
    );
  }

  Widget _item(WatchFeedItem item, DateTime now, bool use24h) => switch (item) {
    WatchRoundItem(:final section) => _RoundHeading(
      key: ValueKey('watch-round-${section.id}'),
      section: section,
      multi: _feed.multiSection,
      now: now,
      use24h: use24h,
    ),
    WatchMatchItem(:final section, :final match) => _MatchCard(
      key: ValueKey('watch-match-${section.id}-${match.key}'),
      match: match,
      onTap: () {
        final first = _feed.items.indexWhere(
          (i) =>
              i is WatchBoardItem &&
              i.section.id == section.id &&
              i.match?.key == match.key,
        );
        if (first >= 0) _goTo(first, haptic: false);
      },
    ),
    WatchBoardItem(:final section, :final game) => _LazyBoard(
      key: ValueKey('watch-board-${game.id}'),
      feed: _feed,
      game: game,
      onTap: () => _openGame(section, game),
    ),
  };

  @override
  Widget build(BuildContext context) => AnimatedBuilder(
    animation: _feed,
    builder: (context, _) {
      final feed = _feed;
      final items = feed.items;
      final now = DateTime.now();
      final use24h = MediaQuery.alwaysUse24HourFormatOf(context);
      final insets = MediaQuery.paddingOf(context);
      final band = WatchStatusBar.heightOf(context);
      final width = MediaQuery.sizeOf(context).width;
      return Stack(
        children: [
          WatchPage(
            title: feed.event.name,
            boardBackLabel: 'Back to Current',
            scrollController: _scroll,
            header: KeyedSubtree(
              key: _keys.putIfAbsent(_heroKey, GlobalKey.new),
              child: _EventHero(
                repository: widget.controller.repository,
                event: feed.event,
              ),
            ),
            onRefresh: feed.refresh,
            refreshing: feed.busy,
            children: [
              if (feed.error != null) WatchNote.status(feed.error!),
              if (feed.busy && items.isEmpty)
                const Padding(
                  padding: EdgeInsets.all(12),
                  child: Center(child: CupertinoActivityIndicator()),
                ),
              if (!feed.busy && feed.loaded && feed.error == null) ...[
                if (feed.tours.isEmpty)
                  const WatchNote(
                    'This event has not published its sections yet.',
                  )
                else if (items.isEmpty)
                  const WatchNote('Boards have not been published yet.'),
              ],
              for (final item in items)
                KeyedSubtree(
                  key: _keys.putIfAbsent(item.id, GlobalKey.new),
                  child: _item(item, now, use24h),
                ),
              if (feed.sections.isNotEmpty)
                WatchRow(
                  label: 'Standings',
                  icon: CupertinoIcons.person_2,
                  onTap: _openStandings,
                ),
            ],
          ),
          Positioned(
            right: insets.right + 1,
            top: band + 4,
            bottom: insets.bottom + 10,
            width: 10,
            // Overlays only: a tap on the edge or the band still reaches
            // the list under them.
            child: IgnorePointer(
              child: ExcludeSemantics(
                child: ValueListenableBuilder<int>(
                  valueListenable: _current,
                  builder: (context, current, _) =>
                      _Spine(items: items, current: current),
                ),
              ),
            ),
          ),
          Positioned(
            left: insets.left + 7,
            top: 0,
            height: band,
            width: width * 0.56,
            child: IgnorePointer(
              child: ExcludeSemantics(
                child: ValueListenableBuilder<int>(
                  valueListenable: _current,
                  builder: (context, current, _) => _Marker(
                    text: current < 0 || current >= items.length
                        ? ''
                        : _markerText(items[current], feed.multiSection),
                  ),
                ),
              ),
            ),
          ),
        ],
      );
    },
  );

  @override
  void dispose() {
    unawaited(_crown?.cancel());
    _stopFlick();
    _scroll
      ..removeListener(_queueMeasure)
      ..dispose();
    _current.dispose();
    _feed
      ..removeListener(_syncInputs)
      ..removeListener(_queueMeasure)
      ..dispose();
    WatchAlwaysOn.state.removeListener(_syncInputs);
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }
}

/// "R3" or, with several sections, "Group A · R3": where the list
/// is, set in the band under the clock as the list scrolls.
String _markerText(WatchFeedItem item, bool multi) {
  final section = item.section;
  final round = _shortRound(section.round.name);
  final parts = [if (multi) section.label, round];
  switch (item) {
    case WatchMatchItem(:final match):
      parts.add('${_firstWord(match.home)}–${_firstWord(match.away)}');
    case WatchBoardItem():
    case WatchRoundItem():
      break;
  }
  return parts.join(' · ');
}

final RegExp _roundNumber = RegExp(r'^round\s+(\d+)\b', caseSensitive: false);
String _shortRound(String name) {
  final match = _roundNumber.firstMatch(name.trim());
  return match == null ? name.trim() : 'R${match.group(1)}';
}

String _firstWord(String name) => name.trim().split(RegExp(r'\s+')).first;

/// The height of a board tile, the same sum the tile lays out, so a jump to
/// an unbuilt board lands close before it is measured.
double _tileHeight(BuildContext context) {
  final media = MediaQuery.of(context);
  final height =
      media.size.height -
      WatchStatusBar.heightOf(context) -
      media.padding.bottom -
      6;
  final line = media.textScaler.scale(12) * 1.3;
  final width =
      media.size.width - media.padding.left - media.padding.right - 10;
  final board = math.min(width, math.max(72.0, height - line * 2 - 8));
  return board + line * 2 + 8;
}

/// A board tile that asks the feed for its position as it is built: the
/// list builds only what is near the screen, so that is the moment to load.
class _LazyBoard extends StatelessWidget {
  const _LazyBoard({
    super.key,
    required this.feed,
    required this.game,
    required this.onTap,
  });
  final WatchEventFeed feed;
  final Games game;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    feed.need(game.id);
    return WatchBoardTile(game: feed.gameOf(game), onTap: onTap);
  }
}

/// The index by the Crown: one mark per board of the round being read, the
/// live ones lit, the one in view drawn in ink and wider. Four hundred
/// boards still fit: marks shrink to two points before they overlap.
class _Spine extends StatelessWidget {
  const _Spine({required this.items, required this.current});
  final List<WatchFeedItem> items;
  final int current;

  @override
  Widget build(BuildContext context) {
    if (current < 0 || current >= items.length) return const SizedBox();
    final section = items[current].section;
    final boards = <(bool live, bool here)>[];
    for (var i = 0; i < items.length; i++) {
      final item = items[i];
      if (item is WatchBoardItem && item.section.id == section.id) {
        boards.add((watchGameIsPlaying(item.game), i == current));
      }
    }
    if (boards.length < 2) return const SizedBox();
    return CustomPaint(painter: _SpinePainter(boards));
  }
}

class _SpinePainter extends CustomPainter {
  const _SpinePainter(this.boards);
  final List<(bool live, bool here)> boards;
  static const _rest = Color(0xFF3A4237);
  static const _live = Color(0xFF6F8A5B);

  @override
  void paint(Canvas canvas, Size size) {
    final n = boards.length;
    final gap = n > 40 ? 1.0 : 2.0;
    final tick = ((size.height - gap * (n - 1)) / n).clamp(2.0, 7.0);
    final total = tick * n + gap * (n - 1);
    var y = (size.height - total) / 2;
    final paint = Paint();
    for (final (live, here) in boards) {
      final width = here ? 8.0 : 4.0;
      paint.color = here
          ? WatchStyle.ink
          : live
          ? _live
          : _rest;
      canvas.drawRRect(
        RRect.fromRectAndRadius(
          Rect.fromLTWH(size.width - width, y, width, tick),
          Radius.circular(tick / 2),
        ),
        paint,
      );
      y += tick + gap;
    }
  }

  @override
  bool shouldRepaint(_SpinePainter old) => old.boards != boards;
}

/// Where the list is, in the band beside the clock. It appears once the
/// header has scrolled away and leaves when the list is back at its top.
class _Marker extends StatelessWidget {
  const _Marker({required this.text});
  final String text;

  @override
  Widget build(BuildContext context) => AnimatedOpacity(
    opacity: text.isEmpty ? 0 : 1,
    duration: const Duration(milliseconds: 150),
    curve: Curves.easeOut,
    child: Align(
      alignment: Alignment.centerLeft,
      child: Text(
        text,
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
        style: WatchStyle.figures.copyWith(
          fontSize: 13,
          fontWeight: FontWeight.w600,
          color: WatchStyle.ink,
        ),
      ),
    ),
  );
}

/// The event's photograph with its name set on it, the same object the
/// Current card shows, so opening an event keeps its picture.
class _EventHero extends StatelessWidget {
  const _EventHero({required this.repository, required this.event});
  final WatchRepository repository;
  final WatchEvent event;

  @override
  Widget build(BuildContext context) {
    final scale = MediaQuery.textScalerOf(context);
    final line = watchTimeControl(event.timeControl);
    const shade = [Shadow(color: Color(0xB3000000), blurRadius: 4)];
    return Padding(
      padding: const EdgeInsets.only(bottom: 6),
      child: ClipRRect(
        borderRadius: BorderRadius.circular(14),
        child: ConstrainedBox(
          constraints: BoxConstraints(minHeight: scale.scale(64)),
          child: Stack(
            children: [
              Positioned.fill(
                child: ColoredBox(
                  color: WatchStyle.surface,
                  child: WatchEventPhoto(
                    repository: repository,
                    eventId: event.id,
                  ),
                ),
              ),
              const Positioned.fill(
                child: DecoratedBox(
                  decoration: BoxDecoration(
                    gradient: LinearGradient(
                      begin: Alignment.bottomCenter,
                      end: Alignment.topCenter,
                      colors: [
                        Color(0xF0000000),
                        Color(0xC7000000),
                        Color(0x8C000000),
                        Color(0x14000000),
                      ],
                      stops: [0, 0.4, 0.68, 1],
                    ),
                  ),
                ),
              ),
              Padding(
                padding: EdgeInsets.fromLTRB(
                  WatchStyle.contentInset,
                  scale.scale(14),
                  WatchStyle.contentInset,
                  9,
                ),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      event.name,
                      maxLines: 3,
                      overflow: TextOverflow.ellipsis,
                      style: WatchStyle.body.copyWith(
                        fontSize: 15,
                        fontWeight: FontWeight.w700,
                        height: 1.18,
                        shadows: shade,
                      ),
                    ),
                    if (line != null && line.isNotEmpty) ...[
                      const SizedBox(height: 2),
                      WatchEventDetailLine(
                        line,
                        timeControl: event.timeControl,
                        shadows: shade,
                      ),
                    ],
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// A round's heading between the boards: which section and round follow
/// ("Group B · Round 8" when the event has several sections) and where the
/// round stands. It only labels the list; the event is one list on the
/// wrist, in the phone's Combined order, with nothing to choose.
class _RoundHeading extends StatelessWidget {
  const _RoundHeading({
    super.key,
    required this.section,
    required this.multi,
    required this.now,
    required this.use24h,
  });
  final WatchSection section;
  final bool multi;
  final DateTime now;
  final bool use24h;

  String get _status {
    final playing = section.playing;
    final total = section.games.length;
    final start = section.startsAt?.toLocal();
    if (!section.hasStarted) {
      return start == null
          ? 'Pairings'
          : 'Starts ${watchWhen(start, now, use24h: use24h)}';
    }
    if (playing > 0) {
      return playing == total ? '$playing live' : '$playing of $total live';
    }
    if (section.isFullyPlayed) return 'Finished';
    final done = section.games.where(watchGameIsFinished).length;
    return '$done of $total finished';
  }

  @override
  Widget build(BuildContext context) {
    final status = _status;
    final live = section.playing > 0;
    final title = multi
        ? '${section.label} · ${section.round.name}'
        : section.round.name;
    return Padding(
      padding: const EdgeInsets.only(bottom: 6),
      child: Semantics(
        header: true,
        label: '$title. $status',
        excludeSemantics: true,
        child: Container(
          width: double.infinity,
          padding: const EdgeInsets.symmetric(
            horizontal: WatchStyle.contentInset,
            vertical: 7,
          ),
          decoration: BoxDecoration(
            color: WatchStyle.surface,
            borderRadius: BorderRadius.circular(14),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                title,
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
                style: WatchStyle.body.copyWith(
                  fontSize: 15,
                  fontWeight: FontWeight.w700,
                  height: 1.18,
                ),
              ),
              const SizedBox(height: 1),
              Text(
                status,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: WatchStyle.figures.copyWith(
                  color: live ? WatchStyle.ink : null,
                  fontWeight: live ? FontWeight.w600 : null,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// One team match: both teams with their match score, and under them the
/// match read board by board from the first-named team's side, like the
/// result column of a team scoresheet (`1 ½ 0 •`, a dot for a game still
/// being played). Its boards follow it in the list; tapping it goes there.
class _MatchCard extends StatelessWidget {
  const _MatchCard({super.key, required this.match, required this.onTap});
  final WatchTeamMatch match;
  final VoidCallback onTap;

  WatchOutcome _board(Games game) {
    final whiteIsHome =
        game.players![0].team.trim().toLowerCase() ==
        match.home.trim().toLowerCase();
    return watchOutcome(game.status, white: whiteIsHome);
  }

  Widget _team(String name, double score, bool lead) => Row(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      Expanded(
        child: Text(
          name,
          maxLines: 3,
          overflow: TextOverflow.ellipsis,
          style: WatchStyle.body.copyWith(
            fontSize: 14,
            height: 1.18,
            fontWeight: lead ? FontWeight.w700 : FontWeight.w500,
            color: lead ? WatchStyle.ink : WatchStyle.secondary,
          ),
        ),
      ),
      const SizedBox(width: 8),
      Text(
        watchScore(score),
        style: WatchStyle.figures.copyWith(
          fontSize: 14,
          height: 1.18,
          fontWeight: lead ? FontWeight.w700 : FontWeight.w500,
          color: lead ? WatchStyle.ink : WatchStyle.secondary,
        ),
      ),
    ],
  );

  @override
  Widget build(BuildContext context) {
    final even = match.homeScore == match.awayScore;
    final playing = match.games.any(watchGameIsPlaying);
    final status = playing
        ? 'Live'
        : match.finished
        ? 'Final'
        : '';
    // Thin spaces: the figures read as one line of a scoresheet, each in
    // its result colour; a game still on is a dot.
    final boards = [
      for (final (i, game) in match.games.indexed) ...[
        if (i > 0) const TextSpan(text: '\u2009\u2009'),
        switch (_board(game)) {
          final o when o.decided => TextSpan(
            text: o.mark,
            style: TextStyle(color: o.color, fontWeight: FontWeight.w800),
          ),
          _ => const TextSpan(text: '•'),
        },
      ],
    ];
    return Padding(
      padding: const EdgeInsets.only(bottom: 6),
      child: Semantics(
        button: true,
        label:
            '${match.home} ${watchScore(match.homeScore)}, '
            '${match.away} ${watchScore(match.awayScore)}. '
            '${match.games.length} boards. $status',
        hint: 'Goes to its boards',
        excludeSemantics: true,
        onTap: onTap,
        child: WatchPressable(
          onPressed: () {
            WatchHaptics.click();
            onTap();
          },
          builder: (context, pressed) => Container(
            width: double.infinity,
            padding: const EdgeInsets.all(WatchStyle.contentInset),
            decoration: BoxDecoration(
              color: pressed ? WatchStyle.surfacePressed : WatchStyle.surface,
              borderRadius: BorderRadius.circular(14),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                _team(
                  match.home,
                  match.homeScore,
                  even || match.homeScore > match.awayScore,
                ),
                const SizedBox(height: 3),
                _team(
                  match.away,
                  match.awayScore,
                  even || match.awayScore > match.homeScore,
                ),
                const SizedBox(height: 6),
                Row(
                  children: [
                    Expanded(
                      child: Text.rich(
                        TextSpan(children: boards),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: WatchStyle.figures.copyWith(fontSize: 15),
                      ),
                    ),
                    if (status.isNotEmpty) ...[
                      const SizedBox(width: 6),
                      Text(
                        status,
                        style: WatchStyle.figures.copyWith(
                          color: playing ? WatchStyle.ink : null,
                          fontWeight: playing ? FontWeight.w600 : null,
                        ),
                      ),
                    ],
                    const SizedBox(width: 4),
                    const Icon(
                      CupertinoIcons.chevron_down,
                      size: 13,
                      color: WatchStyle.secondary,
                    ),
                  ],
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// One side of a game on one line: flag, name (shortened only when it does
/// not fit), and the result or clock in tabular figures. The winner, or the
/// side whose clock is running, sits in ink; the other steps back.
class WatchPlayerLine extends StatelessWidget {
  const WatchPlayerLine({
    super.key,
    required this.game,
    required this.index,
    this.fontSize = 12,
    this.flagWidth = 21,
    this.showFlag = true,
    this.valueOpacity = 1,
  });

  /// How much of a running clock shows, 0 to 1: the game page's focus view
  /// keeps the names and any result, and fades the clocks in when it opens
  /// up. A finished game's result always shows.
  final double valueOpacity;

  /// False on rows too narrow for flag, name and clock together: the name
  /// wins, since the flag repeats on the full board.
  final bool showFlag;
  final Games game;

  /// 0 for White, 1 for Black.
  final int index;
  final double fontSize;
  final double flagWidth;

  @override
  Widget build(BuildContext context) {
    final player = game.players != null && game.players!.length > index
        ? game.players![index]
        : null;
    final flag = showFlag
        ? watchFederation(player?.fed, width: flagWidth)
        : null;
    final clock = watchRemainingSeconds(
      game,
      white: index == 0,
      now: DateTime.now(),
    );
    final white = index == 0;
    final outcome = watchOutcome(game.status, white: white);
    final won = switch (outcome) {
      WatchOutcome.win => true,
      WatchOutcome.loss => false,
      _ => null,
    };
    final value = outcome.decided
        ? outcome.mark
        : (clock == null ? '' : watchClock(clock));
    final lit =
        won ??
        (watchIsLive(game.status) && watchWhiteToMove(game.fen) == white);
    final tone = lit ? WatchStyle.ink : WatchStyle.secondary;
    final shown = outcome.decided ? 1.0 : valueOpacity.clamp(0.0, 1.0);
    final name = player?.name.trim();
    final title = ChessTitleUtils.normalize(player?.title);
    return Row(
      key: ValueKey('watch-player-strip-$index'),
      children: [
        if (flag != null) ...[
          ExcludeSemantics(child: flag),
          SizedBox(width: fontSize >= 12.5 ? 6 : 5),
        ],
        Expanded(
          child: WatchFittedName(
            name == null || name.isEmpty ? (white ? 'White' : 'Black') : name,
            prefix: title,
            prefixStyle: WatchStyle.caption.copyWith(
              fontSize: fontSize,
              color: WatchStyle.secondary,
              fontWeight: FontWeight.w600,
            ),
            style: WatchStyle.caption.copyWith(
              fontSize: fontSize,
              color: won == false ? WatchStyle.secondary : WatchStyle.ink,
              fontWeight: fontSize >= 12.5 ? FontWeight.w500 : null,
            ),
          ),
        ),
        if (value.isNotEmpty && shown > 0) ...[
          const SizedBox(width: 5),
          Opacity(
            opacity: shown,
            child: !outcome.decided
                ? WatchLiveClock(
                    game: game,
                    white: white,
                    builder: (seconds) => Text(
                      seconds == null ? '' : watchClock(seconds),
                      style: WatchStyle.figures.copyWith(
                        fontSize: fontSize,
                        color: tone,
                        fontWeight: lit ? FontWeight.w600 : FontWeight.w400,
                      ),
                    ),
                  )
                : Text(
                    value,
                    // A finished game's result outranks the name: bold,
                    // larger, and in its colour (teal 1, red 0, grey ½).
                    // Line height 1 keeps the strip on its measured height.
                    style: WatchStyle.figures.copyWith(
                      fontFamily: 'CupertinoSystemDisplay',
                      fontSize: fontSize * 1.3,
                      height: 1,
                      color: outcome.color,
                      fontWeight: FontWeight.w800,
                    ),
                  ),
          ),
        ],
      ],
    );
  }
}

/// One position per watch viewport. Player strips use the same colors and
/// federation marks as the phone; the board itself opens its full game
/// tools. A board whose position has not arrived shows its names over an
/// empty board of the same size, so the list never shifts under a finger.
class WatchBoardTile extends StatelessWidget {
  const WatchBoardTile({super.key, required this.game, required this.onTap});
  final Games game;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, constraints) {
      final height =
          MediaQuery.sizeOf(context).height -
          WatchStatusBar.heightOf(context) -
          MediaQuery.paddingOf(context).bottom -
          6;
      final line = MediaQuery.textScalerOf(context).scale(12) * 1.3;
      final board = math.min(
        constraints.maxWidth,
        math.max(72.0, height - line * 2 - 8),
      );
      return Padding(
        padding: const EdgeInsets.only(bottom: 16),
        child: Semantics(
          button: true,
          label:
              'Board ${game.boardNr ?? ''}. ${game.players?.map((p) => p.name).join(' versus ') ?? 'Game'}. ${watchResult(game.status)}.',
          hint: 'Opens game tools',
          // excludeSemantics drops the CupertinoButton's own tap action, so
          // the merged node must carry it or VoiceOver cannot activate it.
          onTap: onTap,
          excludeSemantics: true,
          child: WatchPressable(
            onPressed: () {
              WatchHaptics.click();
              onTap();
            },
            builder: (context, _) => Center(
              child: SizedBox(
                width: board,
                child: Column(
                  children: [
                    WatchPlayerLine(game: game, index: 1),
                    const SizedBox(height: 4),
                    // The board flies into the game page from here.
                    Hero(
                      tag: watchBoardHeroTag(game.id),
                      child: WatchBoard(
                        fen: game.fen ?? watchEmptyFen,
                        lastMove: game.fen == null ? null : game.lastMove,
                      ),
                    ),
                    const SizedBox(height: 4),
                    WatchPlayerLine(game: game, index: 0),
                  ],
                ),
              ),
            ),
          ),
        ),
      );
    },
  );
}

/// A critically damped spring expressed as a curve, so a Crown or flick step
/// moves like the rest of ChessEver's physics-based motion, not an easing.
class _SpringCurve extends Curve {
  const _SpringCurve();
  static final _spring = SpringSimulation(
    SpringDescription.withDampingRatio(mass: 1, stiffness: 300),
    0,
    1,
    0,
  );

  // 0.42 s of spring time: within 0.4 % of rest, so the end is seamless.
  @override
  double transformInternal(double t) => _spring.x(t * 0.42);
}
