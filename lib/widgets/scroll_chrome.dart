import 'dart:async';
import 'dart:collection';
import 'dart:math' as math;

import 'package:chessever2/widgets/glass_surface.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart'
    show
        FabEndOffsetX,
        FabFloatOffsetY,
        ScaffoldPrelayoutGeometry,
        StandardFabLocation;
import 'package:flutter/rendering.dart';
import 'package:flutter/scheduler.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_hooks/flutter_hooks.dart';
import 'package:motor/motor.dart';

/// Chrome that steps out of the way while the reader reads: reading down a
/// list sends the bars away, heading back up brings them back, each time on
/// one spring. The bars never follow the finger part-way; the direction of
/// the reader's scroll decides, and the spring does the moving.
///
/// The reader's speed sets the spring ([motionForSpeed]): a slow drag
/// moves the bars gently ([gentleSettle]), a flick snaps them
/// ([briskSettle]), and the scroll's own momentum is handed to the spring as
/// its starting velocity, so the bars leave (or arrive) at the pace the
/// reader set. A move the app makes (a tab switch, a scroll to the top, a
/// back) settles on [scrollChromeMotion].
///
/// One controller per screen. A [ScrollChromeRegion] around the screen's
/// scrolling content feeds it; [CollapsingChrome] (bars), [SlidingFabs]
/// (floating buttons) and the home dock (which slides and fades itself)
/// follow it, all on its one [value], so the top bar, the dock and the
/// buttons always move as one.
///
/// What moves it, and what never does:
///
/// * the outermost vertical list of the region, by the reader's own scroll:
///   their drag and the coast after it. Never a horizontal scroll, a list
///   nested in another, or a list too short to need the room ([minRange]);
/// * heading up by [listTravel] brings the bars back at the pace required
///   by [ScrollChromeRegion.quickRevealOnly]; heading down by as
///   much sends them away, once the list is past its top region (the top
///   bar's height): a thumb wobbling on the glass, short of [listTravel]
///   either way, never pumps them;
/// * the top is always home: any scroll of the reader's that finds the list
///   at its top ([topSlack]), pulled past it, or pulling against it, brings
///   the bars back, a coast reaching the top included;
/// * the bounce at either end never moves them: past the end only a finger
///   pushing for more counts (heading down); the list easing back from past
///   an end, and anything its coast does after a bounce (a page landing
///   under it restarts it), are the list's rubber band, not the reader.
///   Except a flick up out of the end bounce: a coast the reader's finger
///   sent up, running on up the content, is the reader heading up;
/// * the app moving the list (a jump, a restore, keeping the reader's place
///   as rows arrive) never moves it, unless that scroll ends at the top or
///   carries the reader a screen or more; a switch of tab or page, a new
///   list and a list put back at its top bring it back;
/// * a focused text field ([held], or any field in the region), reduced
///   motion and a screen reader keep it shown;
/// * a paged region ([ScrollChromeRegion.paged]) follows the direction of
///   travel by whole pages instead: it leaves as the reader pages on and
///   comes back the moment they drag back, even when the page then springs
///   back to where it was.
///
/// Why the spring carries the list: the bar folds out of the layout, so the
/// list's viewport grows by exactly what the bar gives up, which would push
/// the content down by as much under the reader. So each step of the spring
/// puts the list back by what the bar moved ([ScrollPosition.correctBy]), in
/// the same frame the bar resizes: the content stays where the reader's
/// finger (or coast) has it while the bars slide over it, as under a
/// floating header. Done from the scroll notifications rather than physics,
/// so it holds for every list, whatever physics it brings.
///
/// The status bar's strip ([CollapsingChrome.statusInset]) leaves and comes
/// back with the bar, so a list read down reaches the top of the screen and
/// runs on behind the clock, with nothing laid over it. It stays
/// while something stands pinned between the bar and the list
/// ([_meetsBar]): that must never sit under the clock.
class ScrollChromeController extends ChangeNotifier
    implements ValueListenable<double> {
  ScrollChromeController({required TickerProvider vsync})
    : _motion = BoundedSingleMotionController(
        motion: scrollChromeMotion,
        vsync: vsync,
        initialValue: 1,
      ) {
    _motion.addListener(_onMotion);
  }

  final BoundedSingleMotionController _motion;

  /// The value at the last notification, to measure each spring step by.
  double _lastValue = 1;

  /// The list a spring step is carrying the bar over, while it does: the one
  /// the reader's scroll is on. Each step of the spring that moves the top
  /// bar puts the list back by as much, so the bar slides over a list that
  /// keeps flowing under the finger (or its coast) instead of being yanked
  /// by the bar's height. Null for the app's own moves (a tab switch, a
  /// scroll to the top), where the list may move.
  ScrollPosition? _carried;

  /// Spring steps not yet given back to [_carried], in [value] units.
  double _pendingStep = 0;

  void _onMotion() {
    final v = value;
    final step = v - _lastValue;
    _lastValue = v;
    if (_carried != null && step != 0) _pendingStep += step;
    notifyListeners();
    // A quicker spring the reader asked for takes over here, inside the
    // spring's own step: redirected mid-frame, it carries on from this
    // frame's value without holding a frame, at the reader's momentum when
    // that is quicker than the spring's own.
    final quicker = _quicker;
    if (quicker != null) {
      _quicker = null;
      if (_motion.isAnimating) {
        final kick = _momentum(_quickerSpeed, _aim, quicker);
        final now = _motion.velocity;
        final ahead = kick > 0 ? kick > now : kick < now;
        _springTo(_aim, quicker, velocity: ahead ? kick : now);
      }
    }
  }

  /// Gives the spring's pending steps back to the list. Run from the top
  /// bar's own layout ([CollapsingChrome]), which in every frame comes after
  /// all the animations have ticked and before the list lays out: so a
  /// fling's simulation (which writes the list's offset on its own tick) can
  /// never overwrite the correction, and the list lays out with it, restarting
  /// its fling from there.
  void _flushCarry() {
    final list = _carried;
    final step = _pendingStep;
    _pendingStep = 0;
    if (list != null && step != 0) _give(list, step);
    if (!_motion.isAnimating) _carried = null;
  }

  /// Moves [list] so its content holds still on screen while the chrome
  /// changes by [step] (negative leaving), never out of the range it is
  /// about to have.
  void _give(ScrollPosition list, double step) {
    if (_topExtent <= 0 || !_live(list) || !list.hasContentDimensions) return;
    final by = _carryFor(list, step);
    if (by == 0) return;
    list.correctBy(by);
    _see(list);
  }

  /// How far to move [list] for a spring step of [step] (see [_give]).
  ///
  /// Leaving gives the list room at its top, so it is put back by as much,
  /// but never above its first row: near the top the list goes up with the
  /// bar instead (a short first scroll is never undone by the list springing
  /// back). At its end it also follows the bottom bar down, by the room that
  /// bar gives up, instead of bouncing back down after it. Coming back takes
  /// room, so the list is pushed on, the content holding still wherever the
  /// list is, a few rows from its top included. Only a list at its top
  /// ([topSlack]) stays there and comes down with the bar, its first row
  /// under it: there the move is the point.
  ///
  /// A list past either end is in its bounce, which its physics brings
  /// back: it is left alone. Pulled into its range mid-bounce it would
  /// restart as a fling at the bounce's speed and run off the other way.
  double _carryFor(ScrollPosition list, double step) {
    final pixels = list.pixels;
    if (pixels < list.minScrollExtent - 0.5 ||
        pixels > list.maxScrollExtent + 0.5) {
      return 0;
    }
    final top = _topExtent;
    final anchor = _anchorOf(list);
    // What the list's viewport gains (negative: loses) as the bars move.
    final grow = -(top + _bottomFold) * step;
    var by = _holdStill(top, anchor, step);
    if (step < 0) {
      final maxAfter = list.maxScrollExtent - (1 - anchor) * grow;
      final minAfter = list.minScrollExtent + anchor * grow;
      by = math.min(by, maxAfter - pixels);
      by = math.max(by, math.min(0.0, minAfter - pixels));
    } else if (pixels - list.minScrollExtent <= topSlack) {
      by = 0;
    }
    return by;
  }

  /// The correction that keeps a list's content still on screen while the
  /// chrome changes by [step]: the top bar moves the viewport's top edge,
  /// and a viewport anchored part-way down ([RenderViewport.anchor], as
  /// ScrollablePositionedList anchors its list) moves its anchor with the
  /// viewport's height too.
  double _holdStill(double top, double anchor, double step) =>
      top * step - anchor * (top + _bottomFold) * step;

  /// A list that scrolls less than this never moves the chrome: there is
  /// nothing to make room for. The floor of [minRange].
  static const double minScrollRange = 160;

  /// A list that scrolls less than this never moves the chrome: at least
  /// [minScrollRange], and never less than the bars' own travel and a
  /// little more, so a list never runs out of room part-way through
  /// folding them.
  double get minRange =>
      math.max(minScrollRange, _topExtent + _bottomFold + 48);

  /// How far the reader's scroll (their drag, and the coast after it) has to
  /// run one way before the bars go that way: past a thumb's wobble, so a
  /// reader resting on the glass never pumps them. Counted afresh each time
  /// the scroll turns round.
  static const double listTravel = 10;

  /// How close to its top a list counts as at its top, where the bars are
  /// always home.
  static const double topSlack = 4;

  /// How long a list has to stay too short to scroll before the chrome comes
  /// back for it, so a list that empties for a moment (a skeleton swapped,
  /// a section hiding itself while it reloads) never flashes the bars.
  static const Duration shortGrace = Duration(milliseconds: 150);

  /// How much of the chrome is on screen: 1 shown, 0 gone.
  @override
  double get value {
    // A spring only approaches its end; parked a hair short, a bar would
    // still take taps and be announced. The ends are exact.
    final v = _motion.value;
    if (v <= 1e-3) return 0;
    if (v >= 1 - 1e-3) return 1;
    return v;
  }

  /// The top bar's height: what the list's viewport gains with it gone, and
  /// the top region of a list, where reading down leaves the bars shown.
  /// Reported by the [CollapsingChrome] at the top; 0 with no top bar.
  double get extent => _topExtent;
  double get _topExtent =>
      _barExtent <= 0 ? 0 : _barExtent + (_foldsInset ? _statusInset : 0);

  /// The top bar's own height, without the status bar's strip over it.
  double _barExtent = 0;

  /// The status bar's strip over the top bar ([CollapsingChrome.statusInset]).
  double _statusInset = 0;

  /// Whether the page lets the strip leave ([CollapsingChrome.foldsInset]).
  bool _mayFoldInset = true;

  /// Whether the strip leaves with the bar this time: decided as the reader
  /// starts down a list with the bars home, and kept until they are home
  /// again, so the strip never changes sides part-way.
  bool _foldsInset = false;

  /// The top bar's box, to tell what stands under it ([_meetsBar]).
  RenderBox? _bar;

  /// How far from the top bar's edge a list may start and still count as
  /// reaching it: a hairline (a filter line's slot), never a row.
  static const double _insetSlack = 8;

  /// Whether [box] starts right under the top bar, with nothing pinned
  /// between the two.
  bool _meetsBar(RenderObject? box) {
    final bar = _bar;
    if (bar == null || !bar.attached || !bar.hasSize) return false;
    if (box is! RenderBox || !box.attached || !box.hasSize) return false;
    final gap =
        box.localToGlobal(Offset.zero).dy -
        bar.localToGlobal(Offset(0, bar.size.height)).dy;
    return gap.abs() <= _insetSlack;
  }

  /// The strip's side is settled for the current scroll ([_decideInset]).
  bool _insetDecided = false;

  /// Settles, with the bars home, whether the strip leaves with them over
  /// [list]: once as a scroll starts down, and again when the bars have been
  /// away and back within it. Between the two nothing it reads moves, and a
  /// list that never hides the bars would ask on every step.
  void _decideInset(ScrollPosition? list) {
    if (value < 1 || _motion.isAnimating) {
      _insetDecided = false;
      return;
    }
    if (_insetDecided) return;
    _insetDecided = true;
    _foldsInset =
        _mayFoldInset &&
        _statusInset > 0 &&
        _live(list) &&
        _meetsBar(list!.context.notificationContext?.findRenderObject());
  }

  /// Gives the strip back when a row lands between the bar and [page]
  /// while they are away (a download's panel): it would stand under the
  /// clock. A region holding the bar itself (the home shell's) has no such
  /// row.
  void _checkInset(BuildContext page) {
    if (!_foldsInset || value > 0) return;
    final bar = _bar;
    if (bar == null || !bar.attached || !bar.hasSize) return;
    final region = page.findRenderObject();
    if (region is! RenderBox || !region.attached || !region.hasSize) return;
    final gap =
        region.localToGlobal(Offset.zero).dy -
        bar.localToGlobal(Offset(0, bar.size.height)).dy;
    if (gap <= _insetSlack) return;
    _whenOutOfFrame(() {
      if (!_foldsInset || value > 0) return;
      _foldsInset = false;
      notifyListeners();
    });
  }

  /// The bottom bar's height, reported by the [CollapsingChrome] at the
  /// bottom; 0 with no bottom bar. With no top bar, the bottom bar alone
  /// leaves with the list.
  double _bottomExtent = 0;

  /// What the bottom bar hands the list's viewport as it folds away: its
  /// height when it folds out of the layout, 0 when it slides over the
  /// content ([CollapsingChrome.overlay]) or reports nothing.
  double _bottomFold = 0;

  /// Where the chrome is headed: the value it rests at, or the one its
  /// spring is carrying it to. A region asks for a side only when it is not
  /// already headed there, so a finger holding still never restarts the
  /// spring.
  double _aim = 1;

  /// The bars' height: 0 with no bar to move.
  double get _travel => _topExtent > 0 ? _topExtent : _bottomExtent;

  /// Off, the chrome stays shown and no scroll moves it (a screen reader is
  /// navigating, a search field has the keyboard, a page has nothing to
  /// read).
  bool get enabled => _enabled;
  bool _enabled = true;
  set enabled(bool value) {
    if (_enabled == value) return;
    _enabled = value;
    // Set from a build: the chrome comes back after it, never during it.
    if (!value) {
      SchedulerBinding.instance.addPostFrameCallback((_) {
        if (!_enabled && !_disposed) show(animate: false);
      });
    }
  }

  bool _disposed = false;

  /// Held, the chrome stays shown whatever the region allows: a field on
  /// the bar has the keyboard. Set by the page that owns the field.
  ///
  /// A [ScrollChromeRegion] also holds the chrome by itself while any text
  /// field inside it has focus, so a page needs this only for a field that
  /// sits outside its region.
  bool get held => _held;
  bool _held = false;
  set held(bool value) {
    if (_held == value) return;
    _held = value;
    if (value) _showAfterFrame();
  }

  /// A text field inside the region has focus (see [ScrollChromeRegion]):
  /// the keyboard is up, and the chrome holds still while it is.
  bool _typing = false;
  void _setTyping(bool value) {
    if (_typing == value || _disposed) return;
    _typing = value;
    if (value) _showAfterFrame();
  }

  /// Held by the page ([held]) or by a focused field in the region.
  bool get _holding => _held || _typing;

  void _showAfterFrame() {
    SchedulerBinding.instance.addPostFrameCallback((_) {
      if (_holding && !_disposed) show();
    });
  }

  /// The region pages rather than scrolls (see [ScrollChromeRegion.paged]).
  bool _paged = false;

  bool _quickRevealOnly = false;
  static const _revealWindow = Duration(milliseconds: 100);
  static const double _revealDistance = 90;
  final _upwardSamples = Queue<({Duration time, double distance})>();

  /// In a paged region, the page the pager stood on at the last
  /// notification, rounded the way [PageView] reports its page.
  int? _page;

  /// In a paged region, the page the current scroll started on.
  int _fromPage = 0;

  /// In a paged region, the furthest the current scroll has gone on and
  /// back since it last turned round, in pixels from the first page.
  double _peak = 0;
  double _trough = 0;

  /// In a paged region, the way the reader is heading: 1 on, -1 back, 0 not
  /// decided yet. Decided only by real travel ([pagedTurn]), so a finger
  /// wobbling in place never flips it.
  int _heading = 0;

  /// How far a reader paging through a paged region has to move one way
  /// before it counts as heading that way: past a finger's wobble, well
  /// short of a page.
  static const double pagedTurn = 32;

  /// How far into the next page (or the one before) a paged region's
  /// scroll has to come before the chrome treats the page as turned: past
  /// the halfway line [PageView] counts by, so a finger held on that line
  /// never flips the chrome back and forth.
  static const double pagedCommit = 0.6;

  /// Settles snap instead of springing.
  bool reduceMotion = false;

  /// The reader's scroll speed at or under which the chrome takes its
  /// gentlest spring, in logical pixels a second: a slow, deliberate drag.
  static const double gentleSpeed = 200;

  /// The reader's scroll speed at or over which the chrome takes its
  /// quickest spring: a flick.
  static const double briskSpeed = 2800;

  /// The spring's settle for a slow drag ([gentleSpeed] or slower).
  static const Duration gentleSettle = Duration(milliseconds: 420);

  /// The spring's settle for a flick ([briskSpeed] or faster).
  static const Duration briskSettle = Duration(milliseconds: 180);

  /// The distance a reader's speed is measured against when it is handed
  /// to the spring: about what the chrome travels (a root's top bar, the
  /// dock's slide past the screen's edge). A taller top bar measures by its
  /// own height.
  static const double momentumReach = 96;

  /// The share of the spring's own pace a reader's momentum may start it
  /// at: the spring is critically damped, and a start at or past its pace
  /// would carry the bars past where they rest.
  static const double _momentumCap = 0.9;

  /// The settle of the spring for a reader's scroll at [speed] (logical
  /// pixels a second): [gentleSettle] at [gentleSpeed] and under,
  /// [briskSettle] at [briskSpeed] and over, and between them quickening
  /// early (by the square root of the way), so a brisk scroll already feels
  /// brisk. A speed of 0 (not known: the app's own move) settles on
  /// [scrollChromeMotion].
  static Duration settleForSpeed(double speed) {
    if (!(speed > 0)) return scrollChromeMotion.duration;
    final way = ((speed - gentleSpeed) / (briskSpeed - gentleSpeed)).clamp(
      0.0,
      1.0,
    );
    final gentle = gentleSettle.inMicroseconds;
    final brisk = briskSettle.inMicroseconds;
    return Duration(
      microseconds: (gentle + (brisk - gentle) * math.sqrt(way)).round(),
    );
  }

  /// The spring for a reader's scroll at [speed] ([settleForSpeed]).
  static CupertinoMotion motionForSpeed(double speed) =>
      CupertinoMotion.smooth(duration: settleForSpeed(speed), snapToEnd: true);

  /// The settle of the spring the chrome is on now (or last moved on).
  Duration _tuned = scrollChromeMotion.duration;

  /// Springs to [target] on a spring of [settle], starting at [velocity], or
  /// at the spring's own when it is null.
  ///
  /// A spring in flight is redirected once: motor restarts it whenever its
  /// motion is set, so it is stopped (its velocity in hand) before that.
  void _springTo(double target, Duration settle, {double? velocity}) {
    var from = velocity;
    if (settle != _tuned) {
      _tuned = settle;
      if (_motion.isAnimating) {
        from ??= _motion.velocity;
        _motion.stop(canceled: true);
      }
      _motion.motion = settle == scrollChromeMotion.duration
          ? scrollChromeMotion
          : CupertinoMotion.smooth(duration: settle, snapToEnd: true);
    }
    _motion.animateTo(target, withVelocity: from);
  }

  /// The velocity, in [value] a second toward [target], a reader's scroll
  /// at [speed] starts the spring with: their own pace over the chrome's
  /// travel ([momentumReach]), capped short of the spring's own pace for
  /// [settle] ([_momentumCap]) so the bars never run past where they rest.
  double _momentum(double speed, double target, Duration settle) {
    final seconds = settle.inMicroseconds / Duration.microsecondsPerSecond;
    final pace = 2 * math.pi / seconds;
    final reach = math.max(momentumReach, _travel);
    final v = math.min(speed / reach, _momentumCap * pace);
    return target >= value ? v : -v;
  }

  /// A spring in flight toward where the reader is heading quickens when
  /// the reader does (a drag that turns into a flick, the coast after it),
  /// never slows: the bars keep up with them. The quicker spring takes over
  /// at the spring's next step ([_onMotion]), never from a pointer event
  /// between frames, where restarting the spring would hold it a frame.
  void _quicken(double speed) {
    if (!(speed > 0) || !_motion.isAnimating) return;
    final settle = settleForSpeed(speed);
    final from = _quicker ?? _tuned;
    if (from - settle >= _quickenStep) {
      _quicker = settle;
      _quickerSpeed = speed;
    }
  }

  /// A quicker settle waiting for the spring's next step ([_quicken]), and
  /// the reader's speed that asked for it.
  Duration? _quicker;
  double _quickerSpeed = 0;

  /// How much quicker a spring in flight must get before it is redirected.
  static const Duration _quickenStep = Duration(milliseconds: 20);

  /// The reader's scroll speed, in logical pixels a second, smoothed over
  /// its last few steps (their drag, or the coast after it). 0 until a
  /// scroll has moved over time.
  double get speed => _speed;
  double _speed = 0;

  /// When [_speed] was last measured, on [_speedByPointer]'s clock.
  Duration? _speedAt;

  /// Whether [_speedAt] is a pointer's own time stamp (a finger) rather
  /// than a frame's (a coast).
  bool _speedByPointer = false;

  /// Travel run at the instant of [_speedAt] (steps landing together).
  double _speedRun = 0;

  /// How quickly the smoothed speed follows the latest step: a step this
  /// long carries about two thirds of the way.
  static const double _speedWindow = 0.04;

  /// Starts measuring a new scroll's speed.
  void _resetSpeed() {
    _speed = 0;
    _speedAt = null;
    _speedRun = 0;
  }

  /// Runs [delta] of the reader's travel into [_speed]. A finger's steps
  /// are timed by its own pointer events ([pointerTime]), a coast's by the
  /// frames that move it; the switch from one to the other (the finger
  /// letting go) keeps the speed and restarts the timing.
  void _noteSpeed(double delta, Duration? pointerTime) {
    final byPointer = pointerTime != null;
    final now =
        pointerTime ?? SchedulerBinding.instance.currentSystemFrameTimeStamp;
    final last = _speedAt;
    if (last == null || byPointer != _speedByPointer) {
      _speedAt = now;
      _speedByPointer = byPointer;
      _speedRun = 0;
      return;
    }
    final dt = (now - last).inMicroseconds / Duration.microsecondsPerSecond;
    if (dt <= 0) {
      // Steps landing at the same instant are one step.
      _speedRun += delta.abs();
      return;
    }
    final instant = (_speedRun + delta.abs()) / dt;
    _speedRun = 0;
    _speedAt = now;
    if (dt >= 0.1 || _speed == 0) {
      // A first step, or one after a pause: it is the speed.
      _speed = instant;
      return;
    }
    _speed += (instant - _speed) * (1 - math.exp(-dt / _speedWindow));
  }

  void _reportExtent(
    VerticalDirection edge,
    double height, {
    required bool folds,
  }) {
    if (edge == VerticalDirection.up) {
      final was = _barExtent;
      _barExtent = height;
      // A bar arriving (or one withdrawn) is not a resize.
      if (folds && was > 0 && height > 0) _holdThroughResize(height - was);
    } else {
      _bottomExtent = height;
      _bottomFold = folds ? height : 0;
    }
  }

  /// The top bar's height changed by [delta] (a row growing in under the
  /// title, a header swapped for another) while it is part-way out. What
  /// shows of it changes by [value] of that, which would push the list's
  /// content by as much under the reader's finger: the list being scrolled
  /// (or carried by a spring) is moved with it, so the content holds still.
  ///
  /// Run from the bar's own layout, which comes before the list's in the
  /// frame, like [_flushCarry]. Shown, the bar's growth is the page's own
  /// layout and moves the content as any header would; gone, nothing of it
  /// shows.
  void _holdThroughResize(double delta) {
    final v = value;
    if (delta.abs() < 0.5 || v <= 0 || v >= 1) return;
    final list = _moving ?? _carried;
    if (!_live(list) || !list!.hasContentDimensions) return;
    final pixels = list.pixels;
    // A list in its bounce is left to its physics.
    if (pixels < list.minScrollExtent - 0.5 ||
        pixels > list.maxScrollExtent + 0.5) {
      return;
    }
    final shown = v * delta;
    // The viewport's top moves by what shows; an anchored viewport's anchor
    // moves with its height too ([_holdStill]).
    var by = shown * (1 - _anchorOf(list));
    // Never out of the range the list is about to have: growing, the bar
    // takes viewport (more room at the end); shrinking, it gives some.
    by = math.max(by, list.minScrollExtent - pixels);
    by = math.min(by, list.maxScrollExtent + math.max(0.0, shown) - pixels);
    if (by.abs() < 0.01) return;
    list.correctBy(by);
    _see(list);
  }

  void _setNow(double value) {
    final next = value.clamp(0.0, 1.0);
    _aim = next;
    // A finger (or the app) takes over from a spring carrying the list.
    _carried = null;
    _pendingStep = 0;
    _quicker = null;
    if (_motion.isAnimating) _motion.stop(canceled: true);
    if ((_motion.value - next).abs() < 1e-6) return;
    // Notifies through the listener in the constructor.
    _motion.value = next;
  }

  /// Springs the chrome to [target] (motor). With [carry], each spring step
  /// that moves the top bar is given back to that list (see [_carried]).
  ///
  /// [speed] is the reader's scroll speed that asked for the move (logical
  /// pixels a second): it picks the spring ([motionForSpeed]) and starts it
  /// with the scroll's momentum ([_momentum]). 0, the app's own move,
  /// settles on [scrollChromeMotion] from wherever the chrome is going.
  void _settleTo(double target, {ScrollPosition? carry, double speed = 0}) {
    if (reduceMotion) {
      final from = value;
      _setNow(target);
      // No spring to carry the list: give it the whole step at once.
      if (carry != null && carry.hasPixels) _give(carry, target - from);
      return;
    }
    if ((value - target).abs() < 1e-3 && !_motion.isAnimating) {
      _setNow(target);
      return;
    }
    _aim = target;
    // Steps the spring has not yet given back belong to the list it was
    // carrying, never to another.
    if (!identical(carry, _carried)) _pendingStep = 0;
    _carried = carry;
    _quicker = null;
    final settle = settleForSpeed(speed);
    _springTo(
      target,
      settle,
      velocity: speed > 0 ? _momentum(speed, target, settle) : null,
    );
  }

  /// Springs the chrome to [target] unless it is already there or on its
  /// way: what a region asks for, frame after frame, as the reader scrolls
  /// or pages. Sending it away waits on [enabled] and [held] like [hide].
  /// On its way already, it quickens to the reader's [speed] ([_quicken]).
  void _headFor(double target, {double speed = 0}) {
    if (target < 1 && (!_enabled || _holding)) return;
    if (_aim == target && (_motion.isAnimating || value == target)) {
      _quicken(speed);
      return;
    }
    _settleTo(target, speed: speed);
  }

  /// Brings the chrome back (a tab switch, a scroll to the top).
  void show({bool animate = true}) => animate ? _settleTo(1) : _setNow(1);

  /// Brings the chrome back at once and stops the reader's coast where it
  /// is, as a finger set on the list would: what a link or a push asks of
  /// the screen it lands on or opens a page over. A coast left running
  /// pauses under that page (a covered route's tickers are muted) and runs
  /// on when the page closes: the list moves on under the reader and,
  /// reading down, sends the bars away again. The list's offset is kept (a
  /// coast caught in its end bounce is put back at that end).
  void showAndHold() {
    final list = _moving;
    // The reader's own scroll, still moving: their coast (a coast whose
    // first step has not come yet still reads as the finger's).
    final readerScroll = _mover == _Mover.fling || _mover == _Mover.finger;
    if (readerScroll &&
        _live(list) &&
        list!.hasContentDimensions &&
        list.isScrollingNotifier.value) {
      list.jumpTo(
        list.pixels.clamp(list.minScrollExtent, list.maxScrollExtent),
      );
    }
    show(animate: false);
  }

  /// Sends the chrome away.
  void hide({bool animate = true}) {
    if (!_enabled || _holding) return;
    animate ? _settleTo(0) : _setNow(0);
  }

  /// Springs the chrome to [target] over [list], the one the reader scrolls,
  /// carrying that list with it, unless it is already there or on its way:
  /// asked frame after frame as the reader scrolls, it never restarts the
  /// spring, only quickens it as the reader speeds up ([_quicken]). The
  /// spring and its start follow the reader's own speed ([speed]).
  void _settleOver(ScrollPosition? list, double target) {
    if (target < 1 && (!_enabled || _holding)) return;
    final speed = _mover == _Mover.app ? 0.0 : _speed;
    if (_aim == target && (_motion.isAnimating || value == target)) {
      _quicken(speed);
      return;
    }
    _settleTo(target, carry: list, speed: speed);
  }

  bool _movable(ScrollMetrics metrics) {
    if (!_enabled || _holding || _travel <= 0) return false;
    if (metrics.axis != Axis.vertical) return false;
    if (axisDirectionIsReversed(metrics.axisDirection)) return false;
    if (!metrics.hasContentDimensions) return false;
    // The range as it would be with the chrome shown: hiding the bars grew
    // the viewport by what they gave up (the top bar above the list, the
    // bottom bar under it), which shrank the range by as much. Counting both
    // keeps the answer the same all the way through a hide, so the bars
    // never stop part-way.
    final range =
        metrics.maxScrollExtent -
        metrics.minScrollExtent +
        (1 - value) * (_topExtent + _bottomFold);
    return range >= minRange;
  }

  /// What is moving the list in the current scroll.
  _Mover _mover = _Mover.none;

  /// The list the current scroll is on.
  ScrollPosition? _moving;

  /// The way the reader's scroll is running: 1 down the list, -1 back up, 0
  /// not yet. Every scroll starts at 0.
  int _runWay = 0;

  /// How far the reader's scroll has run [_runWay] since it last turned.
  double _run = 0;

  /// The current scroll's coast has been past an end: the rest of it is the
  /// list's rubber band (or its fling restarted from inside the bounce, by
  /// a page landing or the bars resizing the list), not the reader heading
  /// anywhere, unless the reader's finger sent it up ([_fingerWay]).
  bool _bounced = false;

  /// The way the reader's finger is heading in the current scroll, past an
  /// end included: 1 down the list, -1 back up, 0 not yet. Set by its first
  /// move, turned only by [listTravel] of travel the other way, so a wobble
  /// at the let-go never turns it. Tells a flick up out of the end bounce
  /// (the reader heading up) from the bounce's own rebound.
  int _fingerWay = 0;

  /// How far the finger has come back against [_fingerWay] since it last
  /// went that way.
  double _fingerBack = 0;

  /// How far the app has moved the list in the current scroll no finger
  /// started.
  double _appTravel = 0;

  /// Per list: where the chrome last saw it (or put it). A list whose
  /// metrics arrive somewhere else was moved without a scroll (a settle,
  /// a correction); one with none here is new.
  final Expando<double> _seen = Expando<double>('scrollChromeSeen');

  /// The pending check that a list too short to scroll is still too short
  /// ([shortGrace]) before the chrome comes back for it.
  Timer? _shortTimer;
  ScrollPosition? _shortList;

  void _see(ScrollPosition? list) {
    if (list != null && list.hasPixels) _seen[list] = list.pixels;
  }

  /// Nothing is moving the chrome or the list it reads: no finger, no
  /// fling, no app scroll, no spring.
  bool _isIdle() {
    if (_mover != _Mover.none && !_live(_moving)) {
      // The list went away mid-scroll (its page was rebuilt): the scroll
      // ended with it.
      _mover = _Mover.none;
      _moving = null;
    }
    return _mover == _Mover.none && !_motion.isAnimating;
  }

  /// The list's size changed without a scroll (it was filtered, a page
  /// loaded or went away, it was rebuilt or put back at its top).
  ///
  /// * A new list, or one the app moved to its top without scrolling it,
  ///   brings the chrome back: at the top the bars are home.
  /// * One that can no longer scroll enough to need the room brings the
  ///   chrome back once it has stayed that way for [shortGrace]: with
  ///   nothing to scroll, the reader could never bring it back by scrolling
  ///   up; a list that empties for a moment never flashes the bars.
  bool handleMetrics(ScrollMetricsNotification notification) {
    final metrics = notification.metrics;
    if (metrics.axis != Axis.vertical ||
        axisDirectionIsReversed(metrics.axisDirection)) {
      return false;
    }
    if (_paged) {
      // A pager with a single page has nowhere to page back from.
      if (value < 1 &&
          metrics.hasContentDimensions &&
          metrics.maxScrollExtent - metrics.minScrollExtent < 1) {
        SchedulerBinding.instance.addPostFrameCallback((_) {
          if (!_disposed && value < 1) show();
        });
      }
      return false;
    }
    final list = _positionOf(notification);
    if (list == null) return false;
    final seen = _seen[list];
    if (value >= 1 ||
        _holding ||
        !_enabled ||
        !metrics.hasContentDimensions ||
        !metrics.hasPixels) {
      _see(list);
      return false;
    }
    if (!_movable(metrics)) {
      // Where it was seen is kept: a list that comes back long at its top
      // was still put there without a scroll.
      _checkShortSoon(list);
      return false;
    }
    final top = metrics.minScrollExtent + 0.5;
    if (metrics.pixels <= top && (seen == null || seen > top)) {
      // Put at its top without a scroll, or new. While something is still
      // moving, the next metrics look again.
      if (_isIdle()) {
        _see(list);
        _whenOutOfFrame(show);
      }
      return false;
    }
    _see(list);
    return false;
  }

  void _checkShortSoon(ScrollPosition? list) {
    if (list == null) return;
    _shortList = list;
    _shortTimer ??= Timer(shortGrace, _checkShort);
  }

  void _checkShort() {
    _shortTimer = null;
    final list = _shortList;
    if (_disposed || list == null) return;
    if (value >= 1 ||
        _holding ||
        !_enabled ||
        !_live(list) ||
        !list.hasContentDimensions ||
        _movable(list)) {
      _shortList = null;
      return;
    }
    if (!_isIdle()) {
      // The reader (or the app) is still moving it: look again after.
      _shortTimer = Timer(shortGrace, _checkShort);
      return;
    }
    _shortList = null;
    show();
  }

  /// Runs [action] now, or after the frame when called from inside one
  /// (a build or a layout must never start the bars moving).
  void _whenOutOfFrame(VoidCallback action) {
    final phase = SchedulerBinding.instance.schedulerPhase;
    if (phase == SchedulerPhase.persistentCallbacks ||
        phase == SchedulerPhase.midFrameMicrotasks) {
      SchedulerBinding.instance.addPostFrameCallback((_) {
        if (!_disposed) action();
      });
      SchedulerBinding.instance.scheduleFrame();
      return;
    }
    action();
  }

  /// Reads one scroll notification. Returns false so it keeps bubbling.
  bool handle(ScrollNotification notification) {
    final metrics = notification.metrics;
    if (metrics.axis != Axis.vertical ||
        axisDirectionIsReversed(metrics.axisDirection)) {
      return false;
    }
    if (_paged) {
      _onPage(notification);
      return false;
    }
    final list = _positionOf(notification);
    switch (notification) {
      case ScrollStartNotification(:final dragDetails):
        _begin(dragDetails != null ? _Mover.finger : _Mover.app, list);
        // The finger's first step is timed from where the drag began.
        final began = dragDetails?.sourceTimeStamp;
        if (began != null) _noteSpeed(0, began);
      case ScrollUpdateNotification():
        _onUpdate(notification, metrics, list);
      case OverscrollNotification():
        _onOverscroll(notification, metrics, list);
      case ScrollEndNotification():
        _end(list, metrics);
      case UserScrollNotification(direction: ScrollDirection.idle):
        _end(list, metrics);
      default:
        break;
    }
    _see(list);
    return false;
  }

  void _begin(_Mover mover, ScrollPosition? list) {
    _mover = mover;
    _moving = list;
    _runWay = 0;
    _run = 0;
    _upwardSamples.clear();
    _bounced = false;
    _fingerWay = 0;
    _fingerBack = 0;
    _appTravel = 0;
    _insetDecided = false;
    _resetSpeed();
  }

  /// Runs [d] of the finger's own travel (positive down the list) into
  /// [_fingerWay].
  void _noteFinger(double d) {
    if (d.abs() < _noise) return;
    final way = d > 0 ? 1 : -1;
    if (_fingerWay == 0 || way == _fingerWay) {
      _fingerWay = way;
      _fingerBack = 0;
      return;
    }
    _fingerBack += d.abs();
    if (_fingerBack >= listTravel) {
      _fingerWay = way;
      _fingerBack = 0;
    }
  }

  /// Notes who moves the list this step: a finger on it, or the coast it
  /// left behind. Returns whether the step is the reader's own.
  bool _byReader(bool finger, ScrollPosition? list) {
    if (finger) {
      if (_mover != _Mover.finger) _begin(_Mover.finger, list);
      return true;
    }
    // The finger has let go and the list coasts on: still the reader's.
    if (_mover == _Mover.finger) _mover = _Mover.fling;
    return _mover == _Mover.fling;
  }

  void _onUpdate(
    ScrollUpdateNotification notification,
    ScrollMetrics m,
    ScrollPosition? list,
  ) {
    final delta = notification.scrollDelta ?? 0;
    final finger = notification.dragDetails != null;
    if (!_byReader(finger, list)) {
      _appTravel += delta.abs();
      return;
    }
    if (!m.hasPixels || !m.hasContentDimensions) return;
    _noteSpeed(delta, notification.dragDetails?.sourceTimeStamp);
    if (finger) _noteFinger(delta);
    if (_atTop(m)) {
      // At the top, or pulled past it, the bars are home: a coast arriving
      // there brings them on its first arrival.
      _settleOver(list, 1);
      return;
    }
    // A coast's first step can be pure rounding (1e-13 either way): no
    // travel at all, never a turn.
    if (delta.abs() < _noise) return;
    final from = m.pixels - delta;
    final pastEnd = m.pixels > m.maxScrollExtent || from > m.maxScrollExtent;
    if (finger) {
      // Past the end, a push for more is the reader heading on; easing back
      // in the bounce is the list's rubber band.
      if (pastEnd && delta < 0) return;
    } else if (pastEnd || from < m.minScrollExtent) {
      // A coast past an end is in its bounce.
      _bounced = true;
      return;
    } else if (_bounced && !(delta < 0 && _fingerWay < 0)) {
      // Back in the content after a bounce: the bounce settling, or its
      // rebound restarted there (a page landing, the bars resizing the
      // list). Unless the reader's finger sent the coast up: a flick up
      // out of the end bounce is the reader heading up.
      return;
    }
    _track(list, m, delta);
  }

  /// The list pushed against an end it does not bounce at: by a finger, or
  /// by its coast.
  void _onOverscroll(
    OverscrollNotification notification,
    ScrollMetrics m,
    ScrollPosition? list,
  ) {
    final finger = notification.dragDetails != null;
    if (!_byReader(finger, list)) return;
    final overscroll = notification.overscroll;
    _noteSpeed(overscroll, notification.dragDetails?.sourceTimeStamp);
    if (finger) _noteFinger(overscroll);
    if (overscroll < 0) {
      // Against the top: home.
      _settleOver(list, 1);
    } else if (overscroll > 0) {
      // Against the end: a finger pushing for more heads on; a coast
      // stopping there is its bounce.
      if (finger) {
        _track(list, m, overscroll);
      } else {
        _bounced = true;
      }
    }
  }

  /// Less travel than this in a step is rounding, not movement.
  static const double _noise = 1e-6;

  /// Whether [m] is at its top (within [topSlack]) or pulled past it.
  static bool _atTop(ScrollMetrics m) =>
      m.pixels <= m.minScrollExtent + topSlack;

  /// Require sustained travel under the finger. A single speed spike or
  /// the coast after a short drag cannot reveal the bars. A rolling window
  /// lets a slow drag turn into a fast one without lifting the finger.
  bool _quickReturn() {
    if (_mover != _Mover.finger) return false;
    final now = _speedAt!;
    while (_upwardSamples.isNotEmpty &&
        now - _upwardSamples.first.time > _revealWindow) {
      _upwardSamples.removeFirst();
    }
    _upwardSamples.addLast((time: now, distance: _run));
    return _run - _upwardSamples.first.distance >= _revealDistance;
  }

  /// Runs [d] of the reader's travel (positive down the list) and, once
  /// it has run [listTravel] one way, springs the bars that way: back when
  /// heading up; away when heading down, if the list can take them away and
  /// is past its top region (the top bar's height and a turn's travel, so
  /// the list it carries is never put back at its top, where the bars would
  /// be home again, and a reader turning straight back never finds the
  /// content sliding under the returning bar).
  void _track(ScrollPosition? list, ScrollMetrics m, double d) {
    final way = d > 0 ? 1 : -1;
    if (way != _runWay) {
      _runWay = way;
      _run = 0;
      _upwardSamples.clear();
    }
    _run += d.abs();
    if (way < 0 && _quickRevealOnly && _aim == 0 && !_quickReturn()) return;
    if (_run < listTravel) return;
    if (way < 0) {
      _settleOver(list, 1);
      return;
    }
    _decideInset(list);
    if (_movable(m) &&
        m.pixels - m.minScrollExtent > _topExtent + 2 * topSlack + listTravel) {
      _settleOver(list, 0);
    }
  }

  /// A scroll ended: the finger let go without a fling, a coast came to
  /// rest, or the app's own scroll is done.
  void _end(ScrollPosition? list, ScrollMetrics m) {
    final mover = _mover;
    _mover = _Mover.none;
    _moving = null;
    switch (mover) {
      case _Mover.finger:
      case _Mover.fling:
        // The reader came to rest at the top: home.
        if (m.hasPixels && m.hasContentDimensions && _atTop(m)) {
          _settleOver(list, 1);
        }
      case _Mover.app:
        // The app's own scroll: home when it ends at the top, or when it
        // has carried the reader a screen or more. Its small moves (keeping
        // a field in view, holding the reader's place as rows arrive, an
        // edit grid scrolling under a lifted card) never move the bars.
        if (value < 1 &&
            m.hasPixels &&
            m.hasContentDimensions &&
            (m.pixels <= m.minScrollExtent + 0.5 ||
                (m.hasViewportDimension &&
                    _appTravel >= m.viewportDimension))) {
          show();
        }
      case _Mover.none:
        break;
    }
    // Never left part-way.
    final v = value;
    if (v > 0 && v < 1 && !_motion.isAnimating) {
      _settleOver(list, v >= 0.5 ? 1 : 0);
    }
  }

  /// A paged region ([ScrollChromeRegion.paged]): the chrome follows the
  /// reader's direction of travel and never takes any of the drag (paging
  /// stays exact). Both ways settle on [scrollChromeMotion].
  ///
  /// * On: once the reader's scroll is heading on and has come
  ///   [pagedCommit] of the way into the next page, the page has turned and
  ///   the chrome goes. A swipe that gives up before then and springs back
  ///   leaves it where it was.
  /// * Back: the moment the reader's finger has travelled [pagedTurn] back,
  ///   the chrome comes back, wherever the page then settles (the reader
  ///   who only wanted the bars lets the post spring back under them). So
  ///   does a fling that carries the scroll [pagedCommit] into the page
  ///   before, the first page, and a pull at the top.
  /// * The way is decided by travel, never by a line: a finger wobbling on
  ///   the halfway mark, or on the commit line, moves nothing.
  ///
  /// Only the reader's own paging sends it away: the app turning a page on
  /// its own (an autoplay advancing) leaves it be, and the app going back
  /// shows it.
  void _onPage(ScrollNotification notification) {
    // The pager itself, not a scroll inside one of its pages.
    if (notification.depth != 0) return;
    final m = notification.metrics;
    if (!m.hasContentDimensions || !m.hasPixels || !m.hasViewportDimension) {
      return;
    }
    final viewport = m.viewportDimension;
    if (viewport <= 0) return;
    // How far from the first page, held to the pages: a bounce past either
    // end is the pager's rubber band, not travel.
    final at =
        m.pixels.clamp(m.minScrollExtent, m.maxScrollExtent) -
        m.minScrollExtent;
    final page = (at / viewport).round();

    switch (notification) {
      case ScrollStartNotification(:final dragDetails):
        _fromDrag = dragDetails != null;
        _page = page;
        _fromPage = page;
        _peak = at;
        _trough = at;
        _heading = 0;
        _resetSpeed();
        final began = dragDetails?.sourceTimeStamp;
        if (began != null) _noteSpeed(0, began);
      case OverscrollNotification(:final overscroll, :final dragDetails):
        // A pull at the first page (its refresh) is at home already.
        if (overscroll < 0) {
          _noteSpeed(overscroll, dragDetails?.sourceTimeStamp);
          _headFor(1, speed: _fromDrag ? _speed : 0);
        }
      case ScrollEndNotification():
        // Settled on the first page, or on a page before the one the scroll
        // started on: home.
        if (page == 0 || page < _fromPage) _headFor(1);
        _fromDrag = false;
        _heading = 0;
        _page = page;
        _fromPage = page;
      case ScrollUpdateNotification(:final dragDetails, :final scrollDelta):
        if (dragDetails != null) _fromDrag = true;
        if (!_fromDrag) {
          // The app turning pages: back, or onto the first page, shows.
          final was = _page ?? page;
          _page = page;
          if (page < was || page == 0) _headFor(1);
          return;
        }
        _page = page;
        _noteSpeed(scrollDelta ?? 0, dragDetails?.sourceTimeStamp);
        _follow(at, viewport, finger: dragDetails != null);
      default:
        break;
    }
  }

  /// In a paged region, the current scroll began with a finger on the
  /// pager: updates with no finger after it are its fling.
  bool _fromDrag = false;

  /// One step of the reader's paging (their drag, or the fling after it),
  /// [at] pixels from the first page. See [_onPage].
  void _follow(double at, double viewport, {required bool finger}) {
    if (at > _peak) _peak = at;
    if (at < _trough) _trough = at;
    // The scroll has carried the page before this one in: turned back.
    final turnedBack = at <= (_fromPage - pagedCommit) * viewport;
    if (_heading <= 0 && at - _trough >= pagedTurn) {
      _heading = 1;
      _peak = at;
    } else if (_heading >= 0 &&
        _peak - at >= pagedTurn &&
        // A page springing back from a swipe that gave up is not the
        // reader heading back; their finger, or a fling into the page
        // before, is.
        (finger || turnedBack)) {
      _heading = -1;
      _trough = at;
    }
    if (_heading < 0 || turnedBack) {
      _headFor(1, speed: _speed);
    } else if (_heading > 0 && at >= (_fromPage + pagedCommit) * viewport) {
      // On, and into the next page far enough that the page has turned.
      _headFor(0, speed: _speed);
    }
  }

  static ScrollPosition? _positionOf(Notification notification) {
    final BuildContext? context = switch (notification) {
      ScrollNotification(:final context) => context,
      ScrollMetricsNotification(:final context) => context,
      _ => null,
    };
    return context?.findAncestorStateOfType<ScrollableState>()?.position;
  }

  /// The viewport each list scrolls in, once found ([_anchorOf]).
  static final Expando<RenderObject> _viewports = Expando<RenderObject>(
    'scrollChromeViewport',
  );

  /// Whether [list] still belongs to a mounted scrollable.
  static bool _live(ScrollPosition? list) =>
      list != null &&
      list.hasPixels &&
      list.context.notificationContext != null;

  /// Where [list]'s viewport anchors its scroll offset, as a share of its
  /// height from the top: 0 for every ordinary list, the item alignment for
  /// a ScrollablePositionedList. Found by walking down from the scrollable
  /// to its viewport (a handful of single-child boxes), which is kept per
  /// list: a spring asks on each of its steps. The anchor itself is read
  /// afresh, because a jump moves it.
  static double _anchorOf(ScrollPosition list) {
    final known = _viewports[list];
    if (known != null && known.attached) {
      return known is RenderViewport ? known.anchor : 0;
    }
    final context = list.context.notificationContext;
    if (context == null) return 0;
    // A list taken out of the tree earlier in this frame (its page rebuilt
    // while a spring still carries it) is still reachable until the frame
    // ends, and has no render object to ask.
    var active = true;
    assert(() {
      active = context is! Element || context.debugIsActive;
      return true;
    }());
    if (!active) return 0;
    RenderObject? node = context.findRenderObject();
    for (var depth = 0; node != null && depth < 16; depth++) {
      if (node is RenderAbstractViewport) {
        _viewports[list] = node;
        return node is RenderViewport ? node.anchor : 0;
      }
      RenderObject? only;
      var children = 0;
      node.visitChildren((child) {
        children++;
        only = child;
      });
      if (children != 1) return 0;
      node = only;
    }
    return 0;
  }

  @override
  void dispose() {
    _disposed = true;
    _carried = null;
    _pendingStep = 0;
    _shortTimer?.cancel();
    _shortTimer = null;
    _shortList = null;
    _moving = null;
    _motion
      ..removeListener(_onMotion)
      ..dispose();
    super.dispose();
  }
}

