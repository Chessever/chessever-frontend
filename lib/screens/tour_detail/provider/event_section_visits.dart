import 'package:chessever2/screens/tour_detail/provider/tour_selection_logic.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';

final eventSectionVisitsProvider = Provider<EventSectionVisits>(
  (ref) => EventSectionVisits(),
);

class _OpenPage {
  _OpenPage(this.eventId);

  final String? eventId;
  String? tourId;
  bool fromLink = false;
}

/// Compared by identity: two links may name the same section.
class _Link {
  _Link(this.eventId, this.tourId);

  final String eventId;
  final String tourId;
}

/// What an event opens on besides the reader's pick: the section each open
/// event page shows, the one shown when a page was left, and the one a link
/// asks for. [selectDefaultTour] weighs them. For this app session only.
class EventSectionVisits {
  EventSectionVisits({DateTime Function()? now}) : _now = now ?? DateTime.now;

  final DateTime Function() _now;

  /// The mounted event pages, oldest first.
  final _pages = <Object, _OpenPage>{};
  final _left = <String, SectionVisit>{};
  _Link? _link;

  void opened(Object page, String? eventId) =>
      _pages[page] = _OpenPage(eventId);

  /// [page] is gone. What it showed is the event's last visit, unless a link
  /// had chosen it.
  void left(Object page) {
    final closed = _pages.remove(page);
    final (eventId, tourId) = (closed?.eventId, closed?.tourId);
    if (closed == null || closed.fromLink) return;
    if (eventId == null || tourId == null) return;
    final now = _now();
    _left
      ..removeWhere((_, visit) => !isVisitFresh(visit, now))
      ..[eventId] = (id: tourId, leftAt: now);
  }

  /// The event's section on screen is now [tourId].
  void shown(String eventId, String tourId) {
    final page = _pages.values
        .where((page) => page.eventId == eventId)
        .lastOrNull;
    if (page == null || page.tourId == tourId) return;
    final fromLink = linkedSection(eventId) == tourId;
    // The link's own page is still to come: this one keeps what it showed.
    if (fromLink && page.tourId != null) return;
    page
      ..tourId = tourId
      ..fromLink = fromLink;
  }

  /// The reader picked [tourId]: every open page of the event follows.
  void picked(String eventId, String tourId) {
    if (_link?.eventId == eventId) _link = null;
    for (final page in _pages.values) {
      if (page.eventId != eventId) continue;
      page
        ..tourId = tourId
        ..fromLink = false;
    }
  }

  /// A link, notification or in-app jump opens the event on [tourId], or on
  /// no section of its own. Call the result once the page it opened is closed:
  /// the section is asked for only until then.
  void Function() openFromLink(String eventId, String? tourId) {
    final link = tourId == null ? null : _Link(eventId, tourId);
    _link = link;
    return () {
      if (identical(_link, link)) _link = null;
    };
  }

  String? linkedSection(String eventId) {
    final link = _link;
    return link?.eventId == eventId ? link?.tourId : null;
  }

  /// The section an open page of the event shows, else the one it was left on.
  SectionVisit? lastVisit(String eventId) {
    final open = _pages.values
        .where((page) => page.eventId == eventId && page.tourId != null)
        .lastOrNull;
    return open == null ? _left[eventId] : (id: open.tourId!, leftAt: null);
  }

  /// Whether a loaded event may keep showing [tourId] on a page that opens
  /// now. If not, its section is chosen anew.
  bool mayKeep(String eventId, String tourId) {
    final linked = linkedSection(eventId);
    if (linked != null) return linked == tourId;
    final visit = lastVisit(eventId);
    return visit != null && visit.id == tourId && isVisitFresh(visit, _now());
  }

  /// What [page] has to go back to showing once it is the top one again: a
  /// link above it may have loaded another section of the same event.
  ({String eventId, String tourId})? sectionOf(Object page) {
    if (_pages.isEmpty || !identical(_pages.keys.last, page)) return null;
    final (eventId, tourId) = (_pages[page]!.eventId, _pages[page]!.tourId);
    if (eventId == null || tourId == null) return null;
    return (eventId: eventId, tourId: tourId);
  }
}
