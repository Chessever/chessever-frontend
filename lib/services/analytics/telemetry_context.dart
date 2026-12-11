import 'package:chessever2/providers/engine_settings_provider.dart';
import 'package:chessever2/revenue_cat_service/subscribe_state.dart';
import 'package:chessever2/services/analytics/analytics_service.dart';
import 'package:chessever2/services/analytics/clarity_bridge.dart';
import 'package:chessever2/utils/responsive_helper.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:package_info_plus/package_info_plus.dart';

/// `premium` (a subscription) or `free`.
String premiumTierFor({required bool subscribed}) =>
    subscribed ? 'premium' : 'free';

/// `both`, `toby` or `stockfish`: what fills the board's engine area.
String engineModeFor(EngineSettings settings) {
  if (settings.wantsBothEngines) return 'both';
  if (settings.usesToby) return 'toby';
  return 'stockfish';
}

/// Records the engine mode the reader uses, as a Clarity tag and an Amplitude
/// user property. Called from engine actions and board opens, never from a
/// build; repeats of the same mode do nothing.
void noteEngineMode(String mode) {
  if (mode == _lastEngineMode) return;
  _lastEngineMode = mode;
  try {
    ClarityBridge.instance.setTag('engine_mode', mode);
    AnalyticsService.instance.setUserProperties({'engine_mode': mode});
  } catch (_) {}
}

String? _lastEngineMode;

/// Keeps Amplitude user properties and Clarity session tags in step with
/// premium tier, form factor and app version.
///
/// Read once from the app shell after startup (the Clarity task's delay), so
/// it never builds a provider earlier than the app does. It only listens:
/// the listener runs when the value changes (a purchase), never per frame.
final telemetryContextProvider = Provider<void>((ref) {
  ref.listen<bool>(subscriptionProvider.select((s) => s.isSubscribed), (
    _,
    subscribed,
  ) {
    try {
      final tier = premiumTierFor(subscribed: subscribed);
      ClarityBridge.instance.setTag('premium_tier', tier);
      AnalyticsService.instance.setUserProperties({
        'premium_tier': tier,
        'is_premium': subscribed,
      });
    } catch (_) {}
  }, fireImmediately: true);

  try {
    final formFactor = ResponsiveHelper.isTablet ? 'tablet' : 'phone';
    ClarityBridge.instance.setTag('form_factor', formFactor);
    AnalyticsService.instance.setUserProperties({
      'form_factor_primary': formFactor,
    });
  } catch (_) {}

  PackageInfo.fromPlatform()
      .then((info) {
        ClarityBridge.instance.setTag('app_version', info.version);
        ClarityBridge.instance.setTag('build_number', info.buildNumber);
      })
      .catchError((Object _) {});
});
