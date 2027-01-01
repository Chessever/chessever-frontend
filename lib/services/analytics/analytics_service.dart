import 'dart:async';
import 'dart:io';

import 'package:amplitude_flutter/amplitude.dart';
import 'package:amplitude_flutter/configuration.dart';
import 'package:amplitude_flutter/constants.dart' show LogLevel;
import 'package:amplitude_flutter/autocapture/attribution.dart';
import 'package:amplitude_flutter/autocapture/autocapture.dart';
import 'package:amplitude_flutter/autocapture/element_interactions.dart';
import 'package:amplitude_flutter/events/base_event.dart';
import 'package:amplitude_flutter/events/identify.dart';
import 'package:chessever2/services/app_package_info.dart';
import 'package:chessever2/services/code_version.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/scheduler.dart';

import '../../repository/authentication/model/app_user.dart';
import 'package:chessever2/services/analytics/paywall_funnel.dart';
import 'package:chessever2/services/analytics/screen_tracker.dart';
import 'package:chessever2/services/appsflyer_service.dart';
import 'package:chessever2/utils/reader_trail.dart';

/// Centralized Amplitude wrapper to keep event names/metadata consistent.
class AnalyticsService {
  AnalyticsService._();

  @visibleForTesting
  AnalyticsService.withClient(Amplitude client) : _client = client;

  static final AnalyticsService instance = AnalyticsService._();
  static const String fallbackApiKey = 'c19481babdae8a9f2d4c20b9bacecfb3';

  Amplitude? _client;
  Future<void>? _initFuture;
  Map<String, dynamic> _baseEventProperties = {};
  String? _userId;
  final _paywall = PaywallFunnel();
  int _identityEpoch = 0;

  /// An in-memory guard only. Never attach this to an analytics payload.
  int get identityEpoch => _identityEpoch;

  void _changeIdentity(String? next) {
    if (_userId == next) return;
    // Initial sign-in can finish while onboarding events are queued. Do not
    // carry an already identified account's pending actions across sign-out
    // or an account switch.
    if (_userId != null) _identityEpoch++;
    _paywall.reset();
    _userId = next;
  }

  /// The (uid, is_anonymous) pair last sent to Amplitude, so token refreshes
  /// and repeated auth emissions do not identify again.
  String? _identifiedKey;

  final AnalyticsRouteObserver routeObserver = AnalyticsRouteObserver();
  final _inAppEvents =
      StreamController<
        ({String name, Map<String, dynamic> properties})
      >.broadcast();

  Stream<({String name, Map<String, dynamic> properties})> get inAppEvents =>
      _inAppEvents.stream;

  Future<void> initialize({required String apiKey}) {
    _initFuture ??= _initialize(apiKey);
    return _initFuture!;
  }

  bool get isReady => _client != null;

  bool get optedOut => _client?.configuration.optOut ?? false;

  static const _buildMode = kDebugMode
      ? 'debug'
      : kProfileMode
      ? 'profile'
      : 'release';

  Future<void> _initialize(String apiKey) async {
    if (apiKey.trim().isEmpty) {
      if (kDebugMode) {
        debugPrint('[Analytics] Skipping init because apiKey is empty');
      }
      return;
    }

    final config = Configuration(
      apiKey: apiKey,
      // 30 events or 30 s per upload: fewer radio wake-ups than 20 / 10 s,
      // and the queue is still flushed when the app goes to the background.
      flushQueueSize: 30,
      flushIntervalMillis: 30000,
      flushEventsOnClose: true,
      logLevel: kDebugMode ? LogLevel.debug : LogLevel.error,
      // Native session and app lifecycle events only. Screen views stay
      // manual (AnalyticsRouteObserver's `Screen Viewed`), deep links are a
      // typed event (`Deep Link Opened`, no raw URLs), and element
      // interactions (experimental on mobile) stay off.
      autocapture: const AutocaptureOptions(
        sessions: true,
        appLifecycles: true,
        deepLinks: false,
        screenViews: false,
        attribution: AttributionDisabled(),
        elementInteractions: ElementInteractionsDisabled(),
      ),
    );

    final amplitude = Amplitude(config);
    await amplitude.isBuilt;

    _client = amplitude;
    _baseEventProperties = await _buildBaseEventProperties();

    // Auth often settles before Amplitude is built; apply that user now so
    // the first events already carry it.
    await _applyUser(amplitude);
    unawaited(
      setUserProperties({
        'platform': _baseEventProperties['platform'],
        'app_version': _baseEventProperties['app_version'],
        'build_number': _baseEventProperties['build_number'],
        'code_version': _baseEventProperties['code_version'],
      }),
    );

    trackEventDetached(
      'App Launched',
      properties: {
        'build_mode': _buildMode,
        'timestamp': DateTime.now().toIso8601String(),
      },
    );
  }

