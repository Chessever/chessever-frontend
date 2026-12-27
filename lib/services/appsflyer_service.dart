import 'dart:async';
import 'dart:io';

import 'package:appsflyer_sdk/appsflyer_sdk.dart';
import 'package:chessever2/services/deep_link_service.dart';
import 'dart:convert';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/scheduler.dart';
import 'package:flutter/services.dart';
import 'package:flutter_dotenv/flutter_dotenv.dart';
import 'package:chessever2/config/app_environment.dart';
import 'package:chessever2/e2e/e2e_config.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:sentry_flutter/sentry_flutter.dart';

import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:app_tracking_transparency/app_tracking_transparency.dart';
import 'package:purchases_flutter/purchases_flutter.dart';
import 'package:chessever2/repository/local_storage/local_storage_repository.dart';
import 'package:chessever2/revenue_cat_service/revenue_cat_service.dart';

/// AppsFlyer predefined event names.
///
/// These match AppsFlyer's "Rich In-App Events" taxonomy so the dashboard
/// classifies them correctly and attribution / partner revenue reporting
/// works without extra mapping in the AppsFlyer console.
abstract class AFEvents {
  static const completeRegistration = 'af_complete_registration';
  static const login = 'af_login';
  static const initiatedCheckout = 'af_initiated_checkout';
  static const purchase = 'af_purchase';
  static const subscribe = 'af_subscribe';
  static const startTrial = 'af_start_trial';
  static const contentView = 'af_content_view';
  static const listView = 'af_list_view';
  static const search = 'af_search';
  static const tutorialCompletion = 'af_tutorial_completion';

  // Chessever-specific custom events (prefixed to stay out of AF namespace).
  static const affiliateAttributed = 'chessever_affiliate_attributed';
  static const paywallDismissed = 'chessever_paywall_dismissed';
  // Offer-code / promo-code funnel — separate from `af_purchase` so partners
  // can split organic conversions from code-driven ones in their dashboards.
  static const redemptionInitiated = 'chessever_redemption_initiated';
  static const redemptionCompleted = 'chessever_redemption_completed';
}

abstract class AFParams {
  static const revenue = 'af_revenue';
  static const currency = 'af_currency';
  static const contentId = 'af_content_id';
  static const contentType = 'af_content_type';
  static const content = 'af_content';
  static const registrationMethod = 'af_registration_method';
  static const searchString = 'af_search_string';
  static const price = 'af_price';
  static const quantity = 'af_quantity';

  // Chessever-specific custom params. Fixed identifiers only, never user,
  // player or account data.
  static const feature = 'chessever_feature';
  static const returnTo = 'chessever_return_to';
}

/// Install conversion data (GCD) can be replayed on later launches. Only
/// the first launch carries a deferred tap. Live taps arrive through UDL.
@visibleForTesting
void handleAppsFlyerInstallConversion(
  Map? data, {
  required Future<void> Function(Map) cacheAttribution,
  required void Function(String) openLink,
}) {
  if (data == null) return;
  final payload = data['payload'] is Map ? data['payload'] as Map : data;
  final first = payload['is_first_launch'];
  if (first != true && first != 'true') return;

  // Cache writes are queued by the service. Waiting for one here can put
  // this link after a later tap or outside the router's UDL repeat window.
  unawaited(cacheAttribution(payload));
  final link = payload['link'];
  if (link is String && link.trim().isNotEmpty) openLink(link.trim());
}

/// Accept utm_source when the SDK supplies it. Privacy-restricted new-user UDL
/// callbacks only carry deep_link_* fields, so shared links should also map the
/// partner into deep_link_sub1 for the deferred-install path.
@visibleForTesting
String? appsFlyerAffiliateCode(Map payload) {
  for (final key in const ['af_sub1', 'deep_link_sub1', 'utm_source']) {
    final value = payload[key]?.toString().trim().toLowerCase();
    if (value != null &&
        RegExp(r'^[a-z0-9_-]{1,48}$').hasMatch(value) &&
        value != 'null') {
      return value;
    }
  }
  return null;
}

/// UDL deliberately omits af_status/af_sub1 on privacy-restricted new installs.
/// Only the SDK's deferred-install callback may establish this attribution;
/// opening a link in an already installed app cannot replace the first partner.
@visibleForTesting
Map<String, dynamic>? deferredAppsFlyerAffiliatePayload(
  Map clickEvent,
  DateTime observedAt,
) {
  if (clickEvent['is_deferred'] != true &&
      clickEvent['is_deferred'] != 'true') {
    return null;
  }
  final code = appsFlyerAffiliateCode(clickEvent);
  if (code == null) return null;
  return {
    'af_status': 'Non-organic',
    'deep_link_sub1': code,
    'install_time': observedAt.toUtc().toIso8601String(),
    if (parseAppsFlyerInstallTime(clickEvent['deep_link_sub2'])
        case final origin?
        when !origin.isAfter(observedAt.add(const Duration(minutes: 1))))
      'attribution_at': origin.toIso8601String(),
    'attribution_source': 'deferred_deep_link',
  };
}

