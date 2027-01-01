import 'dart:math' as math;

import 'package:chessever2/screens/home/widget/home_nav_dock.dart';
import 'package:chessever2/theme/app_colors.dart';
import 'package:chessever2/utils/haptic_feedback_service.dart';
import 'package:chessever2/utils/svg_asset.dart';
import 'package:chessever2/utils/switcher_layers.dart';
import 'package:chessever2/widgets/glass_surface.dart';
import 'package:chessever2/widgets/ink_fab.dart' show AnimationProduct;
import 'package:chessever2/widgets/press_spring.dart';
import 'package:chessever2/widgets/search_mode/search_mode.dart';
import 'package:chessever2/widgets/svg_widget.dart';
import 'package:flutter/material.dart';

/// One control on the [EventBottomBar].
@immutable
class EventBarAction {
  const EventBarAction({
    required this.id,
    required this.label,
    required this.glyph,
    this.onTap,
    this.onTapFrom,
    this.on,
    this.badgeCount = 0,
    this.haptic = HapticFeedbackService.buttonPress,
  });

  /// Which control it is: its key (`event_<id>_fab`), and what tells one
  /// that takes another's place apart from it.
  final String id;

  /// What the control announces, and its tooltip: the bar writes no names.
  final String label;

  /// The mark, in the colour and at the size it is handed.
  final Widget Function(Color color, double size) glyph;

  /// Null while there is nothing for it to do yet: drawn faint, no taps.
  final VoidCallback? onTap;

  /// The same, handed the mark's own context: something rises from it.
  final ValueChanged<BuildContext>? onTapFrom;

  /// Null for a plain action; true/false for a toggle.
  final bool? on;

  /// A count on the mark's shoulder; hidden at 0.
  final int badgeCount;

  /// What the finger feels as it taps.
  final Future<void> Function() haptic;
}

/// The event page's controls on one small glass bar at the foot of the page:
/// the home dock's material and its place on the screen, narrower and lower,
/// so nobody takes it for the way between the app's sections.
///
/// It stands in the middle of the page, however many marks it holds, and the
/// search is always the last of them. A tab with more or fewer marks makes it
/// longer or shorter from the middle, on both sides alike.
///
/// Inside [SlidingFabs] it leaves and comes back with the page's scroll
/// chrome, as the dock does. Under a [SearchModeHost] the whole bar is the
/// search button's glass: a tap on the search lifts it into the field while
/// the other marks step back, and closing flies it back.
///
/// It is painted on its own: the page scrolling under it never draws it
/// again.
class EventBottomBar extends StatefulWidget {
  const EventBottomBar({
    super.key,
    required this.gap,
    required this.actions,
    this.searchLabel,
    this.onSearch,
  });

  /// Space under the bar ([gapOf]). Handed in, because inside the Scaffold's
  /// button slot the system's own inset is already gone.
  final double gap;

  /// The controls before the search, in order.
  final List<EventBarAction> actions;

  /// What the search looks for; null for a page with nothing to search.
  final String? searchLabel;

  /// Told of a tap on the search, which opens by itself.
  final VoidCallback? onSearch;

  static const double height = 48;

  /// One mark's room, above the 44pt minimum target.
  static const double slot = 48;
  static const double step = 4;
  static const double padding = 6;
  static const double mark = 22;

  static double widthOf(int count) =>
      count == 0 ? 0 : count * slot + (count - 1) * step + 2 * padding;

  /// Space under the bar on the screen [context] is on: the home dock's.
  static double gapOf(BuildContext context) =>
      HomeNavMetrics.of(context, count: 1).gap;

  /// How far up from the screen's bottom edge the bar reaches, for a list
  /// under it to end clear of it. Read it from the list's context.
  static double reach(BuildContext context) => gapOf(context) + height;

  @override
  State<EventBottomBar> createState() => _EventBottomBarState();
}

class _EventBottomBarState extends State<EventBottomBar> {
  final GlobalKey _glass = GlobalKey(debugLabel: 'EventBottomBar glass');
  final GlobalKey _magnifier = GlobalKey(debugLabel: 'EventBottomBar search');
  SearchModeScope? _scope;

  /// The bar's width at the last build, and whether it is still growing or
  /// shrinking to it. Only then do marks reach past the glass.
  double? _width;
  bool _resizing = false;

  void _onResized() {
    if (_resizing && mounted) setState(() => _resizing = false);
  }

  /// Whether the marks are to be held inside the glass for a bar going to
  /// [width] now, with [needed] the room its marks take.
  bool _clips(double width, {required double needed, required bool still}) {
    final was = _width;
    _width = width;
    if (still) {
      _resizing = false;
    } else if (was != null && was != width) {
      _resizing = true;
    }
    return _resizing || width < needed;
  }

