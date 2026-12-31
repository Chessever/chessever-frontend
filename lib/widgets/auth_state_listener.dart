import 'dart:async';

import 'package:chessever2/repository/authentication/auth_repository.dart';
import 'package:chessever2/repository/authentication/guest_carrier.dart';
import 'package:chessever2/repository/authentication/guest_join.dart';
import 'package:chessever2/repository/liked_games/liked_games_provider.dart';
import 'package:chessever2/screens/library/providers/library_folders_provider.dart';
import 'package:chessever2/screens/my_space/providers/space_shortcuts_provider.dart';
import 'package:chessever2/providers/board_settings_provider_new.dart';
import 'package:chessever2/providers/engine_settings_provider.dart';
import 'package:chessever2/providers/event_mute_provider.dart';
import 'package:chessever2/providers/notification_preferences_provider.dart';
import 'package:chessever2/repository/authentication/model/auth_state.dart';
import 'package:chessever2/screens/authentication/auth_screen_provider.dart';
import 'package:chessever2/screens/favorites/favorite_players_provider.dart';
import 'package:chessever2/providers/email_choice_provider.dart';
import 'package:chessever2/providers/country_dropdown_provider.dart';
import 'package:chessever2/providers/favorite_events_provider.dart';
import 'package:chessever2/providers/favorite_players_provider.dart';
import 'package:chessever2/providers/guest_session_provider.dart';
import 'package:chessever2/providers/pending_favorite_players_provider.dart';
import 'package:chessever2/e2e/e2e_config.dart';
import 'package:chessever2/screens/onboarding/notification_permission_step.dart';
import 'package:chessever2/screens/onboarding/player_selection_screen.dart';
import 'package:chessever2/theme/app_colors.dart';
import 'package:chessever2/repository/local_storage/country_man/country_man_repository.dart';
import 'package:chessever2/repository/local_storage/onboarding/onboarding_repository.dart';
import 'package:chessever2/repository/local_storage/sesions_manager/session_manager.dart';
import 'package:chessever2/utils/favorites_migration.dart';
import 'package:chessever2/services/analytics/analytics_service.dart';
import 'package:chessever2/services/push_notifications_service.dart';
import 'package:chessever2/revenue_cat_service/revenue_cat_service.dart';
import 'package:chessever2/revenue_cat_service/subscribe_state.dart';
import 'package:chessever2/widgets/phone_update_route_observer.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:supabase_flutter/supabase_flutter.dart' show Supabase;

@visibleForTesting
bool mayRedirectAfterSignOut(PhoneUpdateRouteObserver routes) {
  // The root Navigator's context is above its pages. A popup's name also
  // cannot tell us whether splash or onboarding owns initial navigation.
  final page = routes.currentPage;
  const protectedRoutes = {'/', '/auth_screen', '/onboarding'};
  return page != null &&
      page.isActive &&
      !protectedRoutes.contains(page.settings.name);
}

/// Whether onboarding is on screen, where nobody can sign out: only a
/// sign-in attempt can end.
@visibleForTesting
bool keepsOnboardingPicks(PhoneUpdateRouteObserver routes) =>
    routes.currentPage?.settings.name == '/onboarding';

/// Widget that listens to auth state changes and handles navigation.
/// Receives the root [navigatorKey] so we can interact with the app navigator
/// even though this listener wraps the entire [MaterialApp].
class AuthStateListener extends ConsumerWidget {
  const AuthStateListener({
    required this.child,
    required this.navigatorKey,
    required this.routes,
    super.key,
  });

  final Widget child;
  final GlobalKey<NavigatorState> navigatorKey;
  final PhoneUpdateRouteObserver routes;

  // Track if we've already run post-auth sync for the current user
  // This prevents duplicate runs when auth state fires multiple times
  static String? _lastSyncedUserId;

