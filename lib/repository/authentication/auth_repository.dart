import 'dart:async';
import 'dart:convert';
import 'dart:math';
import 'dart:io' show Platform;

import 'package:chessever2/providers/email_choice_provider.dart';
import 'package:chessever2/services/restart_safety.dart';
import 'package:chessever2/providers/app_resume_signal_provider.dart';
import 'package:chessever2/providers/error_logger_provider.dart';
import 'package:chessever2/config/app_environment.dart';
import 'package:chessever2/repository/authentication/guest_carrier.dart';
import 'package:chessever2/repository/library/library_repository.dart';
import 'package:chessever2/repository/library/saved_game_edits.dart';
import 'package:chessever2/repository/authentication/model/app_user.dart';
import 'package:chessever2/repository/authentication/model/auth_state.dart';
import 'package:chessever2/repository/authentication/model/exceptions.dart';
import 'package:chessever2/repository/local_storage/sesions_manager/session_manager.dart';
import 'package:chessever2/repository/migration/settings_migration_service.dart';
import 'package:chessever2/services/analytics/analytics_service.dart';
import 'package:chessever2/services/appsflyer_service.dart';
import 'package:crypto/crypto.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_dotenv/flutter_dotenv.dart';
import 'package:google_sign_in/google_sign_in.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:sign_in_with_apple/sign_in_with_apple.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

/// Compile-time environment values injected via `--dart-define`.
const Map<String, String> _releaseEnvValues = {
  'GOOGLE_WEB_CLIENT_ID': String.fromEnvironment(
    'GOOGLE_WEB_CLIENT_ID',
    defaultValue: '',
  ),
  'GOOGLE_IOS_CLIENT_ID': String.fromEnvironment(
    'GOOGLE_IOS_CLIENT_ID',
    defaultValue: '',
  ),
};

final authStateProvider =
    AutoDisposeAsyncNotifierProvider<AuthController, AppAuthState>(
      AuthController.new,
    );

const kAuthRestoreTimeout = Duration(seconds: 8);

class AuthController extends AutoDisposeAsyncNotifier<AppAuthState> {
  AuthController();

  static const List<String> _scopes = ['email', 'profile'];
  static Completer<void>? _googleInitCompleter;

  final GoogleSignIn _googleSignIn = GoogleSignIn.instance;

  late final SupabaseClient _supabase;
  late final SessionManager _sessionManager;
  StreamSubscription<AuthState>? _authSubscription;

  /// A guest is being signed in: their own user changing meanwhile is not an
  /// answer yet.
  bool _signingInGuest = false;

  /// The cleanup after a sign-out on Android, while it runs.
  Future<void>? _googleCleanup;
  bool _signingInWithGoogle = false;

  static bool get _isAndroid => defaultTargetPlatform == TargetPlatform.android;

  @override
  bool updateShouldNotify(
    AsyncValue<AppAuthState> previous,
    AsyncValue<AppAuthState> next,
  ) {
    final previousState = previous.valueOrNull;
    final nextState = next.valueOrNull;
    if (previousState != null && nextState != null) {
      return !_isSameAuthState(previousState, nextState);
    }

    return super.updateShouldNotify(previous, next);
  }

  bool _isSameAuthState(AppAuthState previous, AppAuthState next) {
    return previous.status == next.status &&
        previous.errorMessage == next.errorMessage &&
        _isSameUser(previous.user, next.user);
  }

  bool _isSameUser(AppUser? previous, AppUser? next) {
    if (previous == null || next == null) return previous == next;

    return previous.id == next.id &&
        previous.email == next.email &&
        previous.displayName == next.displayName &&
        previous.avatarUrl == next.avatarUrl &&
        previous.createdAt == next.createdAt &&
        previous.isAnonymous == next.isAnonymous &&
        // Linked chess-site usernames live in user_metadata; saving them on
        // My Profile arrives as a userUpdated event that must reach
        // `linkedChessAccountsProvider`.
        previous.lichessUsername == next.lichessUsername &&
        previous.chesscomUsername == next.chesscomUsername;
  }

