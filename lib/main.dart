import 'package:chessever2/services/friend_attribution.dart';
import 'package:chessever2/screens/my_space/providers/space_edit_mode_provider.dart';
import 'package:chessever2/screens/for_you/providers/for_you_tab_provider.dart';
import 'package:chessever2/screens/home/widget/bottom_nav_bar.dart';
import 'package:chessever2/services/pip_service.dart';
import 'package:chessever2/services/restart_place.dart';
import 'package:chessever2/services/restart_safety.dart';
import 'package:chessever2/widgets/app_snack.dart';
import 'package:chessever2/widgets/second_tap_guard.dart';
import 'package:chessever2/widgets/paywall/rewarded_premium/rewarded_navigation.dart';
import 'package:chessever2/widgets/paywall/rewarded_premium/rewarded_access_ui.dart';
import 'package:chessever2/widgets/paywall/premium_paywall_sheet.dart';

import 'services/direct_push_service.dart';
import 'services/watch_companion_service.dart';

import 'package:flutter_watchos/flutter_watchos.dart';

import 'main_watch.dart' as watch;

import 'dart:async';

import 'screens/chessboard/contextual_swipe_coaching.dart';

import 'dart:convert';
import 'dart:io';
import 'dart:ui';

import 'package:chessever2/providers/event_video_provider.dart';
import 'package:logarte/logarte.dart';
import 'package:chessever2/e2e/e2e_config.dart';
import 'package:chessever2/e2e/e2e_ids.dart';
import 'package:chessever2/config/app_environment.dart';
import 'package:chessever2/config/test_network_isolation.dart';
import 'package:chessever2/utils/share_anchor.dart';
import 'package:chessever2/utils/logger/logger.dart';
import 'package:chessever2/utils/reader_trail.dart';
import 'package:chessever2/utils/release_console.dart';
import 'package:chessever2/utils/run_app_once.dart';
import 'package:chessever2/utils/startup_trace.dart';
import 'package:chessever2/localization/locale_provider.dart';
import 'package:chessever2/screens/authentication/auth_screen.dart';
import 'package:chessever2/screens/calendar/calendar_detail_screen.dart';
import 'package:chessever2/screens/favorites/favorites_tab_screen.dart';
import 'package:chessever2/screens/home/home_screen.dart';
import 'package:chessever2/screens/chessboard/provider/stockfish_singleton.dart';
import 'package:chessever2/screens/chessboard/provider/stockfish_lifecycle_provider.dart';
import 'package:chessever2/screens/chessboard/provider/stockfish_net.dart';
import 'package:marionette_flutter/marionette_flutter.dart';
import 'package:chessever2/screens/countryman_games_screen.dart';
import 'package:chessever2/screens/library/library_screen.dart';
import 'package:chessever2/screens/players/player_screen.dart';
import 'package:chessever2/screens/players/providers/player_providers.dart';
import 'package:chessever2/screens/onboarding/onboarding_flow_screen.dart';
import 'package:chessever2/screens/onboarding/player_selection_screen.dart';
import 'package:chessever2/screens/splash/splash_screen.dart';
import 'package:chessever2/screens/standings/score_card_screen.dart';
import 'package:chessever2/screens/tour_detail/team_tour/team_score_card_screen.dart';
import 'package:chessever2/screens/tour_detail/player_tour/player_tour_screen.dart';
import 'package:chessever2/screens/tour_detail/tournament_detail_screen.dart';
import 'package:chessever2/screens/group_event/directory/events_directory_screen.dart';
import 'package:chessever2/screens/calendar/calendar_screen.dart';
import 'package:chessever2/utils/audio_player_service.dart';
import 'package:chessever2/utils/chessground_image_cache.dart';
import 'package:chessever2/utils/device_graphics_tier.dart';
import 'package:chessever2/utils/foreground_task_scheduler.dart';
import 'package:chessever2/utils/lifecycle_event_handler.dart';
import 'package:chessever2/utils/adaptive_window.dart';
import 'package:chessever2/utils/responsive_helper.dart';
import 'package:chessever2/utils/app_motion.dart';
import 'package:chessever2/utils/text_scale.dart';
import 'package:chessever2/widgets/auth_state_listener.dart';
import 'package:chessever2/widgets/board_color_dialog.dart';
import 'package:chessever2/widgets/custom_upgrade_alert.dart';
import 'package:chessever2/widgets/shorebird_patch_gate.dart';
import 'package:chessever2/widgets/dismiss_keyboard.dart';
import 'package:chessever2/widgets/window_orientation_scope.dart';
import 'package:chessever2/widgets/guest_session_gate_listener.dart';
import 'package:chessground/chessground.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_dotenv/flutter_dotenv.dart';
import 'package:flutter_native_splash/flutter_native_splash.dart';
import 'package:flutter_hooks/flutter_hooks.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:sentry_flutter/sentry_flutter.dart';
import 'package:chessever2/repository/local_storage/local_storage_repository.dart';
import 'package:chessever2/repository/gamebase/memorial_player_local_search.dart';
import 'package:chessever2/repository/local_storage/onboarding/onboarding_repository.dart';
import 'package:chessever2/repository/local_storage/sesions_manager/session_manager.dart';
import 'package:chessever2/repository/local_storage/supabase_safe_storage.dart';
import 'package:chessever2/repository/sqlite/app_database.dart';
import 'package:shorebird_code_push/shorebird_code_push.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:clarity_flutter/clarity_flutter.dart';
import 'package:chessever2/services/clarity_identity.dart';
import 'package:heroine/heroine.dart';
import 'package:chessever2/services/forced_update_policy.dart';
import 'package:chessever2/services/pending_patch.dart';
import 'package:chessever2/services/phone_store_upgrader.dart';
import 'package:chessever2/widgets/phone_update_route_observer.dart';
import 'package:purchases_flutter/purchases_flutter.dart';

import 'revenue_cat_service/revenue_cat_service.dart';
import 'services/analytics/analytics_service.dart';
import 'services/analytics/telemetry.dart';
import 'services/analytics/telemetry_context.dart';
import 'services/in_app_messaging/host.dart';
import 'services/in_app_messaging/surface.dart';
import 'services/appsflyer_service.dart';
import 'services/deep_link_service.dart';
import 'services/pgn_file_intake_service.dart';
import 'services/push_notifications_service.dart';
import 'theme/app_theme.dart';
import 'theme/theme_provider.dart';

import 'package:chessever2/repository/authentication/auth_repository.dart';
import 'package:chessever2/providers/app_resume_signal_provider.dart';
import 'package:chessever2/repository/library/library_repository.dart';
import 'package:chessever2/repository/library/saved_game_edits.dart';
import 'package:chessever2/screens/chessboard/video/page_cover_observer.dart';

final RouteObserver<ModalRoute<void>> routeObserver =
    RouteObserver<ModalRoute<void>>();

/// Page-scoped route observer. Unlike [routeObserver] (which tracks every
/// [ModalRoute], including popup menus, dialogs and bottom sheets), this only
/// fires `didPushNext`/`didPopNext` when a full [PageRoute] covers/uncovers the
/// subscriber. Screens that tear themselves down while covered must subscribe
/// here — otherwise a transient popup (e.g. the event card share/copy-pgn menu)
/// would blank the page underneath it.
final RouteObserver<PageRoute<dynamic>> pageRouteObserver =
    RouteObserver<PageRoute<dynamic>>();

/// [pageRouteObserver] for the board's stream: it also hears of a page opened
/// from a sheet or menu over the board ([PageCoverObserver]). Separate because
/// Today counts on not hearing of pages opened over its stories.
final PageCoverObserver pageCoverObserver = PageCoverObserver();

// Global navigator key for upgrader dialog
/// The Shorebird track of our own testers, null for everyone else. Only the
/// server can write `app_metadata`, so no reader can put themselves on it.
String? _patchTrack() {
  try {
    final track =
        Supabase.instance.client.auth.currentUser?.appMetadata['patch_track'];
    return track == 'staging' || track == 'beta' ? track as String : null;
  } catch (_) {
    return null;
  }
}