  /// The account [userId] in use, unless it is a guest's.
  static GuestReader? _signedInReader(String userId) {
    try {
      final user = Supabase.instance.client.auth.currentUser;
      if (user == null || user.isAnonymous || user.id != userId) return null;
      return guestReaderOf(user);
    } catch (_) {
      return null;
    }
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    // What a guest had has just been written to the account: read it again.
    ref.listen(guestThingsJoinedProvider, (_, _) {
      ref
        ..invalidate(likedGamesFolderProvider)
        ..invalidate(libraryFoldersStreamProvider)
        ..invalidate(spaceShortcutsProvider)
        ..invalidate(eventMuteProvider)
        ..invalidate(boardSettingsProviderNew)
        ..invalidate(engineSettingsProviderNew)
        ..invalidate(notificationPreferencesProvider)
        ..invalidate(favoritePlayersNotifierProvider);
      unawaited(ref.read(favoriteEventsProvider.notifier).syncFromSupabase());
      unawaited(
        ref.read(favoritePlayersProviderNew.notifier).syncFromSupabase(),
      );
    });
    ref.listen<AsyncValue<AppAuthState>>(authStateProvider, (previous, next) {
      next.whenData((authState) async {
        final previousState = previous?.valueOrNull;
        final navigator = navigatorKey.currentState;
        final navigatorContext = navigatorKey.currentContext;
        if (navigator == null || navigatorContext == null) {
          if (kDebugMode) {
            print('⚠️ Navigator not ready yet - skipping auth navigation');
          }
          return;
        }

        final currentRoute =
            ModalRoute.of(navigatorContext)?.settings.name ?? '';

        if (kDebugMode) {
          print(
            '🔐 Auth state changed: ${authState.status} (prev: ${previousState?.status})',
          );
          print('📍 Current route: $currentRoute');
        }

        if (currentRoute == '/') {
          // Splash owns initial navigation, but identity side effects still need
          // to run so push registration does not retain the previous account on cold start.
          if (authState.status == AppAuthStatus.authenticated) {
            final currentUserId = authState.user?.id;
            unawaited(AnalyticsService.instance.syncUser(authState.user));
            // Guests get a push identity too — they are a normal free account,
            // so event notifications must work for them as well.
            if (currentUserId != null) {
              unawaited(
                PushNotificationsService.instance.loginUser(currentUserId),
              );
              unawaited(signUpEmailAnswers.retry());
              unawaited(emailConsentPrompt.retry());
            }
          } else if (authState.status == AppAuthStatus.unauthenticated) {
            unawaited(AnalyticsService.instance.clearUser());
          }
          return;
        }

        if (authState.status == AppAuthStatus.authenticated) {
          final currentUserId = authState.user?.id;
          final previousUserId = previousState?.user?.id;
          final isAnonymous = authState.user?.isAnonymous == true;

          // Guests (anonymous sessions) are first-class users: same favorites,
          // same settings, same sync. They are never bounced to the auth screen
          // from here — account creation is asked for on a schedule instead,
          // owned by GuestSessionGateListener (day 7 prompt, day 28 required).
          if (!isAnonymous) {
            // Upgrading out of guest mode stops the guest clock for good.
            unawaited(
              ref.read(guestSessionProvider.notifier).clearGuestSession(),
            );
          }

          // Only run sync when:
          // 1. We're transitioning FROM unauthenticated/loading TO authenticated, OR
          // 2. The user ID changed (different user logged in)
          final wasNotAuthenticated =
              previousState?.status != AppAuthStatus.authenticated;
          final userChanged =
              currentUserId != null && _lastSyncedUserId != currentUserId;
          final shouldRunSync = wasNotAuthenticated || userChanged;

          unawaited(AnalyticsService.instance.syncUser(authState.user));
          if (currentUserId != null) {
            unawaited(
              PushNotificationsService.instance.loginUser(currentUserId),
            );
          }

          // The answer to onboarding's email step goes with a guest who makes an
          // account, whether that keeps their id or gives them another.
          final madeAccount =
              previousState?.user?.isAnonymous == true && !isAnonymous;
          if (shouldRunSync || madeAccount) {
            unawaited(signUpEmailAnswers.retry());
            unawaited(emailConsentPrompt.retry());
          }

          if (shouldRunSync && currentUserId != null) {
            _lastSyncedUserId = currentUserId;

            // Sync user with RevenueCat for subscription management
            unawaited(
              Future(() async {
                try {
                  // If we are switching between 2 identified users without a full unauth transition,
                  // explicitly log out first to avoid aliasing/transferring purchases between accounts.
                  final switchingIdentifiedUsers =
                      previousState?.status == AppAuthStatus.authenticated &&
                      previousUserId != null &&
                      previousUserId != currentUserId;
                  if (switchingIdentifiedUsers) {
                    await RevenueCatService().logOut();
                  }

                  await RevenueCatService().logIn(currentUserId);
                  // Sync purchases and refresh subscription state after login
                  // Using syncAndRefresh() instead of separate syncPurchases() + refresh()
                  // to avoid redundant API calls
                  await ref
                      .read(subscriptionProvider.notifier)
                      .syncAndRefresh();
                } catch (e) {
                  if (kDebugMode) {
                    print('⚠️ [Auth] RevenueCat login failed: $e');
                  }
                }
              }),
            );

            // Clear cached favorites when switching accounts to avoid cross-user bleed
            if (userChanged) {
              if (previousUserId != currentUserId) {
                await ref
                    .read(favoriteEventsProvider.notifier)
                    .clearCache(previousUserId);
                await ref
                    .read(favoritePlayersProviderNew.notifier)
                    .clearCache(previousUserId);
              }
              ref.invalidate(favoriteEventsProvider);
              ref.invalidate(favoritePlayersProviderNew);
            }

            // User just authenticated - migrate old favorites and sync from Supabase
            unawaited(
              Future(() async {
                try {
                  if (kDebugMode) {
                    print(
                      '🔄 [Auth] User authenticated, starting favorites migration & sync...',
                    );
                  }

                  // Step 0: Clear stale favorite caches (fixes duplicate UI issue)
                  // This runs once per user and forces fresh sync from Supabase
                  // Fire and forget - don't block auth flow
                  unawaited(
                    FavoritesMigration.cleanupStaleFavoritesCacheIfNeeded(),
                  );

                  // Step 1: Migrate old SharedPreferences favorites (runs only once per user)
                  await FavoritesMigration.migrateIfNeeded();

                  // Step 1.5: Join what the guest had into the account
                  // (must run before flush/sync so it is visible)
                  final reader = _signedInReader(currentUserId);
                  if (reader != null) {
                    // It goes on by itself when it takes longer, and the lists
                    // are read again then.
                    await ref
                        .read(guestCarrierProvider)
                        .deliver(reader)
                        .timeout(const Duration(seconds: 10), onTimeout: () {});
                  }

                  // Steps 1a+1b and step 2 are independent (different Supabase tables)
                  // so run them in parallel to shave ~200-400ms off the sync chain.
                  await Future.wait([
                    // Steps 1a→1b must remain sequential (1b reads what 1a wrote)
                    Future(() async {
                      await ref
                          .read(countryManRepository)
                          .syncLocalSelectionToSupabase();
                      await ref
                          .read(countryDropdownProvider.notifier)
                          .syncFromSupabase();
                    }),
                    // Step 2: Flush any pending (pre-auth) favorite toggles
                    ref
                        .read(pendingFavoriteSelectionsProvider.notifier)
                        .flushToSupabase(),
                  ]);

                  // Step 3: Sync from Supabase (fetch latest)
                  await Future.wait([
                    ref
                        .read(favoriteEventsProvider.notifier)
                        .syncFromSupabase(),
                    ref
                        .read(favoritePlayersProviderNew.notifier)
                        .syncFromSupabase(),
                  ]);

                  // Step 4: Invalidate the old player provider to trigger reload from Supabase
                  ref.invalidate(favoritePlayersNotifierProvider);

                  if (kDebugMode) {
                    print('✅ [Auth] Favorites migration & sync complete');
                  }
                } catch (e, st) {
                  if (kDebugMode) {
                    print('⚠️ [Auth] Failed to sync favorites: $e');
                    print('Stack: $st');
                  }
                  // Don't rethrow - shouldn't block authentication flow
                }
              }),
            );
          }

          // After OAuth completes on the auth screen, route the user into the
          // app (home or onboarding depending on whether they finished it).
          if (currentRoute == '/auth_screen') {
            final hasSeenOnboarding = await ref
                .read(onboardingRepositoryProvider)
                .hasSeenOnboarding(userId: currentUserId);

            final targetRoute = hasSeenOnboarding
                ? '/home_screen'
                : '/onboarding';
            navigator.pushNamedAndRemoveUntil(targetRoute, (route) => false);
            ref.read(authScreenProvider.notifier).reset();
          }
        } else if (authState.status == AppAuthStatus.unauthenticated) {
          bool canRedirect() =>
              context.mounted &&
              navigator.mounted &&
              mayRedirectAfterSignOut(routes) &&
              ref.read(authStateProvider).valueOrNull?.status ==
                  AppAuthStatus.unauthenticated;
          // Clear the sync tracking when user logs out
          _lastSyncedUserId = null;
          unawaited(AnalyticsService.instance.clearUser());
          unawaited(
            Future(() async {
              await RevenueCatService().logOut();
              if (!context.mounted) return;
              // Ensure UI reflects the logged-out RevenueCat user (anonymous) state.
              await ref.read(subscriptionProvider.notifier).refresh();
            }),
          );

          // Clear favorite caches and state so the next user starts clean
          final leftUserId = previousState?.user?.id;
          await ref
              .read(favoriteEventsProvider.notifier)
              .clearCache(leftUserId);
          if (!context.mounted) return;
          await ref
              .read(favoritePlayersProviderNew.notifier)
              .clearCache(leftUserId);
          if (!context.mounted) return;
          ref.invalidate(favoriteEventsProvider);
          ref.invalidate(favoritePlayersProviderNew);
          // A sign-in cancelled on onboarding's last step reads as signed out
          // too. The players just picked there belong to no account yet.
          if (keepsOnboardingPicks(routes)) return;
          ref.invalidate(pendingFavoriteSelectionsProvider);
          ref.invalidate(onboardingSelectedFideIdsProvider);

          // Don't redirect if we're on splash, onboarding, or already on auth screen
          // Let splash screen handle initial navigation including onboarding check
          if (canRedirect()) {
            // User was logged in and is now unauthenticated (e.g., signed out)
            await ref.read(sessionManagerProvider).clearLocalStorage();
            if (!canRedirect()) return;

            // Check if onboarding was seen - if not, go to onboarding, otherwise auth
            final hasSeenOnboarding = await ref
                .read(onboardingRepositoryProvider)
                .hasSeenOnboarding();

            if (!canRedirect()) return;
            navigator.pushNamedAndRemoveUntil(
              hasSeenOnboarding ? '/auth_screen' : '/onboarding',
              (route) => false,
            );
          }
        }
      });
    });

    return child;
  }
}