  @override
  FutureOr<AppAuthState> build() async {
    _supabase = Supabase.instance.client;
    _sessionManager = ref.read(sessionManagerProvider);

    _startAuthListener();
    // What a guest had and could not be joined yet, tried again.
    ref.listen(appResumedSignalProvider, (_, _) => _deliverGuestThings());

    // Presence of a session = authenticated, even if the access token is
    // currently expired. A pending/failed refresh (e.g. no network / DNS) must
    // not bounce an authenticated user to login — the SDK keeps the session on
    // retryable failures and refreshes when connectivity returns. It only drops
    // the session and emits `signedOut` on a DEFINITIVE invalid refresh token
    // (revoked); the onAuthStateChange listener flips us to unauthenticated on
    // that real event.
    final earlySession = _supabase.auth.currentSession;
    final earlyUser = _supabase.auth.currentUser;
    if (earlySession != null && earlyUser != null) {
      return AppAuthState.authenticated(AppUser.fromSupabaseUser(earlyUser));
    }

    // No session in memory yet — give the SessionManager a bounded window to
    // confirm whether the SDK restored one during init, then re-check.
    final loggedIn = await _sessionManager.isLoggedIn().timeout(
      kAuthRestoreTimeout,
      onTimeout: () => false,
    );
    final currentUser = _supabase.auth.currentUser;
    if (loggedIn && currentUser != null) {
      return AppAuthState.authenticated(AppUser.fromSupabaseUser(currentUser));
    }

    // No recoverable session. The SDK's auto-refresh may still complete later;
    // the onAuthStateChange listener will flip us to authenticated reactively
    // (tokenRefreshed / signedIn) if it does.
    return const AppAuthState.unauthenticated();
  }

  /// The upload endpoint has already saved this account's photo. Reflect it
  /// immediately, then synchronize the SDK session without refreshing tokens.
  Future<void> updateProfileAvatar(String userId, String url) async {
    final user = state.valueOrNull?.user;
    if (user == null ||
        user.id != userId ||
        _supabase.auth.currentUser?.id != userId) {
      return;
    }
    state = AsyncData(
      AppAuthState.authenticated(user.copyWith(avatarUrl: url)),
    );
    try {
      await _supabase.auth.updateUser(
        UserAttributes(data: {'profile_avatar_url': url, 'avatar_url': url}),
      );
    } catch (_) {
      // A successful server upload stays successful during a connectivity loss.
      // Supabase's next normal auth refresh will also carry the saved photo.
    }
  }

  /// Fire `af_complete_registration` once, on the very first signIn event for
  /// a freshly-created Supabase user. Gated on `createdAt` within the last
  /// 2 minutes so session restores and repeat logins never re-fire it.
  ///
  /// Must stay idempotent — AppsFlyer counts this event toward the partner
  /// commission funnel and double-fires inflate attribution.
  void _maybeFireRegistrationEvent(User supabaseUser, AppUser appUser) {
    try {
      final createdAt = DateTime.tryParse(supabaseUser.createdAt);
      if (createdAt == null) return;
      final age = DateTime.now().toUtc().difference(createdAt.toUtc());
      if (age.isNegative || age.inMinutes > 2) return;

      final provider =
          supabaseUser.appMetadata['provider']?.toString() ??
          (supabaseUser.isAnonymous ? 'anonymous' : 'unknown');
      unawaited(
        AppsflyerService.instance.logSignUp(
          method: provider,
          userId: appUser.id,
        ),
      );
    } catch (_) {
      // Never let telemetry break the auth flow.
    }
  }

  void _startAuthListener() {
    _authSubscription?.cancel();
    _authSubscription = _supabase.auth.onAuthStateChange.listen(
      (data) {
        unawaited(_handleAuthStateChange(data));
      },
      onError: (error, stackTrace) async {
        await ref.read(errorLoggerProvider).logError(error, stackTrace);
        state = AsyncValue.data(AppAuthState.error(error.toString()));
      },
    );

    ref.onDispose(() async {
      await _authSubscription?.cancel();
      _authSubscription = null;
    });
  }

  void _deliverGuestThings() {
    final user = _supabase.auth.currentUser;
    if (user == null || user.isAnonymous) return;
    unawaited(ref.read(guestCarrierProvider).deliver(guestReaderOf(user)));
  }

  Future<void> _handleAuthStateChange(AuthState data) async {
    final session = data.session;
    final supabaseUser = session?.user;
    switch (data.event) {
      case AuthChangeEvent.initialSession:
      case AuthChangeEvent.tokenRefreshed:
      case AuthChangeEvent.signedIn:
      case AuthChangeEvent.userUpdated:
        if (supabaseUser != null && session != null) {
          if (_signingInGuest && supabaseUser.isAnonymous) break;
          final appUser = AppUser.fromSupabaseUser(supabaseUser);
          await _sessionManager.saveSession(session, supabaseUser);
          state = AsyncValue.data(AppAuthState.authenticated(appUser));
          _deliverGuestThings();

          if (data.event == AuthChangeEvent.signedIn) {
            _maybeFireRegistrationEvent(supabaseUser, appUser);
          }

          // Trigger migration/sync of local settings to Supabase
          // This runs in the background and doesn't block the auth flow
          // Runs on all auth state changes to ensure settings stay synced
          unawaited(
            ref
                .read(settingsMigrationServiceProvider)
                .migrateSettingsToSupabase(),
          );
        }
        break;
      case AuthChangeEvent.signedOut:
      case AuthChangeEvent.passwordRecovery:
      // ignore: deprecated_member_use
      case AuthChangeEvent.userDeleted:
        await _sessionManager.clearLocalStorage();
        state = const AsyncValue.data(AppAuthState.unauthenticated());
        break;
      default:
        break;
    }
  }