final GlobalKey<NavigatorState> navigatorKey = GlobalKey<NavigatorState>();

/// Drops Sentry events that are expected, transient, or user-driven rather than
/// actionable bugs: offline/DNS network failures, supabase auth retries while
/// offline, user-cancelled Google sign-in, and benign plugin platform
/// exceptions. Keeps the dashboard focused on real crashes. Matches on
/// exception type + message so it survives release obfuscation of our frames.
bool _shouldDropSentryEvent(SentryEvent event) {
  final haystack = StringBuffer();
  final throwable = event.throwable;
  if (throwable != null) haystack.write(throwable.toString());
  final exceptions = event.exceptions;
  if (exceptions != null) {
    for (final ex in exceptions) {
      haystack
        ..write(' ')
        ..write(ex.type ?? '')
        ..write(' ')
        ..write(ex.value ?? '');
    }
  }
  final hay = haystack.toString().toLowerCase();
  if (hay.isEmpty) return false;

  const dropContains = <String>[
    'failed host lookup', // offline / DNS
    'socketexception',
    'authretryablefetchexception', // supabase auth retry while offline
    'connection closed while receiving data',
    'connection closed before full header',
    'connection reset by peer',
    'network is unreachable',
    'handshakeexception', // TLS handshake dropped mid-flight (CHESSEVER-15E)
    'bad_decrypt', // corrupted TLS record on flaky network (CHESSEVER-12B)
    'decryption_failed_or_bad_record_mac', // same TLS record corruption
    'software caused connection abort', // OS killed the socket (CHESSEVER-1NK)
    // The same dead socket as reported by package:http's ClientException:
    // iOS closes it while the app is suspended, Android drops it on a
    // network switch (CHESSEVER-1NK/1VH, CHESSEVER-23A).
    'clientexception: bad file descriptor',
    'clientexception: read failed',
    'no internet connection', // NetworkException
    'connection timeout', // DioException slow network (CHESSEVER-12B)
    'receive timeout', // DioException slow network
    'send timeout', // DioException slow network
    'no active stream to cancel', // benign EventChannel cancel race
    // Sentry Cocoa's native failed-request capture. Our own traffic is Dart
    // sockets, which it never sees, so every one is a third-party SDK's 5xx:
    // RevenueCat receipts, Firebase Remote Config, Google consent, push registration
    // (CHESSEVER-XM). Nothing in the app can act on them.
    'httpclienterror',
    // Self-healing Stockfish engine lifecycle resets: the singleton already
    // retries up to 7x with native quit + back-off and reinitialises on the
    // next request, so these are non-fatal degradations rather than bugs.
    'multiple instances are not supported', // CHESSEVER-108
    'force recovery', // CHESSEVER-103
    'stockfish did not become ready', // CHESSEVER-158 engine init timeout
  ];
  for (final needle in dropContains) {
    if (hay.contains(needle)) return true;
  }
  // User-cancelled Google sign-in is a normal flow, not an error.
  if (hay.contains('googlesigninexception') && hay.contains('cancel')) {
    return true;
  }
  // Apple sign-in cancel / "couldn't be completed" (error 1000/1001) is a normal
  // user-driven outcome, not an actionable bug (CHESSEVER-Q9).
  if (hay.contains('signinwithappleauthorizationexception') &&
      (hay.contains('cancel') ||
          hay.contains('error 1000') ||
          hay.contains('error 1001') ||
          hay.contains('authorizationerrorcode.unknown') ||
          hay.contains('authorizationerrorcode.canceled'))) {
    return true;
  }
  return false;
}

/// Helper function to get environment variables.
///
/// * Prefer compile-time values provided via `--dart-define` or
///   `--dart-define-from-file`.
/// * In local debug runs we can still read an already-loaded `.env` via
///   `flutter_dotenv`, but `.env` must not be bundled as an app asset.
///   See [_releaseEnvValues] for the list of required keys.
String _getEnv(String key) {
  final releaseValue = _releaseEnvValues[key];
  if (releaseValue != null && releaseValue.isNotEmpty) {
    return releaseValue;
  }

  if (kDebugMode && !AppEnvironment.isTest && dotenv.isInitialized) {
    final value = dotenv.env[key];
    if (value == null || value.isEmpty) {
      throw Exception('Missing env variable in .env file: $key');
    }
    return value;
  }

  final value = releaseValue;
  if (value == null || value.isEmpty) {
    throw Exception(
      'Missing env variable "$key". '
      'Ensure you pass --dart-define=$key=... when building the app.',
    );
  }
  return value;
}

String _getOptionalEnv(String key) {
  final releaseValue = _releaseEnvValues[key]?.trim();
  if (releaseValue != null && releaseValue.isNotEmpty) return releaseValue;
  if (kDebugMode && !AppEnvironment.isTest && dotenv.isInitialized) {
    return dotenv.env[key]?.trim() ?? '';
  }
  return '';
}

/// Compile-time environment values injected via `--dart-define`.
/// Codemagic example:
/// `flutter build apk --dart-define=SUPABASE_URL=$SUPABASE_URL --dart-define=SUPABASE_ANON_KEY=$SUPABASE_ANON_KEY ...`
const Map<String, String> _releaseEnvValues = {
  'AMPLITUDE': String.fromEnvironment('AMPLITUDE', defaultValue: ''),
  'SUPABASE_URL': String.fromEnvironment('SUPABASE_URL', defaultValue: ''),
  'SUPABASE_ANON_KEY': String.fromEnvironment(
    'SUPABASE_ANON_KEY',
    defaultValue: '',
  ),
  'GOOGLE_WEB_CLIENT_ID': String.fromEnvironment(
    'GOOGLE_WEB_CLIENT_ID',
    defaultValue: '',
  ),
  'GOOGLE_IOS_CLIENT_ID': String.fromEnvironment(
    'GOOGLE_IOS_CLIENT_ID',
    defaultValue: '',
  ),
  'SENTRY_FLUTTER': String.fromEnvironment('SENTRY_FLUTTER', defaultValue: ''),
  'CLARITY_PROJECT_ID': String.fromEnvironment(
    'CLARITY_PROJECT_ID',
    defaultValue: '',
  ),
  'RevenueCatAPIKey': String.fromEnvironment(
    'RevenueCatAPIKey',
    defaultValue: '',
  ),
  'APPSFLYER_DEV_KEY': String.fromEnvironment(
    'APPSFLYER_DEV_KEY',
    defaultValue: '',
  ),
};

String _resolveAmplitudeApiKey() {
  final envApiKey = _getOptionalEnv('AMPLITUDE');
  if (envApiKey.isNotEmpty) return envApiKey;
  if (AppEnvironment.isTest) return '';
  return AnalyticsService.fallbackApiKey;
}

void _e2eStartupLog(String message) {
  if (!E2eConfig.isEnabled) {
    return;
  }

  final line = '[E2E][main] $message';
  try {
    final traceFile = File(
      '${Directory.systemTemp.path}/chessever_e2e_trace.log',
    );
    traceFile.writeAsStringSync('$line\n', mode: FileMode.append, flush: true);
  } catch (_) {}

  debugPrint(line);
}

Future<void> main() async {
  StartupTrace.start();
  if (FlutterWatchosPlatform.isWatch) {
    watch.main();
    return;
  }
  await runChessEver(AppFlavor.production);
}

