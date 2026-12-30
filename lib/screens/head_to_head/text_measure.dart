import 'package:flutter/painting.dart';

/// Sizes of one-line texts, kept for the widget that measures them so that a
/// rebuild does not lay the same words out again.
///
/// Each size is filed under everything it was measured with (the style and
/// the text scale included), so a window that resizes asks for a new one; a
/// font that arrives late drops them all. Held by a State, which disposes it.
class TextMeasure {
  TextMeasure() {
    PaintingBinding.instance.systemFonts.addListener(_sizes.clear);
  }

  /// Plenty for one widget; a safety net for one that keeps changing words.
  static const _most = 64;

  final _sizes = <(String, TextStyle, TextDirection, TextScaler), Size>{};

  /// The size of [text] on one line in [style], with all the room it wants.
  Size line(
    String text,
    TextStyle style, {
    required TextDirection direction,
    required TextScaler scaler,
  }) {
    final key = (text, style, direction, scaler);
    final known = _sizes[key];
    if (known != null) return known;
    final painter = TextPainter(
      text: TextSpan(text: text, style: style),
      textDirection: direction,
      textScaler: scaler,
      maxLines: 1,
    )..layout();
    final size = painter.size;
    painter.dispose();
    if (_sizes.length >= _most) _sizes.clear();
    return _sizes[key] = size;
  }

  void dispose() {
    PaintingBinding.instance.systemFonts.removeListener(_sizes.clear);
  }
}
