import 'dart:async';
import 'dart:io';

import 'package:chessever2/e2e/e2e_config.dart';
import 'package:chessever2/providers/board_settings_provider_new.dart';
import 'package:chessever2/providers/country_dropdown_provider.dart';
import 'package:chessever2/providers/engine_settings_provider.dart';
import 'package:chessever2/providers/favorite_players_provider.dart';
import 'package:chessever2/providers/guest_session_provider.dart';
import 'package:chessever2/repository/api_utils/api_exceptions.dart';
import 'package:chessever2/repository/local_storage/group_broadcast/group_broadcast_local_storage.dart';
import 'package:chessever2/repository/local_storage/onboarding/onboarding_repository.dart';
import 'package:chessever2/repository/local_storage/sesions_manager/session_manager.dart';
import 'package:chessever2/providers/for_you_games_provider.dart';
import 'package:chessever2/screens/for_you/providers/for_you_tab_provider.dart';
import 'package:chessever2/screens/group_event/group_event_screen.dart';
import 'package:chessever2/screens/home/widget/bottom_nav_bar.dart';
import 'package:chessever2/theme/app_page_transitions.dart';
import 'package:chessever2/utils/chessground_image_cache.dart';
import 'package:chessever2/utils/startup_trace.dart';
import 'package:chessever2/widgets/event_card/starred_provider.dart';
import 'package:chessever2/services/deep_link_service.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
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

/// Replaces the splash with the app's [routeName] page through
/// [StartupHandoffRoute], a short fade instead of the platform's full page
/// transition. The page comes from the app's own route table, so it is the
/// page `pushNamed` would build, under the same name.
void openStartupRoute(BuildContext context, String routeName) {
  final navigator = Navigator.of(context);
  final builder = context
      .findAncestorWidgetOfExactType<MaterialApp>()
      ?.routes?[routeName];
  if (builder == null) {
    navigator.pushNamedAndRemoveUntil(routeName, (_) => false);
    return;
  }
  navigator.pushAndRemoveUntil(
    StartupHandoffRoute<void>(
      builder: builder,
      settings: RouteSettings(name: routeName),
    ),
    (_) => false,
  );
}

final splashScreenProvider = AutoDisposeProvider<_SplashScreenProvider>((ref) {
  return _SplashScreenProvider(ref);
});

class _SplashScreenProvider {
  final Ref ref;

  _SplashScreenProvider(this.ref);