Future<void> runChessEver(AppFlavor flavor) async {
  StartupTrace.start();
  StartupTrace.mark('main');
  AppEnvironment.configure(flavor);
  installTestNetworkIsolation();
  ReleaseConsole.install();
  await runZonedGuarded(
    () async {
      _e2eStartupLog('runZonedGuarded entered');
      WidgetsBinding widgetsBinding;
      if (kDebugMode && !E2eConfig.isEnabled && !AppEnvironment.isTest) {
        widgetsBinding = MarionetteBinding.ensureInitialized();
      } else if (E2eConfig.isEnabled) {
        widgetsBinding = WidgetsFlutterBinding.ensureInitialized();
      } else {
        widgetsBinding = SentryWidgetsFlutterBinding.ensureInitialized();
      }
      _e2eStartupLog('binding initialized: ${widgetsBinding.runtimeType}');
      StartupTrace.mark('binding');
      AnchoredSharePlatform.install();

      // Warm the small reviewed Memorial index only after first paint. Its JSON
      // parse runs in a worker isolate and never enters the normal network
      // search path.
      WidgetsBinding.instance.addPostFrameCallback((_) {
        unawaited(warmBundledMemorialPlayerCatalog());
      });

      // Image cache headroom tiered by device RAM: dense game-card lists
      // benefit from larger budgets on high-RAM phones, while 3-4 GB Android
      // devices need a tighter cap to avoid memory reclaim and OOM kills.
      _configureImageCacheForDevice();
      _registerImageCacheMemoryObserver();

      FlutterNativeSplash.preserve(widgetsBinding: widgetsBinding);
      _e2eStartupLog('native splash preserved');
      // Decoded in the background while Sentry, SQLite and Supabase start;
      // the splash waits for it before Home (M1).
      ChessgroundPieceImageCache.startupPreload =
          _preloadStartupChessgroundAssets();

      FlutterError.onError = (details) {
        // Verbose, colorful, full-stacktrace console log (copy-paste ready).
        talker.handle(details.exception, details.stack, 'FlutterError.onError');
        // Keep feeding the in-app logarte overlay too.
        logarte.log(
          'FLUTTER ERROR: ${details.exception}',
          stackTrace: details.stack,
          source: 'FlutterError.onError',
        );
        FlutterError.presentError(details);
      };
      PlatformDispatcher.instance.onError = (error, stack) {
        talker.handle(error, stack, 'PlatformDispatcher.onError');
        logarte.log(
          'PLATFORM ERROR: $error',
          stackTrace: stack,
          source: 'PlatformDispatcher.onError',
        );
        return false; // Return false so the error continues to Sentry / runZonedGuarded
      };

      // Local debug builds may provide values through --dart-define-from-file.
      // Production-flavor local workflows may still bundle a dotenv asset.
      // Test launches use only their explicit defines, never that shared file.
      if (kDebugMode && !E2eConfig.isEnabled && !AppEnvironment.isTest) {
        try {
          _e2eStartupLog('loading .env');
          await dotenv.load(fileName: ".env");
          _e2eStartupLog('.env loaded');
        } catch (_) {
          _e2eStartupLog('.env not bundled; using dart-define values only');
        }
      }

      // Sentry init with timeout - don't let it block app startup indefinitely.
      // The app starts once, from Sentry's appRunner, the timeout or a
      // failure, whichever comes first (BF-16): a late appRunner after the
      // timeout must not replace the running ProviderScope.
      _e2eStartupLog('starting SentryFlutter.init');
      StartupTrace.mark('sentry:start');
      await launchAppOnce(
        init: (appRunner) => SentryFlutter.init(
          (options) {
            options.dsn = _getOptionalEnv('SENTRY_FLUTTER');
            options.sendDefaultPii = true;
            // On in debug builds unless said otherwise. On iOS it makes Sentry
            // look up symbols while every other thread is paused, and one of
            // those can hold the lock it needs: the app then freezes for good
            // (getsentry/sentry-cocoa#5609, fixed in 9.0.0; sentry_flutter 9
            // ships 8.x). Release builds never had it on.
            options.debug = false;

            // ========== PERFORMANCE OPTIMIZATIONS ==========
            // Disable performance tracing - causes frame drops
            options.tracesSampleRate = 0.0;
            // ignore: experimental_member_use
            options.profilesSampleRate = 0.0;
            options.enableAutoPerformanceTracing = false;
            options.enableUserInteractionTracing = false;

            // Disable expensive features that can block UI
            options.attachScreenshot = false;
            // ignore: experimental_member_use
            options.attachViewHierarchy = false;

            // Limit breadcrumbs to reduce memory/processing overhead
            options.maxBreadcrumbs = 50;
            options.enableAutoNativeBreadcrumbs = false;
            options.enableUserInteractionBreadcrumbs = false;
            // Store builds keep console lines in memory and attach them only
            // when an error is reported (see ReleaseConsole), instead of
            // turning every debugPrint into a breadcrumb pushed to the native
            // SDK on the UI thread.
            if (kReleaseMode) options.enablePrintBreadcrumbs = false;

            // Crashes, freezes and the crash-free rate. Never switch one off
            // here: see the function for what goes dark.
            turnOnCrashReports(options);

            // Disable LoadContextsIntegration to avoid "type 'int' is not a subtype of type 'double?'"
            // error on Android when native layer returns int instead of double for device properties
            for (final integration in List.of(options.integrations)) {
              if (integration.runtimeType.toString() ==
                  'LoadContextsIntegration') {
                options.removeIntegration(integration);
              }
            }

            // Add beforeSend to catch any remaining errors and ensure non-blocking
            options.beforeSend = (event, hint) {
              // Drop expected/transient noise (offline network, cancelled
              // sign-in, benign plugin platform exceptions) so the dashboard
              // only surfaces actionable crashes.
              if (_shouldDropSentryEvent(event)) return null;
              // The console of this run says nothing about the last one's end.
              if (event.tags?[ReaderTrail.exitReasonTag] == null) {
                ReleaseConsole.attachTo(event);
              }
              return event;
            };
          },
          // Don't use SentryWidget - it adds performance monitoring overhead
          // Just run the app directly
          appRunner: appRunner,
        ),
        runApp: () => runApp(ProviderScope(child: StartupGate())),
        timeout: const Duration(seconds: 5),
        onTimeout: () {
          _e2eStartupLog('SentryFlutter.init timed out, running app directly');
          debugPrint('⚠️ SentryFlutter.init() timed out - starting app anyway');
        },
        onError: (e) {
          _e2eStartupLog('Sentry init failed: $e');
          debugPrint('⚠️ Sentry init failed: $e - starting app anyway');
        },
      );
      _e2eStartupLog('SentryFlutter.init completed');
      StartupTrace.mark('sentry:done');
      unawaited(ReaderTrail.reportLastExit());
    },
    (error, stackTrace) {
      logarte.log(
        'GLOBAL ERROR: $error',
        stackTrace: stackTrace,
        source: 'runZonedGuarded',
      );
      // Wrap in try-catch to prevent recursive errors if Sentry itself fails
      try {
        // Use unawaited to make error capture non-blocking
        unawaited(
          Sentry.captureException(
            error,
            stackTrace: stackTrace,
          ).catchError((_) => SentryId.empty()),
        );
      } catch (_) {
        // Silently ignore Sentry errors - don't let monitoring break the app
      }
    },
    zoneSpecification: ReleaseConsole.zoneSpecification,
  );
}

bool _imageCacheObserverRegistered = false;

void _configureImageCacheForDevice() {
  final cache = PaintingBinding.instance.imageCache;
  switch (DeviceGraphicsTier.current) {
    case DeviceGraphicsTier.low:
      cache
        ..maximumSize = 300
        ..maximumSizeBytes = 50 * 1024 * 1024;
    case DeviceGraphicsTier.mid:
      cache
        ..maximumSize = 600
        ..maximumSizeBytes = 96 * 1024 * 1024;
    case DeviceGraphicsTier.high:
      cache
        ..maximumSize = 1500
        ..maximumSizeBytes = 200 * 1024 * 1024;
  }
}

void _registerImageCacheMemoryObserver() {
  if (_imageCacheObserverRegistered) return;
  _imageCacheObserverRegistered = true;
  WidgetsBinding.instance.addObserver(_ImageCacheMemoryObserver());
}