  AppUser? _pendingUser;

  Future<void> syncUser(AppUser? user) async {
    // Remember the user even when Amplitude is not built yet (or its init has
    // not started): `_initialize` applies it, so events carry the user id.
    _changeIdentity(user?.id);
    _pendingUser = user;
    await _initFuture;
    final client = _client;
    if (client == null) return;
    await _applyUser(client);
  }

  Future<void> _applyUser(Amplitude client) async {
    final user = _pendingUser;
    if (user != null && client.configuration.optOut) return;
    final key = user == null ? null : '${user.id}|${user.isAnonymous}';
    if (key == _identifiedKey) return;
    if (key == null) {
      _identifiedKey = null;
      await client.setUserId(null);
      return;
    }
    _identifiedKey = key;

    await client.setUserId(user!.id);
    if (_identifiedKey != key || client.configuration.optOut) return;

    final identify = Identify()..set('is_anonymous', user.isAnonymous);

    if (user.email != null && user.email!.isNotEmpty) {
      identify.set('email', user.email);
    }
    if (user.displayName != null && user.displayName!.isNotEmpty) {
      identify.set('display_name', user.displayName);
    }

    identify.set('created_at', user.createdAt.toIso8601String());
    await client.identify(identify);
  }

  Future<void> clearUser() async {
    // Explicit sign-out also clears a persisted SDK user when this process
    // has not yet seen an auth emission.
    _changeIdentity(null);
    _pendingUser = null;
    await _initFuture;
    final client = _client;
    if (client == null || _pendingUser != null) return;
    _identifiedKey = null;
    await client.setUserId(null);
  }

  /// Amplitude's device and session ids, for linking Clarity recordings.
  Future<({String? deviceId, int? sessionId})> currentIds() async {
    final client = _client;
    if (client == null || client.configuration.optOut) {
      return (deviceId: null, sessionId: null);
    }
    try {
      final deviceId = await client.getDeviceId();
      final sessionId = await client.getSessionId();
      return (deviceId: deviceId, sessionId: sessionId);
    } catch (_) {
      return (deviceId: null, sessionId: null);
    }
  }

  Future<void> trackScreenView({
    required String screenName,
    String? previousScreen,
    Map<String, dynamic>? properties,
  }) {
    return trackEvent(
      'Screen Viewed',
      properties: {
        'screen_name': screenName,
        if (previousScreen != null) 'previous_screen': previousScreen,
        ...?properties,
      },
    );
  }

  Future<void> trackAuthEvent({
    required String action,
    String? method,
    bool? success,
    String? reason,
    AppUser? user,
  }) {
    return trackEvent(
      'Auth Event',
      properties: {
        'action': action,
        if (method != null) 'method': method,
        if (success != null) 'success': success,
        if (reason != null) 'reason': reason,
        'is_anonymous': user?.isAnonymous,
        if (user != null) 'user_id': user.id,
      },
    );
  }

  Future<void> setUserProperties(Map<String, dynamic> properties) async {
    if (optedOut) return;
    final epoch = _identityEpoch;
    await _initFuture;
    final client = _client;
    if (client == null ||
        client.configuration.optOut ||
        properties.isEmpty ||
        epoch != _identityEpoch) {
      return;
    }

    final normalized = _normalizeProperties(properties);
    if (normalized.isEmpty) return;

    final identify = Identify();
    normalized.forEach(identify.set);

    await client.identify(identify);
  }