bool _notificationOfferInFlight = false;

/// Shows onboarding's notification step after the auth screen navigates home,
/// so a returning user who skipped it still gets the permission ask.
Future<void> offerNotificationsAfterSignIn(NavigatorState navigator) async {
  if (E2eConfig.suppressInterruptivePrompts ||
      _notificationOfferInFlight ||
      !navigator.mounted) {
    return;
  }

  // The navigator's own context cannot see its descendant ModalRoute. Read
  // the top route without popping anything: this predicate always stops first.
  Route<dynamic>? topRoute;
  navigator.popUntil((route) {
    topRoute = route;
    return true;
  });
  final homeRoute = topRoute;
  if (homeRoute == null ||
      homeRoute.settings.name != '/home_screen' ||
      !homeRoute.isCurrent) {
    return;
  }

  _notificationOfferInFlight = true;
  try {
    final service = PushNotificationsService.instance;
    if (!await service.shouldOfferPermissionPrompt()) return;
    // A delayed permission read must not interrupt a different screen/session.
    if (!navigator.mounted || !homeRoute.isCurrent) return;
    await navigator.push(
      MaterialPageRoute<void>(
        fullscreenDialog: true,
        builder: (context) {
          final padding = MediaQuery.paddingOf(context);
          final permissionRoute = ModalRoute.of(context);
          return Scaffold(
            backgroundColor: context.colors.background,
            body: NotificationPermissionStep(
              topPadding: padding.top,
              bottomPadding: padding.bottom,
              onContinue: () async {
                try {
                  await service.requestPermissionIfNotGranted();
                } catch (error) {
                  debugPrint(
                    '[PushNotifications] Sign-in permission request failed: $error',
                  );
                } finally {
                  if (context.mounted && permissionRoute?.isCurrent == true) {
                    Navigator.of(context).pop();
                  }
                }
              },
            ),
          );
        },
      ),
    );
  } finally {
    _notificationOfferInFlight = false;
  }
}