@visibleForTesting
Map<String, dynamic> mergeAppsFlyerInstallAttribution(
  Map existing,
  Map incoming,
) {
  // GCD callbacks may arrive after UDL with only Organic/privacy data. Keep the
  // first eligible partner and original timestamp regardless of callback order.
  if (appsFlyerIsNonOrganic(existing) &&
      appsFlyerAffiliateCode(existing) != null) {
    return Map<String, dynamic>.from(existing);
  }
  return {
    ...Map<String, dynamic>.from(incoming),
    if (existing['install_time'] != null)
      'install_time': existing['install_time'],
  };
}

@visibleForTesting
bool appsFlyerIsNonOrganic(Map payload) {
  final status = payload['af_status']?.toString().trim().toLowerCase();
  return status == 'non-organic' || status == 'nonorganic';
}

@visibleForTesting
DateTime? parseAppsFlyerInstallTime(Object? value) {
  if (value == null) return null;
  final raw = value.toString().trim();
  if (raw.isEmpty || raw == 'null') return null;

  final numeric = int.tryParse(raw);
  if (numeric != null) {
    final millis = raw.length <= 10 ? numeric * 1000 : numeric;
    return DateTime.fromMillisecondsSinceEpoch(millis, isUtc: true);
  }

  final normalized = raw.contains('T') ? raw : raw.replaceFirst(' ', 'T');
  final parsed = DateTime.tryParse(normalized);
  if (parsed == null) return null;
  if (parsed.isUtc) return parsed.toUtc();
  return DateTime.utc(
    parsed.year,
    parsed.month,
    parsed.day,
    parsed.hour,
    parsed.minute,
    parsed.second,
    parsed.millisecond,
    parsed.microsecond,
  );
}

/// Match website signup attribution: an existing account cannot become a new
/// referral after following a partner link. Preserve the original website click
/// time when a deferred app install arrives later.
@visibleForTesting
DateTime? appsFlyerSignupAttributionTime({
  required Map payload,
  required String accountCreatedAt,
  required DateTime now,
}) {
  final attributionAt =
      parseAppsFlyerInstallTime(payload['attribution_at']) ??
      parseAppsFlyerInstallTime(payload['install_time']);
  final signupAt = DateTime.tryParse(accountCreatedAt)?.toUtc();
  if (attributionAt == null || signupAt == null) return null;

  const clockSkew = Duration(minutes: 5);
  const window = Duration(days: 14);
  final latest = now.toUtc().add(clockSkew);
  if (attributionAt.isAfter(latest) ||
      now.toUtc().difference(attributionAt) > window ||
      signupAt.isBefore(attributionAt.subtract(clockSkew)) ||
      signupAt.isAfter(latest)) {
    return null;
  }
  return attributionAt;
}

String? _nonEmptyString(Object? value) {
  if (value == null) return null;
  final str = value.toString().trim();
  if (str.isEmpty || str == 'null') return null;
  return str;
}

/// Service to handle AppsFlyer SDK integration for attribution, deep linking
/// and in-app conversion events.
class AppsflyerService {
  static final AppsflyerService instance = AppsflyerService._();
  AppsflyerService._();

  AppsflyerSdk? _appsflyerSdk;
  bool _isInitialized = false;
  bool _sdkStarted = false;
  Timer? _autoStartTimer;

  // iOS: true once Apple's ATT dialog has an answer (or the user can no
  // longer be asked). AppsFlyer must not send anything before that: Apple
  // review requires the tracking request to come before any data is
  // collected (Guideline 2.1, rejected 2026-11-26 on 39.3.2).
  bool _attSettled = false;

  // Holds a CUID that arrived from the auth listener before the SDK finished
  // initializing. Flushed when startSDK fires so the install event carries
  // the identifier.
  String? _pendingCustomerUserId;

  Future<void> _attributionWrite = Future<void>.value();

  static const String _kCachedAffiliateDataKey =
      'appsflyer_cached_affiliate_data';
  static const String _kCachedInstallMetadataKey =
      'appsflyer_cached_install_metadata';
  static const List<String> _oneLinkCustomDomains = ['get.chessever.com'];

