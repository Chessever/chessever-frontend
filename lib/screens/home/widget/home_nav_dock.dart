import 'dart:async';
import 'dart:math' as math;
import 'dart:ui' show Shader, lerpDouble;

import 'package:chessever2/screens/home/start_screen.dart';
import 'package:chessever2/screens/home/widget/bottom_nav_bar.dart';
import 'package:chessever2/screens/home/widget/bottom_nav_bar_widget.dart';
import 'package:chessever2/screens/inbox/inbox_provider.dart';
import 'package:chessever2/theme/app_colors.dart';
import 'package:chessever2/widgets/glass_surface.dart';
import 'package:chessever2/widgets/scroll_chrome.dart';
import 'package:chessever2/widgets/search_mode/search_count_badge.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';

/// The phone dock's geometry: one frosted capsule floating over the foot of
/// the page, [normalHeight] tall across the screen. Heading back up a page
/// (the section's chrome at 1) it stands there; reading on (the chrome at
/// 0) it has left whole: slid down past the screen's edge ([slide]) and
/// faded out.
///
/// Feed is the one exception ([HomeNavDock.compact]): there the capsule
/// never leaves. Reading on, it draws in to [compactHeight] tall and only as
/// wide as its marks need, its marks scaled to [compactMark].
///
/// Its slot in the Scaffold is [extent] tall whether the capsule is there
/// or not, so the capsule coming and going never lays the page out again:
/// the page runs under the slot ([Scaffold.extendBody]) and pads its end by
/// it ([MediaQuery.paddingOf]), so a list's last row clears the capsule
/// when it is shown and nothing jumps while it moves.
@immutable
class HomeNavMetrics {
  const HomeNavMetrics({
    required this.gap,
    required this.count,
    required this.screenWidth,
    this.inset = 0,
  });

  /// [count] marks on the dock of the screen [context] is on.
  ///
  /// The gap under the capsule rides the system's own bottom inset: on an
  /// iPhone the capsule sits a little into the home indicator's strip
  /// (`inset - 12`, 22 on a Face ID phone), never closer than 12 to the
  /// screen's edge; on Android it stays wholly above the gesture bar or the
  /// three buttons, which it must never cover.
  factory HomeNavMetrics.of(BuildContext context, {required int count}) {
    final inset = MediaQuery.viewPaddingOf(context).bottom;
    final ios = Theme.of(context).platform == TargetPlatform.iOS;
    return HomeNavMetrics(
      gap: ios ? math.max(minGap, inset - 12) : math.max(minGap, inset),
      count: count,
      screenWidth: MediaQuery.sizeOf(context).width,
      inset: inset,
    );
  }

  /// Space under the capsule, to the screen's bottom edge.
  final double gap;

  /// Marks on the dock.
  final int count;
  final double screenWidth;

  /// The system's own strip at the screen's foot (the home indicator's,
  /// the gesture bar's, the three buttons'): all that covers the page's
  /// foot with the dock away.
  final double inset;

  /// The capsule's height.
  static const double normalHeight = 56;

  /// Feed's capsule drawn in: down to every mark's own 44pt target and no
  /// further.
  static const double compactHeight = 44;

  /// The marks' side at full size and on Feed's drawn-in capsule
  /// ([BottomNavBarWidget.iconSide] at 28).
  static const double normalMark = 28;
  static const double compactMark = 22;

  /// Feed's drawn-in capsule: [count] 44pt targets, [compactStep] apart,
  /// inside [padding] at either end.
  static const double compactSlot = 44;
  static const double compactStep = 6;

  /// The least space between the capsule and the screen's bottom edge.
  static const double minGap = 12;

  /// The capsule's margin to either side of the screen, and the widest it
  /// ever gets (a landscape phone).
  static const double sideMargin = 16;
  static const double maxWidth = 440;

  /// Inside the capsule's round ends, before the first mark and after the
  /// last: the marks never touch the rim.
  static const double padding = 10;