class _ImageCacheMemoryObserver with WidgetsBindingObserver {
  @override
  void didHaveMemoryPressure() {
    PaintingBinding.instance.imageCache
      ..clear()
      ..clearLiveImages();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.paused) {
      PaintingBinding.instance.imageCache.clear();
    }
  }
}

Future<void> _preloadStartupChessgroundAssets() async {
  try {
    StartupTrace.mark('pieces:start');
    await ChessgroundPieceImageCache.ensurePieceSetLoaded(PieceSet.cburnett);
    StartupTrace.mark('pieces:done');
    _e2eStartupLog('default chessground piece images preloaded');
  } catch (e, st) {
    debugPrint('⚠️ Chessground piece image preload failed: $e');
    if (kDebugMode) {
      debugPrintStack(stackTrace: st);
    }
  }
}

/// These three legacy event lists are also retired by FavoritesMigration.
/// Missing SQLite metadata does not make other preferences disposable.
/// They include guest timing, pending purchases, reminder deadlines and
/// push registration, even on a device which has just recreated its DB.
@visibleForTesting
Set<String> startupKeysToRemove(Set<String> keys) =>
    keys.intersection(const {'current', 'upcoming', 'past'});

Future<void> _migrateToSqliteStorage() async {
  try {
    final db = AppDatabase.instance;
    const migrationKey = 'sqlite_migration_complete_v1';

    // Check if already migrated (stored in SQLite)
    final alreadyMigrated = await db.getBool(migrationKey) ?? false;
    if (alreadyMigrated) return;

    debugPrint('🔄 SQLite Migration: Cleaning up old SharedPreferences...');

    // Get SharedPreferences with timeout to prevent hang on corrupted prefs
    SharedPreferences prefs;
    try {
      prefs = await SharedPreferences.getInstance().timeout(
        const Duration(seconds: 3),
        onTimeout: () {
          throw TimeoutException('SharedPreferences.getInstance() timed out');
        },
      );
    } catch (e) {
      debugPrint(
        '⚠️ SQLite Migration: SharedPreferences timed out, skipping cleanup',
      );
      // Mark as migrated anyway - SQLite will be used going forward
      await db.setBool(migrationKey, true);
      return;
    }

    int removedCount = 0;
    for (final key in startupKeysToRemove(prefs.getKeys())) {
      try {
        await prefs.remove(key).timeout(const Duration(milliseconds: 500));
        removedCount++;
      } catch (_) {
        // Skip keys that timeout
      }
    }

    // Mark migration as complete in SQLite
    await db.setBool(migrationKey, true);

    debugPrint(
      '✅ SQLite Migration complete: Removed $removedCount old SharedPreferences keys',
    );
  } catch (e, st) {
    debugPrint('❌ SQLite Migration error: $e');
    if (kDebugMode) {
      debugPrintStack(stackTrace: st);
    }
    // Don't block app startup on migration errors
  }
}

/// Initialize RevenueCat for subscription management
Future<void> _initializeRevenueCat() async {
  try {
    // Production keeps its existing platform keys. The test app has no
    // fallback: CI must inject the key for its separate RevenueCat app.
    final configuredTestKey = _getOptionalEnv('RevenueCatAPIKey');
    if (AppEnvironment.isTest && configuredTestKey.isEmpty) {
      debugPrint(
        'RevenueCat disabled: ChessEver Test API key is not configured.',
      );
      return;
    }
    final apiKey = AppEnvironment.isTest
        ? configuredTestKey
        : Platform.isIOS
        ? 'appl_hggBdZrNsqmMHEorxxxLYjyHTzz'
        : 'goog_ZmINjxirbMFvSsVMUfviZwrpfBY';

    // If a Supabase session is already restored at boot, configure RC with
    // that UID directly. Without this, RC starts anonymous ($RCAnonymousID:…)
    // and any webhook fired before the auth-listener calls Purchases.logIn(uid)
    // arrives with the anonymous id — the affiliate webhook then can't match
    // it back to affiliate_referrals.referred_user_id and silently drops it.
    //
    // An expired access token still names the same reader: Supabase refreshes
    // it moments later, and if it cannot (signed out elsewhere) the auth
    // listener logs RC out. Offline it cannot refresh at all, and only
    // configuring as that reader lets RC answer from its cached customer
    // info, since Purchases.logIn needs the network.
    String? bootUserId;
    try {
      final session = Supabase.instance.client.auth.currentSession;
      final user = Supabase.instance.client.auth.currentUser;
      if (session != null && user != null) {
        bootUserId = user.id;
      }
    } catch (_) {}

    final configuration = () async {
      await Purchases.configure(
        PurchasesConfiguration(apiKey)..appUserID = bootUserId,
      );
      RevenueCatService().markSdkReady();
      debugPrint(
        '✅ RevenueCat initialized for ${Platform.isIOS ? 'iOS' : 'Android'} '
        '(appUserID=${bootUserId ?? 'anonymous'})',
      );

      // Sync purchases at app startup (non-blocking)
      unawaited(RevenueCatService().syncPurchases());
    }();
    await configuration.timeout(
      const Duration(seconds: 8),
      onTimeout: () {
        final error = TimeoutException(
          'RevenueCat configuration did not finish within 8 seconds',
        );
        RevenueCatService().markSdkConfigurationFailed(error);
        debugPrint('❌ $error');
        // Do not cancel [configuration]. If the native SDK finishes late, its
        // success path above marks the SDK ready and reloads offerings.
      },
    );
  } catch (e, st) {
    RevenueCatService().markSdkConfigurationFailed(e);
    debugPrint('❌ Error initializing RevenueCat: $e');
    if (kDebugMode) {
      debugPrintStack(stackTrace: st);
    }
  }
}

String _buildPersistSessionKey(String supabaseUrl) {
  final supabaseHost = Uri.parse(supabaseUrl).host.split('.').first;
  return 'sb-$supabaseHost-auth-token';
}

/// Local storage would not open. Shown with Retry; never auto-deleted.
class _StartupDatabaseFailure implements Exception {
  const _StartupDatabaseFailure(this.cause);
  final Object cause;

  @override
  String toString() => 'StartupDatabaseFailure($cause)';
}

Future<void> _initializeSqliteWithRecovery() async {
  // A timeout, locked file or plugin error is not evidence of corruption, so
  // it ends at Retry. Only a file SQLite reports as corrupt is replaced, and a
  // copy of it is kept first (AppDatabase.openForStartup).
  try {
    await AppDatabase.instance.openForStartup();
  } catch (e) {
    debugPrint('⚠️ SQLite init failed: $e');
    throw _StartupDatabaseFailure(e);
  }
}

@visibleForTesting
Future<void> sanitizeSupabasePersistedSession(String persistSessionKey) async {
  final prefs = await SharedPreferencesService.instance.ensureInitialized();
  if (prefs == null) return;

  final keys = <String>[persistSessionKey, 'flutter.$persistSessionKey'];

  for (final key in keys) {
    final raw = prefs.get(key);
    if (raw == null) continue;
    try {
      jsonDecode(raw as String);
    } catch (_) {
      // Wrong preference types throw before getString can return. Only
      // discard this unreadable entry, never a valid session on timeout.
      try {
        await prefs.remove(key).timeout(const Duration(seconds: 3));
      } catch (_) {
        debugPrint('Could not persist session cleanup.');
      }
    }
  }
}

Future<void> _clearSupabasePersistedSession(String persistSessionKey) async {
  final prefs = await SharedPreferencesService.instance.ensureInitialized();
  if (prefs == null) return;
  await prefs.remove(persistSessionKey);
  await prefs.remove('flutter.$persistSessionKey');
}

bool _isSupabaseInitialized() {
  try {
    Supabase.instance.client;
    return true;
  } catch (_) {
    return false;
  }
}

