import 'dart:async';
import 'dart:io';

import 'package:chessever2/e2e/e2e_config.dart';
import 'package:chessever2/providers/country_dropdown_provider.dart';
import 'package:chessever2/providers/favorite_players_provider.dart';
import 'package:chessever2/providers/guest_session_provider.dart';
import 'package:chessever2/repository/api_utils/api_exceptions.dart';
import 'package:chessever2/repository/local_storage/group_broadcast/group_broadcast_local_storage.dart';
import 'package:chessever2/repository/local_storage/onboarding/onboarding_repository.dart';
import 'package:chessever2/repository/local_storage/sesions_manager/session_manager.dart';
import 'package:chessever2/screens/group_event/group_event_screen.dart';
import 'package:chessever2/widgets/event_card/starred_provider.dart';
import 'package:chessever2/services/deep_link_service.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_native_splash/flutter_native_splash.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

/// Exception thrown when network is unavailable during splash initialization
class NoNetworkException implements Exception {
  final String message;
  NoNetworkException([this.message = 'No internet connection']);

  @override
  String toString() => message;
}

final splashScreenProvider = AutoDisposeProvider<_SplashScreenProvider>((ref) {
  return _SplashScreenProvider(ref);
});

class _SplashScreenProvider {
  final Ref ref;

  _SplashScreenProvider(this.ref) {
    ref.onDispose(() => _disposed = true);
  }

  bool _disposed = false;

  /// Refreshes the Events caches the app opens on: Current (the default
  /// Events tab) and Upcoming (one swipe away).
  Future<void> _warmTournamentDataInBackground() async {
    unawaited(
      Future(() async {
        if (_disposed) return;
        try {
          await Future.wait([
            ref
                .read(groupBroadcastLocalStorage(GroupEventCategory.current))
                .fetchAndSaveGroupBroadcasts(),
            ref
                .read(groupBroadcastLocalStorage(GroupEventCategory.upcoming))
                .fetchAndSaveGroupBroadcasts(),
          ]);
        } catch (e) {
          if (kDebugMode) {
            print('⚠️ Background tournament refresh failed: $e');
          }
        }
      }),
    );
  }

  /// Upcoming is never on the cold-start critical path: first launch blocks
  /// on Current only and fills this in behind it.
  Future<void> _warmUpcomingTournamentDataInBackground() async {
    unawaited(
      Future(() async {
        if (_disposed) return;
        try {
          ref.read(starredProvider(GroupEventCategory.upcoming.name).notifier);
          await ref
              .read(groupBroadcastLocalStorage(GroupEventCategory.upcoming))
              .fetchAndSaveGroupBroadcasts();
        } catch (e) {
          if (kDebugMode) {
            print('⚠️ Failed to load upcoming tournaments: $e');
          }
        }
      }),
    );
  }

  Future<void> _warmPastTournamentDataInBackground() async {
    unawaited(
      Future(() async {
        if (_disposed) return;
        try {
          ref.read(starredProvider(GroupEventCategory.past.name).notifier);
          await ref
              .read(groupBroadcastLocalStorage(GroupEventCategory.past))
              .fetchAndSaveGroupBroadcasts();
        } catch (e) {
          if (kDebugMode) {
            print('⚠️ Failed to load past tournaments: $e');
          }
        }
      }),
    );
  }