  // Fallback before auto-firing startSDK if no explicit trigger arrives.
  // Covers: returning users who skip onboarding, and users who close the app
  // before reaching the ATT pre-prompt.
  static const Duration _autoStartFallback = Duration(seconds: 120);

  static String _resolveDevKey() {
    const releaseKey = String.fromEnvironment(
      'APPSFLYER_DEV_KEY',
      defaultValue: '',
    );
    if (releaseKey.isNotEmpty) return releaseKey;

    if (kDebugMode && !AppEnvironment.isTest) {
      final envKey = dotenv.env['APPSFLYER_DEV_KEY']?.trim();
      if (envKey != null && envKey.isNotEmpty) return envKey;
    }

    debugPrint(
      '⚠️ APPSFLYER_DEV_KEY is missing. Pass it with --dart-define or --dart-define-from-file.',
    );
    return '';
  }

  /// Initialize the AppsFlyer SDK.
  ///
  /// Call from a post-frame callback so the ATT dialog can reliably appear.
  Future<void> initialize(
    GlobalKey<NavigatorState> navigatorKey,
    WidgetRef ref,
  ) async {
    if (_isInitialized) return;

    final String devKey = _resolveDevKey();
    if (devKey.isEmpty) {
      debugPrint(
        'AppsflyerService: Skipping init — APPSFLYER_DEV_KEY missing.',
      );
      return;
    }

    final appId = Platform.isIOS ? '6752567269' : '';

    final options = AppsFlyerOptions(
      afDevKey: devKey,
      appId: appId,
      showDebug: kDebugMode,
      // startSDK is manual and on iOS only runs after the ATT decision, so
      // the SDK never needs to wait for it itself. We deliberately do NOT
      // set disableAdvertisingIdentifier — that flag also suppresses GAID
      // collection on Android, which would break deterministic attribution
      // there. iOS returns a zero IDFA without ATT consent regardless.
      timeToWaitForATTUserAuthorization: 0,
      disableCollectASA: false,
      manualStart: true, // required to set CUID before first launch event
    );

    _appsflyerSdk = AppsflyerSdk(options);
    _appsflyerSdk?.setOneLinkCustomDomain(_oneLinkCustomDomains);

    try {
      await _appsflyerSdk?.initSdk(
        // GCD — fires onInstallConversionData with af_sub1 etc.
        registerConversionDataCallback: true,
        // Legacy direct-deeplink callback. Per official docs, registering
        // the UDL callback below overrides this, so leave it off.
        registerOnAppOpenAttributionCallback: false,
        // UDL — modern unified deep-link callback, fires onDeepLinking.
        registerOnDeepLinkingCallback: true,
      );

      _isInitialized = true;
      RevenueCatService().onAttributionSyncRequested = _forwardUidToRevenueCat;
      if (RevenueCatService().isSdkReady) unawaited(_forwardUidToRevenueCat());
      debugPrint('AppsflyerService: SDK initialized');

      _appsflyerSdk?.onInstallConversionData((data) {
        handleAppsFlyerInstallConversion(
          data,
          cacheAttribution: _cacheFirstInstallAttribution,
          openLink: (link) =>
              _routeToDeepLink(link, navigatorKey, ref, isDeferred: true),
        );
      });

      _appsflyerSdk?.onDeepLinking((DeepLinkResult res) {
        debugPrint('AppsflyerService: onDeepLinking status: ${res.status}');
        if (res.status == Status.FOUND) {
          _handleUnifiedDeepLink(res.deepLink, navigatorKey, ref);
        } else if (res.status == Status.ERROR) {
          debugPrint('AppsflyerService: Deep link error: ${res.error}');
        }
      });

      // Android-only: flush any pending deep-link resolution through the
      // onDeepLinking callback. Required when manualStart is true and we
      // delay startSDK to set CUID first — otherwise the deep-link payload
      // (and the af_sub1 it carries) can be stranded on the native side.
      if (Platform.isAndroid) {
        _appsflyerSdk?.performOnDeepLinking();
      }

      // startSDK timing strategy:
      //  - Returning users (session already restored): fire now so session
      //    events flow promptly. ATT was decided in a previous launch.
      //  - New users: defer until the onboarding ATT pre-prompt completes,
      //    so the install event carries the correct ATT/IDFA state.
      //  - Auth listener in main.dart calls startSdkIfNotYetStarted on every
      //    auth-state change, covering users who skip the ATT pre-prompt by
      //    signing in directly from the welcome page.
      //  - Fallback timer covers everyone else (guests, app closed early).
      final existingUser = Supabase.instance.client.auth.currentUser;
      if (existingUser != null) {
        debugPrint(
          'AppsflyerService: Session restored at init — starting SDK now',
        );
        startSdkIfNotYetStarted();
      } else if (_attSettled) {
        // The onboarding ATT dialog was answered before init finished.
        startSdkIfNotYetStarted();
      } else {
        _autoStartTimer = Timer(_autoStartFallback, () {
          debugPrint(
            'AppsflyerService: ATT pre-prompt timeout — auto-starting SDK',
          );
          startSdkIfNotYetStarted();
        });
      }
    } catch (e, stackTrace) {
      debugPrint('AppsflyerService: Initialization failed: $e');
      unawaited(Sentry.captureException(e, stackTrace: stackTrace));
    }
  }