  Future<void> trackEvent(
    String eventName, {
    Map<String, dynamic>? properties,
    Map<String, dynamic>? userProperties,
    bool forwardToAppsFlyer = true,
    int? occurredAtMillis,
  }) async {
    final epoch = _identityEpoch;
    final localProperties = {
      ..._baseEventProperties,
      // Read per event: the base properties are built before sign-in.
      'user_id': _userId,
      ...?properties,
    };
    final eventProps = _normalizeProperties(localProperties);
    if (!eventName.startsWith('In-app Message ')) {
      _inAppEvents.add((
        name: eventName,
        properties: Map<String, dynamic>.unmodifiable({
          ...localProperties,
          // Keep explicit nulls and legacy keys available to published filters.
          for (final entry in localProperties.entries)
            if (entry.value == null) _toSnakeCase(entry.key): null,
          // Keep the original values locally before outbound redaction.
          ...eventProps,
        }),
      ));
    }
    if (optedOut) return;
    if (eventName != 'Screen Viewed') ReaderTrail.action(eventName);
    // Existing in-app filters retain their local keys. Search text must not
    // leave the device through either analytics destination.
    if (eventName.endsWith(' Search') || eventName == 'Search Performed') {
      eventProps.remove('query');
    }
    if (eventName == 'Screen Viewed') {
      for (final key in ['screen_name', 'previous_screen']) {
        final value = eventProps[key];
        if (value is String) eventProps[key] = _routeFamily(value);
      }
    }
    await _initFuture;
    final client = _client;
    if (client == null ||
        client.configuration.optOut ||
        epoch != _identityEpoch) {
      return;
    }

    final normalizedUserProps = userProperties != null
        ? _normalizeProperties(userProperties)
        : null;

    final event = BaseEvent(
      eventName,
      timestamp: occurredAtMillis,
      eventProperties: {
        'build_mode': _buildMode,
        ...eventProps,
        if (eventName.startsWith('paywall_'))
          ..._paywall.attributes(eventName, eventProps),
      },
      userProperties:
          normalizedUserProps != null && normalizedUserProps.isNotEmpty
          ? normalizedUserProps
          : null,
    );

    try {
      await client.track(event);

      // Also log to AppsFlyer for affiliate marketing tracking
      if (forwardToAppsFlyer &&
          epoch == _identityEpoch &&
          !client.configuration.optOut) {
        // Keep the existing affiliate events without expanding the fields
        // shared with that destination.
        if (eventName == 'Onboarding Player Toggled') {
          eventProps.remove('selected_count');
        } else if (eventName == 'Player Favorite Toggled') {
          eventProps.remove('state_change_observed');
          eventProps.remove('favorite_player_count');
        }
        unawaited(AppsflyerService.instance.logEvent(eventName, eventProps));
      }
    } catch (e, st) {
      if (kDebugMode) {
        debugPrint('[Analytics] Failed to send $eventName: $e');
        debugPrintStack(stackTrace: st);
      }
    }
  }

  void trackEventDetached(
    String eventName, {
    Map<String, dynamic>? properties,
    Map<String, dynamic>? userProperties,
    bool forwardToAppsFlyer = true,
    int? occurredAtMillis,
  }) {
    unawaited(
      trackEvent(
        eventName,
        properties: properties,
        userProperties: userProperties,
        forwardToAppsFlyer: forwardToAppsFlyer,
        occurredAtMillis: occurredAtMillis,
      ).catchError((Object _) {}),
    );
  }

  Future<Map<String, dynamic>> _buildBaseEventProperties() async {
    String? appVersion;
    String? buildNumber;

    try {
      final packageInfo = await appPackageInfo();
      appVersion = packageInfo.version;
      buildNumber = packageInfo.buildNumber;
    } catch (_) {
      // Safe to ignore; app version is a nice-to-have
    }

    final platformName = kIsWeb ? 'web' : Platform.operatingSystem;
    final osVersion = kIsWeb ? null : Platform.operatingSystemVersion;

    return _normalizeProperties({
      'app_version': appVersion,
      'build_number': buildNumber,
      // The store build's version above; a patch runs newer code on it.
      'code_version': codeVersion,
      'platform': platformName,
      'os_version': osVersion,
    });
  }

  // Preserve simple route names and Flutter route types. A deep link can
  // carry an item, an auth token or a fragment. Never ship those components.
  static String _routeFamily(String value) {
    if (value.contains('://') || value.startsWith('//')) return 'external_link';
    final path = value.split(RegExp('[?#]')).first;
    final segments = path.split('/').where((part) => part.isNotEmpty);
    if (segments.isEmpty) return '/';
    final family = segments.first;
    if (family.contains('@') || family.contains('%')) return 'dynamic_route';
    return path.startsWith('/') ? '/$family' : family;
  }

  Map<String, dynamic> _normalizeProperties(Map<String, dynamic> properties) {
    final normalized = <String, dynamic>{};

    properties.forEach((key, value) {
      if (value == null) return;
      final normalizedKey = _toSnakeCase(key);
      final normalizedValue = _normalizeValue(value);
      if (normalizedValue != null) {
        normalized[normalizedKey] = normalizedValue;
      }
    });

    return normalized;
  }

