import 'dart:math' as math;

import 'package:chessever2/utils/responsive_helper.dart';
import 'package:chessever2/services/discovery_dots/discovery_dot.dart';
import 'package:chessever2/theme/app_colors.dart';
import 'package:chessever2/widgets/discovery_dot.dart';
import 'package:flutter/material.dart';
import '../utils/app_typography.dart';
import 'package:chessever2/utils/text_scale.dart';

class SegmentedSwitcher extends StatefulWidget {
  final List<String> options;
  final int initialSelection;
  final int? currentSelection;
  final Function(int) onSelectionChanged;
  final Color? backgroundColor;
  final Color? selectedBackgroundColor;
  final Color? textColor;
  final Color? selectedTextColor;
  final double? borderRadius;
  final TextStyle? textStyle;
  final TextStyle? selectedTextStyle;
  final List<Widget>? optionLabels;
  final bool notifyOnReselect;

  /// What holding segment `index` does, or null to leave it press-only.
  /// Holding never selects the segment.
  final VoidCallback? Function(int index)? longPressFor;

  /// What assistive technology announces for a segment's long press.
  final String Function(int index)? longPressHint;

  /// A segment that runs an action instead of being selected (a trailing
  /// Add): return its callback, or null for an ordinary segment.
  final VoidCallback? Function(int index)? actionFor;

  /// When true, segments size to their content and scroll horizontally instead
  /// of splitting the width into equal thirds. Used for the 4-tab team layout.
  final bool isScrollable;

  /// How many segments the scrollable strip shows at once ([isScrollable]).
  final double visibleSegments;

  /// Lets compact screens keep scaled labels and 44dp tap targets clear.
  final double? height;

  /// Makes each segment a discovery-dot anchor named `<dotScope>.<label>`,
  /// e.g. `home.tab` + "My Space" is `home.tab.my_space`, so the admin console
  /// can point at a tab. Omitted: no segment is an anchor.
  final String? dotScope;

  const SegmentedSwitcher({
    super.key,
    required this.options,
    this.initialSelection = 0,
    this.currentSelection,
    required this.onSelectionChanged,
    this.backgroundColor,
    this.selectedBackgroundColor,
    this.textColor,
    this.selectedTextColor,
    this.borderRadius,
    this.textStyle,
    this.selectedTextStyle,
    this.optionLabels,
    this.notifyOnReselect = false,
    this.isScrollable = false,
    this.visibleSegments = 3,
    this.height,
    this.longPressFor,
    this.longPressHint,
    this.actionFor,
    this.dotScope,
  }) : assert(
         initialSelection >= 0 && initialSelection < options.length,
         'initialSelection must be within options range',
       ),
       assert(
         optionLabels == null || optionLabels.length == options.length,
         'optionLabels length must match options length',
       );

  /// The height every page's tab switch uses: 40 on the app's scale, grown
  /// with the reader's text size. Pass [height] only when the labels need
  /// more room than one line of text (Prep profile at large text sizes).
  static double standardHeight(BuildContext context) =>
      context.textExtent(40.h);

  @override
  State<SegmentedSwitcher> createState() => _SegmentedSwitcherState();
}

class _SegmentedSwitcherState extends State<SegmentedSwitcher> {
  late int _selectedIndex;

  // Scroll state for the scrollable (team) variant, so the selected tab is
  // kept centered in the strip — revealing the tabs on either side.
  // Made with the first layout, which knows where that tab stands.
  ScrollController? _scrollController;
  double _segmentWidth = 0;
  double _viewportWidth = 0;

  // What the strip was last centred for.
  int? _lastCenteredIndex;
  double _lastSegmentWidth = 0;
  double _lastViewportWidth = 0;

  @override
  void initState() {
    super.initState();
    _selectedIndex = widget.currentSelection ?? widget.initialSelection;
  }

  @override
  void dispose() {
    _scrollController?.dispose();
    super.dispose();
  }