/// What is moving a list in the current scroll ([ScrollChromeController]).
enum _Mover {
  /// No scroll is under way.
  none,

  /// A finger is on the list.
  finger,

  /// The finger has let go and the list coasts on: a fling, or the list
  /// springing back from past an end. Still the reader's scroll.
  fling,

  /// The app, with no finger: a jump, a restore, an animated scroll.
  app,
}

/// A [ScrollChromeController] owned by a hook widget.
ScrollChromeController useScrollChromeController() {
  final vsync = useSingleTickerProvider();
  final controller = useMemoized(() => ScrollChromeController(vsync: vsync));
  useEffect(() => controller.dispose, [controller]);
  return controller;
}

/// The spring every piece of scroll chrome settles on: critically damped,
/// so a bar never overshoots into the content it uncovers.
const CupertinoMotion scrollChromeMotion = CupertinoMotion.smooth(
  duration: Duration(milliseconds: 260),
  snapToEnd: true,
);

/// Provides a [ScrollChromeController] to the subtree, so a screen's pages
/// can reach the chrome they scroll under.
class ScrollChromeScope extends InheritedWidget {
  const ScrollChromeScope({
    super.key,
    required this.controller,
    required super.child,
  });

  final ScrollChromeController controller;

  static ScrollChromeController? maybeOf(BuildContext context) =>
      context.getInheritedWidgetOfExactType<ScrollChromeScope>()?.controller;