  /// Fire the install/launch event. Idempotent — safe to call from multiple
  /// trigger points (post-ATT-decision, fallback timer, manual). The install
  /// event carries the ATT/IDFA state at the moment this runs, so call it
  /// AFTER the ATT decision has been made.
  ///
  /// iOS: waits for the ATT decision. While the status is still
  /// `notDetermined` this does nothing; [AttPromptService] calls it again the
  /// moment the user answers, so every install is still reported (and the
  /// affiliate install data still arrives), just never before the dialog.
  void startSdkIfNotYetStarted() {
    if (_sdkStarted) return;
    if (!_isInitialized || _appsflyerSdk == null) return;
    if (_attSettled ||
        !Platform.isIOS ||
        E2eConfig.suppressInterruptivePrompts) {
      _startSdkNow();
      return;
    }
    unawaited(_startSdkOnceAttDecided());
  }

  /// Called by [AttPromptService] once the ATT question is settled.
  void markAttSettled() => _attSettled = true;

  Future<void> _startSdkOnceAttDecided() async {
    TrackingStatus status;
    try {
      status = await AppTrackingTransparency.trackingAuthorizationStatus;
    } catch (e) {
      debugPrint('AppsflyerService: ATT status unreadable: $e');
      status = TrackingStatus.notSupported;
    }
    if (status == TrackingStatus.notDetermined) {
      debugPrint('AppsflyerService: startSDK waits for the ATT decision');
      return;
    }
    _attSettled = true;
    _startSdkNow();
  }

  void _startSdkNow() {
    if (_sdkStarted) return;
    if (!_isInitialized || _appsflyerSdk == null) return;
    _sdkStarted = true;
    _autoStartTimer?.cancel();
    _autoStartTimer = null;

    // Resolve CUID at start-time (covers the case where auth completed
    // between initialize() and now). Buffered ID wins; otherwise read the
    // current Supabase session.
    String? cuid = _pendingCustomerUserId;
    if (cuid == null) {
      final session = Supabase.instance.client.auth.currentSession;
      final user = Supabase.instance.client.auth.currentUser;
      if (session != null && user != null && !session.isExpired) {
        cuid = user.id;
      }
    }
    if (cuid != null) {
      debugPrint('AppsflyerService: Setting CUID before startSDK: $cuid');
      _appsflyerSdk?.setCustomerUserId(cuid);
      unawaited(_syncAffiliateDataToSupabase(cuid));
    }
    _pendingCustomerUserId = null;

    _appsflyerSdk?.startSDK(
      onSuccess: () async {
        debugPrint('AppsflyerService: SDK started');
        await _forwardUidToRevenueCat();
      },
      onError: (int errorCode, String errorMessage) {
        debugPrint(
          'AppsflyerService: startSDK error: $errorCode - $errorMessage',
        );
      },
    );
  }

  /// Trigger Apple's ATT prompt. No-op on Android, no-op if the user has
  /// already decided. Returns the resulting status (or notDetermined if we
  /// couldn't ask). Call AFTER showing your own pre-prompt explainer.
  Future<TrackingStatus> requestAtt() async {
    if (!Platform.isIOS) return TrackingStatus.notSupported;
    try {
      final current = await AppTrackingTransparency.trackingAuthorizationStatus;
      if (current != TrackingStatus.notDetermined) {
        debugPrint('AppsflyerService: ATT already decided: $current');
        return current;
      }

      // Apple ignores the request if it fires inside a build/layout pass.
      // Wait for the next frame plus a brief scene-active settle delay.
      final completer = Completer<void>();
      SchedulerBinding.instance.addPostFrameCallback(
        (_) => completer.complete(),
      );
      await completer.future;
      await Future<void>.delayed(const Duration(milliseconds: 400));

      final status =
          await AppTrackingTransparency.requestTrackingAuthorization();
      debugPrint('AppsflyerService: ATT status: $status');
      return status;
    } on PlatformException catch (e) {
      debugPrint('AppsflyerService: ATT request failed: $e');
      return TrackingStatus.notDetermined;
    } catch (e) {
      debugPrint('AppsflyerService: ATT unexpected error: $e');
      return TrackingStatus.notDetermined;
    }
  }

