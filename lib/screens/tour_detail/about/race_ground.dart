import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:chessever2/screens/head_to_head/head_to_head_event.dart'
    show eventPlayerKey, pointsText;
import 'package:chessever2/screens/head_to_head/player_ground.dart';
import 'package:chessever2/screens/tour_detail/about/event_pieces.dart';
import 'package:chessever2/screens/tour_detail/about/event_story.dart';
import 'package:chessever2/theme/app_colors.dart';
import 'package:chessever2/utils/app_typography.dart';
import 'package:chessever2/utils/responsive_helper.dart';
import 'package:flutter/material.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';

/// The points of the players as lanes: the ground each one holds is what
/// they have. Everybody else stands under the lanes, a dot at their points,
/// and comes up when they reach the front.
class RaceGround extends StatefulWidget {
  const RaceGround({
    super.key,
    required this.race,
    required this.lanes,
    required this.at,
    required this.nameOf,
    required this.lovedKeys,
    required this.over,
    required this.onPlayer,
    required this.onCrowd,
    this.head,
  });

  /// Stands over the lanes and scrolls away with them.
  final Widget? head;

  final EventRace race;

  /// Who has a lane after every round, first to last.
  final List<List<EventRacer>> lanes;

  /// Which round the race is at; between two of them it is on its way.
  final double at;
  final String Function(EventRacer racer) nameOf;
  final Set<String> lovedKeys;
  final bool over;
  final ValueChanged<EventRacer> onPlayer;
  final VoidCallback onCrowd;

  @override
  State<RaceGround> createState() => _RaceGroundState();
}

class _RaceGroundState extends State<RaceGround> {
  EventRace? _othersRace;
  List<List<EventRacer>>? _othersLanes;
  int? _othersFrom;
  int? _othersTo;
  bool? _othersStill;
  List<EventRacer> _others = const [];

  EventRace get race => widget.race;
  List<List<EventRacer>> get lanes => widget.lanes;
  double get at => widget.at;
  String Function(EventRacer racer) get nameOf => widget.nameOf;
  Set<String> get lovedKeys => widget.lovedKeys;
  bool get over => widget.over;
  ValueChanged<EventRacer> get onPlayer => widget.onPlayer;
  VoidCallback get onCrowd => widget.onCrowd;

  /// The room for the points at the right.
  double get _numbers => sized(race.lead(race.last) >= 10 ? 78 : 62);

  List<EventRacer> _othersFor({
    required int from,
    required int to,
    required bool still,
    required List<EventRacer> cast,
  }) {
    if (identical(_othersRace, race) &&
        identical(_othersLanes, lanes) &&
        _othersFrom == from &&
        _othersTo == to &&
        _othersStill == still) {
      return _others;
    }
    _othersRace = race;
    _othersLanes = lanes;
    _othersFrom = from;
    _othersTo = to;
    _othersStill = still;
    final castKeys = {for (final racer in cast) racer.key};
    return _others = [
      for (final racer in race.racers)
        if (!castKeys.contains(racer.key)) racer,
    ];
  }

  /// No lane is lower than a finger needs; the picture scrolls instead.
  static double get _lane0 => sized(40);

  /// How tall the lanes of [step] have to be, each at its least.
  double _needs(int step) {
    final weights = _weights(lanes[step], step);
    return weights.fold(0.0, (sum, w) => sum + _least(w));
  }

  /// The least height of a lane: the ones in front stand taller, but by less
  /// than their share would give them once the lanes scroll.
  static double _least(double weight) =>
      _lane0 + math.min(weight - 1, 1.8) * sized(40);