  @override
  bool updateShouldNotify(ScrollChromeScope oldWidget) =>
      controller != oldWidget.controller;
}

/// The scrolling content under a screen's chrome. Every vertical list in
/// [child] drives the chrome by the way the reader scrolls it: their drags
/// and the coasts after them. Horizontal scrolls (a page swipe, a carousel)
/// never move it, and nor does a vertical list nested inside another one
/// (a list inside a card, a page's own scroll inside a pager): only the
/// outermost vertical list in the region reads as the page.
///
/// While a text field inside the region has focus the keyboard is up, and
/// the chrome holds still, shown. With a screen reader the chrome stays
/// shown and nothing moves it; with reduced motion it still moves, snapping
/// where it would spring.
class ScrollChromeRegion extends StatefulWidget {
  const ScrollChromeRegion({
    super.key,
    required this.controller,
    required this.child,
    this.enabled = true,
    this.paged = false,
    this.quickRevealOnly = false,
  });

  final ScrollChromeController controller;
  final Widget child;

  /// Off, the chrome stays shown (search with the keyboard up, a page with
  /// nothing to scroll).
  final bool enabled;

  /// The region pages through whole screens (Feed) rather than scrolling a
  /// list: the chrome follows the direction of travel, leaving once the
  /// reader has paged on and coming back the moment they drag back, and
  /// never takes any of the drag. Content under it keeps its size: its
  /// pages are laid out clear of the bars, which slide over them.
  final bool paged;