  /// Fetch the AppsFlyer UID and forward it to RevenueCat so subscription
  /// events get attributed back to the install.
  Future<void> _forwardUidToRevenueCat() async {
    if (!RevenueCatService().isSdkReady) return;
    try {
      final uid = await _appsflyerSdk?.getAppsFlyerUID();
      if (uid == null || uid.isEmpty) return;
      await Purchases.setAppsflyerID(uid);
      await _forwardCachedInstallMetadataToRevenueCat();
      debugPrint('AppsflyerService: AppsFlyer UID ($uid) sent to RevenueCat');
    } catch (e) {
      debugPrint('AppsflyerService: Failed to forward UID to RevenueCat: $e');
    }
  }

  Future<void> _forwardCachedInstallMetadataToRevenueCat() async {
    if (!RevenueCatService().isSdkReady) return;
    try {
      final prefs = await SharedPreferencesService.instance.ensureInitialized();
      final raw = prefs?.getString(_kCachedInstallMetadataKey);
      if (raw == null || raw.isEmpty) return;

      final metadata = Map<String, dynamic>.from(jsonDecode(raw) as Map);
      final attrs = <String, String>{
        for (final entry in metadata.entries)
          if (_nonEmptyString(entry.value) != null)
            'appsflyer_${entry.key}': _nonEmptyString(entry.value)!,
      };
      if (attrs.isEmpty) return;

      await Purchases.setAttributes(attrs);
      await _forwardAttributionToRevenueCat(metadata);
      debugPrint('AppsflyerService: install metadata sent to RevenueCat');
    } catch (e) {
      debugPrint(
        'AppsflyerService: Failed to forward install metadata to RevenueCat: $e',
      );
    }
  }

  /// Forward AppsFlyer install attribution to RevenueCat's campaign-attribution
  /// subscriber attributes. The RC <> AppsFlyer integration uses these to tag
  /// the customer in RC and to enrich postbacks back to AppsFlyer. Empty/null
  /// payload values are skipped so we don't overwrite real data with blanks.
  Future<void> _forwardAttributionToRevenueCat(Map payload) async {
    if (!RevenueCatService().isSdkReady) return;
    Future<void> setIfPresent(
      String key,
      Future<void> Function(String) setter,
    ) async {
      final value = payload[key];
      if (value == null) return;
      final str = value.toString().trim();
      if (str.isEmpty || str == 'null') return;
      try {
        await setter(str);
      } catch (e) {
        debugPrint('AppsflyerService: RC $key forward failed: $e');
      }
    }

    await setIfPresent('media_source', Purchases.setMediaSource);
    await setIfPresent('campaign', Purchases.setCampaign);
    await setIfPresent('adset', Purchases.setAdGroup);
    await setIfPresent('af_ad', Purchases.setAd);
    await setIfPresent('af_keywords', Purchases.setKeyword);
    await setIfPresent('af_adset', Purchases.setCreative);
  }

  /// Set the Customer User ID (CUID). Call on sign-in so the user's events
  /// tie back to the install attribution.
  void setCustomerUserId(String userId) {
    // Buffer the ID if the SDK isn't up yet — initialize() will flush it
    // before startSDK so the install event still carries the CUID. Without
    // this, an auth listener firing during the init window silently drops
    // the assignment.
    if (!_isInitialized || _appsflyerSdk == null) {
      _pendingCustomerUserId = userId;
      debugPrint('AppsflyerService: CUID buffered until SDK init: $userId');
      return;
    }
    try {
      _appsflyerSdk?.setCustomerUserId(userId);
      debugPrint('AppsflyerService: CUID set: $userId');
      unawaited(_syncAffiliateDataToSupabase(userId));
    } catch (e) {
      debugPrint('AppsflyerService: setCustomerUserId failed: $e');
    }
  }

  /// Fire a generic AppsFlyer event. Prefer the typed helpers below.
  Future<bool?> logEvent(
    String eventName, [
    Map<String, dynamic>? eventValues,
  ]) async {
    if (!_isInitialized || _appsflyerSdk == null) return false;
    try {
      return await _appsflyerSdk?.logEvent(eventName, eventValues ?? const {});
    } catch (e) {
      debugPrint('AppsflyerService: logEvent($eventName) failed: $e');
      return false;
    }
  }