  double _crowdHeight(int step, double height) =>
      race.racers.length == lanes[step].length
      ? 0.0
      : math.max(sized(56), height * .14);

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, box) {
      final from = at.floor().clamp(0, race.last);
      final to = math.min(from + 1, race.last);
      final e = glide(at - from);
      final crowd = _crowdHeight(from, box.maxHeight);
      final needs = between(_needs(from), _needs(to), e) + crowd;
      final head = widget.head;
      final lanesHere = LayoutBuilder(
        builder: (context, inner) => _scene(context, inner.biggest, crowd),
      );
      if (head == null && needs <= box.maxHeight) return lanesHere;
      return CustomScrollView(
        key: const ValueKey('race-scroll'),
        primary: false,
        slivers: [
          if (head != null) SliverToBoxAdapter(child: head),
          SliverLayoutBuilder(
            builder: (context, sliver) => SliverToBoxAdapter(
              child: SizedBox(
                height: math.max(
                  needs,
                  sliver.viewportMainAxisExtent -
                      sliver.precedingScrollExtent,
                ),
                child: lanesHere,
              ),
            ),
          ),
        ],
      );
    },
  );

  Widget _scene(BuildContext context, Size size, double crowd) {
    final from = at.floor().clamp(0, race.last);
    final to = math.min(from + 1, race.last);
    final way = at - from;
    final e = glide(way);
    final here = lanes[from];
    final there = lanes[to];
    final cast = way == 0 ? here : {...here, ...there}.toList();
    final others = _othersFor(from: from, to: to, still: way == 0, cast: cast);
    final room = Size(size.width, size.height - crowd);
    final a = _layout(here, from, room);
    final b = way == 0 ? a : _layout(there, to, room);
    // Whoever has no lane yet, or any more, waits just under the last one.
    Rect placeOf(Map<String, Rect> places, EventRacer racer) =>
        places[racer.key] ??
        Rect.fromLTWH(0, room.height, room.width, room.height / 9);
    final scaleA = _scale(from);
    final scaleB = way == 0 ? scaleA : _scale(to);
    final top = between(scaleA.$1, scaleB.$1, e);
    final span = between(scaleA.$2, scaleB.$2, e);
    final start = math.min(sized(184), size.width * .47);
    final end = size.width - _numbers;
    double x(double points) =>
        between(start, end, (1 - (top - points) / span).clamp(-.02, 1.0));

    // The ones moving up pass over the others.
    final drawn = [...cast]
      ..sort((m, n) {
        final up = (placeOf(b, m).top < placeOf(a, m).top ? 1 : 0).compareTo(
          placeOf(b, n).top < placeOf(a, n).top ? 1 : 0,
        );
        return up != 0 ? up : placeOf(b, n).top.compareTo(placeOf(b, m).top);
      });
    final still = way == 0;
    final step = way > .5 ? to : from;
    final live = race.progress.playing && step == race.last;

    return ClipRect(
      child: Stack(
        children: [
          for (final racer in drawn)
            // At rest a new result moves the lanes; on the way from round to
            // round the page moves them itself.
            AnimatedPositioned(
              key: ValueKey(racer.key),
              duration: still && !MediaQuery.disableAnimationsOf(context)
                  ? const Duration(milliseconds: 480)
                  : Duration.zero,
              curve: Curves.easeInOut,
              left: 0,
              right: 0,
              top:
                  between(placeOf(a, racer).top, placeOf(b, racer).top, e) + .5,
              height: math.max(
                0,
                between(placeOf(a, racer).height, placeOf(b, racer).height, e) -
                    1,
              ),
              child: _lane(
                racer,
                step: step,
                bar: x(
                  between(
                    race.pointsAt(racer, from),
                    race.pointsAt(racer, to),
                    e,
                  ),
                ),
                reach: live && still && racer.liveIn(_roundAt(step)) != null
                    ? x(race.pointsAt(racer, step) + 1)
                    : null,
                still: still,
                live: live,
              ),
            ),
          if (crowd > 0)
            Positioned(
              left: 0,
              right: 0,
              bottom: 0,
              height: crowd,
              child: Semantics(
                button: true,
                label: '${race.racers.length - here.length} more players',
                child: GestureDetector(
                  behavior: HitTestBehavior.opaque,
                  onTap: onCrowd,
                  child: RepaintBoundary(
                    child: _CrowdCanvas(
                      count: race.racers.length - here.length,
                      ground: context.colors.background,
                      race: race,
                      others: others,
                      from: from,
                      to: to,
                      e: e,
                      x: x,
                      gap: (end - start) / span,
                      start: start,
                      ink: context.colors.textSecondary,
                      heart: context.colors.danger,
                      lovedKeys: lovedKeys,
                      style: AppTypography.textXsMedium.copyWith(
                        fontSize: 13.f,
                        color: context.colors.textSecondary,
                      ),
                    ),
                  ),
                ),
              ),
            ),
        ],
      ),
    );
  }

  Widget _lane(
    EventRacer racer, {
    required int step,
    required double bar,
    required double? reach,
    required bool still,
    required bool live,
  }) {
    final started = !race.byRound || step > 0;
    final game = live && still ? racer.liveIn(_roundAt(step)) : null;
    final opponent = game == null
        ? null
        : switch (race[eventPlayerKey(game.opponent)]) {
            final other? => nameOf(other),
            null => null,
          };
    return _Lane(
      racer: racer,
      name: nameOf(racer),
      loved: lovedKeys.contains(racer.key),
      leads: started && _leads(racer, step),
      place: !started
          ? ''
          : over && step == race.last
          ? '${racer.rank}'
          : '${race.place(racer, step)}',
      points: pointsText(race.pointsAt(racer, step)),
      bar: bar,
      reach: reach,
      note: opponent != null
          ? 'v $opponent, playing now'
          : still && started
          ? _lastResult(racer, step)
          : '',
      against: opponent == null ? '' : 'v $opponent',
      numbers: _numbers,
      onTap: () => onPlayer(racer),
    );
  }

  /// The one lane in front, or the two that share it, as [_layout] draws them
  /// taller: only they wear their shirt.
  bool _leads(EventRacer racer, int step) {
    final order = lanes[step];
    if (over && step == race.last) return order.first.key == racer.key;
    final most = race.lead(step);
    return race.pointsAt(racer, step) == most &&
        order.where((r) => race.pointsAt(r, step) == most).length <= 2;
  }

  /// The round of the event that [step] stands for: a table that is not told
  /// round by round is the event as it is now.
  int _roundAt(int step) => race.byRound ? step : race.progress.reached;

  /// "beat Alexakis", "won the playoff 1½–½".
  String _lastResult(EventRacer racer, int step) {
    final playoff = race.playoff;
    final round = _roundAt(step);
    if (round > race.steps.total && playoff != null) {
      if (racer.key == playoff.winner) {
        final most = math.max(playoff.aPoints, playoff.bPoints);
        final least = math.min(playoff.aPoints, playoff.bPoints);
        return 'won the playoff ${pointsText(most)}–${pointsText(least)}';
      }
      if (racer.key == playoff.a || racer.key == playoff.b) {
        return playoff.winner == null ? '' : 'lost the playoff';
      }
    }
    final last = racer.rounds[math.min(round, race.steps.total)]?.lastOrNull;
    if (last == null || last.points == null) return '';
    final other = race[eventPlayerKey(last.opponent)];
    if (other == null) return '';
    if (last.unplayed) return '';
    return switch (last.points!) {
      1 => 'beat ${nameOf(other)}',
      0 => 'lost to ${nameOf(other)}',
      _ => 'drew with ${nameOf(other)}',
    };
  }

  /// The most points at [step], and how many the lanes span.
  (double, double) _scale(int step) {
    final playing = race.progress.playing && step == race.last;
    final most = race.lead(step) + (playing ? 1 : 0);
    final least = lanes[step].fold(
      most,
      (low, racer) => math.min(low, race.pointsAt(racer, step)),
    );
    return (most, math.max(3, most - least));
  }

  /// How much taller the ones in front stand.
  List<double> _weights(List<EventRacer> order, int step) {
    final most = race.lead(step);
    final level = order.where((r) => race.pointsAt(r, step) == most).length;
    final last = over && step == race.last;
    return [
      for (var i = 0; i < order.length; i++)
        if (last && i == 0)
          race.small ? 4.4 : 3.4
        else if ((step > 0 || !race.byRound) && level == 1 && i == 0)
          2.5
        else if (step > 0 && level == 2 && i < 2)
          1.9
        else
          1.0,
    ];
  }

  Map<String, Rect> _layout(List<EventRacer> order, int step, Size size) {
    final least = [for (final w in _weights(order, step)) _least(w)];
    // Room to spare is shared out as the lanes stand.
    final unit = size.height / least.fold(0.0, (sum, h) => sum + h);
    final places = <String, Rect>{};
    var top = 0.0;
    for (final (i, racer) in order.indexed) {
      places[racer.key] = Rect.fromLTWH(0, top, size.width, least[i] * unit);
      top += least[i] * unit;
    }
    return places;
  }
}