  /// How far below the capsule its contact shadow reaches, with room to
  /// spare: leaving, the capsule slides this much past the screen's edge
  /// too, so no smear of it is left behind.
  static const double shadowReach = 12;

  /// The Scaffold's slot: constant, so the capsule coming and going moves
  /// the dock alone, never the page.
  double get extent => gap + normalHeight;

  /// How far the page's foot is covered with the dock away: the system's
  /// own strip ([inset]) alone.
  double get awayExtent => inset;

  /// How far the page's foot is covered with Feed's capsule drawn in: what
  /// Feed keeps its posts centred clear of as the reader reads on.
  double get compactExtent => gap + compactHeight;

  /// How far floating buttons over the dock come down as it leaves: from
  /// the end-float corner over the capsule to the one over the system's own
  /// strip, where a page with no dock stands them.
  double get ride => math.max(0.0, extent - inset);

  /// How far the capsule slides to be wholly off the screen, its contact
  /// shadow included.
  double get slide => gap + normalHeight + shadowReach;

  double get normalWidth =>
      math.max(0, math.min(screenWidth - 2 * sideMargin, maxWidth));

  double get compactWidth => math.min(
    normalWidth,
    count * compactSlot + math.max(0, count - 1) * compactStep + 2 * padding,
  );

  /// Feed's capsule at [shown] (the section's chrome: 1 full, 0 drawn in).
  double heightAt(double shown) =>
      lerpDouble(compactHeight, normalHeight, shown.clamp(0.0, 1.0))!;

  double widthAt(double shown) =>
      lerpDouble(compactWidth, normalWidth, shown.clamp(0.0, 1.0))!;

  /// One mark's room in the capsule at [shown].
  double slotWidthAt(double shown) =>
      math.max(0.0, widthAt(shown) - 2 * padding) / count;

  /// The marks' scale at [shown]: drawn at their full size and scaled, so a
  /// photo's cache never changes size as the capsule draws in.
  double markScaleAt(double shown) =>
      lerpDouble(compactMark / normalMark, 1, shown.clamp(0.0, 1.0))!;

  @override
  bool operator ==(Object other) =>
      other is HomeNavMetrics &&
      other.gap == gap &&
      other.count == count &&
      other.screenWidth == screenWidth &&
      other.inset == inset;

  @override
  int get hashCode => Object.hash(gap, count, screenWidth, inset);
}

/// The dock's metrics, for a page under it that composes itself between the
/// bars (Feed keeps its posts centred in the room the dock leaves) or rides
/// buttons over it (Events' search). Absent on a tablet, which has the rail
/// instead, and on pushed pages.
class HomeNavScope extends InheritedWidget {
  const HomeNavScope({super.key, required this.metrics, required super.child});

  final HomeNavMetrics metrics;

  static HomeNavMetrics? maybeOf(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<HomeNavScope>()?.metrics;

  @override
  bool updateShouldNotify(HomeNavScope oldWidget) =>
      metrics != oldWidget.metrics;
}

/// The phone's way between sections: the section marks on one frosted
/// capsule ([GlassSurface], the floating buttons' own material) floating
/// over the page.
///
/// It follows the section's scroll chrome ([chrome]), on the chrome's own
/// value and so on its spring: reading on, the capsule slides down past the
/// screen's edge and fades out at once, leaving the whole page to the
/// reader; heading back up, it slides back and fades in. The reader's
/// speed decides how quickly (the chrome's spring takes it: a flick brings
/// the dock straight back, a slow drag eases it in). With no chrome (a
/// test, a still section) it stands.
///
/// Only paint and compositing change as it moves: the capsule is moved
/// where it is painted, never laid out again, its glass fades through its
/// own material ([GlassFade]: the frost is never put under an opacity), the
/// marks fade in a layer of their own. Gone, it paints nothing, takes no
/// taps (the page under it takes them) and is out of the semantics tree;
/// mostly gone, it already takes no taps.
///
/// Its slot is [HomeNavMetrics.extent] tall at every frame, so the page
/// under it is never laid out again as it comes and goes. Each mark's
/// target runs from the capsule's top down to the screen's edge, so the
/// strip under the capsule is never dead.
///
/// A soft scrim of the page's own ground ([scrim]) rises behind it, so the
/// capsule and the system's own bar under it read over any content. It
/// fades in over many eased steps, with no edge of its own, and leaves with
/// the dock. Feed has its own deck there and turns it off.
///
/// On Feed ([compact]) the capsule never leaves: reading on draws it in to
/// a smaller capsule with smaller marks, heading back opens it up again, on
/// the chrome's own value. Every mark stays a 44pt target at every size.
class HomeNavDock extends ConsumerWidget {
  const HomeNavDock({
    super.key,
    this.chrome,
    this.scrim = true,
    this.compact = false,
  });