  Future<void> _routeAfterStartup(BuildContext context) async {
    if (!context.mounted) return;
    final onboardingRepo = ref.read(onboardingRepositoryProvider);
    bool hasSeenOnboarding = true;
    try {
      hasSeenOnboarding = await onboardingRepo.hasSeenOnboarding().timeout(
        const Duration(seconds: 3),
      );
    } catch (e) {
      if (kDebugMode) {
        print('⚠️ Onboarding check failed/timeout: $e');
      }
      hasSeenOnboarding = true;
    }

    if (!context.mounted) return;

    if (!hasSeenOnboarding) {
      ref.read(countryDropdownProvider);
      FlutterNativeSplash.remove();
      Navigator.pushNamedAndRemoveUntil(context, '/onboarding', (_) => false);
      DeepLinkService.notifyAppReady();
      return;
    }

    // This is a local snapshot, not a token refresh. Read it at the point
    // of routing so a sign-in or sign-out during startup wins.
    bool isLoggedIn;
    try {
      isLoggedIn = await ref
          .read(sessionManagerProvider)
          .isLoggedIn()
          .timeout(const Duration(seconds: 5));
    } catch (_) {
      isLoggedIn = false;
    }
    if (!context.mounted) return;
    FlutterNativeSplash.remove();

    if (isLoggedIn) {
      ref.read(countryDropdownProvider);
      ref.read(favoritePlayersProviderNew);
      Navigator.pushNamedAndRemoveUntil(context, '/home_screen', (_) => false);
    } else {
      Navigator.pushNamedAndRemoveUntil(context, '/auth_screen', (_) => false);
    }

    DeepLinkService.notifyAppReady();
  }

  Future<void> runAuthenticationPreProcessor(BuildContext context) async {
    // A guest (anonymous) session counts as logged in: they use the app exactly
    // like a free signed-in account. Their clock is stamped here so legacy anon
    // installs — created before guest mode shipped — get a full window rather
    // than being asked to sign up on their very next launch.
    bool isGuest = false;
    try {
      isGuest = Supabase.instance.client.auth.currentUser?.isAnonymous == true;
    } catch (_) {
      // Supabase unavailable — routing below already handles "not logged in".
    }
    if (isGuest) {
      unawaited(ref.read(guestSessionProvider.notifier).startGuestSession());
    }

    if (E2eConfig.isEnabled) {
      _warmTournamentDataInBackground();
      _warmPastTournamentDataInBackground();
      await _routeAfterStartup(context);
      return;
    }

    // Tournament data: use local cache when available to avoid blocking on
    // slow network / auth-token refresh race during cold start.
    final currentStorage = ref.read(
      groupBroadcastLocalStorage(GroupEventCategory.current),
    );

    bool hasCachedData = false;
    try {
      hasCachedData = (await currentStorage.getGroupBroadcasts().timeout(
        const Duration(seconds: 3),
      )).isNotEmpty;
    } catch (_) {}

    if (!context.mounted) return;

    // The constructor already starts the local star read. It need not delay
    // the first route or run twice.
    ref.read(starredProvider(GroupEventCategory.current.name).notifier);
    if (!hasCachedData) {
      // Probe the data the app actually needs. A third-party DNS lookup
      // cannot tell us whether this request can succeed. The background
      // warm-up helper swallows network failures and cannot drive Retry.
      try {
        await currentStorage.refresh().timeout(const Duration(seconds: 15));
      } on TimeoutException {
        throw NoNetworkException('Connection timed out. Please try again.');
      } on NetworkException {
        throw NoNetworkException(
          'No internet connection. Please check your network and try again.',
        );
      } on SocketException {
        throw NoNetworkException(
          'Network error. Please check your connection.',
        );
      } catch (error) {
        // The HTTP adapter can wrap a socket failure in GenericApiException.
        final detail = error.toString();
        if (detail.contains('SocketException') ||
            detail.contains('Failed host lookup') ||
            detail.contains('No address associated')) {
          throw NoNetworkException(
            'Network error. Please check your connection.',
          );
        }
        // Keep server/data failures with the tab's own Retry UI, as before.
        if (kDebugMode) {
          debugPrint('Events warm-up failed (${error.runtimeType})');
        }
      }
      if (!context.mounted) return;
    } else {
      // Cache exists — proceed immediately, refresh in background.
      ref.read(starredProvider(GroupEventCategory.upcoming.name).notifier);
      _warmTournamentDataInBackground();
    }

    // Non-critical: Upcoming (first launch only; the cached path above already
    // refreshed it) and Past load in the background.
    if (!hasCachedData) {
      _warmUpcomingTournamentDataInBackground();
    }
    _warmPastTournamentDataInBackground();
    if (!context.mounted) return;
    await _routeAfterStartup(context);
  }
}