  /// Keep hidden bars out of the way during slow upward reading. A quick
  /// scroll back or reaching the top of the list still reveals them.
  final bool quickRevealOnly;

  @override
  State<ScrollChromeRegion> createState() => _ScrollChromeRegionState();
}

class _ScrollChromeRegionState extends State<ScrollChromeRegion> {
  /// Per scrollable: whether it sits inside another vertical scrollable of
  /// this region. Worked out once per scrollable, on its first notification.
  Expando<bool> _nested = Expando<bool>('scrollChromeNested');

  @override
  void initState() {
    super.initState();
    FocusManager.instance.addListener(_onFocus);
  }

  @override
  void didUpdateWidget(ScrollChromeRegion oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.controller != widget.controller) {
      oldWidget.controller._setTyping(false);
      _nested = Expando<bool>('scrollChromeNested');
      _onFocus();
    }
  }

  @override
  void dispose() {
    FocusManager.instance.removeListener(_onFocus);
    widget.controller._setTyping(false);
    super.dispose();
  }

  /// A text field in this region took focus or let it go.
  void _onFocus() {
    if (!mounted) return;
    final focused = FocusManager.instance.primaryFocus?.context;
    final typing =
        focused != null &&
        focused.mounted &&
        focused.findAncestorStateOfType<EditableTextState>() != null &&
        _encloses(focused);
    widget.controller._setTyping(typing);
  }

  /// Whether [descendant] sits inside this region.
  bool _encloses(BuildContext descendant) {
    final region = context;
    var inside = false;
    descendant.visitAncestorElements((element) {
      if (element == region) {
        inside = true;
        return false;
      }
      return true;
    });
    return inside;
  }

  /// Whether the scrollable that sent a notification from [origin] is
  /// nested inside another vertical scrollable of this region.
  bool _isNested(BuildContext? origin) {
    final scrollable = origin?.findAncestorStateOfType<ScrollableState>();
    if (scrollable == null) return false;
    final known = _nested[scrollable];
    if (known != null) return known;
    final region = context;
    var nested = false;
    scrollable.context.visitAncestorElements((element) {
      if (element == region) return false;
      if (element is StatefulElement) {
        final state = element.state;
        if (state is ScrollableState &&
            axisDirectionToAxis(state.widget.axisDirection) == Axis.vertical) {
          nested = true;
          return false;
        }
      }
      return true;
    });
    _nested[scrollable] = nested;
    return nested;
  }

  @override
  Widget build(BuildContext context) {
    final reduceMotion = MediaQuery.disableAnimationsOf(context);
    final controller = widget.controller
      ..reduceMotion = reduceMotion
      .._paged = widget.paged
      .._quickRevealOnly = widget.quickRevealOnly
      // Reduced motion only drops the springs (the bars snap): on Android
      // it is on whenever the animator scale is 0, which many battery
      // savers set, and the bars must still step away there. A screen
      // reader keeps them shown.
      ..enabled = widget.enabled && !MediaQuery.accessibleNavigationOf(context);
    return ScrollChromeScope(
      controller: controller,
      child: NotificationListener<ScrollMetricsNotification>(
        onNotification: (notification) {
          if (_isNested(notification.context)) return false;
          controller._checkInset(context);
          return controller.handleMetrics(notification);
        },
        child: NotificationListener<ScrollNotification>(
          onNotification: (notification) =>
              !_isNested(notification.context) &&
              controller.handle(notification),
          child: widget.child,
        ),
      ),
    );
  }
}

