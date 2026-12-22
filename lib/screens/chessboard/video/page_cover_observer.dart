import 'package:flutter/widgets.dart';

/// Tells a page when another page covers it, whatever lies between the two.
///
/// Flutter's [RouteObserver] looks only at the route directly below the one
/// pushed. A profile opened from a sheet over the board has the sheet there,
/// not the board, so the board never heard it was covered and its stream
/// played on. This one skips the sheets, menus and dialogs: they never count
/// as a cover, and never hide one.
class PageCoverObserver extends RouteObserver<PageRoute<dynamic>> {
  final List<PageRoute<dynamic>> _pages = [];

  PageRoute<dynamic>? get _top => _pages.isEmpty ? null : _pages.last;

  @override
  void didPush(Route<dynamic> route, Route<dynamic>? previousRoute) {
    if (route is! PageRoute<dynamic>) return;
    final below = _top;
    _pages.add(route);
    super.didPush(route, below);
  }

  @override
  void didPop(Route<dynamic> route, Route<dynamic>? previousRoute) =>
      _leave(route);

  @override
  void didRemove(Route<dynamic> route, Route<dynamic>? previousRoute) =>
      _leave(route);

  void _leave(Route<dynamic> route) {
    final wasTop = identical(route, _top);
    // A page taken out from under another one uncovers nothing.
    if (_pages.remove(route) && wasTop) super.didPop(route, _top);
  }

  @override
  void didReplace({Route<dynamic>? newRoute, Route<dynamic>? oldRoute}) {
    final index = _pages.indexWhere((page) => identical(page, oldRoute));
    if (index >= 0 && newRoute is PageRoute<dynamic>) {
      // Page for page: what is below stays covered.
      _pages[index] = newRoute;
      return;
    }
    if (oldRoute != null) _leave(oldRoute);
    if (newRoute != null) didPush(newRoute, oldRoute);
  }
}