  // =========================================================================
  // Typed conversion events (AppsFlyer predefined taxonomy)
  // =========================================================================

  /// Fire on the very first successful signup (not repeated logins).
  Future<void> logSignUp({required String method, String? userId}) async {
    await logEvent(AFEvents.completeRegistration, {
      AFParams.registrationMethod: method,
      if (userId != null) 'user_id': userId,
    });
  }

  /// Fire on repeat logins (optional — skip for most apps).
  Future<void> logLogin({required String method}) async {
    await logEvent(AFEvents.login, {AFParams.registrationMethod: method});
  }

  /// Fire when the paywall opens or a purchase flow begins. [featureId] and
  /// [returnTo] say which feature or CTA started the upgrade and where it
  /// resumes; fixed identifiers only, never user or player data.
  Future<void> logInitiatedCheckout({
    String? productId,
    double? price,
    String? currency,
    String? featureId,
    String? returnTo,
  }) async {
    await logEvent(AFEvents.initiatedCheckout, {
      if (productId != null) AFParams.contentId: productId,
      if (price != null) AFParams.price: price,
      if (currency != null) AFParams.currency: currency,
      if (featureId != null) AFParams.feature: featureId,
      if (returnTo != null) AFParams.returnTo: returnTo,
    });
  }

  /// Client funnel confirmation only. Verified RevenueCat receipts own revenue,
  /// so a trial or discounted offer never reports the package's list price.
  Future<void> logSubscriptionPurchase({
    required String productId,
    required double price,
    required String currency,
    String? packageType,
    bool isTrial = false,
  }) async {
    final base = <String, dynamic>{
      if (!isTrial) AFParams.price: price,
      AFParams.currency: currency,
      AFParams.contentId: productId,
      AFParams.contentType: packageType ?? 'subscription',
      AFParams.quantity: 1,
    };

    if (isTrial) {
      await logEvent(AFEvents.startTrial, base);
    } else {
      await logEvent('chessever_purchase_completed', base);
    }
  }

  /// Fire when the user views a key content screen (premium landing,
  /// player profile, etc.).
  Future<void> logContentView({
    required String contentId,
    String? contentType,
  }) async {
    await logEvent(AFEvents.contentView, {
      AFParams.contentId: contentId,
      if (contentType != null) AFParams.contentType: contentType,
    });
  }

  /// Fire on search queries that qualify as intent signals.
  Future<void> logSearch(String query) async {
    await logEvent(AFEvents.search, {AFParams.searchString: query});
  }

  /// Fire when the user opens the code-redemption flow (taps "Have a code?").
  /// On Android `code` is the value the user typed; on iOS it's null because
  /// Apple's native sheet hides the input from us.
  Future<void> logRedemptionInitiated({
    required String source,
    String? code,
  }) async {
    final affiliate = await getCachedAttributionContext();
    await logEvent(AFEvents.redemptionInitiated, {
      'redemption_source': source,
      if (code != null && code.isNotEmpty) 'redemption_code': code,
      if (affiliate != null) ...affiliate,
    });
  }

  /// Fire when an entitlement becomes active and we have a pending redemption
  /// — i.e., the user just successfully redeemed a code. Sent in addition to
  /// (not instead of) the existing `af_subscribe`/`af_purchase` events when
  /// applicable, so partners that already key off those still get them.
  Future<void> logRedemptionCompleted({
    required String source,
    String? code,
    String? productId,
  }) async {
    final affiliate = await getCachedAttributionContext();
    await logEvent(AFEvents.redemptionCompleted, {
      'redemption_source': source,
      if (code != null && code.isNotEmpty) 'redemption_code': code,
      if (productId != null) AFParams.contentId: productId,
      if (affiliate != null) ...affiliate,
    });
  }