/// A bar that folds out of the layout at its screen edge as the chrome
/// leaves, handing its height to the content beside it.
///
/// [edge] is the side it leaves through: a top bar slides up behind the
/// status bar, a bottom bar slides down past the home indicator. It is never
/// faded and never leaves the tree; fully gone, it is laid out but not
/// painted, and out of the semantics tree. A top bar's height is the travel
/// that takes the chrome out ([ScrollChromeController.extent]).
///
/// With [overlay] the bar keeps its place in the layout and only slides
/// away, clipped at its own edge: for a bar over content laid out to stay
/// clear of it (Feed's pages), which must never change size while the bar
/// moves. On screen the two look the same.
class CollapsingChrome extends StatelessWidget {
  const CollapsingChrome({
    super.key,
    required this.controller,
    required this.child,
    this.edge = VerticalDirection.up,
    this.overlay = false,
    this.reportsExtent = true,
    this.statusInset = 0,
    this.foldsInset = true,
  });

  final ScrollChromeController controller;
  final Widget child;
  final VerticalDirection edge;
  final bool overlay;

  /// Off, the bar's height never counts: it is not the chrome's travel, and
  /// no list makes room for it ([ScrollChromeController.minRange]). For an
  /// [overlay] bar over content that already keeps clear of it.
  ///
  /// A bar that moves itself with the chrome over content laid out to stay
  /// clear of it (the home dock, which slides past the screen's edge and
  /// fades) needs neither: it listens to the controller's
  /// [ScrollChromeController.value] itself and reports nothing.
  final bool reportsExtent;

