import 'dart:async';
import 'dart:math' as math;
import 'package:flutter/cupertino.dart';
import 'package:flutter_watchos/flutter_watchos.dart';
import 'package:motor/motor.dart';
import '../core/watch_models.dart';
import '../core/watch_repository.dart';
import 'watch_realtime_scope.dart';

/// watchOS is always dark. The board is the identity, so every surface is
/// drawn from it: rows are a green-black lifted off the OLED floor toward the
/// dark square, never a stock UI-kit grey, and secondary type carries the same
/// faint green. Numbers read like a scoresheet (tabular figures). The system
/// face preserves Dynamic Type.
abstract final class WatchStyle {
  static const contentInset = 11.0;
  static const background = Color(0xFF000000);
  static const surface = Color(0xFF151A14);
  static const surfacePressed = Color(0xFF222A20);
  static const secondary = Color(0xFFADB5A8);
  static const disabled = Color(0xFF4F584C);
  static const ink = Color(0xFFF5F5F5);

  /// The phone's brand teal (kPrimaryColor), used where the phone uses it on
  /// a result: the winner's "1".
  static const win = Color(0xFF0FB4E5);

  /// The phone's kRedColor: the loser's "0".
  static const loss = Color(0xFFF5453A);

  /// A draw is neither side's result, so its "½" is passive: the phone's
  /// draw grey, quieter than ink and the coloured results.
  static const draw = Color(0xFF868C97);
  static const lightSquare = Color(0xFFBDC4B8);
  static const darkSquare = Color(0xFF596653);
  static const lastMove = Color(0x667F9648);
  static const heading = TextStyle(
    fontFamily: 'CupertinoSystemDisplay',
    fontSize: 21,
    fontWeight: FontWeight.w700,
    color: ink,
    height: 1.15,
  );
  static const body = TextStyle(
    fontFamily: 'CupertinoSystemText',
    fontSize: 16,
    color: ink,
    height: 1.25,
  );
  static const caption = TextStyle(
    fontFamily: 'CupertinoSystemText',
    fontSize: 12,
    color: secondary,
    height: 1.3,
  );

  /// Clocks, scores and ratings: fixed-width digits so a ticking clock or a
  /// column of scores never shifts sideways.
  static const figures = TextStyle(
    fontFamily: 'CupertinoSystemText',
    fontSize: 12,
    color: secondary,
    height: 1.3,
    fontFeatures: [FontFeature.tabularFigures()],
  );

  /// Press feedback shared by every target: a short spring to 0.97, the same
  /// motion as the phone's tab bar.
  static const press = CupertinoMotion.snappy(
    duration: Duration(milliseconds: 220),
  );
}

/// A tap target that answers the finger: it settles to 0.97 on a spring and
/// hands its pressed state to [builder] for a tonal lift. Reduce Motion keeps
/// the tonal change and drops the scale. Semantics match a button; the
/// minimum target is 44 points.
class WatchPressable extends StatefulWidget {
  const WatchPressable({
    super.key,
    required this.onPressed,
    required this.builder,
  });
  final VoidCallback? onPressed;
  final Widget Function(BuildContext context, bool pressed) builder;

  @override
  State<WatchPressable> createState() => _WatchPressableState();
}

class _WatchPressableState extends State<WatchPressable> {
  bool _pressed = false;

  void _set(bool value) {
    if (_pressed != value && mounted) setState(() => _pressed = value);
  }

  @override
  Widget build(BuildContext context) {
    final enabled = widget.onPressed != null;
    return Semantics(
      button: true,
      enabled: enabled,
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTapDown: enabled ? (_) => _set(true) : null,
        onTapUp: enabled ? (_) => _set(false) : null,
        onTapCancel: enabled ? () => _set(false) : null,
        onTap: widget.onPressed,
        child: ConstrainedBox(
          constraints: const BoxConstraints(minWidth: 44, minHeight: 44),
          child: SingleMotionBuilder(
            motion: WatchStyle.press,
            value: _pressed ? 0.97 : 1.0,
            active: !MediaQuery.disableAnimationsOf(context),
            builder: (context, scale, child) =>
                Transform.scale(scale: scale, child: child),
            child: widget.builder(context, _pressed),
          ),
        ),
      ),
    );
  }
}

