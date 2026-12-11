import 'package:chessever2/services/analytics/clarity_bridge.dart';
import 'package:flutter/widgets.dart';

/// Knows which screen the reader is on, as a stable snake_case id.
///
/// Routes are named by [screenIdForRoute] (the route's name, else the screen
/// widget it shows), and a route may carry a tab-level screen on top
/// ([setTab]: the home pager, a bottom-nav section). Every change is handed to
/// Clarity as its current screen name so heatmaps group by screen.
///
/// Everything here runs once per navigation, never per frame.
class ScreenTracker {
  ScreenTracker._();

  static final ScreenTracker instance = ScreenTracker._();

  final Expando<String> _routeScreen = Expando<String>('routeScreen');
  final Expando<String> _tabScreen = Expando<String>('tabScreen');
  Route<dynamic>? _top;
  String? _current;

  /// The screen the reader is on now, or null before the first route.
  String? get current => _current;

  /// Records that [route] is now on top, showing [screen].
  void routeShown(Route<dynamic> route, String screen) {
    _routeScreen[route] = screen;
    _top = route;
    _apply(_tabScreen[route] ?? screen);
  }

  /// The screen a route was last named, if any.
  String? screenOf(Route<dynamic>? route) =>
      route == null ? null : (_tabScreen[route] ?? _routeScreen[route]);

  /// Sets the tab-level screen inside the route around [context]: the home
  /// pager page, a bottom-nav section, an event tab. Returns the previous
  /// screen when this changed what the reader sees, else null.
  String? setTab(BuildContext context, String screen) {
    try {
      final route = ModalRoute.of(context);
      if (route == null) return null;
      if (_tabScreen[route] == screen) return null;
      _tabScreen[route] = screen;
      if (!identical(route, _top) && !route.isCurrent) return null;
      _top = route;
      final previous = _current;
      _apply(screen);
      return previous;
    } catch (_) {
      return null;
    }
  }

  void _apply(String screen) {
    if (_current == screen) return;
    _current = screen;
    ClarityBridge.instance.setScreen(screen);
  }

  @visibleForTesting
  void debugReset() {
    _top = null;
    _current = null;
  }
}

/// Framework and package widgets that wrap a screen without being one.
const Set<String> _wrapperNames = {
  'PageView',
  'ListView',
  'GridView',
  'CustomScrollView',
  'SingleChildScrollView',
  'NestedScrollView',
  'TabBarView',
  'ScrollView',
  'PlatformView',
  'AndroidView',
  'UiKitView',
  'BottomSheet',
  'ModalBottomSheet',
  'ModalBottomSheetRoute',
  'BottomSheetSuspendedCurve',
  'DraggableScrollableSheet',
  'Dialog',
  'AlertDialog',
  'SimpleDialog',
  'CupertinoAlertDialog',
  'CupertinoPopupSurface',
  'WebView',
  'WebViewWidget',
  'PlatformWebViewWidget',
  'InteractiveViewer',
  'TextFieldTapRegion',
  'SheetViewport',
  'PagedSheet',
  'Sheet',
  'DisplayFeatureSubScreen',
};

const List<String> _screenSuffixes = [
  'Screen',
  'Sheet',
  'Page',
  'View',
  'Dialog',
  'Viewer',
  'Panel',
  'Flow',
  'Modal',
  'Picker',
  'Menu',
  'Editor',
];

/// A stable id for [route]: its route name, else the first screen-like widget
/// inside it (`ChessBoardScreenNew` → `chess_board_screen_new`), else its kind.
///
/// Walks at most a few hundred elements, once per navigation.
String screenIdForRoute(Route<dynamic> route) {
  final name = route.settings.name;
  // `/home_screen` names a screen. `/news/<slug>` or `/x?id=1` names one
  // item: never use it whole, or every article becomes its own screen.
  final segments = name == null
      ? const <String>[]
      : name.split(RegExp('[?#]')).first.split('/').where((s) => s.isNotEmpty);
  final isScreenName =
      segments.length == 1 && !name!.contains('?') && !name.contains('#');
  if (isScreenName) return screenIdFromName(segments.first);
  if (route is ModalRoute) {
    final context = route.subtreeContext;
    if (context != null) {
      final widget = _findScreenWidget(context);
      if (widget != null) return screenIdFromName(widget);
    }
  }
  if (segments.isNotEmpty) return screenIdFromName(segments.first);
  if (name == '/') return 'splash';
  if (route is PopupRoute) {
    final type = route.runtimeType.toString().toLowerCase();
    if (type.contains('sheet')) return 'sheet';
    if (type.contains('dialog')) return 'dialog';
    return 'popup';
  }
  return 'route';
}

String? _findScreenWidget(BuildContext context) {
  var visited = 0;
  String? found;
  void visit(Element element, int depth) {
    if (found != null || visited > 400 || depth > 60) return;
    visited++;
    final type = _bareTypeName(element.widget.runtimeType.toString());
    if (_looksLikeScreen(type)) {
      found = type;
      return;
    }
    element.visitChildElements((child) => visit(child, depth + 1));
  }

  try {
    if (context is Element) {
      context.visitChildElements((child) => visit(child, 0));
    }
  } catch (_) {
    return null;
  }
  return found;
}

String _bareTypeName(String type) {
  final generic = type.indexOf('<');
  return generic < 0 ? type : type.substring(0, generic);
}

bool _looksLikeScreen(String type) {
  final bare = type.startsWith('_') ? type.substring(1) : type;
  if (bare.isEmpty || _wrapperNames.contains(bare)) return false;
  // Framework scroll and sheet primitives end in these too.
  if (bare.startsWith('Sliver') || bare.startsWith('Cupertino')) return false;
  if (bare.startsWith('Sheet') || bare.endsWith('ScrollView')) return false;
  // `ChessBoardScreenNew`, `HomeScreenShell`.
  if (bare.contains('Screen')) return true;
  for (final suffix in _screenSuffixes) {
    if (bare.endsWith(suffix) && bare.length > suffix.length) return true;
  }
  return false;
}

/// `/home_screen` → `home_screen`; `ChessBoardScreenNew` →
/// `chess_board_screen_new`; `_PremiumPaywallSheet` → `premium_paywall_sheet`.
String screenIdFromName(String raw) {
  var value = _bareTypeName(raw.trim());
  value = value.replaceAll(RegExp(r'^[/_]+'), '');
  value = value.replaceAll(RegExp(r'[/\-\s.]+'), '_');
  value = value.replaceAllMapped(
    RegExp(r'(?<=[a-z0-9])([A-Z])'),
    (match) => '_${match.group(1)}',
  );
  value = value.replaceAllMapped(
    RegExp(r'(?<=[A-Z])([A-Z][a-z])'),
    (match) => '_${match.group(1)}',
  );
  value = value.toLowerCase().replaceAll(RegExp('_+'), '_');
  value = value.replaceAll(RegExp(r'^_+|_+$'), '');
  if (value.isEmpty) return 'unknown';
  return value.length > 80 ? value.substring(0, 80) : value;
}
