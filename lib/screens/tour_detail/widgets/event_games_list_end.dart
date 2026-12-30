import 'dart:math' as math;

import 'package:chessever2/screens/tour_detail/widgets/event_bottom_bar.dart';
import 'package:chessever2/utils/responsive_helper.dart';
import 'package:chessever2/widgets/search_mode/search_mode.dart';
import 'package:flutter/material.dart';

/// Where an event's Games list ends, as its last row (the board list, the
/// team matchup list and Combined alike): clear of the home indicator, and
/// of the page's bar ([EventBottomBar]) over the list.
///
/// That room is the shared [SearchModeListEnd]: it gives way on the search
/// mode's own timeline as the Games search opens (the bar leaves with it) and
/// grows back as it closes, so a reader at the very end of the list sees it
/// settle with the morph instead of jumping by the bar's height, as on every
/// other Games list.
class EventGamesListEnd extends StatelessWidget {
  const EventGamesListEnd({super.key});

  /// Between the list's last row and the bottom edge whatever floats: the
  /// list's own margin.
  static double get margin => 8.sp;

  /// Where a Standings or Players table ends: clear of the bar over it
  /// ([EventBottomBar.reach]), or of the keyboard when that is higher.
  static double tableEnd(BuildContext context) => math.max(
    MediaQuery.viewInsetsOf(context).bottom + 16.sp,
    EventBottomBar.reach(context) + margin,
  );

  @override
  Widget build(BuildContext context) {
    final indicator = MediaQuery.viewPaddingOf(context).bottom;
    return SearchModeListEnd(
      base: indicator + margin,
      buttons: EventBottomBar.reach(context) - indicator,
    );
  }
}
