import 'package:flutter/material.dart';

/// Text that breaks into lines of about one length instead of leaving a
/// single word on the last. It never takes more lines than plain text would.
class EvenLines extends StatelessWidget {
  const EvenLines(this.span, {super.key, this.align = TextAlign.start});

  final TextSpan span;
  final TextAlign align;

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, box) => ConstrainedBox(
      constraints: BoxConstraints(maxWidth: _width(context, box.maxWidth)),
      child: Text.rich(span, textAlign: align),
    ),
  );

  /// The narrowest that still keeps the lines [room] gives.
  double _width(BuildContext context, double room) {
    final painter = TextPainter(
      text: TextSpan(
        style: DefaultTextStyle.of(context).style,
        children: [span],
      ),
      textDirection: Directionality.of(context),
      textScaler: MediaQuery.textScalerOf(context),
    );
    try {
      int lines(double width) {
        painter.layout(maxWidth: width);
        return painter.computeLineMetrics().length;
      }

      final most = lines(room);
      if (most < 2) return room;
      // No narrower than its longest word.
      var low = painter.minIntrinsicWidth;
      var high = room;
      while (high - low > 2) {
        final middle = (low + high) / 2;
        lines(middle) > most ? low = middle : high = middle;
      }
      // Room for rounding.
      return high + 1 > room ? room : high + 1;
    } finally {
      painter.dispose();
    }
  }
}