  Future<AppUser> signInWithGoogle({bool allowAnonymousUpgrade = true}) =>
      RestartSafety.instance.during(() async {
        _signingInWithGoogle = true;
        try {
          // It would forget the account that is being picked now.
          await _googleCleanup?.timeout(
            const Duration(seconds: 3),
            onTimeout: () {},
          );
          return await _signInWithGoogle(
            allowAnonymousUpgrade: allowAnonymousUpgrade,
          );
        } finally {
          _signingInWithGoogle = false;
        }
      });

  Future<AppUser> _signInWithGoogle({
    required bool allowAnonymousUpgrade,
  }) async {
    state = const AsyncValue.data(AppAuthState.loading());
    unawaited(
      AnalyticsService.instance.trackAuthEvent(
        action: 'google_sign_in_started',
        method: 'google',
      ),
    );

    // Pre-flight cleanup to close any stale Google auth UI/sessions
    await _resetGoogleForSignIn();

    final currentUser = _supabase.auth.currentUser;
    final isAnonymous = currentUser?.isAnonymous == true;
    if (isAnonymous && allowAnonymousUpgrade) {
      try {
        unawaited(
          AnalyticsService.instance.trackAuthEvent(
            action: 'anonymous_upgrade_google_started',
            method: 'google',
          ),
        );
        final appUser = await _linkProviderForAnonymous(
          OAuthProvider.google,
          scopes: _scopes.join(' '),
        );
        unawaited(
          AnalyticsService.instance.trackAuthEvent(
            action: 'anonymous_upgrade_google',
            method: 'google',
            success: true,
            user: appUser,
          ),
        );
        return appUser;
      } catch (e, st) {
        signUpEmailAnswers.guestStays();
        await ref.read(errorLoggerProvider).logError(e, st);
        state = AsyncValue.data(AppAuthState.error(_exceptionMessage(e)));
        unawaited(
          AnalyticsService.instance.trackAuthEvent(
            action: 'anonymous_upgrade_google',
            method: 'google',
            success: false,
            reason: e.toString(),
          ),
        );
        rethrow;
      }
    }

    try {
      await _ensureGoogleInitialized();
    } catch (e, st) {
      await ref.read(errorLoggerProvider).logError(e, st);
      final message = _exceptionMessage(e);
      state = AsyncValue.data(
        AppAuthState.error(
          message.isEmpty
              ? 'Google Sign-In is unavailable. Check Google Play Services or configuration.'
              : message,
        ),
      );
      rethrow;
    }

    try {
      if (kDebugMode) {
        debugPrint('🔵 [GOOGLE AUTH] Step 1: Authenticating...');
      }

      // Step 1: Authenticate (without authorization scopes)
      // Don't pass scopeHint here - we'll authorize separately
      final account = await _googleSignIn.authenticate();

      if (kDebugMode) {
        debugPrint('✅ [GOOGLE AUTH] Step 1 complete: Authenticated');
        debugPrint('🔵 [GOOGLE AUTH] Step 2: Getting ID token...');
      }

      final tokenData = account.authentication;
      final idToken = tokenData.idToken;

      if (idToken == null || idToken.isEmpty) {
        throw Exception('Failed to obtain Google ID token.');
      }

      if (kDebugMode) {
        debugPrint('✅ [GOOGLE AUTH] Step 2 complete: Got ID token');
        debugPrint('🔵 [GOOGLE AUTH] Step 3: Authorizing scopes...');
      }

      // Step 2: Try to get authorization (might already be authorized)
      GoogleSignInClientAuthorization? authorization;
      try {
        authorization = await account.authorizationClient
            .authorizationForScopes(_scopes);
      } catch (e) {
        if (kDebugMode) {
          debugPrint(
            '⚠️ [GOOGLE AUTH] authorizationForScopes failed, trying authorizeScopes: $e',
          );
        }
      }

      // If not authorized, request authorization (this will show UI)
      if (authorization == null) {
        if (kDebugMode) {
          debugPrint(
            '🔵 [GOOGLE AUTH] Not authorized yet, requesting authorization...',
          );
        }
        authorization = await account.authorizationClient.authorizeScopes(
          _scopes,
        );
      }

      final accessToken = authorization.accessToken;
      if (accessToken.isEmpty) {
        throw Exception(
          'Failed to obtain Google access token. Please try again.',
        );
      }

      if (kDebugMode) {
        debugPrint('✅ [GOOGLE AUTH] Step 3 complete: Got access token');
        debugPrint('🔵 [GOOGLE AUTH] Step 4: Signing in to Supabase...');
      }

      final response = await _supabase.auth.signInWithIdToken(
        provider: OAuthProvider.google,
        idToken: idToken,
        accessToken: accessToken,
      );

      final user = response.user;
      final session = response.session;
      if (user == null || session == null) {
        throw Exception('Failed to authenticate with Supabase.');
      }

      final appUser = AppUser.fromSupabaseUser(user);
      await _sessionManager.saveSession(session, user);

      if (kDebugMode) {
        debugPrint('✅ [GOOGLE AUTH] Sign-in complete!');
      }

      state = AsyncValue.data(AppAuthState.authenticated(appUser));
      unawaited(
        AnalyticsService.instance.trackAuthEvent(
          action: 'google_sign_in',
          method: 'google',
          success: true,
          user: appUser,
        ),
      );
      return appUser;
    } on GoogleSignInException catch (e, st) {
      await ref.read(errorLoggerProvider).logError(e, st);
      await _resetGoogleForSignIn(); // Ensure any Google auth UI is closed
      unawaited(
        AnalyticsService.instance.trackAuthEvent(
          action: 'google_sign_in',
          method: 'google',
          success: false,
          reason: e.code.name,
        ),
      );

      if (kDebugMode) {
        debugPrint(
          '❌ [GOOGLE AUTH] GoogleSignInException: ${e.code} - ${e.description}',
        );
      }

      if (e.code == GoogleSignInExceptionCode.canceled) {
        state = const AsyncValue.data(AppAuthState.unauthenticated());
        throw const CancelledSignInException();
      }

      final mapped = _mapGoogleSignInException(e);
      // Do not surface error state on auth screen; reset to unauthenticated
      state = const AsyncValue.data(AppAuthState.unauthenticated());
      throw mapped;
    } catch (e, st) {
      await ref.read(errorLoggerProvider).logError(e, st);
      await _resetGoogleForSignIn(); // Ensure any Google auth UI is closed
      unawaited(
        AnalyticsService.instance.trackAuthEvent(
          action: 'google_sign_in',
          method: 'google',
          success: false,
          reason: e.toString(),
        ),
      );
      // Do not surface programmatic error on auth; reset to unauthenticated
      state = const AsyncValue.data(AppAuthState.unauthenticated());
      rethrow;
    }
  }