  @override
  void didUpdateWidget(SegmentedSwitcher oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.currentSelection != null &&
        widget.currentSelection != _selectedIndex &&
        mounted) {
      _onSelectionChanged(widget.currentSelection!, fromExternal: true);
    }
  }

  /// The offset that centres the selected segment, before the strip's ends
  /// have their say.
  double get _centredOffset =>
      _selectedIndex * _segmentWidth + _segmentWidth / 2 - _viewportWidth / 2;

  void _noteCentered() {
    _lastCenteredIndex = _selectedIndex;
    _lastSegmentWidth = _segmentWidth;
    _lastViewportWidth = _viewportWidth;
  }

  /// The strip's controller, opening on the selected segment: there from the
  /// first frame, never at the start and then jumping to it.
  ScrollController _openStrip() {
    final kept = _scrollController;
    if (kept != null) return kept;
    final end = widget.options.length * _segmentWidth - _viewportWidth;
    _noteCentered();
    return _scrollController = ScrollController(
      initialScrollOffset: _centredOffset.clamp(0.0, math.max(0.0, end)),
      keepScrollOffset: false,
    );
  }

  /// Scrolls so the selected segment sits centered in the strip: gliding to
  /// another selection, at once when the strip changed its width (a phone
  /// that unfolds or turns).
  void _centerSelectedSegment() {
    final controller = _scrollController;
    if (!mounted || controller == null || !controller.hasClients) return;
    if (_segmentWidth <= 0) return;
    final resized =
        _lastSegmentWidth != _segmentWidth ||
        _lastViewportWidth != _viewportWidth;
    final first = _lastCenteredIndex == null;
    if (!resized && _lastCenteredIndex == _selectedIndex) return;
    final target = _centredOffset.clamp(
      0.0,
      controller.position.maxScrollExtent,
    );
    _noteCentered();
    if (first || resized) {
      controller.jumpTo(target);
    } else {
      controller.animateTo(
        target,
        duration: const Duration(milliseconds: 300),
        curve: Curves.easeInOutCubic,
      );
    }
  }

  /// A segment's tap target: select on tap, and run [longPressFor] on hold.
  Widget _segmentTarget(int index, {required Widget child}) {
    final onLongPress = widget.longPressFor?.call(index);
    final dotScope = widget.dotScope;
    final action = widget.actionFor?.call(index);
    final Widget target = GestureDetector(
      onTap: action ?? () => _onSelectionChanged(index),
      onLongPress: onLongPress,
      behavior: HitTestBehavior.opaque,
      child: dotScope == null
          ? child
          : DiscoveryDotAnchor(
              id: discoveryDotId(dotScope, widget.options[index]),
              selected: index == _selectedIndex,
              offset: const Offset(-10, 7),
              child: child,
            ),
    );
    final hint = onLongPress == null ? null : widget.longPressHint?.call(index);
    // Only the segments that announce a hold carry the extra semantics node.
    if (hint == null) return target;
    return Semantics(onLongPressHint: hint, child: target);
  }

  void _onSelectionChanged(int index, {bool fromExternal = false}) {
    if (!mounted) return;
    final isReselect = index == _selectedIndex;

    if (!isReselect) {
      setState(() {
        _selectedIndex = index;
      });
    }

    if (fromExternal) return;
    if (isReselect && !widget.notifyOnReselect) return;
    widget.onSelectionChanged(index);
  }

  @override
  Widget build(BuildContext context) {
    final backgroundColor = widget.backgroundColor ?? context.colors.popup;
    final selectedBackgroundColor =
        widget.selectedBackgroundColor ?? context.colors.popup;
    final textColor = widget.textColor ?? context.colors.tabInactive;
    final selectedTextColor =
        widget.selectedTextColor ?? context.colors.textPrimary;
    final borderRadius = widget.borderRadius ?? 8.br;

    final defaultTextStyle =
        widget.textStyle ??
        AppTypography.textSmMedium.copyWith(color: textColor);
    final defaultSelectedTextStyle =
        widget.selectedTextStyle ??
        AppTypography.textSmMedium.copyWith(color: selectedTextColor);

    if (widget.isScrollable) {
      // Each segment is exactly [visibleSegments] of the strip width (a third
      // by default), so the visible area always shows 3 tabs — identical to
      // the fixed layout — and any extra tab (the team "Players" tab) is
      // revealed by horizontal scroll.
      return LayoutBuilder(
        builder: (context, constraints) {
          final segmentWidth = constraints.maxWidth / widget.visibleSegments;
          _segmentWidth = segmentWidth;
          _viewportWidth = constraints.maxWidth;
          final controller = _openStrip();
          WidgetsBinding.instance.addPostFrameCallback(
            (_) => _centerSelectedSegment(),
          );
          return Container(
            height: widget.height ?? SegmentedSwitcher.standardHeight(context),
            decoration: BoxDecoration(
              color: backgroundColor,
              borderRadius: BorderRadius.circular(borderRadius),
            ),
            clipBehavior: Clip.antiAlias,
            child: SingleChildScrollView(
              controller: controller,
              scrollDirection: Axis.horizontal,
              physics: const ClampingScrollPhysics(),
              child: Row(
                children: List.generate(widget.options.length, (index) {
                  final isSelected = index == _selectedIndex;
                  final textOpacity = isSelected ? 1.0 : 0.7;
                  final style =
                      (isSelected ? defaultSelectedTextStyle : defaultTextStyle)
                          .copyWith(
                            color: (isSelected ? selectedTextColor : textColor)
                                .withValues(alpha: textOpacity),
                          );

                  return _segmentTarget(
                    index,
                    child: AnimatedContainer(
                      duration: const Duration(milliseconds: 250),
                      curve: Curves.easeInOutCubic,
                      width: segmentWidth,
                      alignment: Alignment.center,
                      padding: EdgeInsets.symmetric(vertical: 8.h),
                      decoration: BoxDecoration(
                        color: isSelected
                            ? selectedBackgroundColor
                            : Colors.transparent,
                        borderRadius: BorderRadius.circular(borderRadius),
                      ),
                      child: widget.optionLabels != null
                          ? DefaultTextStyle.merge(
                              style: style,
                              child: widget.optionLabels![index],
                            )
                          : Text(
                              widget.options[index],
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: style,
                            ),
                    ),
                  );
                }),
              ),
            ),
          );
        },
      );
    }

    // A strip that comes back later is centred afresh.
    _lastCenteredIndex = null;
    return Container(
      height: widget.height ?? SegmentedSwitcher.standardHeight(context),
      decoration: BoxDecoration(
        color: backgroundColor,
        borderRadius: BorderRadius.circular(borderRadius),
      ),
      child: Stack(
        children: [
          Positioned.fill(
            child: Row(
              children: List.generate(widget.options.length, (index) {
                final isSelected = index == _selectedIndex;
                final isFirst = index == 0;
                final isLast = index == widget.options.length - 1;

                return Expanded(
                  child: AnimatedContainer(
                    duration: const Duration(milliseconds: 250),
                    curve: Curves.easeInOutCubic,
                    decoration: BoxDecoration(
                      color: isSelected
                          ? selectedBackgroundColor
                          : Colors.transparent,
                      borderRadius: BorderRadius.only(
                        topLeft: Radius.circular(isFirst ? 12.0.br : 0.0),
                        bottomLeft: Radius.circular(isFirst ? 12.0.br : 0.0),
                        bottomRight: Radius.circular(isLast ? 12.0.br : 0.0),
                        topRight: Radius.circular(isLast ? 12.0.br : 0.0),
                      ),
                    ),
                  ),
                );
              }),
            ),
          ),
          Row(
            children: List.generate(widget.options.length, (index) {
              final isSelected = index == _selectedIndex;
              final textOpacity = isSelected ? 1.0 : 0.7;
              final style =
                  (isSelected ? defaultSelectedTextStyle : defaultTextStyle)
                      .copyWith(
                        color: (isSelected ? selectedTextColor : textColor)
                            .withValues(alpha: textOpacity),
                      );

              return Expanded(
                child: _segmentTarget(
                  index,
                  child: Container(
                    alignment: Alignment.center,
                    padding: EdgeInsets.symmetric(vertical: 8.h),
                    child: widget.optionLabels != null
                        ? DefaultTextStyle.merge(
                            style: style,
                            child: widget.optionLabels![index],
                          )
                        : Text(
                            widget.options[index],
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: style,
                          ),
                  ),
                ),
              );
            }),
          ),
        ],
      ),
    );
  }
}