Future<void> _initializeSupabaseWithRecovery({
  required String supabaseUrl,
  required String supabaseAnonKey,
  required String persistSessionKey,
}) async {
  if (_isSupabaseInitialized()) {
    return;
  }

  // Clean corrupted persisted sessions before init to avoid hard crashes.
  await sanitizeSupabasePersistedSession(persistSessionKey);

  final authOptions = FlutterAuthClientOptions(
    localStorage: SafeSupabaseLocalStorage(
      persistSessionKey: persistSessionKey,
    ),
    pkceAsyncStorage: SafeGotrueAsyncStorage(),
  );

  Future<void> initialize() {
    return Supabase.initialize(
      url: supabaseUrl,
      publishableKey: supabaseAnonKey,
      authOptions: authOptions,
    ).timeout(
      const Duration(seconds: 6),
      onTimeout: () {
        throw TimeoutException('Supabase.initialize timed out');
      },
    );
  }

  try {
    await initialize();
  } catch (e) {
    debugPrint('⚠️ Supabase init failed: $e');
    if (_isSupabaseInitialized()) {
      return;
    }
    // Retry once, but never clear auth storage here. A slow network or a
    // refresh race must not turn a valid persisted session into a logout.
    await initialize();
  }
}

Future<void> _initializeCoreServices() async {
  StartupTrace.mark('sqlite:start');
  await _initializeSqliteWithRecovery();
  StartupTrace.mark('sqlite:done');

  final supabaseUrl = _getEnv('SUPABASE_URL');
  final supabaseAnonKey = _getEnv('SUPABASE_ANON_KEY');
  AppEnvironment.validateSupabaseUrl(supabaseUrl);
  final persistSessionKey = _buildPersistSessionKey(supabaseUrl);

  StartupTrace.mark('supabase:start');
  await _initializeSupabaseWithRecovery(
    supabaseUrl: supabaseUrl,
    supabaseAnonKey: supabaseAnonKey,
    persistSessionKey: persistSessionKey,
  );
  FriendAttribution.start();
  StartupTrace.mark('supabase:done');
}

Future<void> _bootstrapE2eSession(WidgetRef ref) async {
  if (!E2eConfig.isEnabled) {
    return;
  }

  if (!E2eConfig.hasCredentials) {
    throw StateError(
      'E2E mode requires E2E_TEST_EMAIL and E2E_TEST_PASSWORD dart defines.',
    );
  }

  final auth = Supabase.instance.client.auth;
  final sessionManager = ref.read(sessionManagerProvider);
  final onboardingRepository = ref.read(onboardingRepositoryProvider);

  try {
    await auth.signOut(scope: SignOutScope.local);
  } catch (_) {}

  await sessionManager.clearLocalStorage();

  final response = await auth.signInWithPassword(
    email: E2eConfig.testEmail.trim(),
    password: E2eConfig.testPassword,
  );

  final session = response.session;
  final user = response.user;
  if (session == null || user == null) {
    throw StateError('Supabase did not return an authenticated E2E session.');
  }

  await sessionManager.saveSession(session, user);

  if (E2eConfig.resetOnboarding) {
    await onboardingRepository.resetOnboarding(userId: user.id);
  } else {
    await onboardingRepository.markAsSeen(userId: user.id);
  }
}

void _initializePostStartupServices(WidgetRef ref) {
  final supabaseUrl = _getEnv('SUPABASE_URL');
  if (!AppEnvironment.isTest && !E2eConfig.isEnabled) {
    unawaited(
      WatchCompanionService.instance.initialize(
        client: Supabase.instance.client,
        publicKey: _getEnv('SUPABASE_ANON_KEY'),
        url: supabaseUrl,
        // The companion outlives this gate: a tap before the router is
        // attached is buffered, and the live router's ref is used, not
        // this one, which a remounted gate may have disposed.
        openGame: (id, fen) => DeepLinkService.instance.ingestNotificationData({
          'type': 'game_started',
          'game_id': id,
          // The board opens at the move the watch was showing.
          if (fen != null)
            'url': '${Uri.https('chessever.com', '/games/$id', {'fen': fen})}',
        }),
      ),
    );
  }
  unawaited(_migrateToSqliteStorage());

  // Add lifecycle observer
  final appInForeground = ref.read(appInForegroundProvider.notifier);
  WidgetsBinding.instance.addObserver(
    LifecycleEventHandler(
      onAppExit: () async {
        appInForeground.state = false;
        Telemetry.backgrounded();
        StockfishSingleton().markAppBackgrounded();
        // Fully dispose the engine on background to free native resources.
        // On Android this prevents the OS from aggressively killing the app
        // due to background native thread activity. The engine will lazily
        // reinitialize on the next evaluatePosition() call after resume.
        //
        // Skip this in debug mode to prevent hot-restarts from
        // triggering native FFI teardowns that crash the VM (Service disappeared).
        if (!kDebugMode) {
          await StockfishSingleton().disposeAsync();
        }
      },
      onAppResume: () async {
        Telemetry.resumed();
        StockfishSingleton().markAppForegrounded();
        if (kDebugMode) {
          unawaited(
            Sentry.captureMessage(
              'app resumed while debugging share/deep link flow',
              level: SentryLevel.info,
              withScope: (scope) {
                scope.setTag('area', 'deep_link');
                scope.setTag('stage', 'app_resume');
                scope.setContexts('deep_link', {
                  'source': 'lifecycle_event_handler',
                });
              },
            ),
          );
        }
        // Engine was disposed on background — it will lazily reinitialize
        // on the next evaluatePosition() call. Only force recovery if a
        // stale engine reference remains in a broken state.
        ForegroundTaskScheduler.schedule(
          key: 'root_stockfish_recovery',
          delay: kForegroundHeavyRefreshDelay,
          task: () async {
            final stockfish = StockfishSingleton();
            if (stockfish.requiresRecovery) {
              await stockfish.forceRecovery();
            } else if (!Platform.isAndroid) {
              await stockfish.warmUp();
            }
            notifyStockfishForegroundResumed(ref);
          },
        );

        // NOTE: We intentionally do NOT refresh the auth token on resume here.
        // The Supabase SDK already owns this: its lifecycle observer calls
        // startAutoRefresh() on AppLifecycleState.resumed, which fires an
        // immediate refresh tick (see supabase_flutter SupabaseAuth /
        // gotrue startAutoRefresh). A second manual auth.refreshSession() races
        // the SDK's refresh and can replay an already-rotated refresh token,
        // tripping GoTrue reuse-detection → whole-session-family revocation →
        // a forced "signedOut" the next time the SDK refreshes. Let the SDK be
        // the single refresh authority.

        ForegroundTaskScheduler.schedule(
          key: 'root_revenuecat_resume_sync',
          delay: kForegroundHeavyRefreshDelay,
          task: () {
            // Sync purchases when app comes to foreground.
            final revenueCat = RevenueCatService();
            if (revenueCat.onAppResumeCallback != null) {
              unawaited(revenueCat.onAppResumeCallback!());
            } else {
              unawaited(revenueCat.syncPurchases());
            }
          },
        );

        // Let data owners (event lists, live-id snapshots) catch up on
        // whatever changed server-side while the app was backgrounded.
        ForegroundTaskScheduler.schedule(
          key: 'root_app_resumed_signal',
          delay: kForegroundHeavyRefreshDelay,
          task: () {
            appInForeground.state = true;
            ref.read(appResumedSignalProvider.notifier).state++;
          },
        );
      },
    ),
  );

  // Register notification taps and devices directly with Firebase and our service.
  if (!E2eConfig.suppressInterruptivePrompts) {
    unawaited(
      PushNotificationsService.instance.initialize().catchError((Object error) {
        debugPrint('[PushNotifications] Initialization deferred: $error');
      }),
    );
  }
  unawaited(DirectPushService.instance.initialize());

  // Non-critical initializers - run in parallel, don't block app startup
  unawaited(
    Future.wait([
      // Initialize Amplitude (with error handling)
      () async {
        try {
          await AnalyticsService.instance
              .initialize(apiKey: _resolveAmplitudeApiKey())
              .timeout(const Duration(seconds: 5));
        } catch (e) {
          debugPrint('⚠️ Analytics init failed: $e');
        }
      }(),
      // Initialize RevenueCat for subscriptions
      _initializeRevenueCat(),
    ]),
  );

  ForegroundTaskScheduler.schedule(
    key: 'startup_audio_assets',
    // Past the splash→auth brand-logo assemble so native audio init stall
    // can't make the wall-clock logo controller skip frames. See
    // [kAudioWarmupDelay].
    delay: kAudioWarmupDelay,
    task: () => AudioPlayerService.instance.initializeAndLoadAllAssets(),
  );

  // Edits of saved games that could not be sent before the app was closed.
  // From here on the provider tries again on every return to the app.
  ForegroundTaskScheduler.schedule(
    key: 'startup_saved_game_edits',
    delay: kStartupWarmupDelay,
    task: () => ref
        .read(savedGameEditsProvider)
        .sendWaiting(ref.read(libraryRepositoryProvider)),
  );

  if (!Platform.isAndroid) {
    ForegroundTaskScheduler.schedule(
      key: 'startup_stockfish_warmup',
      delay: kStartupWarmupDelay + const Duration(seconds: 1),
      task: () => StockfishSingleton().warmUp(),
    );
  } else if (!kDebugMode || kEnableStockfishInDebug) {
    // No engine warm-up on Android, but its net is copied out of the APK
    // once (StockfishNet), so do that before the reader first opens a board.
    ForegroundTaskScheduler.schedule(
      key: 'startup_stockfish_net',
      delay: kStartupWarmupDelay + const Duration(seconds: 1),
      task: StockfishNet.prepare,
    );
  }
}