  /// How much of the section's chrome is shown: 1 the dock in place, 0 the
  /// dock gone. Null stands it in place.
  final ValueListenable<double>? chrome;

  /// Whether the page's ground rises behind the dock.
  final bool scrim;

  /// Whether the capsule draws in as the chrome goes instead of leaving
  /// (Feed).
  final bool compact;

  /// How far the scrim reaches above the dock's slot.
  static const double scrimReach = 24;

  /// Under this much of the chrome the dock takes no taps: it is mostly
  /// past the screen's edge and nearly faded, on its way out or only just
  /// arriving.
  static const double tapFloor = RenderChromeSlide.tapFloor;

  /// How much of the dock is drawn at [shown] of the chrome: one for one,
  /// so it fades exactly as far as it has slid.
  static double fadeAt(double shown) => shown.clamp(0.0, 1.0);

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final items = ref.watch(visibleBottomNavItemsProvider);
    final selected = ref.watch(selectedBottomNavBarItemProvider);
    final unread = ref.watch(inboxHasUnreadProvider);
    final botvinnikUnread = unread && items.contains(BottomNavBarItem.botvinnik)
        ? ref.watch(inboxUnreadCountProvider)
        : 0;
    final m = HomeNavMetrics.of(context, count: items.length);
    final shown = chrome;
    final compact = this.compact && shown != null;
    final markScale = compact ? _DockMarkScale(shown, m) : null;
    final slotWidth = items.isEmpty ? 0.0 : m.slotWidthAt(1);

    final Widget glass = GlassSurface(
      key: const ValueKey('home-nav-capsule'),
      // Round ends at every height the capsule takes: a radius is never
      // drawn larger than half the box.
      borderRadius: BorderRadius.circular(HomeNavMetrics.normalHeight / 2),
      // On Feed even a light-theme dock can sit over a black Short page.
      // Raise the white plate enough to keep inactive marks readable.
      tint: this.compact && context.isLightTheme
          ? const Color(0x33FFFFFF)
          : null,
      child: const SizedBox.expand(),
    );
    final marks = <Widget>[
      for (final item in items)
        BottomNavBarWidget(
          key: bottomNavBarItemKey(item),
          width: slotWidth,
          bottomInset: m.gap,
          markScale: markScale,
          semanticsValue: switch (item) {
            BottomNavBarItem.botvinnik when botvinnikUnread > 0 =>
              '$botvinnikUnread unread Inbox ${botvinnikUnread == 1 ? 'message' : 'messages'}',
            BottomNavBarItem.profile when unread => 'Unread Inbox messages',
            _ => null,
          },
          isSelected: selected == item,
          dotId: item == BottomNavBarItem.botvinnik && botvinnikUnread > 0
              ? null
              : bottomNavBarDotIds[item],
          onTap: () => selectBottomNavBarItem(ref, item),
          glyph: (ink, side) {
            final mark = bottomNavBarGlyph(
              item,
              ink: ink,
              side: side,
              selected: selected == item,
            );
            if (item != BottomNavBarItem.botvinnik || botvinnikUnread == 0) {
              return mark;
            }
            return Stack(
              clipBehavior: Clip.none,
              children: [
                mark,
                PositionedDirectional(
                  top: -6,
                  end: -10,
                  child: IgnorePointer(
                    child: SearchCountBadge(
                      key: const ValueKey('botvinnik-dock-unread-badge'),
                      count: botvinnikUnread,
                      diameter: 16,
                    ),
                  ),
                ),
              ],
            );
          },
          title: namesBottomNavBarIcons[item]!,
          onLongPress: () =>
              unawaited(makeStartScreenDefault(context, ref, section: item)),
        ),
    ];