  /// The strip kept over a top bar for the status bar. The bar starts under
  /// it, as under a [SizedBox] of this height, and at rest that is all it
  /// is. As the bar leaves over a list that starts right under it, the strip
  /// leaves too and the list reaches the top of the screen; with anything
  /// pinned between the two, or [foldsInset] off, the strip stays and the
  /// bar folds up to it.
  final double statusInset;

  /// Off, the strip always stays: for a list that pins something of its own
  /// to its top (group headers, a line that must stay readable), which would
  /// come to stand under the clock.
  final bool foldsInset;

  /// Whether [context] is inside a [CollapsingChrome]: a bar there already
  /// leaves with it, and must not fold a second time.
  static bool encloses(BuildContext context) =>
      context.getInheritedWidgetOfExactType<_InsideCollapsingChrome>() != null;

  @override
  Widget build(BuildContext context) {
    final top = edge == VerticalDirection.up;
    final folding = top && !overlay;
    if (folding) {
      controller
        .._statusInset = statusInset
        .._mayFoldInset = foldsInset;
      if (!foldsInset) controller._foldsInset = false;
    }
    return AnimatedBuilder(
      animation: controller,
      child: _ReportHeight(
        controller: controller,
        edge: edge,
        folds: !overlay,
        reports: reportsExtent,
        child: RepaintBoundary(child: _InsideCollapsingChrome(child: child)),
      ),
      builder: (context, child) {
        final f = controller.value;
        final away = 1 - f;
        // Home, the strip always stands over the bar and clips it there;
        // leaving with the bar, it is part of what folds.
        final inside = folding && f < 1 && controller._foldsInset
            ? statusInset
            : 0.0;
        Widget bar = ExcludeSemantics(
          excluding: f <= 0,
          child: IgnorePointer(
            ignoring: f <= 0,
            child: ClipRect(
              child: overlay
                  ? FractionalTranslation(
                      translation: Offset(0, top ? -away : away),
                      child: child,
                    )
                  : Align(
                      alignment: top
                          ? Alignment.bottomCenter
                          : Alignment.topCenter,
                      heightFactor: f,
                      child: folding
                          ? Padding(
                              padding: EdgeInsets.only(top: inside),
                              child: child,
                            )
                          : child,
                    ),
            ),
          ),
        );
        if (folding) {
          bar = Padding(
            padding: EdgeInsets.only(top: statusInset - inside),
            child: bar,
          );
        }
        // The top bar lays out above the list, after the frame's animations:
        // the one place a spring step can be given back to the list safely.
        return top ? _CarryFlush(controller: controller, child: bar) : bar;
      },
    );
  }
}