  dynamic _normalizeValue(dynamic value) {
    if (value is DateTime) return value.toIso8601String();
    if (value is Enum) return value.name;
    if (value is Map<String, dynamic>) return _normalizeProperties(value);
    if (value is Iterable) {
      return value.map(_normalizeValue).whereType<Object>().toList();
    }
    if (value is String) {
      final trimmed = value.trim();
      return trimmed.isEmpty ? null : trimmed;
    }
    return value;
  }

  String _toSnakeCase(String value) {
    final withUnderscores = value
        .replaceAll(RegExp(r'[\s\-]+'), '_')
        .replaceAllMapped(
          RegExp(r'(?<=[a-z0-9])([A-Z])'),
          (match) => '_${match.group(0)}',
        );
    final collapsed = withUnderscores.replaceAll(RegExp('_+'), '_');
    final trimmed = collapsed.replaceAll(RegExp('^_+|_+\$'), '');
    return trimmed.toLowerCase();
  }
}

/// Sends `Screen Viewed` on route changes and updates [ScreenTracker].
///
/// `screen_name` keeps its old value (the route name, else the route's type)
/// so saved charts and in-app message filters keep working; `screen` adds the
/// readable id (`chess_board_screen_new`, `premium_paywall_sheet`) and
/// `screen_kind` says what it is. A pushed route is named after its first
/// frame, once per navigation; nothing runs per frame.
class AnalyticsRouteObserver extends RouteObserver<PageRoute<dynamic>> {
  // The last route reported. Two different screens can share one route type
  // name (`MaterialPageRoute<dynamic>`), so the route itself is compared.
  Route<dynamic>? _currentRoute;

  @override
  void didPush(Route<dynamic> route, Route<dynamic>? previousRoute) {
    super.didPush(route, previousRoute);
    _track(route, previousRoute);
  }

  @override
  void didReplace({Route<dynamic>? newRoute, Route<dynamic>? oldRoute}) {
    super.didReplace(newRoute: newRoute, oldRoute: oldRoute);
    _track(newRoute, oldRoute);
  }

  @override
  void didPop(Route<dynamic> route, Route<dynamic>? previousRoute) {
    super.didPop(route, previousRoute);
    _track(previousRoute, route);
  }

  @override
  void didRemove(Route<dynamic> route, Route<dynamic>? previousRoute) {
    super.didRemove(route, previousRoute);
    // A removed top route uncovers the one below without a pop.
    if (route.isCurrent || previousRoute?.isCurrent != true) return;
    _track(previousRoute, route);
  }

  void _track(Route<dynamic>? route, Route<dynamic>? previousRoute) {
    if (route == null) return;
    try {
      final screenName = _routeName(route);
      final previousName = _routeName(previousRoute);
      final previousScreen = ScreenTracker.instance.screenOf(previousRoute);
      void resolve() {
        try {
          // Superseded by a later navigation before its first frame.
          if (!route.isActive || !route.isCurrent) return;
          final screen = screenIdForRoute(route);
          ScreenTracker.instance.routeShown(route, screen);
          if (screenName == null || identical(route, _currentRoute)) return;
          _currentRoute = route;
          AnalyticsService.instance.trackScreenView(
            screenName: screenName,
            previousScreen: previousName,
            properties: {
              'screen': ScreenTracker.instance.screenOf(route) ?? screen,
              'screen_kind': _screenKind(route),
              'previous_screen_id': ?previousScreen,
            },
          );
        } catch (_) {}
      }

      final mounted =
          route is ModalRoute && route.subtreeContext?.mounted == true;
      if (mounted) {
        resolve();
      } else {
        SchedulerBinding.instance.addPostFrameCallback((_) => resolve());
      }
    } catch (_) {}
  }

  static String _screenKind(Route<dynamic> route) {
    if (route is PageRoute) return 'route';
    final type = route.runtimeType.toString().toLowerCase();
    if (type.contains('sheet')) return 'sheet';
    if (type.contains('dialog')) return 'dialog';
    return 'popup';
  }

  String? _routeName(Route<dynamic>? route) {
    final name = route?.settings.name;
    if (name != null && name.isNotEmpty) return name;
    final runtimeName = route?.runtimeType.toString();
    return runtimeName != null && runtimeName.isNotEmpty ? runtimeName : null;
  }
}