  /// Refreshes the Events caches the app opens on: Current (the default
  /// Events tab) and Upcoming (one swipe away).
  Future<void> _warmTournamentDataInBackground() async {
    unawaited(
      Future(() async {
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
        try {
          await Future.wait([
            ref
                .read(groupBroadcastLocalStorage(GroupEventCategory.upcoming))
                .fetchAndSaveGroupBroadcasts(),
            ref
                .read(
                  starredProvider(GroupEventCategory.upcoming.name).notifier,
                )
                .init(),
          ]);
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
        try {
          await Future.wait([
            ref
                .read(groupBroadcastLocalStorage(GroupEventCategory.past))
                .fetchAndSaveGroupBroadcasts(),
            ref
                .read(starredProvider(GroupEventCategory.past.name).notifier)
                .init(),
          ]);
        } catch (e) {
          if (kDebugMode) {
            print('⚠️ Failed to load past tournaments: $e');
          }
        }
      }),
    );
  }

  Future<bool> _readHasSeenOnboarding() async {
    try {
      return await ref
          .read(onboardingRepositoryProvider)
          .hasSeenOnboarding()
          .timeout(const Duration(seconds: 3));
    } catch (e) {
      if (kDebugMode) {
        print('⚠️ Onboarding check failed/timeout: $e');
      }
      return true;
    }
  }

  Future<bool> _readIsLoggedIn() async {
    // Resolve auth token state up-front so subsequent Supabase calls don't
    // race against token refresh on cold start.
    try {
      return await ref
          .read(sessionManagerProvider)
          .isLoggedIn()
          .timeout(const Duration(seconds: 5));
    } catch (e) {
      if (kDebugMode) {
        print('⚠️ Startup session warm-up failed/timeout: $e');
      }
      return false;
    }
  }

  Future<void> _routeAfterStartup(
    BuildContext context, {
    required bool isLoggedIn,
    required bool hasSeenOnboarding,
  }) async {
    if (!context.mounted) {
      DeepLinkService.notifyAppReady();
      return;
    }

    switch (startupDestination(
      isLoggedIn: isLoggedIn,
      hasSeenOnboarding: hasSeenOnboarding,
    )) {
      case StartupDestination.onboarding:
        ref.read(countryDropdownProvider);
        FlutterNativeSplash.remove();
        StartupTrace.mark('route:onboarding');
        openStartupRoute(context, '/onboarding');
      case StartupDestination.home:
        // Home's first boards paint with pieces (the preload main() started),
        // and its games stand in the view and on the board the reader chose.
        await Future.wait([
          ChessgroundPieceImageCache.awaitStartupPreload(),
          _awaitBoardSettings(),
        ]);
        // The session was read before the waits above. Supabase refreshes a
        // stored one in the background and drops it when it was revoked, and
        // AuthStateListener leaves a sign-out during the splash to us.
        final stillLoggedIn = await _readIsLoggedIn();
        if (!context.mounted) {
          DeepLinkService.notifyAppReady();
          return;
        }
        if (!stillLoggedIn) {
          _openAuth(context);
          break;
        }
        FlutterNativeSplash.remove();
        ref.read(countryDropdownProvider);
        ref.read(favoritePlayersProviderNew);
        StartupTrace.mark('route:home');
        openStartupRoute(context, '/home_screen');
      case StartupDestination.auth:
        _openAuth(context);
    }

    DeepLinkService.notifyAppReady();
  }

  /// The reader's board and engine settings. The copy this phone keeps is
  /// there at once; without one the account gets a moment to answer.
  Future<void> _awaitBoardSettings() async {
    try {
      await Future.wait([
        ref.read(boardSettingsProviderNew.future),
        ref.read(engineSettingsProviderNew.future),
      ]).timeout(const Duration(seconds: 1));
    } catch (_) {
      // They follow once Home is open.
    }
  }

  void _openAuth(BuildContext context) {
    FlutterNativeSplash.remove();
    StartupTrace.mark('route:auth');
    openStartupRoute(context, '/auth_screen');
  }

  /// Fills the Current list before the splash lets go, for a reader whose
  /// start section is Events and who has none saved (first launch, cleared
  /// data). No network is the splash's error ([NoNetworkException]). Anything
  /// else, such as a failing server, must not keep the reader out of the app:
  /// Home opens and the Events tab shows its own error and Retry.
  Future<void> _fetchCurrentEventsForStart(
    GroupBroadcastLocalStorage currentStorage,
  ) async {
    try {
      await Future.wait([
        // Not fetchAndSaveGroupBroadcasts, which hides every error.
        currentStorage.refresh(),
        ref
            .read(starredProvider(GroupEventCategory.current.name).notifier)
            .init(),
      ]).timeout(const Duration(seconds: 15));
    } on TimeoutException {
      throw NoNetworkException('Connection timed out. Please try again.');
    } catch (e) {
      if (kDebugMode) {
        print('⚠️ Tournament data fetch failed: $e');
      }
      if (isNetworkUnavailableError(e)) {
        throw NoNetworkException(
          'No internet connection. Please check it and try again.',
        );
      }
    }
  }

  Future<void> runAuthenticationPreProcessor(BuildContext context) async {
    StartupTrace.mark('splash:start');

    if (E2eConfig.isEnabled) {
      final isLoggedIn = await _readIsLoggedIn();
      _startGuestClockIfGuest();
      _warmTournamentDataInBackground();
      _warmPastTournamentDataInBackground();
      if (!context.mounted) {
        DeepLinkService.notifyAppReady();
        return;
      }
      await _routeAfterStartup(
        context,
        isLoggedIn: isLoggedIn,
        hasSeenOnboarding: await _readHasSeenOnboarding(),
      );
      return;
    }

    // Only a reader who starts on Events waits for its list (M18). Everyone
    // else goes straight on: Today has its own loading and Retry, and the
    // Events tab fetches a missing list when it opens. The saved list is
    // only checked for, never decoded here (M4).
    final startsOnEvents = startSectionIsEvents(readDefaultBottomTab());
    final currentStorage = ref.read(
      groupBroadcastLocalStorage(GroupEventCategory.current),
    );
    final checks = await Future.wait<bool>([
      _readIsLoggedIn(),
      _readHasSeenOnboarding(),
      startsOnEvents
          ? currentStorage.hasCachedGroupBroadcasts()
          : Future<bool>.value(true),
    ]);
    final isLoggedIn = checks[0];
    final hasSeenOnboarding = checks[1];
    final hasCachedEvents = checks[2];
    StartupTrace.mark('splash:checks');

    final isGuest = _startGuestClockIfGuest();

    if (shouldPrefetchTodayFromSplash(
      isLoggedIn: isLoggedIn,
      isGuest: isGuest,
      hasSeenOnboarding: hasSeenOnboarding,
      startSection: readDefaultBottomTab(),
      forYouTab: readDefaultForYouTab(),
    )) {
      // Today's first page is asked for now, not after the route and Home's
      // first frame (M9). The provider keeps itself alive for Home.
      StartupTrace.mark('today:prefetch');
      ref.read(forYouEventsProvider);
    }

    if (startsOnEvents && !hasCachedEvents) {
      await _fetchCurrentEventsForStart(currentStorage);
      _warmUpcomingTournamentDataInBackground();
    } else {
      // Refresh in the background. Warm up starred providers (constructor
      // calls init).
      ref.read(starredProvider(GroupEventCategory.current.name).notifier);
      ref.read(starredProvider(GroupEventCategory.upcoming.name).notifier);
      _warmTournamentDataInBackground();
    }
    _warmPastTournamentDataInBackground();

    if (!context.mounted) {
      DeepLinkService.notifyAppReady();
      return;
    }
    await _routeAfterStartup(
      context,
      isLoggedIn: isLoggedIn,
      hasSeenOnboarding: hasSeenOnboarding,
    );
  }

  /// A guest (anonymous) session counts as logged in: they use the app
  /// exactly like a free signed-in account. Their clock is stamped here so
  /// legacy anon installs — created before guest mode shipped — get a full
  /// window rather than being asked to sign up on their very next launch.
  bool _startGuestClockIfGuest() {
    bool isGuest = false;
    try {
      isGuest = Supabase.instance.client.auth.currentUser?.isAnonymous == true;
    } catch (_) {
      // Supabase unavailable — routing already handles "not logged in".
    }
    if (isGuest) {
      unawaited(ref.read(guestSessionProvider.notifier).startGuestSession());
    }
    return isGuest;
  }
}

/// Where the splash sends the reader.
enum StartupDestination { onboarding, home, auth }

@visibleForTesting
StartupDestination startupDestination({
  required bool isLoggedIn,
  required bool hasSeenOnboarding,
}) {
  if (!hasSeenOnboarding) return StartupDestination.onboarding;
  return isLoggedIn ? StartupDestination.home : StartupDestination.auth;
}

/// Whether the launch opens on Events, the only start section whose list
/// the splash may wait for.
bool startSectionIsEvents(BottomNavBarItem startSection) =>
    startSection == BottomNavBarItem.tournaments;

/// Whether the splash may start Today's feed: a signed-in (not guest)
/// reader past onboarding whose launch opens on Home's Today page. Anyone
/// else would fetch a feed they are not about to see, or one a guest gate or
/// onboarding stands in front of.
@visibleForTesting
bool shouldPrefetchTodayFromSplash({
  required bool isLoggedIn,
  required bool isGuest,
  required bool hasSeenOnboarding,
  required BottomNavBarItem startSection,
  required ForYouTab forYouTab,
}) =>
    isLoggedIn &&
    !isGuest &&
    hasSeenOnboarding &&
    startSection == BottomNavBarItem.forYou &&
    forYouTab == ForYouTab.today;

/// A failed request that only means the phone is offline or cannot reach
/// the server.
@visibleForTesting
bool isNetworkUnavailableError(Object error) {
  // BaseRepository turns a SocketException into a NetworkException.
  if (error is SocketException || error is NetworkException) return true;
  final text = error.toString();
  return text.contains('SocketException') ||
      text.contains('Failed host lookup') ||
      text.contains('No address associated');
}
