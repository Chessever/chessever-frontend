import 'dart:math' as math;

import 'package:chessever2/widgets/home_top_bar.dart' show PageTitle;
import 'package:chessever2/widgets/search_mode/search_mode.dart'
    show PageBackButton, SearchHeaderMetrics;
import 'package:flutter/material.dart';

/// A pushed page's top row: the back
/// chevron on the leading inset, the centred [PageTitle], and bare glyph
/// controls whose ink ends on the page gutter.
class PageHeaderRow extends StatelessWidget {
  const PageHeaderRow({
    super.key,
    required this.title,
    this.trailing = const [],
  });

  final String title;
  final List<Widget> trailing;

  @override
  Widget build(BuildContext context) => SizedBox(
    height: SearchHeaderMetrics.rowHeight,
    child: NavigationToolbar(
      middleSpacing: 8,
      leading: Padding(
        padding: EdgeInsetsDirectional.only(
          start: SearchHeaderMetrics.leadingInset,
        ),
        child: const Center(widthFactor: 1, child: PageBackButton()),
      ),
      middle: PageTitle(title),
      trailing: trailing.isEmpty
          ? null
          : Padding(
              padding: EdgeInsetsDirectional.only(
                end: math.max(
                  0.0,
                  SearchHeaderMetrics.gutter -
                      SearchHeaderMetrics.trailingReach,
                ),
              ),
              child: Row(mainAxisSize: MainAxisSize.min, children: trailing),
            ),
    ),
  );
}