  Future<AppUser> signInWithApple({bool allowAnonymousUpgrade = true}) =>
      RestartSafety.instance.during(
        () => _signInWithApple(allowAnonymousUpgrade: allowAnonymousUpgrade),
      );

  Future<AppUser> _signInWithApple({
    required bool allowAnonymousUpgrade,
  }) async {
    state = const AsyncValue.data(AppAuthState.loading());
    unawaited(
      AnalyticsService.instance.trackAuthEvent(
        action: 'apple_sign_in_started',
        method: 'apple',
      ),
    );

    if (!Platform.isIOS) {
      final message = 'Apple Sign-In is only available on iOS devices.';
      state = AsyncValue.data(AppAuthState.error(message));
      debugPrint('❌ [APPLE AUTH] Not iOS, aborting');
      throw Exception(message);
    }

    try {
      final currentUser = _supabase.auth.currentUser;
      final isAnonymous = currentUser?.isAnonymous == true;
      if (isAnonymous && allowAnonymousUpgrade) {
        try {
          unawaited(
            AnalyticsService.instance.trackAuthEvent(
              action: 'anonymous_upgrade_apple_started',
              method: 'apple',
            ),
          );
          final appUser = await _linkProviderForAnonymous(
            OAuthProvider.apple,
            scopes: 'name email',
          );
          unawaited(
            AnalyticsService.instance.trackAuthEvent(
              action: 'anonymous_upgrade_apple',
              method: 'apple',
              success: true,
              user: appUser,
            ),
          );
          return appUser;
        } catch (e, st) {
          signUpEmailAnswers.guestStays();
          await ref.read(errorLoggerProvider).logError(e, st);
          // Fallback logic for Apple if needed, or just rethrow
          // Since we removed _fallbackToExistingOauth, we just rethrow here
          // Apple usually uses native flow so stuck webview is less of an issue
          state = AsyncValue.data(AppAuthState.error(_exceptionMessage(e)));
          unawaited(
            AnalyticsService.instance.trackAuthEvent(
              action: 'anonymous_upgrade_apple',
              method: 'apple',
              success: false,
              reason: e.toString(),
            ),
          );
          rethrow;
        }
      }

      final available = await SignInWithApple.isAvailable();
      if (!available) {
        const message = 'Apple Sign-In is not available on this device.';
        debugPrint('❌ [APPLE AUTH] Not available');
        state = const AsyncValue.data(AppAuthState.error(message));
        throw Exception(message);
      }

      final rawNonce = _generateNonce();
      final hashedNonce = _sha256ofString(rawNonce);

      final credential = await SignInWithApple.getAppleIDCredential(
        scopes: [
          AppleIDAuthorizationScopes.email,
          AppleIDAuthorizationScopes.fullName,
        ],
        nonce: hashedNonce,
      );

      final idToken = credential.identityToken;
      if (idToken == null) {
        throw Exception('Failed to get Apple ID token.');
      }

      final response = await _supabase.auth.signInWithIdToken(
        provider: OAuthProvider.apple,
        idToken: idToken,
        nonce: rawNonce,
      );

      final user = response.user;
      final session = response.session;
      if (user == null || session == null) {
        throw Exception('Failed to authenticate with Supabase.');
      }

      await _sessionManager.saveSession(session, user);

      final fullName =
          '${credential.givenName ?? ''} ${credential.familyName ?? ''}'.trim();
      final data = <String, dynamic>{};
      if (fullName.isNotEmpty) data['full_name'] = fullName;
      if (credential.email != null) data['email'] = credential.email;
      if (data.isNotEmpty) {
        await _supabase.auth.updateUser(UserAttributes(data: data));
      }

      final appUser = AppUser.fromSupabaseUser(user);
      state = AsyncValue.data(AppAuthState.authenticated(appUser));
      unawaited(
        AnalyticsService.instance.trackAuthEvent(
          action: 'apple_sign_in',
          method: 'apple',
          success: true,
          user: appUser,
        ),
      );
      return appUser;
    } on SignInWithAppleAuthorizationException catch (e, st) {
      await ref.read(errorLoggerProvider).logError(e, st);
      unawaited(
        AnalyticsService.instance.trackAuthEvent(
          action: 'apple_sign_in',
          method: 'apple',
          success: false,
          reason: e.code.name,
        ),
      );
      switch (e.code) {
        case AuthorizationErrorCode.canceled:
          state = const AsyncValue.data(AppAuthState.unauthenticated());
          throw const CancelledSignInException();
        case AuthorizationErrorCode.notHandled:
        case AuthorizationErrorCode.failed:
        case AuthorizationErrorCode.invalidResponse:
        case AuthorizationErrorCode.unknown:
        default:
          const message = 'Apple sign in failed. Please try again.';
          state = const AsyncValue.data(AppAuthState.error(message));
          debugPrint('❌ [APPLE AUTH] Authorization failed');
          throw Exception(message);
      }
    } catch (e, st) {
      await ref.read(errorLoggerProvider).logError(e, st);
      unawaited(
        AnalyticsService.instance.trackAuthEvent(
          action: 'apple_sign_in',
          method: 'apple',
          success: false,
          reason: e.toString(),
        ),
      );
      final message = _exceptionMessage(e);
      state = AsyncValue.data(AppAuthState.error(message));
      rethrow;
    }
  }

