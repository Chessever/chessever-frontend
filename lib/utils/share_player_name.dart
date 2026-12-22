import 'dart:math' as math;

import 'package:flutter/material.dart';

/// The shorter ways a share card may write [name], longest first.
///
/// "Surname, Given" names keep the surname and give up the given names. A
/// name with no comma only ever loses a trailing lone initial ("Gukesh D"):
/// there is no telling which of its other words is the surname.
List<String> shareNameForms(String name) {
  final full = name.trim();
  final comma = full.indexOf(',');
  if (comma <= 0) {
    final initial = RegExp(r'\s+\S\.?$').firstMatch(full);
    return [full, if (initial != null) full.substring(0, initial.start)];
  }

  final surname = full.substring(0, comma).trim();
  final initials = full
      .substring(comma + 1)
      .trim()
      .split(RegExp(r'\s+'))
      .where((part) => part.isNotEmpty)
      .map((part) => '${part.characters.first}.')
      .join(' ');
  if (initials.isEmpty) return [full];
  return [full, '$surname, $initials', surname];
}

/// "GM Surname, Given" on one line of a share card, never cut mid-surname
/// while a shorter honest form fits.
///
/// A share image cannot be tapped or scrolled, so an ellipsis there is lost
/// information. The name gives up size a little first, then the given names
/// become initials; the ellipsis is only for a surname too long on its own.
class SharePlayerName extends StatelessWidget {
  const SharePlayerName({
    super.key,
    required this.name,
    required this.style,
    this.title,
    this.titleColor,
    this.shorten = true,
  });

  final String name;
  final String? title;
  final Color? titleColor;
  final TextStyle style;

  /// False for a team's name: it may be set smaller, never abbreviated.
  final bool shorten;

  /// The smallest a name is set, as a share of [style]'s size.
  static const _floor = 0.88;

  /// Below this, initials read better than a smaller full name.
  static const _fullNameFloor = 0.94;

  TextSpan _span(String form, double scale) {
    final size = (style.fontSize ?? 14) * scale;
    final sized = style.copyWith(fontSize: size);
    final titleText = (title ?? '').trim();
    return TextSpan(
      style: sized,
      children: [
        if (titleText.isNotEmpty)
          TextSpan(text: '$titleText ', style: TextStyle(color: titleColor)),
        TextSpan(text: form),
      ],
    );
  }

  double _widthOf(TextSpan span) {
    final painter = TextPainter(
      text: span,
      textDirection: TextDirection.ltr,
      maxLines: 1,
    )..layout();
    final width = painter.width;
    painter.dispose();
    return width;
  }

  TextSpan _fit(double maxWidth) {
    final forms = shorten ? shareNameForms(name) : [name.trim()];
    final canAbbreviate = forms.length > 1;
    for (var i = 0; i < forms.length; i++) {
      final floor = i == 0 && canAbbreviate ? _fullNameFloor : _floor;
      final natural = _widthOf(_span(forms[i], 1));
      if (natural <= maxWidth) return _span(forms[i], 1);
      // Text width tracks size closely; the half percent covers hinting.
      final scale = math.max(floor, maxWidth / natural - 0.005);
      final span = _span(forms[i], scale);
      if (_widthOf(span) <= maxWidth) return span;
    }
    // Even the shortest form is too long: keep the initial and cut the end.
    return _span(canAbbreviate ? forms[1] : forms.first, _floor);
  }

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder:
          // RichText, not Text: it must paint exactly what was measured, with
          // nothing merged in from the surrounding DefaultTextStyle.
          (context, constraints) => RichText(
            text: _fit(constraints.maxWidth),
            maxLines: 1,
            softWrap: false,
            overflow: TextOverflow.ellipsis,
          ),
    );
  }
}
