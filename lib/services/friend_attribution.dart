import 'dart:async';
import 'dart:convert';
import 'package:http/http.dart' as http;
import 'package:shared_preferences/shared_preferences.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

/// Hold anonymous clicks through OAuth and process restarts. The database
/// compares server timestamps, including out-of-order install callbacks.
class FriendAttribution {
  static const _key = 'pendingFriendClicks.v1';
  static final _ids = RegExp(r'^[0-9a-f]{8}-(?:[0-9a-f]{4}-){3}[0-9a-f]{12}$');
  static bool _started = false;
  static Timer? _retry;

  static void start() {
    if (_started) return;
    _started = true;
    Supabase.instance.client.auth.onAuthStateChange.listen((event) {
      if (event.session != null) unawaited(_attach());
    }, onError: (Object _) {});
    unawaited(_attach());
  }

  static bool _trusted(Uri uri) {
    if (uri.scheme != 'https' ||
        !const {'chessever.com', 'www.chessever.com'}.contains(uri.host) ||
        uri.port != 443 ||
        uri.userInfo.isNotEmpty) {
      return false;
    }
    return true;
  }

  static String? referralCode(Uri uri) {
    if (!_trusted(uri)) return null;
    final match = RegExp(
      r'^/r/([2-9a-hj-km-np-z]{8}|[a-f0-9]{32}|[a-z][a-z0-9_]{2,23})/?$',
    ).firstMatch(uri.path.toLowerCase());
    return match?.group(1);
  }

  static bool capture(Uri uri) {
    if (!_trusted(uri)) return false;
    final code = referralCode(uri);
    if (code != null) {
      unawaited(_click(code));
      return true;
    }
    final parts = uri.pathSegments;
    if (parts.length != 2) return false;
    final id = parts.first == 'friend-claim'
        ? parts.last
        : uri.path == '/app/profile'
        ? uri.queryParameters['friend']
        : null;
    if (id == null || !_ids.hasMatch(id)) return false;
    unawaited(_save(id));
    return true;
  }

  static Future<void> _click(String code) async {
    try {
      final response = await http
          .get(
            Uri.https('chessever.com', '/api/friends/click', {'code': code}),
            headers: {'Accept': 'application/json'},
          )
          .timeout(const Duration(seconds: 10));
      if (response.statusCode == 200) {
        final token = jsonDecode(response.body)['click'] as String;
        if (_ids.hasMatch(token)) await _save(token);
      }
    } catch (_) {
      // Attribution failures must not block navigation or authentication.
    }
  }

  static Future<void> _save(String id) async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final ids = prefs.getStringList(_key) ?? [];
      if (!ids.contains(id)) {
        await prefs.setStringList(_key, [id, ...ids.take(9)]);
      }
      if (_started) await _attach();
    } catch (_) {}
  }

  static Future<void> _attach() async {
    try {
      final auth = Supabase.instance.client.auth;
      final user = auth.currentUser;
      if (user == null || user.isAnonymous) return;
      final prefs = await SharedPreferences.getInstance();
      for (final id in prefs.getStringList(_key) ?? <String>[]) {
        if (user.id != auth.currentUser?.id) return;
        await Supabase.instance.client.rpc(
          'friend_attach',
          params: {'p_click': id},
        );
        final remaining = prefs.getStringList(_key) ?? [];
        remaining.remove(id);
        await prefs.setStringList(_key, remaining);
      }
    } catch (_) {
      _retry?.cancel();
      _retry = Timer(const Duration(seconds: 30), _attach);
    }
  }
}
