import 'dart:async';
import 'dart:math';

import 'package:chessever2/services/analytics/analytics_service.dart';
import 'package:clarity_flutter/clarity_flutter.dart';
import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// The one place that hands screen names, tags and session links to Clarity.
///
/// Values set before Clarity starts (it starts late, and never in debug) are
/// kept and applied when it starts, and again on every new Clarity session,
/// because Clarity scopes tags to a session. Every call is synchronous, cheap
/// and wrapped, so nothing here can throw into the caller.
///
/// Masking and sampling are untouched: this only names and tags.
class ClarityBridge {
  ClarityBridge._();

  static final ClarityBridge instance = ClarityBridge._();

  static const String _anonymousIdKey = 'analytics.clarity_anonymous_id.v1';

  bool _started = false;
  String? _screen;
  final Map<String, String> _tags = <String, String>{};
  String? _anonymousId;
  Future<String?>? _anonymousIdLoad;

  /// Calls that would reach Clarity, for tests.
  @visibleForTesting
  static void Function(String call, List<Object?> args)? debugCalls;

  bool get isStarted => _started;

  /// Clarity is running. Applies everything set so far.
  void markStarted() {
    _started = true;
    _applyAll();
  }

  /// Clarity stopped (app shell disposed).
  void markStopped() => _started = false;

  /// The screen heatmaps should group under.
  void setScreen(String screen) {
    if (screen.trim().isEmpty) return;
    _screen = screen;
    if (_started) _call('setCurrentScreenName', [screen]);
  }

  /// A session tag (premium tier, engine mode, form factor, app version...).
  void setTag(String key, Object? value) {
    final text = value?.toString().trim() ?? '';
    if (key.isEmpty || text.isEmpty) return;
    final clipped = text.length > 255 ? text.substring(0, 255) : text;
    if (_tags[key] == clipped) return;
    _tags[key] = clipped;
    if (_started) _call('setCustomTag', [key, clipped]);
  }

  /// A Clarity session started or resumed: tags are per session, so apply
  /// them again, and link it with Amplitude.
  void onClaritySession() {
    if (!_started) return;
    _applyAll();
    unawaited(linkAmplitude());
  }

  /// Tags the Clarity session with Amplitude's device and session ids, and
  /// stores the recording URL on the Amplitude user. Fire-and-forget.
  Future<void> linkAmplitude() async {
    try {
      final ids = await AnalyticsService.instance.currentIds();
      if (ids.deviceId != null) setTag('amp_device_id', ids.deviceId);
      if (ids.sessionId != null) {
        final session = ids.sessionId.toString();
        setTag('amp_session_id', session);
        if (_started) _call('setCustomSessionId', [session]);
      }
      if (!_started) return;
      final url = _sessionUrl();
      if (url != null && url.isNotEmpty) {
        unawaited(
          AnalyticsService.instance.setUserProperties({
            'clarity_last_session_url': url,
          }),
        );
      }
    } catch (error) {
      if (kDebugMode) debugPrint('[ClarityBridge] link failed: $error');
    }
  }

  /// A stable random id for this install, used as Clarity's user id while
  /// nobody is signed in, so guests are not merged into one user.
  Future<String?> anonymousId() {
    final known = _anonymousId;
    if (known != null) return Future<String?>.value(known);
    return _anonymousIdLoad ??= _loadAnonymousId();
  }

  /// The anonymous id if already loaded, else null.
  String? get anonymousIdIfLoaded => _anonymousId;

  Future<String?> _loadAnonymousId() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      var id = prefs.getString(_anonymousIdKey);
      if (id == null || id.isEmpty) {
        id = 'anon-${_randomHex(16)}';
        await prefs.setString(_anonymousIdKey, id);
      }
      _anonymousId = id;
      return id;
    } catch (_) {
      _anonymousIdLoad = null;
      return null;
    }
  }

  static String _randomHex(int bytes) {
    final random = Random.secure();
    final buffer = StringBuffer();
    for (var i = 0; i < bytes; i++) {
      buffer.write(random.nextInt(256).toRadixString(16).padLeft(2, '0'));
    }
    return buffer.toString();
  }

  String? _sessionUrl() {
    if (debugCalls != null) return null;
    try {
      return Clarity.getCurrentSessionUrl();
    } catch (_) {
      return null;
    }
  }

  void _applyAll() {
    final screen = _screen;
    if (screen != null) _call('setCurrentScreenName', [screen]);
    for (final entry in _tags.entries) {
      _call('setCustomTag', [entry.key, entry.value]);
    }
  }

  void _call(String call, List<Object?> args) {
    try {
      final sink = debugCalls;
      if (sink != null) {
        sink(call, args);
        return;
      }
      switch (call) {
        case 'setCurrentScreenName':
          Clarity.setCurrentScreenName(args[0] as String);
        case 'setCustomTag':
          Clarity.setCustomTag(args[0] as String, args[1] as String);
        case 'setCustomSessionId':
          Clarity.setCustomSessionId(args[0] as String);
      }
    } catch (error) {
      if (kDebugMode) debugPrint('[ClarityBridge] $call failed: $error');
    }
  }

  @visibleForTesting
  void debugReset() {
    _started = false;
    _screen = null;
    _tags.clear();
    _anonymousId = null;
    _anonymousIdLoad = null;
    debugCalls = null;
  }

  @visibleForTesting
  Map<String, String> get debugTags => Map.unmodifiable(_tags);
}