  /// The place a mark stands in: its own, but for the three that take turns
  /// in the first one and cross-fade there.
  static String _placeOf(String id) => switch (id) {
    'live_first' || 'alerts' || 'rounds' => 'lead',
    _ => id,
  };

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final scope = SearchModeScope.maybeOf(context);
    _scope?.unregisterSearchButton(_glass);
    _scope = scope;
    _register();
  }

  @override
  void didUpdateWidget(EventBottomBar oldWidget) {
    super.didUpdateWidget(oldWidget);
    if ((oldWidget.searchLabel == null) != (widget.searchLabel == null)) {
      _scope?.unregisterSearchButton(_glass);
      _register();
    }
  }

  void _register() {
    if (widget.searchLabel == null) return;
    _scope?.registerSearchButton(disc: _glass, glyph: _magnifier);
  }

  @override
  void dispose() {
    _scope?.unregisterSearchButton(_glass);
    super.dispose();
  }

  void _openSearch() {
    _scope?.openFromSearchButton(disc: _glass);
    widget.onSearch?.call();
  }

  /// The magnifier's file is drawn at 70%: beside the other marks it takes
  /// the ink at its full strength.
  static ColorFilter _inkOverFaintAsset(Color ink) => ColorFilter.matrix([
    0, 0, 0, 0, ink.r * 255, //
    0, 0, 0, 0, ink.g * 255, //
    0, 0, 0, 0, ink.b * 255, //
    0, 0, 0, ink.a / 0.7, 0, //
  ]);

  @override
  Widget build(BuildContext context) {
    final searchLabel = widget.searchLabel;
    final marks = [
      ...widget.actions,
      if (searchLabel != null)
        EventBarAction(
          id: 'search',
          label: searchLabel,
          onTap: _openSearch,
          // The field's own magnifier: the glass carries this same asset in.
          glyph: (color, size) => SvgWidget(
            SvgAsset.searchIcon,
            key: _magnifier,
            height: size * 0.84,
            width: size * 0.84,
            colorFilter: _inkOverFaintAsset(color),
          ),
        ),
    ];
    if (marks.isEmpty) {
      _width = null;
      _resizing = false;
      return const SizedBox.shrink();
    }

    final scope = _scope;
    final searching = scope?.isSearching ?? false;
    // The glass is in the air, or is the field.
    final carried = searchLabel != null && (scope?.searchButtonHidden ?? false);
    final chrome = GlassFade.maybeOf(context);
    final siblings = scope?.siblingOpacity;
    final fade = switch ((chrome, siblings)) {
      (final a?, final b?) => AnimationProduct(a, b),
      (final a, final b) => a ?? b,
    };
    final still = MediaQuery.disableAnimationsOf(context);

    Widget shown(Widget child, Animation<double>? opacity) => opacity == null
        ? child
        : FadeTransition(opacity: opacity, child: child);

    // Kept by what stands there, so a bar that gains or loses a mark keeps
    // the others as they are.
    Widget row = Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        for (final (index, action) in marks.indexed) ...[
          if (index > 0) const SizedBox(width: EventBottomBar.step),
          KeyedSubtree(
            key: ValueKey('event-bar-place-${_placeOf(action.id)}'),
            child: action.id == 'search'
                ? Opacity(
                    // The flying glass draws the magnifier meanwhile.
                    opacity: carried ? 0 : 1,
                    child: _BarMark(action),
                  )
                : shown(
                    AnimatedSwitcher(
                      layoutBuilder: switcherStack,
                      duration: still
                          ? Duration.zero
                          : const Duration(milliseconds: 180),
                      child: _BarMark(key: ValueKey(action.id), action),
                    ),
                    siblings,
                  ),
          ),
        ],
      ],
    );
    // One fade with the chrome for all of them: they never overlap.
    row = shown(row, chrome);

    return RepaintBoundary(
      child: IgnorePointer(
        ignoring: searching,
        child: ExcludeSemantics(
          excluding: searching,
          child: SizedBox(
            width: double.infinity,
            height: widget.gap + EventBottomBar.height,
            child: LayoutBuilder(
              builder: (context, constraints) {
                final room = constraints.maxWidth;
                final needed = EventBottomBar.widthOf(marks.length);
                final width = math.min(
                  needed,
                  room - 2 * HomeNavMetrics.sideMargin,
                );
                final clips = _clips(width, needed: needed, still: still);
                return Stack(
                  clipBehavior: Clip.none,
                  children: [
                    Positioned(
                      left: 0,
                      right: 0,
                      bottom: 0,
                      height:
                          widget.gap +
                          EventBottomBar.height +
                          HomeNavDock.scrimReach,
                      child: IgnorePointer(child: DockScrim(shown: fade)),
                    ),
                    Positioned(
                      left: 0,
                      right: 0,
                      bottom: widget.gap,
                      height: EventBottomBar.height,
                      // The middle holds while the width glides, and follows a
                      // page that turns or resizes at once.
                      child: Center(
                        child: AnimatedContainer(
                          duration: still
                              ? Duration.zero
                              : const Duration(milliseconds: 240),
                          curve: Curves.easeOutCubic,
                          onEnd: _onResized,
                          width: width,
                          height: EventBottomBar.height,
                          child: Stack(
                            fit: StackFit.expand,
                            children: [
                              // Laid out (the glass flies back to it) but not drawn
                              // while the search has it.
                              KeyedSubtree(
                                key: _glass,
                                child: Opacity(
                                  opacity: carried ? 0 : 1,
                                  child: GlassSurface(
                                    borderRadius: BorderRadius.circular(
                                      EventBottomBar.height / 2,
                                    ),
                                    child: const SizedBox.expand(),
                                  ),
                                ),
                              ),
                              ClipRRect(
                                clipBehavior: clips
                                    ? Clip.antiAlias
                                    : Clip.none,
                                borderRadius: BorderRadius.circular(
                                  EventBottomBar.height / 2,
                                ),
                                child: OverflowBox(
                                  alignment: Alignment.centerRight,
                                  minWidth: 0,
                                  maxWidth: double.infinity,
                                  child: Padding(
                                    padding: const EdgeInsets.symmetric(
                                      horizontal: EventBottomBar.padding,
                                    ),
                                    child: row,
                                  ),
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                    ),
                  ],
                );
              },
            ),
          ),
        ),
      ),
    );
  }
}

/// One mark: its target, its press, and while it is on a soft blue ground.
class _BarMark extends StatelessWidget {
  const _BarMark(this.action, {super.key});

  final EventBarAction action;

  void _activate(BuildContext context) {
    action.haptic();
    action.onTap?.call();
    action.onTapFrom?.call(context);
  }

  @override
  Widget build(BuildContext context) {
    final style = GlassStyle.of(context);
    final accent = context.colors.accentText;
    final on = action.on ?? false;
    final enabled = action.onTap != null || action.onTapFrom != null;
    final ink = !enabled
        ? style.ink.withValues(alpha: style.ink.a * 0.4)
        : on
        ? accent
        : style.ink;
    final count = action.badgeCount;
    return Tooltip(
      message: action.label,
      excludeFromSemantics: true,
      child: Semantics(
        key: ValueKey('event_${action.id}_fab'),
        container: true,
        button: true,
        toggled: action.on,
        enabled: enabled,
        label: count > 0 ? '${action.label}, $count unread' : action.label,
        onTap: enabled ? () => _activate(context) : null,
        excludeSemantics: true,
        child: GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTap: enabled ? () => _activate(context) : null,
          child: SizedBox(
            width: EventBottomBar.slot,
            height: EventBottomBar.height,
            child: PressSpring(
              pressedScale: 0.9,
              child: Stack(
                clipBehavior: Clip.none,
                alignment: Alignment.center,
                children: [
                  action.glyph(ink, EventBottomBar.mark),
                  if (count > 0)
                    Positioned(
                      top: -6,
                      right: -10,
                      child: SearchCountBadge(count: count, diameter: 16),
                    ),
                ],
              ),
              builder: (context, press, child) => Center(
                child: AnimatedContainer(
                  duration: const Duration(milliseconds: 160),
                  width: EventBottomBar.slot,
                  // As far from the bar's rim above as at its end.
                  height: EventBottomBar.height - 2 * EventBottomBar.padding,
                  alignment: Alignment.center,
                  decoration: BoxDecoration(
                    color: accent.withValues(alpha: on ? 0.18 : 0),
                    borderRadius: BorderRadius.circular(
                      EventBottomBar.height / 2,
                    ),
                  ),
                  child: Transform.scale(scale: 1 - 0.1 * press, child: child),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// Stands the [EventBottomBar] at the foot of the page. The bar holds the
/// room under it itself, and stays there when the keyboard comes up over it.
class EventBottomBarLocation extends FloatingActionButtonLocation {
  const EventBottomBarLocation();

  @override
  Offset getOffset(ScaffoldPrelayoutGeometry geometry) => Offset(
    0,
    geometry.scaffoldSize.height - geometry.floatingActionButtonSize.height,
  );

  @override
  String toString() => 'EventBottomBarLocation()';
}