  /// Creates a guest session so the user can enter the app without signing in.
  ///
  /// A guest is a normal free account as far as the app is concerned — the only
  /// difference is that the identity lives on this device until they upgrade.
  /// Upgrading later goes through [signInWithGoogle] / [signInWithApple], and
  /// everything the guest made comes along ([GuestCarrier.signIn]).
  ///
  /// Reuses any existing session instead of minting a second one, so replaying
  /// onboarding can never orphan a guest's data.
  Future<AppUser> signInAnonymously() async {
    final existing = _supabase.auth.currentUser;
    if (existing != null) {
      final appUser = AppUser.fromSupabaseUser(existing);
      state = AsyncValue.data(AppAuthState.authenticated(appUser));
      return appUser;
    }

    state = const AsyncValue.data(AppAuthState.loading());
    try {
      final response = await _supabase.auth.signInAnonymously();
      final supabaseUser = response.user;
      if (supabaseUser == null) {
        throw Exception('Guest sign-in returned no user');
      }

      final appUser = AppUser.fromSupabaseUser(supabaseUser);
      state = AsyncValue.data(AppAuthState.authenticated(appUser));

      unawaited(
        AnalyticsService.instance.trackAuthEvent(
          action: 'guest_session_started',
          method: 'anonymous',
          success: true,
          user: appUser,
        ),
      );

      return appUser;
    } catch (e, st) {
      await ref.read(errorLoggerProvider).logError(e, st);
      unawaited(
        AnalyticsService.instance.trackAuthEvent(
          action: 'guest_session_started',
          method: 'anonymous',
          success: false,
          reason: e.toString(),
        ),
      );
      state = AsyncValue.data(AppAuthState.error(_exceptionMessage(e)));
      rethrow;
    }
  }

