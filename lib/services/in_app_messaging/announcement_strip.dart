import 'dart:math' as math;

import 'package:cached_network_image/cached_network_image.dart';
import 'package:chessever2/theme/app_colors.dart';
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
    // The colors, height and moving text beside a card are for builds that
    // cannot draw one.
    if (content['card'] == true) {
      return _AnnouncementCard(
        text: text,
        line: (content['line'] as String?)?.trim() ?? '',
        image: (content['image'] as String?)?.trim() ?? '',
        open: destination == null ? null : () => open(destination),
        dismiss: content['showCloseButton'] == false ? null : dismiss,
      );
    }
    final transparent = content['transparentBackground'] == true;
    final rawColorHex = content['color'] as String?;
    final colorRgb = rawColorHex == null
        ? null
        : int.tryParse(rawColorHex.replaceFirst('#', ''), radix: 16);
    final color = transparent
        ? Colors.transparent
        : Color(0xff000000 | (colorRgb ?? 0));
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

/// A picture, a headline and a line that stand still, in the app's colors.
class _AnnouncementCard extends StatelessWidget {
  const _AnnouncementCard({
    required this.text,
    required this.line,
    required this.image,
    required this.open,
    required this.dismiss,
  });

  final String text;
  final String line;
  final String image;
  final VoidCallback? open;
  final VoidCallback? dismiss;

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    return ColoredBox(
      color: colors.background,
      child: SafeArea(
        left: false,
        right: false,
        bottom: false,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(12, 4, 12, 6),
          child: Material(
            color: colors.surface,
            borderRadius: BorderRadius.circular(16),
            clipBehavior: Clip.antiAlias,
            child: MediaQuery.withClampedTextScaling(
              maxScaleFactor: 1.4,
              child: Row(
                children: [
                  Expanded(
                    child: Semantics(
                      link: open != null,
                      child: InkWell(
                        onTap: open,
                        child: Padding(
                          padding: const EdgeInsets.all(10),
                          child: Row(
                            children: [
                              if (image.isNotEmpty) ...[
                                ClipRRect(
                                  borderRadius: BorderRadius.circular(10),
                                  child: CachedNetworkImage(
                                    imageUrl: image,
                                    width: 46,
                                    height: 46,
                                    memCacheWidth: 184,
                                    fit: BoxFit.cover,
                                    alignment: const Alignment(0, -.24),
                                    placeholder: (_, _) => ColoredBox(
                                      color: colors.surfaceRecessed,
                                    ),
                                    errorWidget: (_, _, _) => ColoredBox(
                                      color: colors.surfaceRecessed,
                                    ),
                                  ),
                                ),
                                const SizedBox(width: 12),
                              ],
                              Expanded(
                                child: Column(
                                  mainAxisSize: MainAxisSize.min,
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Text(
                                      text,
                                      maxLines: 2,
                                      overflow: TextOverflow.ellipsis,
                                      style: TextStyle(
                                        fontFamily: 'InterDisplay',
                                        fontSize: 16,
                                        height: 1.25,
                                        fontWeight: FontWeight.w700,
                                        color: colors.textPrimary,
                                      ),
                                    ),
                                    if (line.isNotEmpty)
                                      Padding(
                                        padding: const EdgeInsets.only(top: 2),
                                        child: Text(
                                          line,
                                          maxLines: 2,
                                          overflow: TextOverflow.ellipsis,
                                          style: TextStyle(
                                            fontFamily: 'InterDisplay',
                                            fontSize: 14,
                                            height: 1.3,
                                            color: colors.textSecondary,
                                          ),
                                        ),
                                      ),
                                  ],
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                    ),
                  ),
                  if (dismiss case final dismiss?)
                    IconButton(
                      tooltip: 'Dismiss announcement',
                      onPressed: dismiss,
                      style: IconButton.styleFrom(
                        fixedSize: const Size.square(44),
                      ),
                      icon: Icon(
                        Icons.close_rounded,
                        size: 20,
                        color: colors.iconSecondary,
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

class _AnnouncementText extends StatefulWidget {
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
  State<_AnnouncementText> createState() => _AnnouncementTextState();
}

class _AnnouncementTextState extends State<_AnnouncementText> {
  String? _measuredText;
  TextStyle? _measuredStyle;
  TextDirection? _measuredDirection;
  TextScaler? _measuredScaler;
  Locale? _measuredLocale;
  Size? _measuredSize;

  Size _measure({
    required String text,
    required TextStyle style,
    required TextDirection direction,
    required TextScaler scaler,
    required Locale? locale,
  }) {
    if (_measuredSize != null &&
        _measuredText == text &&
        _measuredStyle == style &&
        _measuredDirection == direction &&
        _measuredScaler == scaler &&
        _measuredLocale == locale) {
      return _measuredSize!;
    }
    final painter = TextPainter(
      text: TextSpan(text: text, style: style),
      textDirection: direction,
      textScaler: scaler,
      locale: locale,
      maxLines: 1,
    )..layout();
    final size = Size(painter.width, painter.height);
    painter.dispose();
    _measuredText = text;
    _measuredStyle = style;
    _measuredDirection = direction;
    _measuredScaler = scaler;
    _measuredLocale = locale;
    _measuredSize = size;
    return size;
  }

  @override
  Widget build(BuildContext context) {
    final defaultStyle = widget.linked
        ? Theme.of(context).textTheme.labelLarge ??
              DefaultTextStyle.of(context).style
        : DefaultTextStyle.of(context).style;
    final style = defaultStyle.copyWith(
      color: widget.color,
      fontSize: widget.fontSize,
      decoration: widget.linked
          ? TextDecoration.underline
          : TextDecoration.none,
    );
    final label = Center(
      child: SingleChildScrollView(
        primary: false,
        child: Text(widget.text, textAlign: TextAlign.center, style: style),
      ),
    );
    if (!widget.allowScroll ||
        MediaQuery.disableAnimationsOf(context) ||
        MediaQuery.accessibleNavigationOf(context)) {
      return label;
    }
    final direction = Directionality.of(context);
    final scaler = MediaQuery.textScalerOf(context);
    final locale = Localizations.maybeLocaleOf(context);
    return LayoutBuilder(
      builder: (context, constraints) {
        if (!constraints.hasBoundedWidth || constraints.maxWidth <= 0) {
          return label;
        }
        final size = _measure(
          text: widget.text,
          style: style,
          direction: direction,
          scaler: scaler,
          locale: locale,
        );
        if (size.width <= constraints.maxWidth) return label;
        return RepaintBoundary(
          child: _ScrollingAnnouncementText(
            key: ValueKey((widget.text, widget.reverse)),
            text: widget.text,
            style: style,
            textWidth: size.width,
            viewportWidth: constraints.maxWidth,
            reverse: widget.reverse,
            height: size.height,
          ),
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