  /// Read attribution metadata cached on first install. Non-organic installs
  /// include affiliate_code/campaign/network; every install can carry
  /// install_at so the backend can enforce the 14-day payout window.
  Future<Map<String, String>?> getCachedAttributionContext() async {
    try {
      final prefs = await SharedPreferencesService.instance.ensureInitialized();
      if (prefs == null) return null;

      final context = <String, String>{};

      final cachedInstallString = prefs.getString(_kCachedInstallMetadataKey);
      if (cachedInstallString != null && cachedInstallString.isNotEmpty) {
        final cachedInstall = Map<String, dynamic>.from(
          jsonDecode(cachedInstallString) as Map,
        );
        for (final key in const [
          'affiliate_code',
          'campaign',
          'media_source',
          'install_at',
          'attribution_at',
          'af_status',
        ]) {
          final value = _nonEmptyString(cachedInstall[key]);
          if (value != null) context[key] = value;
        }
      }

      final cachedDataString = prefs.getString(_kCachedAffiliateDataKey);
      if (cachedDataString != null && cachedDataString.isNotEmpty) {
        final Map<String, dynamic> cached = jsonDecode(cachedDataString);
        final affiliateCode = appsFlyerAffiliateCode(cached);
        if (affiliateCode != null && appsFlyerIsNonOrganic(cached)) {
          context['affiliate_code'] = affiliateCode;
          final campaign = _nonEmptyString(cached['campaign']);
          final mediaSource = _nonEmptyString(cached['media_source']);
          if (campaign != null) context['campaign'] = campaign;
          if (mediaSource != null) context['media_source'] = mediaSource;
        }
      }

      return context.isEmpty ? null : context;
    } catch (e) {
      debugPrint('AppsflyerService: getCachedAttributionContext failed: $e');
      return null;
    }
  }

  Future<Map<String, String>?> getCachedAffiliateContext() async {
    final context = await getCachedAttributionContext();
    if (context == null || !context.containsKey('affiliate_code')) return null;
    return context;
  }

  // =========================================================================
  // Affiliate attribution caching
  // =========================================================================

  /// Sync cached affiliate data to Supabase on signup.
  Future<void> _syncAffiliateDataToSupabase(String userId) async {
    try {
      final account = Supabase.instance.client.auth.currentUser;
      // Keep the cache through guest onboarding. Recording a disposable guest
      // would inflate signup counts and consume attribution before real sign-in.
      if (account == null || account.isAnonymous || account.id != userId) {
        return;
      }
      final prefs = await SharedPreferencesService.instance.ensureInitialized();
      if (prefs == null) return;

      final cachedDataString = prefs.getString(_kCachedAffiliateDataKey);
      if (cachedDataString == null || cachedDataString.isEmpty) return;

      final Map<String, dynamic> cachedData = jsonDecode(cachedDataString);

      // af_sub1 is the recommended slot for the affiliate code in OneLink.
      // Fall back to deep_link_sub1, then utm_source, for alternate links.
      final String? affiliateCode = appsFlyerAffiliateCode(cachedData);
      final String? campaignName = _nonEmptyString(cachedData['campaign']);
      final String? network = _nonEmptyString(cachedData['media_source']);

      if (!appsFlyerIsNonOrganic(cachedData) ||
          affiliateCode == null ||
          affiliateCode.isEmpty) {
        await prefs.remove(_kCachedAffiliateDataKey);
        return;
      }

      final installAt = appsFlyerSignupAttributionTime(
        payload: cachedData,
        // A guest's user is older than their account: that begins with the
        // address the sign-up confirmed.
        accountCreatedAt: account.emailConfirmedAt ?? account.createdAt,
        now: DateTime.now().toUtc(),
      );
      if (installAt == null) {
        // A later login is not a new signup. Keep the original install cache
        // available for a genuinely new account; never modify an existing row.
        return;
      }

      final platform = Platform.isIOS
          ? 'ios'
          : Platform.isAndroid
          ? 'android'
          : 'unknown';

      await Supabase.instance.client.from('affiliate_referrals').insert({
        'referred_user_id': userId,
        'affiliate_code': affiliateCode,
        'campaign_name': campaignName,
        'network': network,
        'appsflyer_data': cachedData,
        'platform': platform,
        'install_at': installAt.toIso8601String(),
        // Partner / admin dashboards filter `is_sandbox = false`. NULL would
        // be filtered out and the row would be invisible. Debug builds are
        // tagged sandbox so my-own-testing rows don't pollute the production
        // payout view; the admin dashboard's sandbox toggle still surfaces them.
        'is_sandbox': kDebugMode,
      });
      debugPrint(
        'AppsflyerService: Affiliate synced for $userId / $affiliateCode',
      );

      // Fire a custom AppsFlyer event so the partner's dashboard reflects the
      // attributed signup in addition to the install.
      unawaited(
        logEvent(AFEvents.affiliateAttributed, {
          'affiliate_code': affiliateCode,
          if (campaignName != null) 'campaign': campaignName,
          if (network != null) 'media_source': network,
        }),
      );

      await prefs.remove(_kCachedAffiliateDataKey);
    } catch (e) {
      if (e is PostgrestException && e.code == '23505') {
        // UNIQUE(referred_user_id) — already attributed; safe to drop cache.
        debugPrint('AppsflyerService: Referral already exists for user.');
        final prefs = await SharedPreferencesService.instance
            .ensureInitialized();
        await prefs?.remove(_kCachedAffiliateDataKey);
      } else {
        debugPrint('AppsflyerService: Failed to sync affiliate data: $e');
      }
    }
  }