    // The capsule at its full size, in place or leaving whole.
    Widget standing() {
      final fade = shown == null ? null : ChromeFade(shown);
      Widget capsule = glass;
      Widget row = Row(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: marks,
      );
      if (fade != null) {
        // The glass scales its own plate, rim, shadow and frost; the marks,
        // which hold no glass, fade in their own layer.
        capsule = GlassFade(opacity: fade, child: capsule);
        row = FadeTransition(opacity: fade, child: row);
      }
      final width = m.normalWidth;
      final left = (m.screenWidth - width) / 2;
      return Stack(
        clipBehavior: Clip.none,
        children: [
          Positioned(
            left: left,
            width: width,
            bottom: m.gap,
            height: HomeNavMetrics.normalHeight,
            child: capsule,
          ),
          // The marks: each target from the capsule's top to the screen's
          // edge, its mark centred in the capsule.
          Positioned(
            left: left + HomeNavMetrics.padding,
            width: math.max(0, width - 2 * HomeNavMetrics.padding),
            bottom: 0,
            height: HomeNavMetrics.normalHeight + m.gap,
            child: row,
          ),
        ],
      );
    }

    return RepaintBoundary(
      child: SizedBox(
        key: const ValueKey('home-nav-dock'),
        height: m.extent,
        width: double.infinity,
        child: Stack(
          clipBehavior: Clip.none,
          fit: StackFit.expand,
          children: [
            if (scrim)
              Positioned(
                left: 0,
                right: 0,
                bottom: 0,
                height: m.extent + scrimReach,
                child: IgnorePointer(
                  child: DockScrim(shown: compact ? null : shown),
                ),
              ),
            if (shown == null)
              standing()
            else if (compact)
              _CompactDock(
                shown: shown,
                metrics: m,
                textDirection: Directionality.of(context),
                children: [glass, ...marks],
              )
            else
              _DockSlide(shown: shown, slide: m.slide, child: standing()),
          ],
        ),
      ),
    );
  }
}

/// The marks' scale on Feed's capsule, read off the chrome's value
/// ([HomeNavMetrics.markScaleAt]).
@immutable
class _DockMarkScale implements ValueListenable<double> {
  const _DockMarkScale(this.shown, this.metrics);

  final ValueListenable<double> shown;
  final HomeNavMetrics metrics;

  @override
  double get value => metrics.markScaleAt(shown.value);

  @override
  void addListener(VoidCallback listener) => shown.addListener(listener);

  @override
  void removeListener(VoidCallback listener) => shown.removeListener(listener);

  @override
  bool operator ==(Object other) =>
      other is _DockMarkScale &&
      identical(other.shown, shown) &&
      other.metrics == metrics;

  @override
  int get hashCode => Object.hash(identityHashCode(shown), metrics);
}

/// Feed's capsule: the glass (the first child) and the marks in their slots,
/// drawn in as far as the chrome has gone. It reads [shown] itself and only
/// lays its children out in their new boxes; each mark is scaled by its own
/// layer ([BottomNavBarWidget.markScale]), and nothing is built.
class _CompactDock extends MultiChildRenderObjectWidget {
  const _CompactDock({
    required this.shown,
    required this.metrics,
    required this.textDirection,
    required super.children,
  });

