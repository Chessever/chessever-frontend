import 'dart:convert';

import 'package:shared_preferences/shared_preferences.dart';

/// The named pages [RestartPlace] opens again: none needs arguments.
const restartRoutes = {
  '/group_event_screen',
  '/calendar_screen',
  '/library_screen',
  '/favorites_screen',
  '/player_list_screen',
};

/// Where the reader was when the app restarted itself into a patch, so the
/// next launch opens there. Kept on this phone, read once, and only soon
/// after: a launch hours later starts as any other.
class RestartPlace {
  const RestartPlace({this.section, this.homePage, this.route, this.link});

  static const key = 'restart_place_v1';
  static const maxAge = Duration(minutes: 30);

  /// Home's section (`BottomNavBarItem.name`).
  final String? section;

  /// The page of Home's own section (`ForYouTab.name`).
  final String? homePage;

  /// A named page that opens without arguments.
  final String? route;

  /// The link of an open game.
  final String? link;

  Future<bool> save(SharedPreferences prefs, DateTime now) => prefs.setString(
    key,
    jsonEncode({
      'at': now.millisecondsSinceEpoch,
      'section': section,
      'homePage': homePage,
      'route': route,
      'link': link,
    }),
  );

  /// Null when there is none, it is too old, or it cannot be read.
  static RestartPlace? read(SharedPreferences? prefs, DateTime now) {
    try {
      final text = prefs?.getString(key);
      if (text == null) return null;
      final json = jsonDecode(text) as Map<String, dynamic>;
      final age = now.millisecondsSinceEpoch - (json['at'] as int);
      if (age < 0 || age > maxAge.inMilliseconds) return null;
      return RestartPlace(
        section: json['section'] as String?,
        homePage: json['homePage'] as String?,
        route: json['route'] as String?,
        link: json['link'] as String?,
      );
    } catch (_) {
      return null;
    }
  }
}