  Map<String, String> _installMetadataFromPayload(Map payload) {
    final installAt =
        parseAppsFlyerInstallTime(payload['install_time']) ??
        DateTime.now().toUtc();
    final origin =
        parseAppsFlyerInstallTime(payload['attribution_at']) ??
        parseAppsFlyerInstallTime(payload['deep_link_sub2']);
    final metadata = <String, String>{
      'install_at': installAt.toIso8601String(),
      'attribution_at':
          (origin != null &&
                      !origin.isAfter(
                        DateTime.now().toUtc().add(const Duration(minutes: 1)),
                      )
                  ? origin
                  : installAt)
              .toIso8601String(),
    };

    final status = _nonEmptyString(payload['af_status']);
    if (status != null) metadata['af_status'] = status;

    if (appsFlyerIsNonOrganic(payload)) {
      final affiliateCode = appsFlyerAffiliateCode(payload);
      final campaign = _nonEmptyString(payload['campaign']);
      final mediaSource = _nonEmptyString(payload['media_source']);

      if (affiliateCode != null) metadata['affiliate_code'] = affiliateCode;
      if (campaign != null) metadata['campaign'] = campaign;
      if (mediaSource != null) metadata['media_source'] = mediaSource;
    }

    return metadata;
  }

  Future<void> _cacheFirstInstallAttribution(Map payload) {
    final operation = _attributionWrite.then((_) async {
      final prefs = await SharedPreferencesService.instance.ensureInitialized();
      if (prefs == null) return;
      final raw = prefs.getString(_kCachedInstallMetadataKey);
      final previous = raw == null
          ? <String, dynamic>{}
          : Map<String, dynamic>.from(jsonDecode(raw) as Map);
      final previousPayload = {
        ...previous,
        if (previous['affiliate_code'] != null)
          'af_sub1': previous['affiliate_code'],
        if (previous['install_at'] != null)
          'install_time': previous['install_at'],
      };
      final merged = mergeAppsFlyerInstallAttribution(previousPayload, payload);
      final metadata = _installMetadataFromPayload(merged);
      merged['attribution_at'] = metadata['attribution_at'];
      await prefs.setString(_kCachedInstallMetadataKey, jsonEncode(metadata));
      if (appsFlyerIsNonOrganic(merged) &&
          appsFlyerAffiliateCode(merged) != null) {
        await prefs.setString(_kCachedAffiliateDataKey, jsonEncode(merged));
        final user = Supabase.instance.client.auth.currentUser;
        if (user != null) await _syncAffiliateDataToSupabase(user.id);
      }
      await _forwardCachedInstallMetadataToRevenueCat();
    });
    // Keep later callbacks retryable after a storage or network failure.
    _attributionWrite = operation.catchError((Object error) {
      debugPrint(
        'AppsflyerService: Failed to cache install attribution: $error',
      );
    });
    return _attributionWrite;
  }

  void _handleUnifiedDeepLink(
    DeepLink? deepLink,
    GlobalKey<NavigatorState> navigatorKey,
    WidgetRef ref,
  ) {
    if (deepLink == null) return;
    final deferred = deferredAppsFlyerAffiliatePayload(
      deepLink.clickEvent,
      DateTime.now().toUtc(),
    );
    if (deferred != null) unawaited(_cacheFirstInstallAttribution(deferred));
    final String? deepLinkValue = deepLink.deepLinkValue;
    if (deepLinkValue == null || deepLinkValue.isEmpty) return;

    if (deepLinkValue.startsWith('http')) {
      _routeToDeepLink(
        deepLinkValue,
        navigatorKey,
        ref,
        isDeferred: deepLink.isDeferred,
      );
    } else {
      final uri = Uri.tryParse(
        'https://chessever.com/${deepLinkValue.replaceFirst(RegExp(r"^/+"), "")}',
      );
      if (uri != null) {
        DeepLinkService.instance.handleDeepLink(
          uri,
          navigatorKey,
          ref,
          linkSource: 'onelink',
          isDeferred: deepLink.isDeferred,
        );
      }
    }
  }

  void _routeToDeepLink(
    String link,
    GlobalKey<NavigatorState> navigatorKey,
    WidgetRef ref, {
    bool? isDeferred,
  }) {
    final uri = Uri.tryParse(link);
    if (uri != null) {
      DeepLinkService.instance.handleDeepLink(
        uri,
        navigatorKey,
        ref,
        linkSource: 'onelink',
        isDeferred: isDeferred,
      );
    }
  }
}