  final ValueListenable<double> shown;
  final HomeNavMetrics metrics;
  final TextDirection textDirection;

  @override
  _RenderCompactDock createRenderObject(BuildContext context) =>
      _RenderCompactDock(
        shown: shown,
        metrics: metrics,
        textDirection: textDirection,
      );

  @override
  void updateRenderObject(
    BuildContext context,
    _RenderCompactDock renderObject,
  ) {
    renderObject
      ..shown = shown
      ..metrics = metrics
      ..textDirection = textDirection;
  }
}

class _DockPart extends ContainerBoxParentData<RenderBox> {}

class _RenderCompactDock extends RenderBox
    with
        ContainerRenderObjectMixin<RenderBox, _DockPart>,
        RenderBoxContainerDefaultsMixin<RenderBox, _DockPart> {
  _RenderCompactDock({
    required this._shown,
    required this._metrics,
    required this._textDirection,
  });

  ValueListenable<double> _shown;
  set shown(ValueListenable<double> value) {
    if (identical(value, _shown)) return;
    if (attached) {
      _shown.removeListener(_moved);
      value.addListener(_moved);
    }
    _shown = value;
    _moved();
  }

  HomeNavMetrics _metrics;
  set metrics(HomeNavMetrics value) {
    if (value == _metrics) return;
    _metrics = value;
    markNeedsLayout();
  }

  TextDirection _textDirection;
  set textDirection(TextDirection value) {
    if (value == _textDirection) return;
    _textDirection = value;
    markNeedsLayout();
  }

  double get _at => _shown.value.clamp(0.0, 1.0);

  /// [_at] at the last layout.
  double? _laidOutAt;

  void _moved() {
    if (_at != _laidOutAt) markNeedsLayout();
  }

  @override
  void attach(PipelineOwner owner) {
    super.attach(owner);
    _shown.addListener(_moved);
    _moved();
  }

  @override
  void detach() {
    _shown.removeListener(_moved);
    super.detach();
  }

  @override
  void setupParentData(RenderBox child) {
    if (child.parentData is! _DockPart) child.parentData = _DockPart();
  }

  // The dock's slot is a fixed box: the parts move inside it alone.
  @override
  bool get sizedByParent => true;

  @override
  Size computeDryLayout(BoxConstraints constraints) => constraints.biggest;

  @override
  void performLayout() {
    final at = _laidOutAt = _at;
    final m = _metrics;
    final width = m.widthAt(at);
    final height = m.heightAt(at);
    final left = (m.screenWidth - width) / 2;
    final top = size.height - m.gap - height;

    final glass = firstChild;
    if (glass == null) return;
    glass.layout(BoxConstraints.tightFor(width: width, height: height));
    (glass.parentData! as _DockPart).offset = Offset(left, top);

    // The marks: each target from the capsule's top to the screen's edge,
    // its mark centred in the capsule.
    final count = childCount - 1;
    if (count <= 0) return;
    final slot = math.max(0.0, width - 2 * HomeNavMetrics.padding) / count;
    final box = BoxConstraints.tightFor(width: slot, height: height + m.gap);
    var mark = childAfter(glass);
    for (var i = 0; mark != null; i++) {
      final place = _textDirection == TextDirection.rtl ? count - 1 - i : i;
      mark.layout(box);
      (mark.parentData! as _DockPart).offset = Offset(
        left + HomeNavMetrics.padding + place * slot,
        top,
      );
      mark = childAfter(mark);
    }
  }

  @override
  void paint(PaintingContext context, Offset offset) =>
      defaultPaint(context, offset);

  @override
  bool hitTestChildren(BoxHitTestResult result, {required Offset position}) =>
      defaultHitTestChildren(result, position: position);
}