class WatchPage extends StatelessWidget {
  const WatchPage({
    super.key,
    required this.title,
    required this.children,
    this.onRefresh,
    this.refreshing = false,
    this.root = false,
    this.boardFirst = false,
    this.boardBackLabel = 'Back to games',
    this.scrollController,
    this.header,
  });
  final String title;

  /// Replaces the plain title heading with a composed header (the event
  /// hero). The title still names the page for VoiceOver.
  final Widget? header;
  final List<Widget> children;
  final Future<void> Function()? onRefresh;
  final bool refreshing;
  final bool root;
  final bool boardFirst;
  final String boardBackLabel;
  final ScrollController? scrollController;

  @override
  Widget build(BuildContext context) {
    final insets = MediaQuery.paddingOf(context);
    return CupertinoPageScaffold(
      backgroundColor: WatchStyle.background,
      child: _ClockEdge(
        child: WatchCrownScroll(
          child: CustomScrollView(
            controller: scrollController,
            physics: const WatchScrollPhysics(
              parent: AlwaysScrollableScrollPhysics(),
            ),
            slivers: [
              // Native Crown overscroll and finger drags share the same scroll
              // position. The Cupertino control arms beyond the threshold and
              // refreshes once on release, retaining its extent until completion.
              if (onRefresh != null)
                CupertinoSliverRefreshControl(
                  refreshTriggerPullDistance: 52,
                  refreshIndicatorExtent: 32,
                  onRefresh: onRefresh,
                ),
              SliverPadding(
                padding: EdgeInsets.fromLTRB(
                  insets.left + 5,
                  WatchStatusBar.heightOf(context) + 4,
                  insets.right + 5,
                  insets.bottom + 16,
                ),
                sliver: SliverList.list(
                  children: [
                    if (!root && !boardFirst && header == null)
                      Align(
                        alignment: Alignment.centerLeft,
                        child: WatchPressable(
                          onPressed: () {
                            WatchHaptics.click();
                            Navigator.of(context).maybePop();
                          },
                          builder: (context, _) => const Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Icon(
                                CupertinoIcons.chevron_back,
                                size: 18,
                                color: WatchStyle.ink,
                              ),
                              SizedBox(width: 4),
                              Text('Back', style: WatchStyle.body),
                            ],
                          ),
                        ),
                      ),
                    if (!boardFirst && header != null)
                      Semantics(header: true, label: title, child: header),
                    if (!boardFirst && header == null)
                      Semantics(
                        header: true,
                        child: Padding(
                          padding: const EdgeInsets.fromLTRB(
                            WatchStyle.contentInset,
                            0,
                            WatchStyle.contentInset,
                            12,
                          ),
                          child: Text(title, style: WatchStyle.heading),
                        ),
                      ),
                    ...children,
                    if (boardFirst || (header != null && !root))
                      WatchRow(
                        label: boardBackLabel,
                        showChevron: false,
                        icon: CupertinoIcons.chevron_back,
                        onTap: () => Navigator.of(context).maybePop(),
                      ),
                    if (onRefresh != null)
                      WatchRow(
                        label: 'Refresh',
                        showChevron: false,
                        icon: CupertinoIcons.refresh,
                        onTap: refreshing ? null : onRefresh,
                        trailing: refreshing
                            ? const CupertinoActivityIndicator(radius: 7)
                            : null,
                      ),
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

/// watchOS fades a list out under the system clock as it scrolls; without
/// it a row runs straight into the time. The page is pure black, so a black
/// veil over the band reads as the content fading. At
/// rest it is invisible: the band row (mark or back chevron) stays crisp.
class _ClockEdge extends StatefulWidget {
  const _ClockEdge({required this.child});
  final Widget child;
  @override
  State<_ClockEdge> createState() => _ClockEdgeState();
}

class _ClockEdgeState extends State<_ClockEdge> {
  final _scrolled = ValueNotifier<double>(0);
  double _nextStrength = 0;
  bool _queued = false;

  @override
  void dispose() {
    _scrolled.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final band = WatchStatusBar.heightOf(context);
    return NotificationListener<ScrollNotification>(
      onNotification: (notification) {
        if (notification.depth == 0) {
          final pixels = notification.metrics.pixels;
          _nextStrength = (pixels / math.max(band, 1)).clamp(0.0, 1.0);
          // Refresh slivers may correct their extent during layout. Update
          // the veil after that frame, rather than rebuilding during layout.
          if (!_queued) {
            _queued = true;
            WidgetsBinding.instance.addPostFrameCallback((_) {
              _queued = false;
              if (mounted) _scrolled.value = _nextStrength;
            });
          }
        }
        return false;
      },
      child: Stack(
        children: [
          widget.child,
          Positioned(
            top: 0,
            left: 0,
            right: 0,
            height: band,
            child: IgnorePointer(
              child: ValueListenableBuilder<double>(
                valueListenable: _scrolled,
                builder: (context, strength, _) => strength == 0
                    ? const SizedBox.shrink()
                    : Opacity(
                        opacity: strength,
                        child: const DecoratedBox(
                          decoration: BoxDecoration(
                            gradient: LinearGradient(
                              begin: Alignment.topCenter,
                              end: Alignment.bottomCenter,
                              colors: [
                                WatchStyle.background,
                                WatchStyle.background,
                                Color(0x00000000),
                              ],
                              stops: [0, 0.62, 1],
                            ),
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
}

class WatchRow extends StatelessWidget {
  const WatchRow({
    super.key,
    required this.label,
    this.detail,
    this.value,
    this.valueLit = false,
    this.trailing,
    this.visual,
    this.icon,
    this.leading,
    this.onTap,
    this.semanticLabel,
    this.showChevron = true,
    this.maxLines = 2,
  });
  final String label;
  final String? detail;

  /// A figure set flush right on the detail line (a clock, a score), in
  /// tabular digits. [valueLit] raises it to ink, e.g. the side to move.
  final String? value;
  final bool valueLit;
  final Widget? trailing;
  final Widget? visual;
  final IconData? icon;

  /// A mark ahead of the text, centred on the row (a game's result).
  final Widget? leading;
  final VoidCallback? onTap;
  final String? semanticLabel;
  final bool showChevron;

  /// Long event names hold to two lines instead of a four-line staircase;
  /// VoiceOver still reads the whole name.
  final int maxLines;

  Widget _details(BuildContext context) {
    final mark = visual == null ? null : ExcludeSemantics(child: visual!);
    final figure = value == null
        ? null
        : Text(
            value!,
            style: WatchStyle.figures.copyWith(
              color: valueLit ? WatchStyle.ink : null,
              fontWeight: valueLit ? FontWeight.w600 : null,
            ),
          );
    if (MediaQuery.textScalerOf(context).scale(12) >= 18) {
      // A large clock and the player's marks need separate lines on a watch.
      // Preserve their reading size rather than squeezing or clipping them.
      return Wrap(
        spacing: 6,
        runSpacing: 4,
        crossAxisAlignment: WrapCrossAlignment.center,
        children: [
          ?mark,
          if (detail != null) Text(detail!, style: WatchStyle.figures),
          ?figure,
        ],
      );
    }
    final lead = Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        if (mark != null) ...[mark, const SizedBox(width: 6)],
        if (detail != null)
          Flexible(
            child: Text(
              detail!,
              maxLines: 1,
              softWrap: false,
              overflow: TextOverflow.ellipsis,
              style: WatchStyle.figures,
            ),
          ),
      ],
    );
    if (figure == null) return lead;
    // The figure sits flush right beside the marks; on a row too narrow for
    // both (a result mark ahead, a long clock) it drops under them instead
    // of overflowing.
    return OverflowBar(
      alignment: MainAxisAlignment.spaceBetween,
      spacing: 6,
      overflowSpacing: 2,
      children: [lead, figure],
    );
  }

  @override
  Widget build(BuildContext context) {
    final accessory =
        trailing ??
        (onTap == null || !showChevron
            ? null
            : const Icon(
                CupertinoIcons.chevron_forward,
                size: 13,
                color: WatchStyle.secondary,
              ));
    Widget content(bool pressed) => Container(
      width: double.infinity,
      constraints: const BoxConstraints(minHeight: 48),
      padding: const EdgeInsets.all(WatchStyle.contentInset),
      decoration: BoxDecoration(
        color: pressed ? WatchStyle.surfacePressed : WatchStyle.surface,
        borderRadius: BorderRadius.circular(14),
      ),
      child: Row(
        children: [
          if (icon != null) ...[
            Icon(icon, size: 18, color: WatchStyle.secondary),
            const SizedBox(width: 8),
          ],
          if (leading != null) ...[leading!, const SizedBox(width: 9)],
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                _WatchRowLabel(label, maxLines: maxLines),
                if (detail != null || value != null) ...[
                  const SizedBox(height: 3),
                  _details(context),
                ],
              ],
            ),
          ),
          if (accessory != null) ...[const SizedBox(width: 6), accessory],
        ],
      ),
    );
    return Padding(
      padding: const EdgeInsets.only(bottom: 6),
      child: onTap == null
          ? content(false)
          : Semantics(
              label: semanticLabel,
              child: WatchPressable(
                onPressed: () {
                  WatchHaptics.click();
                  onTap!();
                },
                builder: (context, pressed) => content(pressed),
              ),
            ),
    );
  }
}

/// One size for every row label; long names end in an ellipsis on screen
/// while VoiceOver reads them whole.
class _WatchRowLabel extends StatelessWidget {
  const _WatchRowLabel(this.text, {this.maxLines = 2});
  final String text;
  final int maxLines;

  @override
  Widget build(BuildContext context) => Text(
    text,
    maxLines: maxLines,
    overflow: TextOverflow.ellipsis,
    style: WatchStyle.body.copyWith(fontWeight: FontWeight.w500),
  );
}

class WatchNote extends StatelessWidget {
  const WatchNote(this.text, {super.key}) : live = false;

  /// A note that appears in response to an action (a sync, a handoff, an
  /// error). It is a live region, so VoiceOver speaks it when it appears or
  /// changes instead of leaving the user to hunt for it.
  const WatchNote.status(this.text, {super.key}) : live = true;

  final String text;
  final bool live;
  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.fromLTRB(
      WatchStyle.contentInset,
      6,
      WatchStyle.contentInset,
      12,
    ),
    child: Semantics(
      liveRegion: live,
      child: Text(text, style: WatchStyle.caption),
    ),
  );
}

/// A player's name on one line, set whole when it fits and shortened only
/// when it does not (`Rapport, Richard` → `Rapport, R.`), so a narrow watch
/// keeps the surname readable instead of cutting it with an ellipsis.
/// VoiceOver always reads the full name.
class WatchFittedName extends StatelessWidget {
  const WatchFittedName(
    this.name, {
    super.key,
    required this.style,
    this.prefix = '',
    this.prefixStyle,
  });
  final String name;
  final TextStyle style;

  /// A short mark set before the name in [prefixStyle], the player's title
  /// ("GM"). It counts toward the fit and is never shortened.
  final String prefix;
  final TextStyle? prefixStyle;

  TextSpan _span(String shown) => TextSpan(
    style: style,
    children: [
      if (prefix.isNotEmpty) TextSpan(text: '$prefix ', style: prefixStyle),
      TextSpan(text: shown),
    ],
  );

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, constraints) {
      final scaler = MediaQuery.textScalerOf(context);
      final direction = Directionality.of(context);
      bool fits(String text) {
        final painter = TextPainter(
          text: _span(text),
          maxLines: 1,
          textScaler: scaler,
          textDirection: direction,
        )..layout();
        final ok = painter.width <= constraints.maxWidth;
        painter.dispose();
        return ok;
      }

      var shown = name;
      if (constraints.hasBoundedWidth && !fits(name)) {
        final short = watchShortName(name);
        final comma = name.indexOf(',');
        final surname = comma > 0 ? name.substring(0, comma).trim() : short;
        shown = fits(short) ? short : surname;
      }
      return Text.rich(
        _span(shown),
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
        semanticsLabel: prefix.isEmpty ? name : '$prefix $name',
      );
    },
  );
}

void watchPush(BuildContext context, Widget page) =>
    Navigator.of(context).push(CupertinoPageRoute<void>(builder: (_) => page));

/// Reusable data screen. Keeps real data on transient failures, makes retries
/// explicit, and only offers another page when the preceding one was full.
class WatchDataPage<T> extends StatefulWidget {
  const WatchDataPage({
    super.key,
    required this.title,
    required this.load,
    required this.items,
    this.pageSize,
    this.empty = 'Nothing here yet.',
    this.updates,
    this.sourceKey,
  });
  final String title;
  final Future<List<T>> Function(int offset) load;
  final List<Widget> Function(BuildContext context, List<T> data) items;
  final int? pageSize;
  final String empty;
  final Stream<WatchChange> Function()? updates;
  final Object? sourceKey;
  @override
  State<WatchDataPage<T>> createState() => _WatchDataPageState<T>();
}

class _WatchDataPageState<T> extends State<WatchDataPage<T>> {
  List<T> _data = [];
  bool _busy = false;
  bool _more = false;
  String? _error;
  bool _reloadPending = false;
  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load({bool more = false}) async {
    if (_busy) {
      if (!more) _reloadPending = true;
      return;
    }
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      final page = await widget.load(more ? _data.length : 0);
      if (!mounted) return;
      setState(() {
        _data = more ? [..._data, ...page] : page;
        _more = widget.pageSize != null && page.length == widget.pageSize;
      });
    } catch (_) {
      if (mounted) setState(() => _error = 'Could not update. Try again.');
    } finally {
      if (mounted) setState(() => _busy = false);
      if (mounted && _reloadPending) {
        _reloadPending = false;
        unawaited(_load());
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final page = WatchPage(
      title: widget.title,
      onRefresh: () => _load(),
      refreshing: _busy,
      children: [
        if (_busy && _data.isEmpty)
          const Padding(
            padding: EdgeInsets.all(12),
            child: Center(child: CupertinoActivityIndicator()),
          ),
        if (_error != null) WatchNote.status(_error!),
        if (!_busy && _error == null && _data.isEmpty) WatchNote(widget.empty),
        ...widget.items(context, _data),
        if (_more && !_busy)
          WatchRow(label: 'Load more', onTap: () => _load(more: true)),
      ],
    );
    final updates = widget.updates;
    return updates == null
        ? page
        : WatchRealtimeScope(
            sourceKey: widget.sourceKey,
            subscribe: updates,
            onChange: (_) => unawaited(_load()),
            child: page,
          );
  }
}

/// One side's result in a game, the way a scoresheet reads it.
enum WatchOutcome {
  win('1', 'Won'),
  loss('0', 'Lost'),
  draw('½', 'Drew'),
  live('Live', 'Live'),
  pending('–', 'Scheduled');

  const WatchOutcome(this.mark, this.spoken);
  final String mark;
  final String spoken;

  bool get decided => this == win || this == loss || this == draw;

  /// Teal win, red loss, passive grey draw: the phone's result colours, so
  /// the outcome reads before any word on a glance at the wrist.
  Color get color => switch (this) {
    win => WatchStyle.win,
    loss => WatchStyle.loss,
    draw => WatchStyle.draw,
    live => WatchStyle.ink,
    pending => WatchStyle.disabled,
  };
}

WatchOutcome watchOutcome(String? status, {required bool white}) {
  if (watchIsLive(status)) return WatchOutcome.live;
  if (watchIsDraw(status)) return WatchOutcome.draw;
  return switch (status?.trim()) {
    '1-0' => white ? WatchOutcome.win : WatchOutcome.loss,
    '0-1' => white ? WatchOutcome.loss : WatchOutcome.win,
    _ => WatchOutcome.pending,
  };
}

/// A result set big at the head of a row, in a fixed column so the names
/// after it share one left edge.
class WatchResultMark extends StatelessWidget {
  const WatchResultMark(this.outcome, {super.key, this.compact = false});
  final WatchOutcome outcome;

  /// Text-sized and inline, for a detail line beside the side mark and flag
  /// (a game's player rows), so the name keeps the row's full width.
  final bool compact;

  @override
  Widget build(BuildContext context) => ExcludeSemantics(
    child: SizedBox(
      width: compact ? null : 30,
      child: Text(
        outcome.mark,
        textAlign: TextAlign.center,
        maxLines: 1,
        softWrap: false,
        style: WatchStyle.figures.copyWith(
          fontFamily: 'CupertinoSystemDisplay',
          fontSize: outcome == WatchOutcome.live
              ? 12
              : compact
              ? 16
              : 30,
          height: 1,
          fontWeight: FontWeight.w700,
          color: outcome.color,
        ),
      ),
    ),
  );
}