  Future<void> signOut() async {
    state = const AsyncValue.data(AppAuthState.loading());

    bool supabaseSignOutSucceeded = false;
    String? signOutErrorReason;

    try {
      // On Android last: where the system answers it twice the app is closed
      // (CHESSEVER-2N2), and the reader would still be signed in.
      if (!_isAndroid) await _signOutGoogle();

      await _supabase.auth.signOut();
      supabaseSignOutSucceeded = true;
    } catch (e, st) {
      signOutErrorReason = e.toString();
      await ref.read(errorLoggerProvider).logError(e, st);
      if (_supabase.auth.currentSession == null) {
        supabaseSignOutSucceeded = true;
      } else {
        final rawMessage = _exceptionMessage(e);
        final message = rawMessage.isEmpty
            ? 'Failed to sign out. Please try again.'
            : rawMessage;
        // Log the error but continue with local sign-out to avoid sticky sessions.
        state = AsyncValue.data(AppAuthState.error(message));
      }
    } finally {
      if (!supabaseSignOutSucceeded) {
        var localSignOutSucceeded = false;
        // Best-effort local cleanup if Supabase sign-out did not complete.
        try {
          await _supabase.auth.signOut(scope: SignOutScope.local);
          supabaseSignOutSucceeded = true;
          localSignOutSucceeded = true;
        } catch (_) {
          // Best-effort: ignore local sign-out failures
        }
        if (!localSignOutSucceeded) {
          await _sessionManager.clearLocalStorage();
          state = const AsyncValue.data(AppAuthState.unauthenticated());
        }
      }

      unawaited(
        AnalyticsService.instance.trackAuthEvent(
          action: 'sign_out',
          method: 'manual',
          success: supabaseSignOutSucceeded,
          reason: supabaseSignOutSucceeded ? null : signOutErrorReason,
        ),
      );
    }
    await _cleanUpGoogleLast();
  }

  /// Android's cleanup once our own session has ended.
  Future<void> _cleanUpGoogleLast() async {
    // The server may have answered late: somebody can be signing in by now.
    if (!_isAndroid ||
        _signingInWithGoogle ||
        _supabase.auth.currentSession != null) {
      return;
    }
    await (_googleCleanup = _signOutGoogle());
    _googleCleanup = null;
  }

  /// The cleanup around a sign-in, before it and after a failed one. Not on
  /// Android: some phones answer it twice, which closes the app
  /// (CHESSEVER-2N2), and Google's own account chooser opens there anyway.
  Future<void> _resetGoogleForSignIn() async {
    if (!_isAndroid) await _signOutGoogle();
  }

  /// Best-effort Google sign out to clear cached accounts and refresh tokens.
  /// This runs even if the current session is anonymous to avoid sticky Google auth.
  Future<void> _signOutGoogle() async {
    try {
      await _ensureGoogleInitialized();
      await _googleSignIn.signOut();
      await _googleSignIn.disconnect();
    } catch (e, st) {
      // Log but don't block overall sign-out flow.
      await ref
          .read(errorLoggerProvider)
          .logError('Google sign out failed: $e', st);
    }
  }

  /// Signs [guest] in with a provider's token ([GuestCarrier.signIn]).
  Future<AuthResponse> _signInGuest(
    User guest,
    OAuthProvider provider, {
    required String idToken,
    String? nonce,
    String? fullName,
  }) async {
    _signingInGuest = true;
    try {
      // What the guest changed on saved games offline: once an existing
      // account is signed in, nobody can send it any more.
      await ref
          .read(savedGameEditsProvider)
          .sendWaiting(ref.read(libraryRepositoryProvider))
          .timeout(const Duration(seconds: 5), onTimeout: () {});
      return await ref
          .read(guestCarrierProvider)
          .signIn(
            _supabase,
            guest,
            provider,
            idToken: idToken,
            nonce: nonce,
            fullName: fullName,
            // The sign-up of someone the server has known since they were a
            // guest: [_maybeFireRegistrationEvent] sees no new user.
            onSignedUp: () => unawaited(
              AppsflyerService.instance.logSignUp(
                method: provider.name,
                userId: guest.id,
              ),
            ),
          );
    } finally {
      _signingInGuest = false;
    }
  }

