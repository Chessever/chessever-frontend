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
    final color = Color(
      0xff000000 |
          int.parse((content['color'] as String).substring(1), radix: 16),
    );
    final textColor = color.computeLuminance() > .179
        ? Colors.black
        : Colors.white;
    final stripText = _AnnouncementText(
      text: text,
      color: textColor,
      linked: destination != null,
      allowScroll: !reduceMotion && content['textMode'] != 'multiline',
    );
    return SafeArea(
      bottom: false,
      child: Material(
        color: color,
        child: ConstrainedBox(
          constraints: BoxConstraints(
            minHeight: (content['height'] as num).toDouble(),
          ),
          child: Row(
            children: [
              Expanded(
                child: destination == null
                    ? Padding(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 12,
                          vertical: 8,
                        ),
                        child: stripText,
                      )
                    : TextButton(
                        style: TextButton.styleFrom(foregroundColor: textColor),
                        onPressed: () => open(destination),
                        child: stripText,
                      ),
              ),
              if (content['showCloseButton'] != false)
                Semantics(
                  label: 'Dismiss announcement',
                  child: IconButton(
                    color: textColor,
                    icon: const Icon(Icons.close),
                    onPressed: dismiss,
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
    required this.linked,
    required this.allowScroll,
  });

  final String text;
  final Color color;
  final bool linked;
  final bool allowScroll;

  @override
  Widget build(BuildContext context) {
    final style = DefaultTextStyle.of(context).style.copyWith(
      color: color,
      decoration: linked ? TextDecoration.underline : TextDecoration.none,
    );
    final label = Text(text, textAlign: TextAlign.center, style: style);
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
          key: ValueKey(text),
          text: text,
          style: style,
          width: width,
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
    required this.width,
    required this.height,
    super.key,
  });

  final String text;
  final TextStyle style;
  final double width;
  final double height;

  @override
  State<_ScrollingAnnouncementText> createState() =>
      _ScrollingAnnouncementTextState();
}

class _ScrollingAnnouncementTextState extends State<_ScrollingAnnouncementText>
    with SingleTickerProviderStateMixin {
  static const double _gap = 32;
  static const double _pixelsPerSecond = 36;
  late final AnimationController _motion;

  double get _distance => widget.width + _gap;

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
    if (oldWidget.width != widget.width) _start();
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
        child: SizedBox(
          width: double.infinity,
          height: widget.height,
          child: Stack(
            clipBehavior: Clip.hardEdge,
            children: [
              Positioned(
                left: -_distance,
                top: 0,
                child: AnimatedBuilder(
                  animation: _motion,
                  builder: (context, child) => Transform.translate(
                    offset: Offset(_motion.value * _distance, 0),
                    child: child,
                  ),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    textDirection: TextDirection.ltr,
                    children: [
                      label,
                      const SizedBox(width: _gap),
                      label,
                    ],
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