/// The ground of a lane that does not lead: dark and nearly without color, a
/// step lighter than the track it runs on, so its length still reads.
Color quietLane(Color shirt) =>
    Color.lerp(shirt, const Color(0xFF34343A), .86)!;

class _Lane extends ConsumerWidget {
  const _Lane({
    required this.racer,
    required this.name,
    required this.loved,
    required this.leads,
    required this.place,
    required this.points,
    required this.bar,
    required this.reach,
    required this.note,
    required this.against,
    required this.numbers,
    required this.onTap,
  });

  final EventRacer racer;
  final String name;
  final bool loved;

  /// In front: the lane in the color of the shirt, the others in one quiet
  /// ground.
  final bool leads;
  final String place;
  final String points;
  final double bar;

  /// Where a win would take the bar, while a game is on.
  final double? reach;
  final String note;
  final String against;
  final double numbers;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final colors = context.colors;
    final shirt = watchGround(ref, racer.card, whole: false);
    final ground = leads ? shirt : quietLane(shirt);
    return Semantics(
      button: true,
      label: '$name, $points points',
      excludeSemantics: true,
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: onTap,
        child: LayoutBuilder(
          builder: (context, box) {
            final height = box.maxHeight;
            final big = height >= sized(54);
            // The name keeps its half of the bar.
            final face = math.min(height, bar * .54);
            final size = big
                ? math.min(24.0, height * .27)
                : (height * .44).clamp(11.0, 15.0);
            return Stack(
              children: [
                Positioned.fill(child: ColoredBox(color: colors.surface)),
                if (reach case final reach? when reach > bar)
                  Positioned(
                    left: bar,
                    width: reach - bar,
                    top: 0,
                    bottom: 0,
                    child: ColoredBox(
                      color: colors.textPrimary.withValues(alpha: .07),
                    ),
                  ),
                Positioned(
                  left: 0,
                  width: bar,
                  top: 0,
                  bottom: 0,
                  child: ClipRect(
                    child: Stack(
                      children: [
                        Positioned.fill(child: ColoredBox(color: ground)),
                        Positioned(
                          right: 0,
                          width: face,
                          top: 0,
                          bottom: 0,
                          child: FaceSquare(player: racer.card, ground: ground),
                        ),
                        Positioned(
                          right: face * .5,
                          width: face * .52,
                          top: 0,
                          bottom: 0,
                          child: DecoratedBox(
                            decoration: BoxDecoration(
                              gradient: LinearGradient(
                                colors: [ground, ground.withValues(alpha: 0)],
                              ),
                            ),
                          ),
                        ),
                        Positioned(
                          left: place.isEmpty && big ? 14 : 0,
                          right: face * .7,
                          top: 0,
                          bottom: 0,
                          child: Row(
                            children: [
                              if (!big || place.isNotEmpty)
                                SizedBox(
                                  width: 27,
                                  child: Text(
                                    place,
                                    textAlign: TextAlign.end,
                                    maxLines: 1,
                                    softWrap: false,
                                    style: AppTypography.textXsMedium.copyWith(
                                      color: Colors.white.withValues(alpha: .6),
                                      fontFeatures: const [
                                        FontFeature.tabularFigures(),
                                      ],
                                    ),
                                  ),
                                ),
                              if (!big || place.isNotEmpty)
                                const SizedBox(width: 8),
                              Expanded(
                                child: Column(
                                  mainAxisAlignment: MainAxisAlignment.center,
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Row(
                                      children: [
                                        Flexible(
                                          child: SnugText(
                                            name,
                                            least: big ? .56 : .7,
                                            fades: true,
                                            style: AppTypography.textSmBold
                                                .copyWith(
                                                  fontSize: size.f,
                                                  height: 1.2,
                                                  color: Colors.white,
                                                ),
                                          ),
                                        ),
                                        if (loved) ...[
                                          const SizedBox(width: 5),
                                          LovedMark(size: size * .8),
                                        ],
                                      ],
                                    ),
                                    if (big && note.isNotEmpty)
                                      SnugText(
                                        note,
                                        least: .8,
                                        style: AppTypography.textXsMedium
                                            .copyWith(
                                              fontSize: 13.f,
                                              height: 1.3,
                                              color: Colors.white.withValues(
                                                alpha: .75,
                                              ),
                                            ),
                                      ),
                                  ],
                                ),
                              ),
                            ],
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
                if (against.isNotEmpty &&
                    !big &&
                    box.maxWidth - numbers - bar > 60)
                  Positioned(
                    left: bar + 8,
                    right: numbers,
                    top: 0,
                    bottom: 0,
                    child: Align(
                      alignment: Alignment.centerLeft,
                      child: SnugText(
                        against,
                        least: .9,
                        style: AppTypography.textXsMedium.copyWith(
                          color: colors.textSecondary,
                        ),
                      ),
                    ),
                  ),
                Positioned(
                  right: 10,
                  top: 0,
                  bottom: 0,
                  child: Center(
                    child: Text(
                      points,
                      style: AppTypography.textSmBold.copyWith(
                        fontSize:
                            (big
                                    ? math.min(26.0, height * .34)
                                    : (height * .46).clamp(12.0, 16.0))
                                .f,
                        color: colors.textPrimary,
                        fontFeatures: const [FontFeature.tabularFigures()],
                      ),
                    ),
                  ),
                ),
              ],
            );
          },
        ),
      ),
    );
  }
}

/// Precomputed slot index for one crowd dot at two adjacent rounds.
class _CrowdDot {
  const _CrowdDot({
    required this.fromPoints,
    required this.fromSlot,
    required this.toPoints,
    required this.toSlot,
    required this.loved,
  });

  final double fromPoints;
  final int fromSlot;
  final double toPoints;
  final int toSlot;
  final bool loved;
}

/// Everyone without a lane, stacked over their points. Reuses slot metadata,
/// point buffers, and [TextPainter] instances across animation frames.
class _CrowdCanvas extends StatefulWidget {
  const _CrowdCanvas({
    required this.count,
    required this.ground,
    required this.race,
    required this.others,
    required this.from,
    required this.to,
    required this.e,
    required this.x,
    required this.gap,
    required this.start,
    required this.ink,
    required this.heart,
    required this.lovedKeys,
    required this.style,
  });

  final int count;
  final Color ground;
  final EventRace race;
  final List<EventRacer> others;
  final int from;
  final int to;
  final double e;
  final double Function(double points) x;
  final double gap;
  final double start;
  final Color ink;
  final Color heart;
  final Set<String> lovedKeys;
  final TextStyle style;

  @override
  State<_CrowdCanvas> createState() => _CrowdCanvasState();
}

class _CrowdCanvasState extends State<_CrowdCanvas> {
  List<_CrowdDot> _dots = const [];
  EventRace? _dotsRace;
  int? _dotsFrom;
  int? _dotsTo;
  int? _dotsOthersLen;
  Set<String>? _dotsLoved;

  final List<Offset> _normalBuffer = [];
  final List<Offset> _lovedBuffer = [];
  final Paint _groundPaint = Paint();
  final Paint _normalPaint = Paint()
    ..strokeWidth = 3.8
    ..strokeCap = StrokeCap.round;
  final Paint _lovedPaint = Paint()
    ..strokeWidth = 3.8
    ..strokeCap = StrokeCap.round;

  TextPainter? _morePainter;
  int? _moreCount;
  TextStyle? _moreStyle;

  TextPainter? _behindPainter;
  int? _behindCount;
  TextStyle? _behindStyle;

  void _ensureDots() {
    if (identical(_dotsRace, widget.race) &&
        _dotsFrom == widget.from &&
        _dotsTo == widget.to &&
        _dotsOthersLen == widget.others.length &&
        identical(_dotsLoved, widget.lovedKeys)) {
      return;
    }
    _dotsRace = widget.race;
    _dotsFrom = widget.from;
    _dotsTo = widget.to;
    _dotsOthersLen = widget.others.length;
    _dotsLoved = widget.lovedKeys;
    final fromCounts = <double, int>{};
    final toCounts = <double, int>{};
    _dots = [
      for (final racer in widget.others)
        () {
          final fp = widget.race.pointsAt(racer, widget.from);
          final fs = fromCounts[fp] = (fromCounts[fp] ?? -1) + 1;
          final tp = widget.from == widget.to
              ? fp
              : widget.race.pointsAt(racer, widget.to);
          final ts = widget.from == widget.to
              ? fs
              : (toCounts[tp] = (toCounts[tp] ?? -1) + 1);
          return _CrowdDot(
            fromPoints: fp,
            fromSlot: fs,
            toPoints: tp,
            toSlot: ts,
            loved: widget.lovedKeys.contains(racer.key),
          );
        }(),
    ];
  }

  TextPainter _getMorePainter() {
    if (_morePainter == null ||
        _moreCount != widget.count ||
        _moreStyle != widget.style) {
      _morePainter?.dispose();
      _moreCount = widget.count;
      _moreStyle = widget.style;
      _morePainter = TextPainter(
        text: TextSpan(
          text: '${widget.count} more players',
          style: widget.style,
        ),
        textDirection: TextDirection.ltr,
        maxLines: 1,
      )..layout();
    }
    return _morePainter!;
  }

  TextPainter _getBehindPainter(int behind) {
    if (_behindPainter == null ||
        _behindCount != behind ||
        _behindStyle != widget.style) {
      _behindPainter?.dispose();
      _behindCount = behind;
      _behindStyle = widget.style;
      _behindPainter = TextPainter(
        text: TextSpan(text: '$behind further back', style: widget.style),
        textDirection: TextDirection.ltr,
        maxLines: 1,
      )..layout();
    }
    return _behindPainter!;
  }

  @override
  void dispose() {
    _morePainter?.dispose();
    _behindPainter?.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    _ensureDots();
    final morePainter = _getMorePainter();
    return CustomPaint(
      painter: _CrowdPainter(
        count: widget.count,
        ground: widget.ground,
        dots: _dots,
        from: widget.from,
        e: widget.e,
        x: widget.x,
        gap: widget.gap,
        start: widget.start,
        ink: widget.ink,
        heart: widget.heart,
        morePainter: morePainter,
        behindPainterFor: _getBehindPainter,
        normalBuffer: _normalBuffer,
        lovedBuffer: _lovedBuffer,
        groundPaint: _groundPaint,
        normalPaint: _normalPaint,
        lovedPaint: _lovedPaint,
      ),
    );
  }
}

class _CrowdPainter extends CustomPainter {
  const _CrowdPainter({
    required this.count,
    required this.ground,
    required this.dots,
    required this.from,
    required this.e,
    required this.x,
    required this.gap,
    required this.start,
    required this.ink,
    required this.heart,
    required this.morePainter,
    required this.behindPainterFor,
    required this.normalBuffer,
    required this.lovedBuffer,
    required this.groundPaint,
    required this.normalPaint,
    required this.lovedPaint,
  });

  final int count;

  /// Covers a lane on its way in or out under this one.
  final Color ground;
  final List<_CrowdDot> dots;
  final int from;
  final double e;
  final double Function(double points) x;

  /// The width of one point.
  final double gap;
  final double start;
  final Color ink;
  final Color heart;
  final TextPainter morePainter;
  final TextPainter Function(int behind) behindPainterFor;
  final List<Offset> normalBuffer;
  final List<Offset> lovedBuffer;
  final Paint groundPaint;
  final Paint normalPaint;
  final Paint lovedPaint;

  static const _dot = 5.2;

  @override
  void paint(Canvas canvas, Size size) {
    groundPaint.color = ground;
    canvas.drawRect(Offset.zero & size, groundPaint);
    morePainter.paint(canvas, const Offset(12, 6));
    final columns = (gap * .5 / _dot).floor().clamp(3, 16);
    final baseY = size.height - 8;
    final halfGap = gap * .5;
    normalBuffer.clear();
    lovedBuffer.clear();
    var behind = 0;
    for (final dot in dots) {
      final fromX =
          x(dot.fromPoints) - halfGap + (dot.fromSlot % columns) * _dot + 4;
      final fromY = baseY - (dot.fromSlot ~/ columns) * _dot;
      final double dx;
      final double dy;
      if (e == 0) {
        dx = fromX;
        dy = fromY;
      } else {
        final toX =
            x(dot.toPoints) - halfGap + (dot.toSlot % columns) * _dot + 4;
        final toY = baseY - (dot.toSlot ~/ columns) * _dot;
        dx = fromX + (toX - fromX) * e;
        dy = fromY + (toY - fromY) * e;
      }
      if (dx < start - 6 || dy < 24) {
        behind++;
        continue;
      }
      if (dot.loved) {
        lovedBuffer.add(Offset(dx, dy));
      } else {
        normalBuffer.add(Offset(dx, dy));
      }
    }
    if (normalBuffer.isNotEmpty) {
      normalPaint.color = ink;
      canvas.drawPoints(ui.PointMode.points, normalBuffer, normalPaint);
    }
    if (lovedBuffer.isNotEmpty) {
      lovedPaint.color = heart;
      canvas.drawPoints(ui.PointMode.points, lovedBuffer, lovedPaint);
    }
    if (behind > count * .15) {
      behindPainterFor(behind).paint(canvas, Offset(12, size.height - 24));
    }
  }

  @override
  bool shouldRepaint(_CrowdPainter old) =>
      old.e != e ||
      old.from != from ||
      !identical(old.dots, dots) ||
      old.gap != gap ||
      old.start != start ||
      old.ink != ink ||
      old.heart != heart ||
      old.ground != ground ||
      old.count != count;
}
