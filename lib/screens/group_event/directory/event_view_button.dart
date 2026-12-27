import 'package:chessever2/screens/group_event/directory/event_directory_reader.dart';
import 'package:chessever2/widgets/ink_fab.dart';
import 'package:flutter/material.dart';

/// Cycles the Events page through the list, the week chart and the month
/// chart. The glyph shows the view that is on now.
class EventViewButton extends StatelessWidget {
  const EventViewButton({
    super.key,
    required this.view,
    required this.onChanged,
  });

  final EventsView view;
  final ValueChanged<EventsView> onChanged;

  static EventsView _next(EventsView view) => switch (view) {
    EventsView.list => EventsView.weeks,
    EventsView.weeks => EventsView.months,
    EventsView.months => EventsView.list,
  };

  static IconData _icon(EventsView view) => switch (view) {
    EventsView.list => Icons.view_agenda_outlined,
    EventsView.weeks => Icons.view_timeline_outlined,
    EventsView.months => Icons.calendar_view_month_outlined,
  };

  static String _label(EventsView view) => switch (view) {
    EventsView.list => 'Events as a list. Show the week chart',
    EventsView.weeks => 'Week chart. Show the month chart',
    EventsView.months => 'Month chart. Show the list',
  };

  @override
  Widget build(BuildContext context) {
    final reduceMotion = MediaQuery.disableAnimationsOf(context);
    return InkFab(
      key: const ValueKey('events_view_fab'),
      label: _label(view),
      on: view != EventsView.list,
      glyph: (color, size) => AnimatedSwitcher(
        duration: reduceMotion
            ? Duration.zero
            : const Duration(milliseconds: 180),
        switchInCurve: Curves.easeOut,
        switchOutCurve: Curves.easeIn,
        transitionBuilder: (child, animation) {
          final icon = FadeTransition(opacity: animation, child: child);
          if (reduceMotion) return icon;
          return ScaleTransition(
            scale: Tween<double>(begin: 0.88, end: 1).animate(animation),
            child: icon,
          );
        },
        child: Icon(_icon(view), key: ValueKey(view), size: size, color: color),
      ),
      onTap: () => onChanged(_next(view)),
    );
  }
}