  Future<AppUser> _linkProviderForAnonymous(
    OAuthProvider provider, {
    String? scopes,
  }) async {
    final currentUser = _supabase.auth.currentUser;
    if (currentUser == null || currentUser.isAnonymous != true) {
      throw Exception('No anonymous session to upgrade.');
    }

    // Their answer to onboarding's email step goes with them. A new account keeps
    // the guest's id and so the answer; for one that exists already this says
    // whose answer it is.
    signUpEmailAnswers.guestUpgrades(currentUser.id);

    // For Google, we use the native flow to avoid stuck webviews
    if (provider == OAuthProvider.google) {
      try {
        await _ensureGoogleInitialized();
        // 1. Get ID Token natively
        final account = await _googleSignIn.authenticate();
        final tokenData = account.authentication;
        final idToken = tokenData.idToken;

        if (idToken == null) {
          throw Exception('Failed to get Google ID token.');
        }

        // 2. Sign in with it. An access token is not required, and
        // GoogleSignInAuthentication (v7.0.0+) no longer has one.
        final response = await _signInGuest(
          currentUser,
          OAuthProvider.google,
          idToken: idToken,
        );

        final user = response.user;
        final session = response.session;
        if (user == null || session == null) {
          throw Exception('Failed to authenticate with Supabase.');
        }

        await _sessionManager.saveSession(session, user);
        final appUser = AppUser.fromSupabaseUser(user);

        state = AsyncValue.data(AppAuthState.authenticated(appUser));
        return appUser;
      } catch (e, st) {
        await ref.read(errorLoggerProvider).logError(e, st);
        // Ensure Google is signed out on error
        await _resetGoogleForSignIn();
        rethrow;
      }
    }

    // For Apple, the native flow too, for new and existing accounts
    if (provider == OAuthProvider.apple) {
      try {
        final available = await SignInWithApple.isAvailable();
        if (!available) {
          throw Exception('Apple Sign-In is not available on this device.');
        }

        final rawNonce = _generateNonce();
        final hashedNonce = _sha256ofString(rawNonce);

        final credential = await SignInWithApple.getAppleIDCredential(
          scopes: [
            AppleIDAuthorizationScopes.email,
            AppleIDAuthorizationScopes.fullName,
          ],
          nonce: hashedNonce,
        );

        final idToken = credential.identityToken;
        if (idToken == null) {
          throw Exception('Failed to get Apple ID token.');
        }

        final fullName =
            '${credential.givenName ?? ''} ${credential.familyName ?? ''}'
                .trim();
        final response = await _signInGuest(
          currentUser,
          OAuthProvider.apple,
          idToken: idToken,
          nonce: rawNonce,
          fullName: fullName.isEmpty ? null : fullName,
        );

        final user = response.user;
        final session = response.session;
        if (user == null || session == null) {
          throw Exception('Failed to authenticate with Supabase.');
        }

        await _sessionManager.saveSession(session, user);

        // Update user metadata with Apple credential info if available
        final data = <String, dynamic>{};
        if (fullName.isNotEmpty) data['full_name'] = fullName;
        if (credential.email != null) data['email'] = credential.email;
        if (data.isNotEmpty) {
          await _supabase.auth.updateUser(UserAttributes(data: data));
        }

        final appUser = AppUser.fromSupabaseUser(user);
        state = AsyncValue.data(AppAuthState.authenticated(appUser));
        return appUser;
      } on SignInWithAppleAuthorizationException catch (e) {
        if (e.code == AuthorizationErrorCode.canceled) {
          state = const AsyncValue.data(AppAuthState.unauthenticated());
          throw const CancelledSignInException();
        }
        rethrow;
      } catch (e, st) {
        await ref.read(errorLoggerProvider).logError(e, st);
        rethrow;
      }
    }

    // For other providers, use the web-based linkIdentity flow
    final completer = Completer<AppUser>();
    StreamSubscription<AuthState>? sub;

    try {
      sub = _supabase.auth.onAuthStateChange.listen((data) async {
        final user = data.session?.user;
        final session = data.session;
        if (user != null && user.isAnonymous != true && session != null) {
          await _sessionManager.saveSession(session, user);
          final appUser = AppUser.fromSupabaseUser(user);
          if (!completer.isCompleted) {
            completer.complete(appUser);
          }
          await sub?.cancel();
        }
      });

      final launched = await _supabase.auth.linkIdentity(
        provider,
        scopes: scopes,
        redirectTo: '${AppEnvironment.authRedirectScheme}://login-callback',
      );

      if (!launched) {
        throw Exception('Failed to launch ${provider.name} link flow.');
      }
    } catch (e, st) {
      await sub?.cancel();
      // Force-close any Supabase web auth session
      try {
        await _supabase.auth.signOut(scope: SignOutScope.global);
      } catch (_) {}

      await ref.read(errorLoggerProvider).logError(e, st);
      state = const AsyncValue.data(
        AppAuthState.error('Unable to start sign-in. Please try again.'),
      );
      rethrow;
    }

    try {
      final user = await completer.future.timeout(const Duration(seconds: 90));
      state = AsyncValue.data(AppAuthState.authenticated(user));
      return user;
    } on TimeoutException {
      await sub.cancel();
      state = const AsyncValue.data(
        AppAuthState.error('Sign in timed out. Please try again.'),
      );
      throw Exception('Linking timed out. Please try again.');
    } catch (e) {
      await sub.cancel();
      rethrow;
    }
  }