/// Marks the subtree of a [CollapsingChrome] ([CollapsingChrome.encloses]).
class _InsideCollapsingChrome extends InheritedWidget {
  const _InsideCollapsingChrome({required super.child});

  @override
  bool updateShouldNotify(_InsideCollapsingChrome oldWidget) => false;
}

/// Floating buttons that slide down off the screen with the chrome and come
/// back up with it, their glass fading in step (the home dock leaves the
/// same way, on the same spring, so on Home they move as one; PM,
/// 2026-11-21). They keep their place in the layout, so nothing under them
/// moves; while away they take no taps and, fully gone, paint nothing.
///
/// With [ride] they never leave: they ride down [ride] as the chrome goes
/// (over the home dock, which leaves: down to where a page with no dock
/// stands them, over the system's own strip) and back up as it comes, in
/// view, tappable and announced the whole way, on the chrome's own spring.
class SlidingFabs extends StatelessWidget {
  const SlidingFabs({
    super.key,
    required this.controller,
    required this.child,
    this.ride,
  });

  final ScrollChromeController? controller;
  final Widget child;

  /// How far the buttons ride down with the chrome gone, instead of
  /// leaving. Their slot is [ride] taller than the buttons, reaching down to
  /// where they stand with the chrome gone, so a tap anywhere on them lands
  /// at every point of the ride. Put the slot there with
  /// `floatingActionButtonLocation: RidingFabLocation(ride)`: the buttons
  /// then rest exactly where [StandardFabLocation]'s end-float corner puts
  /// them (without it they rest [ride] higher).
  final double? ride;

  @override
  Widget build(BuildContext context) {
    final chrome = controller;
    if (chrome == null) return child;
    final ride = this.ride;
    // Off the bottom of the window, measured from where the buttons really
    // sit: the Scaffold strips the safe-area inset inside its button slot,
    // so a distance built from the inset stopped short and left the buttons
    // peeking at the rounded corner.
    final window = ride == null ? MediaQuery.sizeOf(context).height : 0.0;
    // Leaving buttons fade their own glass with the chrome (never an
    // opacity over a backdrop filter): [GlassFade] reaches each button's
    // [GlassSurface], and a stack's own fades multiply with it.
    final faded = ride == null
        ? GlassFade(opacity: ChromeFade(chrome), child: child)
        : child;
    // The slide follows the chrome where it is composited: nothing here is
    // built again as it moves.
    return _SlideDown(shown: chrome, window: window, ride: ride, child: faded);
  }
}

/// Something that stands over the dock and never leaves: it rides down by
/// [ride] as the chrome goes and back up as it comes, as [SlidingFabs.ride]
/// buttons do, moved by its layer alone. Its box is [ride] taller than
/// [child], reaching down to where it stands with the chrome gone.
class ChromeRide extends StatelessWidget {
  const ChromeRide({
    super.key,
    required this.controller,
    required this.ride,
    required this.child,
  });

  final ScrollChromeController controller;
  final double ride;
  final Widget child;

  @override
  Widget build(BuildContext context) =>
      _SlideDown(shown: controller, window: 0, ride: ride, child: child);
}

/// Reports its child's laid-out height to the controller as the [edge]
/// bar's (and whether it [folds] out of the layout), and withdraws it when
/// it leaves the tree. With [reports] off it reports nothing.
class _ReportHeight extends SingleChildRenderObjectWidget {
  const _ReportHeight({
    required this.controller,
    required this.edge,
    required this.folds,
    required this.reports,
    required Widget super.child,
  });

  final ScrollChromeController controller;
  final VerticalDirection edge;
  final bool folds;
  final bool reports;

  @override
  RenderObject createRenderObject(BuildContext context) =>
      _RenderReportHeight(controller, edge, folds: folds, reports: reports);

  @override
  void updateRenderObject(
    BuildContext context,
    _RenderReportHeight renderObject,
  ) {
    renderObject.update(controller, edge, folds: folds, reports: reports);
  }
}

class _RenderReportHeight extends RenderProxyBox {
  _RenderReportHeight(
    this._controller,
    this._edge, {
    required this._folds,
    required this._reports,
  });

  ScrollChromeController _controller;
  VerticalDirection _edge;
  bool _folds;
  bool _reports;

  void update(
    ScrollChromeController controller,
    VerticalDirection edge, {
    required bool folds,
    required bool reports,
  }) {
    if (identical(controller, _controller) &&
        edge == _edge &&
        folds == _folds &&
        reports == _reports) {
      return;
    }
    _withdraw();
    _controller = controller;
    _edge = edge;
    _folds = folds;
    _reports = reports;
    if (hasSize) _report();
  }

  void _report() {
    if (_reports) {
      if (_edge == VerticalDirection.up) _controller._bar = this;
      _controller._reportExtent(_edge, size.height, folds: _folds);
    }
  }

  void _withdraw() {
    if (_reports && !_controller._disposed) {
      if (identical(_controller._bar, this)) _controller._bar = null;
      _controller._reportExtent(_edge, 0, folds: false);
    }
  }

  @override
  void performLayout() {
    super.performLayout();
    _report();
  }

  @override
  void detach() {
    _withdraw();
    super.detach();
  }
}

/// Gives the chrome's pending spring steps back to the list it carries, at
/// the start of the top bar's layout ([ScrollChromeController._flushCarry]).
class _CarryFlush extends SingleChildRenderObjectWidget {
  const _CarryFlush({required this.controller, required Widget super.child});

  final ScrollChromeController controller;