/// The database is copied aside before it is deleted; if the copy fails,
/// nothing is deleted and [DatabaseBackupException] says why.
Future<void> _resetLocalData() async {
  final key = _buildPersistSessionKey(_getEnv('SUPABASE_URL'));
  await AppDatabase.instance.backupAndReset();
  await _clearSupabasePersistedSession(key);
}

class StartupGate extends ConsumerStatefulWidget {
  const StartupGate({
    super.key,
    this.initializeCore = _initializeCoreServices,
    this.resetLocalData = _resetLocalData,
    this.postStartup = _initializePostStartupServices,
    this.removeSplash = FlutterNativeSplash.remove,
    this.child = const MyApp(),
  });

  /// SQLite and Supabase; a failure shows Retry.
  final Future<void> Function() initializeCore;

  /// What the confirmed "Reset local data" does.
  final Future<void> Function() resetLocalData;

  /// Optional services (pushes, purchases, lifecycle). A failure here never
  /// blocks a ready core.
  final void Function(WidgetRef) postStartup;
  final VoidCallback removeSplash;
  final Widget child;

  @override
  ConsumerState<StartupGate> createState() => _StartupGateState();
}

class _StartupGateState extends ConsumerState<StartupGate> {
  bool _ready = false;
  bool _inFlight = false;
  bool _postStartupInitialized = false;
  String? _errorMessage;
  bool _canReset = false;

  @override
  void initState() {
    super.initState();
    StartupTrace.mark('runApp');
    unawaited(
      WidgetsBinding.instance.waitUntilFirstFrameRasterized.then(
        (_) => StartupTrace.mark('firstFrame:rasterized'),
      ),
    );
    _startInitialization();
  }

  /// Tear down native resources before hot restart to prevent orphaned
  /// isolates/threads from blocking Flutter's reassemble mechanism.
  ///
  /// Any open Supabase Realtime WebSocket keeps a native socket + its Dart
  /// stream callback alive across the isolate swap — which is exactly what
  /// hangs "Performing hot restart…". Tear everything down synchronously
  /// before super.reassemble().
  /// Runs on both hot reload and hot restart (Flutter framework doesn't
  /// distinguish here). Must be safe for hot reload — any aggressive cleanup
  /// (provider invalidation, refresh cancellation flags, etc.) will visibly
  /// reset state that hot reload is supposed to preserve.
  ///
  /// Hot restart on mobile is a known Flutter limitation (issue #69949):
  /// widgets are NOT disposed, so native resources (Supabase WebSockets,
  /// Stockfish FFI, etc.) leak. We disconnect Supabase's realtime socket as
  /// a best-effort mitigation — Supabase Flutter itself does this on web via
  /// `hot_restart_cleanup_web.dart` but has a no-op stub on mobile.
  @override
  void reassemble() {
    StockfishSingleton().prepareForHotRestart();
    try {
      // Terminates the realtime WebSocket. On hot reload, a new socket gets
      // opened lazily when any `from().stream()` call fires again. On hot
      // restart, this prevents the old socket from lingering and causing
      // duplicate realtime events.
      Supabase.instance.client.realtime.disconnect();
    } catch (_) {}
    super.reassemble();
  }

  Future<void> _startInitialization({bool resetLocalData = false}) async {
    if (!mounted || _inFlight) return;
    final services = widget;
    _inFlight = true;
    setState(() {
      _errorMessage = null;
    });

    try {
      if (resetLocalData) {
        // Confirmed by the user.
        try {
          await services.resetLocalData();
        } catch (e) {
          // Still a storage failure: the page keeps offering the reset.
          throw _StartupDatabaseFailure(e);
        }
        if (!mounted) return;
      }
      _e2eStartupLog('StartupGate: initializeCoreServices start');
      await services.initializeCore();
      // A gate that is gone must not release the splash or start services.
      if (!mounted) return;
      _e2eStartupLog('StartupGate: initializeCoreServices done');
      _e2eStartupLog('StartupGate: bootstrapE2eSession start');
      await _bootstrapE2eSession(ref);
      if (!mounted) return;
      _e2eStartupLog('StartupGate: bootstrapE2eSession done');
      if (!_postStartupInitialized) {
        // Marked first: a Retry must never register these services twice.
        _postStartupInitialized = true;
        _e2eStartupLog('StartupGate: initializePostStartupServices start');
        try {
          services.postStartup(ref);
        } catch (error, st) {
          // Storage and auth are ready. An optional plugin failing cannot
          // make them unavailable, and must not show the failure page.
          debugPrint('[Startup] optional service failed: $error');
          if (kDebugMode) debugPrintStack(stackTrace: st);
        }
        _e2eStartupLog('StartupGate: initializePostStartupServices done');
      }
      if (!mounted) return;
      services.removeSplash();
      StartupTrace.mark('core:ready');
      _e2eStartupLog('StartupGate: splash removed, app ready');
      setState(() {
        _ready = true;
      });
    } catch (e, st) {
      if (!mounted) return;
      _e2eStartupLog('StartupGate: failed with $e');
      debugPrint('❌ Startup failed: $e');
      if (kDebugMode) {
        debugPrintStack(stackTrace: st);
      }
      services.removeSplash();
      setState(() {
        _ready = false;
        // Offer the destructive reset only for a database that answered with
        // an error, never for a slow one or for a network/auth failure.
        _canReset =
            e is _StartupDatabaseFailure && e.cause is! TimeoutException;
        _errorMessage = _friendlyStartupError(e);
      });
    } finally {
      _inFlight = false;
    }
  }

  @override
  Widget build(BuildContext context) {
    if (_ready) {
      return widget.child;
    }

    if (_errorMessage != null) {
      return _StartupFailureApp(
        message: _errorMessage!,
        onRetry: _startInitialization,
        onResetAndRetry: _canReset
            ? () => _startInitialization(resetLocalData: true)
            : null,
      );
    }

    return const _StartupLoadingApp();
  }
}

String _friendlyStartupError(Object error) {
  if (error is _StartupDatabaseFailure) {
    final cause = error.cause;
    if (cause is DatabaseBackupException) {
      return cause.isOutOfSpace
          ? 'Not enough free space to keep a copy of your local data. '
                'Free some space and retry.'
          : 'ChessEver could not keep a copy of your local data, so nothing '
                'was deleted. Please retry.';
    }
    return 'ChessEver could not open local storage. Please retry.';
  }
  if (error is TimeoutException) {
    return 'Startup timed out. Please check your connection and try again.';
  }
  return 'Startup failed. Please retry.';
}