  /// Deletes the account on the server, and only then signs this phone out and
  /// wipes it. Throws when the server did not delete it: the account is still
  /// there, so the reader stays signed in, is told, and can try again.
  Future<void> deleteAccount() async {
    final deleted = _supabase.auth.currentUser;
    try {
      // Call RPC to delete user account from Supabase
      // This deletes from auth.users which CASCADE deletes:
      // - user_favorite_events
      // - user_favorite_players
      // - user_engine_settings
      // - user_folders
      // - user_saved_analyses
      await _supabase.rpc('delete_user_account');
    } catch (e, st) {
      await ref.read(errorLoggerProvider).logError(e, st);
      // The server's words when an earlier try went through and only its
      // answer was lost.
      final alreadyGone =
          e is PostgrestException && e.message == 'Account no longer exists';
      if (!alreadyGone) {
        unawaited(
          AnalyticsService.instance.trackAuthEvent(
            action: 'delete_account',
            success: false,
            reason: e.toString(),
          ),
        );
        rethrow;
      }
    }

    unawaited(
      AnalyticsService.instance.trackAuthEvent(
        action: 'delete_account',
        success: true,
      ),
    );

    // The account is gone. Nothing below may say otherwise. Google is last on
    // Android, as in [signOut]: the app may close there (CHESSEVER-2N2).
    if (!_isAndroid) await _signOutGoogle();
    if (deleted != null) {
      await ref.read(guestCarrierProvider).forget(guestReaderOf(deleted));
    }

    // Clear ALL local data (SharedPreferences) for complete wipe
    try {
      await _sessionManager.clearAllUserData();
    } catch (e, st) {
      await ref.read(errorLoggerProvider).logError(e, st);
    }

    // Clear local Supabase session
    try {
      await _supabase.auth.signOut(scope: SignOutScope.local);
    } catch (_) {
      // Best-effort: ignore local sign-out failures (user already deleted)
    }

    state = const AsyncValue.data(AppAuthState.unauthenticated());
    // Not waited for: the dialog closes itself when this returns, and the
    // sign-in page would be on top by then.
    unawaited(_cleanUpGoogleLast());
  }

  Future<void> _ensureGoogleInitialized() {
    final existing = _googleInitCompleter;
    if (existing != null) {
      return existing.future;
    }

    final completer = Completer<void>();
    _googleInitCompleter = completer;

    () async {
      try {
        await _initializeGoogleSignIn();
        completer.complete();
      } catch (error, stackTrace) {
        await ref.read(errorLoggerProvider).logError(error, stackTrace);
        _googleInitCompleter = null;
        if (!completer.isCompleted) {
          completer.completeError(error, stackTrace);
        }
      }
    }();

    return completer.future;
  }

  Future<void> _initializeGoogleSignIn() async {
    if (kDebugMode) {
      debugPrint('🔵 [GOOGLE INIT] Starting initialization...');
      debugPrint('   Platform: ${Platform.isAndroid ? "Android" : "iOS"}');
    }

    // clientId is only needed for iOS (Android auto-handles it via SHA-1/package name)
    String? clientId;
    if (Platform.isIOS) {
      clientId = _env('GOOGLE_IOS_CLIENT_ID');
    }

    // serverClientId (web client ID) is REQUIRED for server-side auth
    final serverClientId = _env('GOOGLE_WEB_CLIENT_ID');

    await _googleSignIn.initialize(
      clientId: clientId,
      serverClientId: serverClientId,
    );

    if (kDebugMode) {
      debugPrint('✅ [GOOGLE INIT] Initialization successful');
      debugPrint('   clientId: ${clientId ?? "null (Android auto-handled)"}');
      debugPrint('   serverClientId: $serverClientId');
    }
  }

  String _env(String key, {bool required = true}) {
    String? value;
    final releaseValue = _releaseEnvValues[key]?.trim();

    if (releaseValue != null && releaseValue.isNotEmpty) {
      value = releaseValue;
    } else if (kDebugMode && !AppEnvironment.isTest) {
      value = dotenv.env[key]?.trim();
    } else {
      value = releaseValue;
    }

    if (value == null || value.isEmpty) {
      if (required) {
        throw Exception('Missing env: $key');
      }
      return '';
    }

    return value;
  }

  Exception _mapGoogleSignInException(GoogleSignInException e) {
    switch (e.code) {
      case GoogleSignInExceptionCode.canceled:
        return Exception('Google sign in was cancelled.');
      case GoogleSignInExceptionCode.interrupted:
      case GoogleSignInExceptionCode.uiUnavailable:
        return Exception('Google sign in was interrupted. Please try again.');
      case GoogleSignInExceptionCode.clientConfigurationError:
      case GoogleSignInExceptionCode.providerConfigurationError:
        return Exception(
          e.description ??
              'Google Sign-In configuration error. Verify bundle ID, client IDs, and URL schemes.',
        );
      case GoogleSignInExceptionCode.userMismatch:
        return Exception('Google sign in failed due to account mismatch.');
      default:
        return Exception(
          e.description ?? 'Google sign in failed. Please try again.',
        );
    }
  }

  String _exceptionMessage(Object error) {
    final message = error.toString();
    const prefix = 'Exception: ';
    if (message.startsWith(prefix)) {
      return message.substring(prefix.length);
    }
    return message;
  }

  String _generateNonce([int length = 32]) {
    const charset =
        '0123456789ABCDEFGHIJKLMNOPQRSTUVXYZabcdefghijklmnopqrstuvwxyz-._';
    final random = Random.secure();
    return List.generate(
      length,
      (_) => charset[random.nextInt(charset.length)],
    ).join();
  }

  String _sha256ofString(String input) {
    final bytes = utf8.encode(input);
    final digest = sha256.convert(bytes);
    return digest.toString();
  }
}