  @override
  RenderObject createRenderObject(BuildContext context) =>
      _RenderCarryFlush(controller);

  @override
  void updateRenderObject(
    BuildContext context,
    _RenderCarryFlush renderObject,
  ) {
    renderObject.controller = controller;
  }
}

class _RenderCarryFlush extends RenderProxyBox {
  _RenderCarryFlush(this.controller);

  ScrollChromeController controller;

  @override
  void performLayout() {
    if (!controller._disposed) controller._flushCarry();
    super.performLayout();
  }
}

/// Where a Scaffold stands buttons that ride a dock ([SlidingFabs.ride]):
/// the end-float corner, lowered by [ride]. The buttons' slot, [ride]
/// taller than they are, then reaches from where they stand with the chrome
/// shown (exactly where the end-float corner puts them) down to where they
/// stand with it gone.
class RidingFabLocation extends StandardFabLocation
    with FabEndOffsetX, FabFloatOffsetY {
  const RidingFabLocation(this.ride);

  /// The [SlidingFabs.ride] of the buttons in the slot.
  final double ride;

  @override
  double getOffsetY(
    ScaffoldPrelayoutGeometry scaffoldGeometry,
    double adjustment,
  ) => super.getOffsetY(scaffoldGeometry, adjustment) + ride;

  @override
  bool operator ==(Object other) =>
      other is RidingFabLocation && other.ride == ride;

  @override
  int get hashCode => ride.hashCode;

  @override
  String toString() => 'RidingFabLocation($ride)';
}

/// A bar or a set of buttons that slides down with the chrome ([shown]: 1 in
/// place, 0 away) without being built, laid out or painted again: its layer
/// alone is moved. Taps and the semantics tree follow it to where it is
/// drawn.
///
/// One that [leaves] paints nothing once away and is out of the semantics
/// tree, and takes no taps under [tapFloor].
abstract class RenderChromeSlide extends RenderProxyBox {
  RenderChromeSlide(this._shown);

  /// Under this much of the chrome what leaves takes no taps: it is mostly
  /// past the screen's edge, on its way out or only just arriving.
  static const double tapFloor = 0.5;

  ValueListenable<double> _shown;
  set shown(ValueListenable<double> value) {
    if (identical(value, _shown)) return;
    if (attached) {
      _shown.removeListener(moved);
      value.addListener(moved);
    }
    _shown = value;
    moved();
  }

  /// How much of the chrome is shown.
  @protected
  double get at => _shown.value.clamp(0.0, 1.0);

  /// How far down the child stands now.
  @protected
  double get dy;

  /// Whether the child is gone with the chrome away.
  @protected
  bool get leaves => true;

  /// The child has left: no layer, no paint, no semantics.
  bool _gone = false;

  /// The child takes no taps.
  @protected
  bool get inert => _inert;
  bool _inert = false;

  /// The end the chrome last rested at. What the semantics tree knows of
  /// where the child stands is taken again there.
  double _rest = 1;

  /// The chrome moved.
  @protected
  @mustCallSuper
  void moved() {
    final at = this.at;
    final gone = leaves && at <= 0;
    final inert = leaves && at < tapFloor;
    final rested = (at <= 0 || at >= 1) && at != _rest;
    if (rested) _rest = at;
    final turned = gone != _gone;
    if (turned || inert != _inert || rested) markNeedsSemanticsUpdate();
    _gone = gone;
    _inert = inert;
    if (turned && child != null) markNeedsCompositingBitsUpdate();
    markNeedsCompositedLayerUpdate();
  }

  @override
  void attach(PipelineOwner owner) {
    super.attach(owner);
    _shown.addListener(moved);
    // In case it moved while nothing listened.
    moved();
  }

  @override
  void detach() {
    _shown.removeListener(moved);
    super.detach();
  }

  @override
  bool get isRepaintBoundary => child != null && !_gone;

  @override
  OffsetLayer updateCompositedLayer({
    required covariant TransformLayer? oldLayer,
  }) =>
      (oldLayer ?? TransformLayer())
        ..transform = Matrix4.translationValues(0, dy, 0);

  @override
  void paint(PaintingContext context, Offset offset) {
    if (!_gone) super.paint(context, offset);
  }

  @override
  bool paintsChild(RenderBox child) => !_gone;

  @override
  bool hitTest(BoxHitTestResult result, {required Offset position}) =>
      !_inert && super.hitTest(result, position: position);

  @override
  bool hitTestChildren(BoxHitTestResult result, {required Offset position}) =>
      result.addWithPaintOffset(
        offset: Offset(0, dy),
        position: position,
        hitTest: (result, transformed) =>
            child?.hitTest(result, position: transformed) ?? false,
      );

  @override
  void applyPaintTransform(RenderBox child, Matrix4 transform) {
    transform.translateByDouble(0, dy, 0, 1);
  }

  @override
  void visitChildrenForSemantics(RenderObjectVisitor visitor) {
    if (!_gone) super.visitChildrenForSemantics(visitor);
  }
}

/// Moves [child] down, as [shown] goes from 1 to 0, from where it sits to
/// just past the bottom of the window, without changing its layout. Fully
/// away, the buttons and their one-light shadow are wholly off the screen.
///
/// With [ride], [child] moves down by [ride] instead, inside a box [ride]
/// taller than it, so it takes taps at every point of the ride.
class _SlideDown extends SingleChildRenderObjectWidget {
  const _SlideDown({
    required this.shown,
    required this.window,
    this.ride,
    required Widget super.child,
  });

  final ValueListenable<double> shown;

  /// The window's height, in the same logical pixels as the layout.
  final double window;

  final double? ride;

  @override
  RenderObject createRenderObject(BuildContext context) =>
      _RenderSlideDown(shown, window: window, ride: ride);

  @override
  void updateRenderObject(BuildContext context, _RenderSlideDown renderObject) {
    renderObject
      ..window = window
      ..ride = ride
      ..shown = shown;
  }
}

class _RenderSlideDown extends RenderChromeSlide {
  _RenderSlideDown(super.shown, {required this._window, this._ride});

  /// Past the window's edge by the buttons' one-light glass shadow (at most
  /// 6 blur, 2 down) with room to spare, so no smear is left behind.
  static const double _shadowReach = 16;

  double _window;
  set window(double value) {
    if (value == _window) return;
    _window = value;
    _travel = null;
    markNeedsCompositedLayerUpdate();
  }

  double? _ride;
  set ride(double? value) {
    if (value == _ride) return;
    _ride = value;
    markNeedsLayout();
    // Leaving or riding: whether it is gone may change with it.
    moved();
  }

  @override
  bool get leaves => _ride == null;

  /// From where the child sits to past the window's edge. Measured once for
  /// a move (a walk up to the window) and kept until the bars are home
  /// again, or the window or the child changes size.
  double? _travel;

  @override
  double get dy {
    final at = this.at;
    if (at >= 1 || !attached || !hasSize) return 0;
    final travel =
        _ride ??
        (_travel ??= math.max(
          0.0,
          _window - localToGlobal(Offset.zero).dy + _shadowReach,
        ));
    return (1 - at) * travel;
  }

  @override
  void moved() {
    if (at >= 1) _travel = null;
    super.moved();
  }

  // Mostly away, its buttons are not offered to a screen reader either.
  @override
  void describeSemanticsConfiguration(SemanticsConfiguration config) {
    super.describeSemanticsConfiguration(config);
    config.isBlockingUserActions = inert;
  }

  @override
  void performLayout() {
    _travel = null;
    final ride = _ride;
    final child = this.child;
    if (ride == null || child == null) {
      super.performLayout();
      return;
    }
    child.layout(constraints.loosen(), parentUsesSize: true);
    size = constraints.constrain(
      Size(child.size.width, child.size.height + ride),
    );
  }

  @override
  Size computeDryLayout(BoxConstraints constraints) {
    final ride = _ride;
    final child = this.child;
    if (ride == null || child == null) {
      return super.computeDryLayout(constraints);
    }
    final inner = child.getDryLayout(constraints.loosen());
    return constraints.constrain(Size(inner.width, inner.height + ride));
  }

  @override
  double computeMinIntrinsicHeight(double width) =>
      super.computeMinIntrinsicHeight(width) + (_ride ?? 0);

  @override
  double computeMaxIntrinsicHeight(double width) =>
      super.computeMaxIntrinsicHeight(width) + (_ride ?? 0);
}

/// The chrome's shown value (1 shown, 0 away) as an [Animation], for
/// [GlassFade] and [FadeTransition], which then follow the chrome with no
/// rebuild. Equal for one chrome, so what is built again hands its glass and
/// marks the same fade.
class ChromeFade extends Animation<double> {
  ChromeFade(this.shown);

  final ValueListenable<double> shown;

  @override
  double get value => shown.value.clamp(0.0, 1.0);

  @override
  AnimationStatus get status => value >= 1
      ? AnimationStatus.completed
      : value <= 0
      ? AnimationStatus.dismissed
      : AnimationStatus.forward;

  @override
  void addListener(VoidCallback listener) => shown.addListener(listener);

  @override
  void removeListener(VoidCallback listener) => shown.removeListener(listener);

  // Nothing reads the fade's status changes: what fades follows its value.
  @override
  void addStatusListener(AnimationStatusListener listener) {}

  @override
  void removeStatusListener(AnimationStatusListener listener) {}

  @override
  bool operator ==(Object other) =>
      other is ChromeFade && identical(other.shown, shown);

  @override
  int get hashCode => identityHashCode(shown);
}