class _StartupLoadingApp extends StatelessWidget {
  const _StartupLoadingApp();

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      debugShowCheckedModeBanner: false,
      home: Scaffold(
        key: e2eKey(E2eIds.splashRoot),
        body: Stack(
          fit: StackFit.expand,
          children: [
            Image.asset(
              'assets/launch.webp',
              fit: BoxFit.cover,
              cacheWidth:
                  (MediaQuery.sizeOf(context).width *
                          MediaQuery.devicePixelRatioOf(context))
                      .toInt(),
              cacheHeight:
                  (MediaQuery.sizeOf(context).height *
                          MediaQuery.devicePixelRatioOf(context))
                      .toInt(),
            ),
            const Align(
              alignment: Alignment.bottomCenter,
              child: Padding(
                padding: EdgeInsets.only(bottom: 64),
                child: CircularProgressIndicator(),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _StartupFailureApp extends StatelessWidget {
  const _StartupFailureApp({
    required this.message,
    required this.onRetry,
    required this.onResetAndRetry,
  });

  final String message;
  final VoidCallback onRetry;
  final VoidCallback? onResetAndRetry;

  Future<void> _confirmReset(BuildContext context) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Reset local data?'),
        content: const Text(
          'This clears local data on this device, including anything not yet '
          'synced, and signs you out. A copy of the old data is kept on the '
          'device.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('Cancel'),
          ),
          TextButton(
            onPressed: () => Navigator.pop(context, true),
            child: const Text('Reset local data'),
          ),
        ],
      ),
    );
    if (confirmed == true && context.mounted) onResetAndRetry?.call();
  }

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      debugShowCheckedModeBanner: false,
      home: Scaffold(
        body: Stack(
          fit: StackFit.expand,
          children: [
            Image.asset(
              'assets/launch.webp',
              fit: BoxFit.cover,
              cacheWidth:
                  (MediaQuery.sizeOf(context).width *
                          MediaQuery.devicePixelRatioOf(context))
                      .toInt(),
              cacheHeight:
                  (MediaQuery.sizeOf(context).height *
                          MediaQuery.devicePixelRatioOf(context))
                      .toInt(),
            ),
            Align(
              alignment: Alignment.bottomCenter,
              child: SafeArea(
                child: SingleChildScrollView(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 24,
                    vertical: 32,
                  ),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      const Icon(
                        Icons.error_outline,
                        color: Colors.white70,
                        size: 32,
                      ),
                      const SizedBox(height: 12),
                      Text(
                        message,
                        textAlign: TextAlign.center,
                        style: const TextStyle(
                          color: Colors.white70,
                          fontSize: 14,
                        ),
                      ),
                      const SizedBox(height: 16),
                      SizedBox(
                        width: 180,
                        child: ElevatedButton(
                          onPressed: onRetry,
                          child: const Text('Retry'),
                        ),
                      ),
                      if (onResetAndRetry != null) ...[
                        const SizedBox(height: 8),
                        SizedBox(
                          width: 220,
                          child: Builder(
                            builder: (context) => OutlinedButton(
                              onPressed: () => _confirmReset(context),
                              style: OutlinedButton.styleFrom(
                                foregroundColor: Colors.white70,
                                side: const BorderSide(color: Colors.white54),
                              ),
                              child: const Text('Reset Local Data & Retry'),
                            ),
                          ),
                        ),
                      ],
                    ],
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

// Initialize logarte globally
// Console logs disabled — Talker owns the console so errors print once,
// verbose with full stacktrace. Logarte keeps the in-app overlay + network logs.
final logarte = Logarte(password: 'devr0ll', disableDebugConsoleLogs: true);

@visibleForTesting
VoidCallback registerStartupIntake({
  required BuildContext context,
  required VoidCallback attach,
  required Future<void> Function() links,
  required Future<void> Function() files,
  required Future<void> Function() attribution,
}) {
  var cancelled = false;
  Future<void> start(String name, Future<void> Function() initialize) async {
    if (cancelled || !context.mounted) return;
    try {
      await initialize();
    } catch (_) {
      debugPrint('[Startup] $name unavailable');
    }
  }

  WidgetsBinding.instance.addPostFrameCallback((_) {
    if (cancelled) return;
    // Give the notification router its navigator first, before the mounted
    // check: a cold-start tap may already be buffered and this lets it
    // through. Only a torn-down shell (cancelled) skips it.
    attach();
    if (!context.mounted) return;
    // Cold-start universal links are read at once, never via the scheduler,
    // which could drop a launch that is not yet resumed.
    unawaited(start('initial link', links));
    // File intake and attribution each install their own callbacks. Neither
    // waits for the other: a stalled or failed PGN setup used to skip
    // AppsFlyer for the whole process. Waits for resume, never dropped.
    ForegroundTaskScheduler.schedule(
      key: 'startup_deep_link_services',
      delay: const Duration(milliseconds: 250),
      runWhenResumed: true,
      task: () async {
        await Future.wait([
          start('PGN', files),
          start('AppsFlyer', attribution),
        ]);
      },
    );
  });
  return () {
    cancelled = true;
    ForegroundTaskScheduler.cancel('startup_deep_link_services');
  };
}

class MyApp extends HookConsumerWidget {
  const MyApp({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    // Dark stays the default for everyone who never picked a theme; the
    // Settings → Appearance choice (Dark / Auto / Light) is restored from prefs.
    final themeMode = ref.watch(themeModeProvider);
    final locale = ref.watch(localeProvider);
    ref.watch(eventVideoPreloadProvider);

    // Listen to auth state changes to set AppsFlyer Customer User ID and
    // ensure the install/launch event fires. startSdk is idempotent — for
    // new users who completed the onboarding ATT pre-prompt this is a no-op.
    // On iOS startSdk still waits for the ATT decision; it fires here only
    // once the user has answered the tracking dialog.
    ref.listen(authStateProvider, (previous, next) {
      final user = next.value?.user;
      if (user != null) {
        AppsflyerService.instance.setCustomerUserId(user.id);
        AppsflyerService.instance.startSdkIfNotYetStarted();
      }
    });

    /// Initializing Responsive Unit. [AdaptiveWindowScope] below refines it
    /// to the content area and keeps it current as the window resizes.
    final windowSize = MediaQuery.sizeOf(context);
    final safeInsets = MediaQuery.viewPaddingOf(context);
    ResponsiveHelper.initFromSize(
      Size(windowSize.width - safeInsets.horizontal, windowSize.height),
      windowSize: windowSize,
      displaySize: displaySizeOf(context),
    );
    // Rotation is managed separately from layout by WindowOrientationScope.
    // Keep status-bar appearance and edge-to-edge mode tied to the theme.
    useEffect(() {
      SystemChrome.setEnabledSystemUIMode(SystemUiMode.edgeToEdge);
      final platformDark =
          WidgetsBinding.instance.platformDispatcher.platformBrightness ==
          Brightness.dark;
      final resolvedDark = switch (themeMode) {
        ThemeMode.dark => true,
        ThemeMode.light => false,
        ThemeMode.system => platformDark,
      };
      SystemChrome.setSystemUIOverlayStyle(
        AppTheme.overlayFor(resolvedDark ? Brightness.dark : Brightness.light),
      );

      return null;
    }, [themeMode]);

    useEffect(
      () => RestartSafety.instance.addCheck(
        () =>
            PipService.instance.isInPip ||
            DeepLinkService.instance.mayBeOpening ||
            ref.read(spaceEditModeProvider) ||
            ref.read(forYouSearchQueryProvider).isNotEmpty,
      ),
      const [],
    );
    final upgrader = useMemoized(
      () => PhoneStoreUpgrader(messages: CustomUpgraderMessages()),
      const [],
    );
    final updateRouteObserver = useMemoized(
      PhoneUpdateRouteObserver.new,
      const [],
    );
    // Firebase Remote Config `min_app_version` (Upgrader's minAppVersion) and
    // `force_update_on_major` decide when a store update is mandatory.
    final forcedUpdatePolicy = useMemoized(
      FirebaseForcedUpdatePolicySource.new,
      const [],
    );

    useEffect(() {
      final cancelIntake = registerStartupIntake(
        context: context,
        attach: () => DeepLinkService.instance.attachNotificationRouter(
          navigatorKey,
          ref,
        ),
        links: () => DeepLinkService.instance.initialize(navigatorKey, ref),
        files: () =>
            PgnFileIntakeService.instance.initialize(navigatorKey, ref),
        attribution: () =>
            AppsflyerService.instance.initialize(navigatorKey, ref),
      );
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!context.mounted) return;
        ForegroundTaskScheduler.schedule(
          key: 'startup_favorites_service',
          delay: kForegroundHeavyRefreshDelay,
          task: () async {
            try {
              await _initializeFavoritesService(ref);
            } catch (e, st) {
              if (kDebugMode) {
                debugPrint('Failed to initialize favorites service: $e');
                debugPrintStack(stackTrace: st);
              }
            }
          },
        );

        // Premium tier, form factor and app version as Amplitude user
        // properties and Clarity tags. Late, so it builds nothing early.
        ForegroundTaskScheduler.schedule(
          key: 'startup_telemetry_context',
          delay: kStartupWarmupDelay,
          task: () {
            if (!context.mounted) return;
            try {
              ref.read(telemetryContextProvider);
            } catch (e) {
              debugPrint('Telemetry context failed: $e');
            }
          },
        );

        if (!kDebugMode) {
          ForegroundTaskScheduler.schedule(
            key: 'startup_clarity',
            delay: kStartupWarmupDelay,
            task: () {
              if (!context.mounted) return;
              try {
                final projectId = _getOptionalEnv('CLARITY_PROJECT_ID');
                if (projectId.isEmpty) return;
                final clarityConfig = ClarityConfig(projectId: projectId);

                final initialized = Clarity.initialize(context, clarityConfig);
                debugPrint('Clarity initialized: $initialized');
                if (initialized) {
                  ClarityIdentity.instance.start(Supabase.instance.client);
                }
              } catch (e, st) {
                debugPrint('Failed to initialize Clarity: $e');
                debugPrintStack(stackTrace: st);
              }
            },
          );
        }
      });

      return () {
        cancelIntake();
        updateRouteObserver.dispose();
        ForegroundTaskScheduler.cancel('startup_favorites_service');
        ForegroundTaskScheduler.cancel('startup_telemetry_context');
        ForegroundTaskScheduler.cancel('startup_clarity');
        ClarityIdentity.instance.stop();
        DeepLinkService.instance.detachNotificationRouter();
        DeepLinkService.instance.dispose();
        PgnFileIntakeService.instance.dispose();
      };
    }, const []);

    return AuthStateListener(
      navigatorKey: navigatorKey,
      routes: updateRouteObserver,
      child: GuestSessionGateListener(
        navigatorKey: navigatorKey,
        child: MaterialApp(
          locale: locale,
          // supportedLocales: AppLocalizations.supportedLocales,
          // localizationsDelegates: AppLocalizations.localizationsDelegates,
          // builder: DevicePreview.appBuilder,
          debugShowCheckedModeBanner: false,
          title: 'ChessEver',
          theme: AppTheme.lightTheme,
          darkTheme: AppTheme.darkTheme,
          themeMode: themeMode,
          navigatorKey: navigatorKey,
          scaffoldMessengerKey: appMessengerKey,
          navigatorObservers: [
            SecondTapGuard.observer,
            RewardedNavigationObserver.instance,
            routeObserver,
            contextualSwipeCoaching,
            pageRouteObserver,
            pageCoverObserver,
            HeroineController(),
            AnalyticsService.instance.routeObserver,
            inAppMessageRoutes,
            // Tells the guest gate which screen is visible, so an upgrade
            // prompt never interrupts splash/onboarding/auth or stacks on top
            // of an open sheet.
            GuestGateRouteObserver.instance,
            updateRouteObserver,
          ],
          initialRoute: '/',
          // AdaptiveWindowScope sits above every route, dialog and sheet so
          // all of them follow the window as it folds, opens or resizes.
          builder: (context, child) => AppTextScaleCap(
            child: AppMotionAlwaysOn(
              child: WindowOrientationScope(
                child: AdaptiveWindowScope(
                  child: DismissKeyboard(
                    child: AnnotatedRegion<SystemUiOverlayStyle>(
                      value: AppTheme.overlayFor(Theme.of(context).brightness),
                      child: CustomUpgradeAlert(
                        upgrader: upgrader,
                        navigatorKey: navigatorKey,
                        routeObserver: updateRouteObserver,
                        policySource: forcedUpdatePolicy,
                        patchBeingReplaced: () => patchBeingReplaced(
                          ShorebirdUpdater(),
                          track: _patchTrack(),
                        ),
                        // The first store check waits until Home has been up
                        // a moment (M15).
                        launchDelay: kStartupWarmupDelay,
                        // Shorebird patches: silent unless a row of
                        // app_patch_policy asks for more.
                        child: ShorebirdPatchGate(
                          navigatorKey: navigatorKey,
                          routeObserver: updateRouteObserver,
                          track: _patchTrack,
                          capturePlace: () {
                            final page = updateRouteObserver.currentPage;
                            return RestartPlace(
                              section: ref
                                  .read(selectedBottomNavBarItemProvider)
                                  .name,
                              homePage: ref
                                  .read(selectedForYouTabProvider)
                                  .name,
                              route: page?.settings.name,
                              link: RestartSafety.instance
                                  .board(page)
                                  ?.link()
                                  ?.toString(),
                            );
                          },
                          // After Today's first page, or 5 s at most.
                          startAfter: () =>
                              StartupTrace.reached('today:published').timeout(
                                const Duration(seconds: 5),
                                onTimeout: () {},
                              ),
                          child: RewardedAccessHost(
                            navigatorKey: navigatorKey,
                            upgrade: (context) => showPremiumPaywallSheet(
                              context: context,
                              allowRewarded: false,
                            ),
                            child: InAppMessagingHost(
                              navigatorKey: navigatorKey,
                              reduceMotion: MediaQuery.disableAnimationsOf(
                                context,
                              ),
                              child: SecondTapGuard(
                                child: child ?? const SizedBox.shrink(),
                              ),
                            ),
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ),
          routes: {
            '/': (context) => const SplashScreen(),
            '/auth_screen': (context) => const AuthScreen(),
            '/home_screen': (context) => const HomeScreen(),
            '/group_event_screen': (context) =>
                const EventsDirectoryScreen(root: false),
            '/tournament_detail_screen': (context) =>
                const TournamentDetailScreen(),
            '/calendar_screen': (context) => const CalendarScreen(),
            '/library_screen': (context) => const LibraryScreen(),
            '/favorites_screen': (context) => const FavoritesTabScreen(),
            '/scorecard_screen': (context) => const ScoreCardScreen(),
            '/team_scorecard_screen': (context) => const TeamScoreCardScreen(),
            '/player_list_screen': (context) => const PlayerListScreen(),
            '/countryman_games_screen': (context) =>
                const CountrymanGamesScreen(),
            '/standings': (context) => const PlayerTourScreen(),
            '/calendar_detail_screen': (context) => CalendarDetailsScreen(),
            '/Board_sheet': (context) => BoardColorDialog(),
            '/onboarding': (context) => const OnboardingFlowScreen(),
            '/player_selection_screen': (context) =>
                const PlayerSelectionScreen(),
          },
        ),
      ),
    );
  }
}

Future<void> _initializeFavoritesService(WidgetRef ref) async {
  final playerViewModel = ref.read(playerViewModelProvider);
  await playerViewModel.initialize();
}
