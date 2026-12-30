import 'package:flutter/material.dart';

/// Records page identity independently from transient sheets and dialogs.
class InAppMessageRoutes extends NavigatorObserver {
  final _changes = ValueNotifier(0);
  Listenable get changes => _changes;
  final _screenNames = Expando<String>();
  Route<dynamic>? top;
  PageRoute<dynamic>? page;

  bool get isPageCurrent => page != null && top == page;

  /// Whether this launch went through sign-in or onboarding: the reader has
  /// only just arrived, and an ad can wait for the next launch.
  bool get hadSignIn => _hadSignIn;
  bool _hadSignIn = false;

  String? get screen {
    final current = page;
    if (current == null) return null;
    return _screenNames[current] ??
        switch (current.settings.name) {
          '/group_event_screen' => 'events',
          '/tournament_detail_screen' ||
          '/calendar_detail_screen' => 'tournament',
          '/calendar_screen' => 'calendar',
          '/library_screen' => 'library',
          '/favorites_screen' => 'favorites',
          '/app/collections' => 'collections',
          '/scorecard_screen' ||
          '/team_scorecard_screen' ||
          '/standings' => 'scorecard',
          _ => null,
        };
  }

  static const _signInPages = {
    '/auth_screen',
    '/onboarding',
    '/player_selection_screen',
  };

  bool get ordinaryPage =>
      page != null &&
      page!.settings.name != '/' &&
      !_signInPages.contains(page!.settings.name);

  @override
  void didChangeTop(Route<dynamic> topRoute, Route<dynamic>? previousTopRoute) {
    top = topRoute;
    // A full-screen question is over a page, as a sheet is: messages wait.
    if (topRoute is PageRoute<dynamic> && !topRoute.fullscreenDialog) {
      page = topRoute;
    }
    if (_signInPages.contains(topRoute.settings.name)) _hadSignIn = true;
    _changes.value++;
  }

  void identify(BuildContext context, String screen) {
    final route = ModalRoute.of(context);
    if (route is! PageRoute<dynamic> || _screenNames[route] == screen) return;
    _screenNames[route] = screen;
    if (route == page) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        _changes.value++;
      });
    }
  }
}

final inAppMessageRoutes = InAppMessageRoutes();