/// Moves the dock's capsule down by [slide] times how far the chrome has
/// gone (`1 - shown`), as one layer ([RenderChromeSlide]): nothing is laid
/// out, rebuilt or painted again as it moves, and taps and the semantics tree
/// follow it to where it is drawn. Gone, it paints nothing and is out of the
/// semantics tree; under [HomeNavDock.tapFloor] it takes no taps, which fall
/// through to the page.
class _DockSlide extends SingleChildRenderObjectWidget {
  const _DockSlide({
    required this.shown,
    required this.slide,
    required Widget super.child,
  });

  final ValueListenable<double> shown;
  final double slide;

  @override
  _RenderDockSlide createRenderObject(BuildContext context) =>
      _RenderDockSlide(shown, slide: slide);

  @override
  void updateRenderObject(BuildContext context, _RenderDockSlide renderObject) {
    renderObject
      ..shown = shown
      ..slide = slide;
  }
}

class _RenderDockSlide extends RenderChromeSlide {
  _RenderDockSlide(super.shown, {required this._slide});

  double _slide;
  set slide(double value) {
    if (value == _slide) return;
    _slide = value;
    markNeedsCompositedLayerUpdate();
  }

  @override
  double get dy => (1 - at) * _slide;
}

/// The page's ground rising behind the dock: from nothing at its top to
/// [_strength] at the screen's edge, over many eased steps, so no line or
/// band shows where it starts. It leaves with the dock, its strength
/// scaled by the dock's fade where it is painted (no layer, no rebuild).
class DockScrim extends StatefulWidget {
  const DockScrim({super.key, required this.shown});

  /// The chrome the dock follows; null stands the scrim in full.
  final ValueListenable<double>? shown;

  @override
  State<DockScrim> createState() => _DockScrimState();
}

class _DockScrimState extends State<DockScrim> {
  final _ScrimShader _shader = _ScrimShader();

  @override
  Widget build(BuildContext context) => CustomPaint(
    painter: _ScrimPainter(
      ground: context.colors.background,
      shown: widget.shown,
      shader: _shader,
    ),
    size: Size.infinite,
  );
}

/// The scrim's gradient in full, made again only for another size or ground.
class _ScrimShader {
  static const double _strength = 0.92;
  static const int _steps = 14;

  /// The stops, and each one's share of [_strength]: eased in and out
  /// (smoothstep), so there is no slope break at either end.
  static final List<double> _stops = [
    for (var i = 0; i < _steps; i++) i / (_steps - 1),
  ];
  static final List<double> _eased = [
    for (final t in _stops) t * t * (3 - 2 * t),
  ];

  Shader? _shader;
  Size? _size;
  Color? _ground;

  Shader of(Size size, Color ground) {
    final kept = _shader;
    if (kept != null && size == _size && ground == _ground) return kept;
    _size = size;
    _ground = ground;
    return _shader = LinearGradient(
      begin: Alignment.topCenter,
      end: Alignment.bottomCenter,
      colors: [
        for (final e in _eased)
          ground.withValues(alpha: ground.a * _strength * e),
      ],
      stops: _stops,
    ).createShader(Offset.zero & size);
  }
}

class _ScrimPainter extends CustomPainter {
  _ScrimPainter({
    required this.ground,
    required this.shown,
    required this.shader,
  }) : super(repaint: shown);

  final Color ground;
  final ValueListenable<double>? shown;
  final _ScrimShader shader;

  @override
  void paint(Canvas canvas, Size size) {
    final f = HomeNavDock.fadeAt(shown?.value ?? 1);
    if (f <= 0 || size.isEmpty) return;
    canvas.drawRect(
      Offset.zero & size,
      Paint()
        ..shader = shader.of(size, ground)
        // Only the alpha counts over a shader: the dock's fade.
        ..color = Color.fromRGBO(0, 0, 0, f),
    );
  }

  @override
  bool shouldRepaint(_ScrimPainter oldDelegate) =>
      oldDelegate.ground != ground || oldDelegate.shown != shown;
}
