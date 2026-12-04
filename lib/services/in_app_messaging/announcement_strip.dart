import 'dart:math' as math;

import 'package:flutter/material.dart';

import 'message.dart';

class InAppAnnouncementStrip extends StatelessWidget {
  const InAppAnnouncementStrip({
    required this.message,
    required this.open,
    required this.dismiss,
    this.reduceMotion = false,
    super.key,
  });
  final InAppMessage message;
  final ValueChanged<Uri> open;
  final VoidCallback dismiss;
  final bool reduceMotion;

  @override
  Widget build(BuildContext context) {
    final content = message.content;
    final url = (content['url'] as String?)?.trim();
    final destination = url == null || url.isEmpty ? null : Uri.tryParse(url);
    final text = content['text'] as String;
    final transparent = content['transparentBackground'] == true;
    final color = transparent
        ? Colors.transparent
        : Color(
            0xff000000 |
                int.parse((content['color'] as String).substring(1), radix: 16),
          );
    final textHex = content['textColor'] as String?;
    final textRgb = textHex == null
        ? null
        : int.tryParse(textHex.replaceFirst('#', ''), radix: 16);
    final foreground = transparent
        ? Theme.of(context).colorScheme.onSurface
        : color.computeLuminance() > .179
        ? Colors.black
        : Colors.white;
    final textColor = textRgb == null
        ? foreground
        : Color(0xff000000 | textRgb);
    final height = math.min(
      (content['height'] as num).toDouble(),
      math.max(
        0.0,
        MediaQuery.sizeOf(context).height - MediaQuery.paddingOf(context).top,
      ),
    );
    final stripText = _AnnouncementText(
      text: text,
      color: textColor,
      fontSize: (content['textSize'] as num?)?.toDouble(),
      linked: destination != null,
      allowScroll: !reduceMotion && content['textMode'] != 'multiline',
      reverse: content['scrollDirection'] == 'right-to-left',
    );
    return SafeArea(
      left: false,
      right: false,
      bottom: false,
      child: Material(
        color: color,
        child: SizedBox(
          height: height,
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Expanded(
                child: destination == null
                    ? stripText
                    : Semantics(
                        link: true,
                        child: InkWell(
                          onTap: () => open(destination),
                          child: stripText,
                        ),
                      ),
              ),
              if (content['showCloseButton'] != false)
                SizedBox(
                  width: math.min(height, 44),
                  child: Semantics(
                    label: 'Dismiss announcement',
                    button: true,
                    child: InkWell(
                      onTap: dismiss,
                      child: Icon(
                        Icons.close,
                        color: foreground,
                        size: math.min(height, 24),
                      ),
                    ),
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }
}

class _AnnouncementText extends StatelessWidget {
  const _AnnouncementText({
    required this.text,
    required this.color,
    required this.fontSize,
    required this.linked,
    required this.allowScroll,
    required this.reverse,
  });

  final String text;
  final Color color;
  final double? fontSize;
  final bool linked;
  final bool allowScroll;
  final bool reverse;

  @override
  Widget build(BuildContext context) {
    final defaultStyle = linked
        ? Theme.of(context).textTheme.labelLarge ??
              DefaultTextStyle.of(context).style
        : DefaultTextStyle.of(context).style;
    final style = defaultStyle.copyWith(
      color: color,
      fontSize: fontSize,
      decoration: linked ? TextDecoration.underline : TextDecoration.none,
    );
    final label = Center(
      child: SingleChildScrollView(
        primary: false,
        child: Text(text, textAlign: TextAlign.center, style: style),
      ),
    );
    if (!allowScroll ||
        MediaQuery.disableAnimationsOf(context) ||
        MediaQuery.accessibleNavigationOf(context)) {
      return label;
    }
    return LayoutBuilder(
      builder: (context, constraints) {
        if (!constraints.hasBoundedWidth || constraints.maxWidth <= 0) {
          return label;
        }
        final painter = TextPainter(
          text: TextSpan(text: text, style: style),
          textDirection: Directionality.of(context),
          textScaler: MediaQuery.textScalerOf(context),
          locale: Localizations.maybeLocaleOf(context),
          maxLines: 1,
        )..layout();
        final width = painter.width;
        final height = painter.height;
        painter.dispose();
        if (width <= constraints.maxWidth) return label;
        return _ScrollingAnnouncementText(
          key: ValueKey((text, reverse)),
          text: text,
          style: style,
          textWidth: width,
          viewportWidth: constraints.maxWidth,
          reverse: reverse,
          height: height,
        );
      },
    );
  }
}

class _ScrollingAnnouncementText extends StatefulWidget {
  const _ScrollingAnnouncementText({
    required this.text,
    required this.style,
    required this.textWidth,
    required this.viewportWidth,
    required this.reverse,
    required this.height,
    super.key,
  });

  final String text;
  final TextStyle style;
  final double textWidth;
  final double viewportWidth;
  final bool reverse;
  final double height;

  @override
  State<_ScrollingAnnouncementText> createState() =>
      _ScrollingAnnouncementTextState();
}

class _ScrollingAnnouncementTextState extends State<_ScrollingAnnouncementText>
    with SingleTickerProviderStateMixin {
  static const double _pixelsPerSecond = 36;
  late final AnimationController _motion;

  double get _distance => widget.textWidth + widget.viewportWidth;

  @override
  void initState() {
    super.initState();
    _motion = AnimationController(vsync: this);
    _start();
  }

  void _start() {
    _motion.repeat(
      period: Duration(
        milliseconds: (_distance * 1000 / _pixelsPerSecond).round(),
      ),
    );
  }

  @override
  void didUpdateWidget(covariant _ScrollingAnnouncementText oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.textWidth != widget.textWidth ||
        oldWidget.viewportWidth != widget.viewportWidth) {
      _start();
    }
  }

  @override
  void dispose() {
    _motion.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final label = Text(
      widget.text,
      maxLines: 1,
      softWrap: false,
      style: widget.style,
    );
    return Semantics(
      label: widget.text,
      child: ExcludeSemantics(
        child: Center(
          child: SizedBox(
            width: widget.viewportWidth,
            height: widget.height,
            child: ClipRect(
              child: Stack(
                clipBehavior: Clip.none,
                children: [
                  Positioned(
                    left: -widget.textWidth,
                    top: 0,
                    child: AnimatedBuilder(
                      animation: _motion,
                      builder: (context, child) => Transform.translate(
                        offset: Offset(
                          (widget.reverse ? 1 - _motion.value : _motion.value) *
                              _distance,
                          0,
                        ),
                        child: child,
                      ),
                      child: label,
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}
