import 'package:flutter/material.dart';

/// Closes the page, sheet or dialog [context] is in, and never the one under
/// it.
///
/// For work that ends by closing its own screen. `Navigator.pop` closes
/// whatever is on top by then: when the reader pressed back a moment before
/// (a route keeps its state while it slides away, so `mounted` still holds),
/// that was the page below, or the whole app.
void popOwnRoute<T extends Object?>(BuildContext context, [T? result]) {
  if (!context.mounted) return;
  var route = ModalRoute.of(context);
  // The first page of a sheet's own navigator: the sheet is what closes.
  while (route != null && route.isFirst) {
    final around = ModalRoute.of(route.navigator!.context);
    if (around == null) break;
    route = around;
  }
  // The last page of all is never closed: nothing but black is under it.
  if (route == null || !route.isActive || route.isFirst) return;
  final navigator = route.navigator!;
  route.isCurrent
      ? navigator.pop(result)
      : navigator.removeRoute(route, result);
}

/// Whether the reader still looks at the page [context] is on.
///
/// Ask it after an await and before opening the next page: false when a second
/// tap already opened it, and when the reader has gone back or elsewhere.
bool isPageOnTop(BuildContext context) {
  if (!context.mounted) return false;
  var route = ModalRoute.of(context);
  while (route != null) {
    if (!route.isCurrent) return false;
    final navigator = route.navigator;
    route = navigator == null ? null : ModalRoute.of(navigator.context);
  }
  return true;
}
