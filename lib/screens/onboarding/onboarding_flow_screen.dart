import 'dart:async';
import 'dart:math' as math;
import 'package:chessever2/e2e/e2e_config.dart';
import 'package:chessever2/e2e/e2e_ids.dart';
import 'package:chessever2/providers/country_dropdown_provider.dart';
import 'package:chessever2/providers/guest_session_provider.dart';
import 'package:chessever2/screens/players/providers/player_providers.dart';
import 'package:chessever2/repository/authentication/auth_repository.dart';
import 'package:chessever2/repository/local_storage/onboarding/onboarding_repository.dart';
import 'package:chessever2/repository/authentication/model/app_user.dart';
import 'package:chessever2/repository/authentication/model/exceptions.dart';
import 'package:chessever2/screens/onboarding/account_step.dart';
import 'package:chessever2/screens/onboarding/notification_permission_step.dart';
import 'package:chessever2/screens/onboarding/player_selection_screen.dart';
import 'package:chessever2/screens/onboarding/widgets/onboarding_ui.dart';
import 'package:chessever2/utils/user_error_message.dart';
import 'package:chessever2/services/analytics/analytics_service.dart';
import 'package:chessever2/services/analytics/onboarding_telemetry.dart';
import 'package:chessever2/services/att_prompt_service.dart';
import 'package:chessever2/theme/app_colors.dart';
import 'package:chessever2/theme/app_theme.dart';
import 'package:chessever2/utils/app_typography.dart';
import 'package:chessever2/services/push_notifications_service.dart';
import 'package:chessever2/utils/png_asset.dart';
import 'package:chessever2/utils/responsive_helper.dart';
import 'package:chessever2/widgets/app_snack.dart';
import 'package:chessever2/widgets/country_dropdown.dart';
import 'package:chessever2/widgets/paywall/premium_showcase.dart'
    show PremiumInk;
import 'package:chessever2/widgets/screen_wrapper.dart';
import 'package:country_picker/country_picker.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_animate/flutter_animate.dart';
import 'package:flutter_hooks/flutter_hooks.dart';
import 'package:google_sign_in/google_sign_in.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

// Premium spring curves for buttery smooth animations. Defined in
// `widgets/onboarding_ui.dart` so steps in their own files ease identically.
final Curve _smoothSpring = onboardingSmoothSpring;
final Curve _gentleSpring = onboardingGentleSpring;

/// The favourites the user picked on the previous step, resolved for display.
///
/// `onboardingSelectedFideIdsProvider` holds the selection as ids only, so the
/// loaded player rows are joined back in here. Rows that have not loaded (or a
/// selection restored from a previous session whose row is not in this page)
/// are skipped rather than shown as a blank face — the step degrades to copy.
List<NotificationStepPlayer> onboardingFavoritePlayers(WidgetRef ref) {
  final selectedIds = ref.watch(onboardingSelectedFideIdsProvider);
  if (selectedIds.isEmpty) return const <NotificationStepPlayer>[];

  final loaded = ref.watch(onboardingPlayerProvider).valueOrNull ?? const [];
  final byFideId = <String, Map<String, dynamic>>{
    for (final player in loaded)
      if (player['fideId']?.toString() case final id? when id.isNotEmpty)
        id: player,
  };

  return <NotificationStepPlayer>[
    for (final id in selectedIds)
      if (byFideId[id] case final player?)
        if ((player['name'] ?? '').toString().trim() case final name
            when name.isNotEmpty)
          NotificationStepPlayer(
            name: name,
            fideId: id,
            title: player['title']?.toString(),
          ),
  ];
}

class OnboardingFlowScreen extends HookConsumerWidget {
  const OnboardingFlowScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final pageController = usePageController();
    final currentPage = useState(0);
    final journey = useMemoized(OnboardingTelemetry.new);
    int selectedCount() => ref.read(onboardingSelectedFideIdsProvider).length;
    final countryState = ref.watch(countryDropdownProvider);
    final topPadding = MediaQuery.of(context).padding.top;
    final bottomPadding = MediaQuery.of(context).padding.bottom;

    // Check if user is authenticated (not anonymous)
    final user = Supabase.instance.client.auth.currentUser;
    // The account step as it was when the reader took one of its ways out. A
    // new session and the picks handed over rebuild this page while it is
    // still in view under Home: it must not turn into another step then.
    final leaving =
        useRef<({List<NotificationStepPlayer> players, int count})?>(null);
    final isAuthenticated =
        leaving.value == null && user != null && user.isAnonymous != true;

    // Favorites are followed by the notification-context step, which is the
    // only place the native permission dialog is raised. The final page's
    // content still differs based on auth status.
    final totalPages = OnboardingStep.values.length;

    useEffect(() {
      ref.read(countryDropdownProvider);

      // Log onboarding start for affiliate tracking
      AnalyticsService.instance.trackEventDetached('Onboarding Started');

      // iOS: ask about tracking on the first screen of a fresh install,
      // before AppsFlyer sends anything. The later onboarding calls are
      // then no-ops. A short beat lets the welcome page paint first.
      var cancelled = false;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (cancelled || !context.mounted) return;
        journey.start(selected: selectedCount());
        Future<void>.delayed(const Duration(milliseconds: 600), () {
          if (cancelled || !context.mounted) return;
          unawaited(AttPromptService.instance.ensurePrompted(context));
        });
      });
      return () => cancelled = true;
    }, const []);

    Future<void> goToPage(int index) async {
      await pageController.animateToPage(
        index,
        duration: const Duration(milliseconds: 500),
        curve: _smoothSpring,
      );
    }

    final favorites = onboardingFavoritePlayers(ref);
    void hold() => leaving.value = (players: favorites, count: selectedCount());

    Future<void> signIn(
      Future<AppUser> Function(AuthController auth) attempt,
    ) async {
      hold();
      final entered = await signInFromOnboarding(
        context,
        journey: journey,
        signIn: attempt,
      );
      if (!entered) leaving.value = null;
    }

    return ScreenWrapper(
      child: Scaffold(
        key: e2eKey(E2eIds.onboardingRoot),
        backgroundColor: context.colors.background,
        body: Stack(
          children: [
            // Main content
            Positioned.fill(
              child: PageView(
                controller: pageController,
                physics: const ClampingScrollPhysics(),
                onPageChanged: (index) {
                  currentPage.value = index;
                  journey.viewed(
                    OnboardingStep.values[index],
                    selected: selectedCount(),
                  );
                },
                children: [
                  _WelcomeStep(
                    onNext: () => goToPage(1),
                    onSignIn: () async {
                      journey.choose(
                        OnboardingPath.welcomeSignIn,
                        selected: selectedCount(),
                      );
                      // Welcome → Sign In bypasses the player-selection step,
                      // so trigger ATT here as well. Without this, users who
                      // sign in straight from the welcome page never see the
                      // system dialog and AppsFlyer reports the install with
                      // ATT status notDetermined.
                      await AttPromptService.instance.ensurePrompted(context);

                      // Mark onboarding as seen before navigating to auth
                      try {
                        await ref
                            .read(onboardingRepositoryProvider)
                            .markAsSeen(
                              userId:
                                  Supabase.instance.client.auth.currentUser?.id,
                            );
                        if (kDebugMode) {
                          debugPrint(
                            '[Onboarding] Marked as seen before auth navigation',
                          );
                        }
                      } catch (e) {
                        journey.failed(OnboardingFailure.markSeen);
                        if (kDebugMode) {
                          debugPrint('[Onboarding] Failed to mark as seen: $e');
                        }
                      }
                      if (context.mounted) {
                        Navigator.pushReplacementNamed(context, '/auth_screen');
                      }
                    },
                    topPadding: topPadding,
                    bottomPadding: bottomPadding,
                  ),
                  _CountryStep(
                    countryState: countryState,
                    onNext: () => goToPage(2),
                    onRetry: () => ref.invalidate(countryDropdownProvider),
                    topPadding: topPadding,
                    bottomPadding: bottomPadding,
                  ),
                  Padding(
                    padding: EdgeInsets.only(
                      top: topPadding + 60.h,
                      left: ResponsiveHelper.isTablet ? 16.w : 0,
                      right: ResponsiveHelper.isTablet ? 16.w : 0,
                    ),
                    child: PlayerSelectionContent(
                      isCurrentStep:
                          currentPage.value == OnboardingStep.players.index,
                      actionLabel: 'Continue',
                      onComplete: () async {
                        // iOS only: trigger Apple's ATT system dialog so the
                        // install can be attributed to the creator/campaign
                        // that referred the user. Explainer sheet renders
                        // first; the system dialog always follows, regardless
                        // of how the explainer is dismissed. No-op on Android,
                        // on test runs, or if already decided.
                        await AttPromptService.instance.ensurePrompted(context);
                        if (context.mounted) await goToPage(3);
                      },
                    ),
                  ),
                  NotificationPermissionStep(
                    players: favorites,
                    topPadding: topPadding,
                    bottomPadding: bottomPadding,
                    onContinue: () async {
                      if (!E2eConfig.suppressInterruptivePrompts) {
                        await PushNotificationsService.instance
                            .requestPermissionIfNotGranted();
                      }
                      if (context.mounted) await goToPage(4);
                    },
                  ),
                  // 5th page: Different content based on auth status
                  if (isAuthenticated)
                    _AuthenticatedUserStep(
                      user: user,
                      topPadding: topPadding,
                      bottomPadding: bottomPadding,
                      onContinue: () async {
                        journey.choose(
                          OnboardingPath.signedIn,
                          selected: selectedCount(),
                        );
                        await markOnboardingComplete(context, journey: journey);
                      },
                    )
                  else
                    OnboardingAccountStep(
                      players: leaving.value?.players ?? favorites,
                      selectedCount: leaving.value?.count ?? selectedCount(),
                      countryCode: countryState.valueOrNull?.countryCode,
                      topPadding: topPadding,
                      bottomPadding: bottomPadding,
                      onGoogle: () => signIn((auth) => auth.signInWithGoogle()),
                      onApple: () => signIn((auth) => auth.signInWithApple()),
                      onHaveAccount: () async {
                        journey.choose(
                          OnboardingPath.accountSignIn,
                          selected: selectedCount(),
                        );
                        try {
                          await ref
                              .read(onboardingRepositoryProvider)
                              .markAsSeen(
                                userId: Supabase
                                    .instance
                                    .client
                                    .auth
                                    .currentUser
                                    ?.id,
                              );
                          if (kDebugMode) {
                            debugPrint(
                              '[Onboarding] Marked as seen before auth navigation',
                            );
                          }
                        } catch (e) {
                          journey.failed(OnboardingFailure.markSeen);
                          if (kDebugMode) {
                            debugPrint(
                              '[Onboarding] Failed to mark as seen: $e',
                            );
                          }
                        }
                        if (context.mounted) {
                          Navigator.pushReplacementNamed(
                            context,
                            '/auth_screen',
                          );
                        }
                      },
                      onNotNow: () async {
                        journey.choose(
                          OnboardingPath.guest,
                          selected: selectedCount(),
                        );
                        hold();
                        await continueAsGuest(context, journey: journey);
                      },
                    ),
                ],
              ),
            ),

            // Progress, over the pages: the last one's art fills the screen.
            Positioned(
              top: topPadding + 16.h,
              left: 0,
              right: 0,
              child: Center(
                child: ConstrainedBox(
                  constraints: BoxConstraints(
                    maxWidth: ResponsiveHelper.isTablet
                        ? 500.0
                        : double.infinity,
                  ),
                  child: Padding(
                    padding: EdgeInsets.symmetric(
                      horizontal: ResponsiveHelper.adaptive(
                        phone: 24.w,
                        tablet: 32.w,
                      ),
                    ),
                    child: _PageIndicator(
                      currentPage: currentPage.value,
                      totalPages: totalPages,
                      onArt:
                          !isAuthenticated &&
                          currentPage.value == OnboardingStep.account.index,
                    ),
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

/// Signs in from the account step and enters the app with the players and
/// the country just chosen. The auth listener moves them to the account;
/// a cancelled or failed attempt leaves the reader on the step (false).
Future<bool> signInFromOnboarding(
  BuildContext context, {
  required OnboardingTelemetry journey,
  required Future<AppUser> Function(AuthController auth) signIn,
}) async {
  // The container outlives this widget; see [markOnboardingComplete].
  final container = ProviderScope.containerOf(context, listen: false);
  journey.choose(
    OnboardingPath.accountSignIn,
    selected: container.read(onboardingSelectedFideIdsProvider).length,
  );
  await AttPromptService.instance.ensurePrompted(context);
  try {
    await signIn(container.read(authStateProvider.notifier));
  } on CancelledSignInException {
    return false;
  } catch (e) {
    // A guest's upgrade passes Google's own cancel on.
    if (e is GoogleSignInException &&
        e.code == GoogleSignInExceptionCode.canceled) {
      return false;
    }
    if (kDebugMode) debugPrint('[Onboarding] Sign-in failed: $e');
    if (context.mounted) {
      showAppSnack(
        context,
        userFacingError(e, fallback: 'Could not sign in. Please try again.'),
        tone: AppSnackTone.danger,
      );
    }
    return false;
  }
  if (context.mounted) {
    await markOnboardingComplete(context, journey: journey);
  }
  return true;
}

/// Enters the app without signing in.
///
/// Creates a guest (anonymous) session so everything that needs a user id —
/// favorites, settings, saved analyses, the paywall — keeps working exactly as
/// it does for a signed-in free account. The guest clock started here drives
/// the day-7 prompt and the day-28 requirement in `GuestSessionGateListener`.
Future<void> continueAsGuest(
  BuildContext context, {
  required OnboardingTelemetry journey,
}) async {
  // The container outlives this widget; see [markOnboardingComplete].
  final container = ProviderScope.containerOf(context, listen: false);
  // Mirror the sign-in path: guests must still be attributable. Notifications
  // are asked for once, in the post-favorites step.
  await AttPromptService.instance.ensurePrompted(context);

  var isGuest = false;
  try {
    final user = await container
        .read(authStateProvider.notifier)
        .signInAnonymously();
    isGuest = user.isAnonymous;
  } catch (e) {
    journey.failed(OnboardingFailure.guestSignIn);
    if (kDebugMode) {
      debugPrint('[Onboarding] Guest session failed: $e');
    }
    if (context.mounted) {
      showAppSnack(
        context,
        userFacingError(
          e,
          fallback: 'Could not continue as guest. Please sign in.',
        ),
        tone: AppSnackTone.danger,
      );
    }
    // No session means no user id to hang data off — markOnboardingComplete
    // routes to the auth screen, which is the only honest fallback here.
  }

  // Idempotent: a returning guest keeps their original start date.
  await container.read(guestSessionProvider.notifier).startGuestSession();

  // An exception routes to auth, and a reused session can be signed in.
  if (isGuest) {
    AnalyticsService.instance.trackEventDetached(
      'Onboarding Continued As Guest',
    );
  }

  if (context.mounted) {
    await markOnboardingComplete(context, journey: journey);
  }
}

// ════════════════════════════════════════════════════════════════════════════
// AUTHENTICATED USER STEP - Welcome back for existing users
// ════════════════════════════════════════════════════════════════════════════

class _AuthenticatedUserStep extends HookWidget {
  const _AuthenticatedUserStep({
    required this.user,
    required this.topPadding,
    required this.bottomPadding,
    required this.onContinue,
  });

  final User user;
  final double topPadding;
  final double bottomPadding;
  final VoidCallback onContinue;

  String get _displayName {
    // Try to get display name from user metadata
    final metadata = user.userMetadata;
    if (metadata != null) {
      final name = metadata['full_name'] ?? metadata['name'];
      if (name != null && name.toString().isNotEmpty) {
        return name.toString();
      }
    }
    // Fallback to email prefix
    final email = user.email;
    if (email != null && email.contains('@')) {
      return email.split('@').first;
    }
    return 'Chess Player';
  }

  String? get _avatarUrl {
    final metadata = user.userMetadata;
    if (metadata != null) {
      return metadata['avatar_url']?.toString();
    }
    return null;
  }

  String get _initials {
    final name = _displayName;
    final parts = name.split(' ');
    if (parts.length >= 2) {
      return '${parts[0][0]}${parts[1][0]}'.toUpperCase();
    }
    return name.substring(0, name.length >= 2 ? 2 : 1).toUpperCase();
  }

  @override
  Widget build(BuildContext context) {
    // Tablet-specific constraints
    final horizontalPadding = ResponsiveHelper.adaptive(
      phone: 24.w,
      tablet: 32.w,
    );
    final maxWidth = ResponsiveHelper.isTablet ? 500.0 : double.infinity;

    return Center(
      child: ConstrainedBox(
        constraints: BoxConstraints(maxWidth: maxWidth),
        child: Padding(
          padding: EdgeInsets.fromLTRB(
            horizontalPadding,
            topPadding + 60.h,
            horizontalPadding,
            16.h,
          ),
          child: LayoutBuilder(
            builder: (context, constraints) {
              return SingleChildScrollView(
                physics: const BouncingScrollPhysics(),
                child: ConstrainedBox(
                  constraints: BoxConstraints(minHeight: constraints.maxHeight),
                  child: Column(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      // Top content
                      Column(
                        children: [
                          SizedBox(height: 32.h),

                          // User avatar with glow
                          _UserAvatarVisual(
                                avatarUrl: _avatarUrl,
                                initials: _initials,
                              )
                              .animate()
                              .fadeIn(duration: 600.ms, curve: _gentleSpring)
                              .scale(
                                begin: const Offset(0.8, 0.8),
                                end: const Offset(1, 1),
                                duration: 700.ms,
                                curve: _smoothSpring,
                              ),

                          SizedBox(height: 32.h),

                          // Welcome message
                          Text(
                                'Welcome back,',
                                textAlign: TextAlign.center,
                                style: AppTypography.textMdRegular.copyWith(
                                  color: context.textInk(0.6),
                                ),
                              )
                              .animate(delay: 200.ms)
                              .fadeIn(duration: 500.ms, curve: _smoothSpring),

                          SizedBox(height: 4.h),

                          Text(
                                _displayName,
                                textAlign: TextAlign.center,
                                style: AppTypography.displayXsBold.copyWith(
                                  color: context.colors.textPrimary,
                                  height: 1.2,
                                ),
                              )
                              .animate(delay: 300.ms)
                              .fadeIn(duration: 500.ms, curve: _smoothSpring)
                              .move(
                                begin: const Offset(0, 16),
                                curve: _smoothSpring,
                              ),

                          SizedBox(height: 24.h),

                          // Confirmation text
                          Container(
                                padding: EdgeInsets.symmetric(
                                  horizontal: 20.sp,
                                  vertical: 16.sp,
                                ),
                                decoration: BoxDecoration(
                                  borderRadius: BorderRadius.circular(16.br),
                                  color: kGreenColor.withValues(alpha: 0.08),
                                  border: Border.all(
                                    color: kGreenColor.withValues(alpha: 0.2),
                                  ),
                                ),
                                child: Row(
                                  mainAxisSize: MainAxisSize.min,
                                  children: [
                                    Container(
                                      width: 32.w,
                                      height: 32.h,
                                      decoration: BoxDecoration(
                                        shape: BoxShape.circle,
                                        color: kGreenColor.withValues(
                                          alpha: 0.15,
                                        ),
                                      ),
                                      child: Icon(
                                        Icons.check_rounded,
                                        size: 18.ic,
                                        color: context.colors.successStrong,
                                      ),
                                    ),
                                    SizedBox(width: 12.w),
                                    Flexible(
                                      child: Column(
                                        crossAxisAlignment:
                                            CrossAxisAlignment.start,
                                        children: [
                                          Text(
                                            'Your preferences are saved',
                                            style: AppTypography.textSmMedium
                                                .copyWith(
                                                  color: context
                                                      .colors
                                                      .textPrimary,
                                                ),
                                          ),
                                          Text(
                                            'Synced across all your devices',
                                            style: AppTypography.textXsRegular
                                                .copyWith(
                                                  color: context.textInk(0.5),
                                                ),
                                          ),
                                        ],
                                      ),
                                    ),
                                  ],
                                ),
                              )
                              .animate(delay: 450.ms)
                              .fadeIn(duration: 500.ms, curve: _smoothSpring)
                              .move(
                                begin: const Offset(0, 20),
                                curve: _smoothSpring,
                              ),
                        ],
                      ),

                      // Bottom button
                      Column(
                        children: [
                          SizedBox(height: 24.h),

                          // Continue button
                          OnboardingPrimaryButton(
                                label: 'Continue to Chessever',
                                onTap: onContinue,
                                buttonKey: e2eKey(
                                  E2eIds.onboardingAuthenticatedContinueButton,
                                ),
                              )
                              .animate(delay: 600.ms)
                              .fadeIn(duration: 400.ms, curve: _smoothSpring)
                              .move(
                                begin: const Offset(0, 30),
                                curve: _smoothSpring,
                              ),

                          SizedBox(height: 16.h),

                          // Subtle app branding
                          Row(
                                mainAxisAlignment: MainAxisAlignment.center,
                                children: [
                                  Image.asset(
                                    PngAsset.newAppLogoCircle,
                                    height: 20.h,
                                    width: 20.w,
                                    cacheWidth:
                                        (20 *
                                                MediaQuery.devicePixelRatioOf(
                                                  context,
                                                ))
                                            .toInt(),
                                    cacheHeight:
                                        (20 *
                                                MediaQuery.devicePixelRatioOf(
                                                  context,
                                                ))
                                            .toInt(),
                                  ),
                                  SizedBox(width: 8.w),
                                  Text(
                                    'Your chess journey continues',
                                    style: AppTypography.textXsRegular.copyWith(
                                      color: context.textInk(0.4),
                                    ),
                                  ),
                                ],
                              )
                              .animate(delay: 750.ms)
                              .fadeIn(duration: 400.ms, curve: _smoothSpring),
                        ],
                      ),
                    ],
                  ),
                ),
              );
            },
          ),
        ),
      ),
    );
  }
}

class _UserAvatarVisual extends HookWidget {
  const _UserAvatarVisual({required this.avatarUrl, required this.initials});

  final String? avatarUrl;
  final String initials;

  @override
  Widget build(BuildContext context) {
    final pulseController = useAnimationController(
      duration: const Duration(milliseconds: 2500),
    )..repeat(reverse: true);

    final pulseAnimation = useAnimation(
      CurvedAnimation(parent: pulseController, curve: Curves.easeInOut),
    );

    return SizedBox(
      height: 160.h,
      width: 160.w,
      child: Stack(
        alignment: Alignment.center,
        children: [
          // Outer glow ring
          Transform.scale(
            scale: 1.0 + pulseAnimation * 0.06,
            child: Container(
              width: 150.w,
              height: 150.h,
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                gradient: context.isLightTheme
                    ? null
                    : RadialGradient(
                        colors: [
                          kGreenColor.withValues(alpha: 0.18),
                          kGreenColor.withValues(alpha: 0.0),
                        ],
                      ),
              ),
            ),
          ),

          // Middle ring
          Container(
            width: 130.w,
            height: 130.h,
            decoration: BoxDecoration(
              shape: BoxShape.circle,
              border: Border.all(
                color: kGreenColor.withValues(alpha: 0.15),
                width: 1,
              ),
            ),
          ),

          // Avatar container
          Container(
            width: 110.w,
            height: 110.h,
            decoration: BoxDecoration(
              shape: BoxShape.circle,
              color: context.colors.surface.withValues(alpha: 0.9),
              border: Border.all(
                color: kGreenColor.withValues(alpha: 0.4),
                width: 2.5,
              ),
              boxShadow: context.isLightTheme
                  ? null
                  : [
                      BoxShadow(
                        color: kGreenColor.withValues(alpha: 0.2),
                        blurRadius: 30,
                        spreadRadius: 5,
                      ),
                    ],
            ),
            child: ClipOval(
              child: avatarUrl != null
                  ? Image.network(
                      avatarUrl!,
                      fit: BoxFit.cover,
                      cacheWidth: (110 * MediaQuery.devicePixelRatioOf(context))
                          .toInt(),
                      cacheHeight:
                          (110 * MediaQuery.devicePixelRatioOf(context))
                              .toInt(),
                      errorBuilder: (_, __, ___) => _buildInitials(context),
                    )
                  : _buildInitials(context),
            ),
          ),

          // Verified badge
          Positioned(
            bottom: 20.h,
            right: 20.w,
            child: Container(
              width: 32.w,
              height: 32.h,
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                color: kGreenColor,
                border: Border.all(color: context.colors.background, width: 3),
                boxShadow: context.isLightTheme
                    ? null
                    : [
                        BoxShadow(
                          color: kGreenColor.withValues(alpha: 0.4),
                          blurRadius: 8,
                        ),
                      ],
              ),
              child: Icon(
                Icons.check_rounded,
                size: 18.ic,
                color: context.colors.textPrimary,
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildInitials(BuildContext context) {
    return Center(
      child: Text(
        initials,
        style: AppTypography.displaySmBold.copyWith(
          color: context.colors.textPrimary,
          letterSpacing: 2,
        ),
      ),
    );
  }
}

// ════════════════════════════════════════════════════════════════════════════
// AMBIENT BACKGROUND GLOW
// ════════════════════════════════════════════════════════════════════════════

// ignore: unused_element
class _AmbientGlow extends HookWidget {
  const _AmbientGlow();

  @override
  Widget build(BuildContext context) {
    final controller = useAnimationController(
      duration: const Duration(seconds: 8),
    )..repeat(reverse: true);

    final animation = useAnimation(
      CurvedAnimation(parent: controller, curve: Curves.easeInOut),
    );

    return CustomPaint(
      painter: _AmbientGlowPainter(animation),
      size: Size.infinite,
    );
  }
}

class _AmbientGlowPainter extends CustomPainter {
  _AmbientGlowPainter(this.animation);
  final double animation;

  @override
  void paint(Canvas canvas, Size size) {
    // Primary glow - subtle movement
    final paint1 = Paint()
      ..color = kPrimaryColor.withValues(alpha: 0.08 + (animation * 0.04))
      ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 120);

    canvas.drawCircle(
      Offset(
        size.width * (0.3 + animation * 0.1),
        size.height * (0.25 + animation * 0.05),
      ),
      size.width * 0.4,
      paint1,
    );

    // Secondary glow
    final paint2 = Paint()
      ..color = const Color(
        0xFF08647F,
      ).withValues(alpha: 0.06 + (animation * 0.03))
      ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 100);

    canvas.drawCircle(
      Offset(
        size.width * (0.7 - animation * 0.1),
        size.height * (0.7 - animation * 0.05),
      ),
      size.width * 0.35,
      paint2,
    );
  }

  @override
  bool shouldRepaint(covariant _AmbientGlowPainter oldDelegate) =>
      oldDelegate.animation != animation;
}

// ════════════════════════════════════════════════════════════════════════════
// FLOATING PARTICLES
// ════════════════════════════════════════════════════════════════════════════

// ignore: unused_element
class _FloatingParticles extends HookWidget {
  const _FloatingParticles();

  @override
  Widget build(BuildContext context) {
    final controller = useAnimationController(
      duration: const Duration(seconds: 20),
    )..repeat();

    final animation = useAnimation(controller);

    return CustomPaint(
      // Paper: white motes vanish, so they drift as faint ink instead.
      painter: _ParticlePainter(
        animation,
        base: context.isLightTheme
            ? context.colors.textPrimary.withValues(alpha: 0.5)
            : Colors.white,
      ),
      size: Size.infinite,
    );
  }
}

class _ParticlePainter extends CustomPainter {
  _ParticlePainter(this.animation, {this.base = Colors.white});
  final double animation;

  /// Mote colour; its own alpha scales each particle's opacity.
  final Color base;

  static final List<_Particle> particles = List.generate(
    12,
    (i) => _Particle(
      x: (i * 0.083) + 0.05,
      y: (i % 3) * 0.3 + 0.1,
      size: 2.0 + (i % 3) * 1.5,
      speed: 0.3 + (i % 4) * 0.15,
      opacity: 0.15 + (i % 3) * 0.1,
    ),
  );

  @override
  void paint(Canvas canvas, Size size) {
    for (final particle in particles) {
      final y = ((particle.y + animation * particle.speed) % 1.2) - 0.1;
      final x =
          particle.x +
          math.sin(animation * 2 * math.pi + particle.x * 10) * 0.02;

      final paint = Paint()
        ..color = base.withValues(
          alpha: base.a * particle.opacity * (1 - y.abs() * 0.5),
        );

      canvas.drawCircle(
        Offset(x * size.width, y * size.height),
        particle.size,
        paint,
      );
    }
  }

  @override
  bool shouldRepaint(covariant _ParticlePainter oldDelegate) =>
      oldDelegate.animation != animation || oldDelegate.base != base;
}

class _Particle {
  const _Particle({
    required this.x,
    required this.y,
    required this.size,
    required this.speed,
    required this.opacity,
  });

  final double x, y, size, speed, opacity;
}

// ════════════════════════════════════════════════════════════════════════════
// PAGE INDICATOR
// ════════════════════════════════════════════════════════════════════════════

class _PageIndicator extends StatelessWidget {
  const _PageIndicator({
    required this.currentPage,
    required this.totalPages,
    this.onArt = false,
  });

  final int currentPage;
  final int totalPages;

  /// Over the account step's scene, which is dark in both themes.
  final bool onArt;

  @override
  Widget build(BuildContext context) {
    return Row(
      children: List.generate(totalPages, (index) {
        final isActive = index <= currentPage;
        return Expanded(
          child: AnimatedContainer(
            duration: const Duration(milliseconds: 400),
            curve: _smoothSpring,
            margin: EdgeInsets.symmetric(horizontal: 3.w),
            height: 4.h,
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(2.br),
              color: onArt
                  ? PremiumInk.accent
                  : isActive
                  ? context.colors.accentText
                  : context.colors.textPrimary.withValues(alpha: 0.12),
            ),
          ),
        );
      }),
    );
  }
}

// ════════════════════════════════════════════════════════════════════════════
// WELCOME STEP - Hero visual with minimal text
// ════════════════════════════════════════════════════════════════════════════

class _WelcomeStep extends HookWidget {
  const _WelcomeStep({
    required this.onNext,
    required this.onSignIn,
    required this.topPadding,
    required this.bottomPadding,
  });

  final VoidCallback onNext;
  final VoidCallback onSignIn;
  final double topPadding;
  final double bottomPadding;

  @override
  Widget build(BuildContext context) {
    // Tablet-specific constraints
    final horizontalPadding = ResponsiveHelper.adaptive(
      phone: 24.w,
      tablet: 32.w,
    );
    final maxWidth = ResponsiveHelper.isTablet ? 500.0 : double.infinity;

    return Center(
      child: ConstrainedBox(
        constraints: BoxConstraints(maxWidth: maxWidth),
        child: OnboardingScrollBody(
          child: Padding(
            padding: EdgeInsets.fromLTRB(
              horizontalPadding,
              topPadding + 60.h,
              horizontalPadding,
              bottomPadding + 16.h,
            ),
            child: Column(
              children: [
                const Spacer(flex: 1),

                // App logo
                Image.asset(
                  PngAsset.newAppLogoCircle,
                  height: 120.h,
                  width: 120.w,
                  cacheWidth: (120 * MediaQuery.devicePixelRatioOf(context))
                      .toInt(),
                  cacheHeight: (120 * MediaQuery.devicePixelRatioOf(context))
                      .toInt(),
                ).animate().scale(
                  begin: const Offset(0.8, 0.8),
                  end: const Offset(1, 1),
                  duration: 800.ms,
                  curve: _smoothSpring,
                ),

                SizedBox(height: 48.h),

                // Tagline - "Follow Chess Better."
                RichText(
                      textAlign: TextAlign.center,
                      text: TextSpan(
                        style: AppTypography.displayXsBold.copyWith(
                          color: context.colors.textPrimary,
                          height: 1.2,
                        ),
                        children: [
                          const TextSpan(text: 'Follow Chess '),
                          TextSpan(
                            text: 'Better.',
                            style: AppTypography.displayXsBold.copyWith(
                              color: context.colors.textPrimary,
                              fontWeight: FontWeight.w800,
                            ),
                          ),
                        ],
                      ),
                    )
                    .animate(delay: 300.ms)
                    .move(begin: const Offset(0, 20), curve: _smoothSpring),

                SizedBox(height: 12.h),

                Text(
                  'Follow players, Track Events, Analyze games',
                  textAlign: TextAlign.center,
                  style: AppTypography.textSmRegular.copyWith(
                    color: context.textInk(0.6),
                    letterSpacing: 0.3,
                  ),
                ).animate(delay: 450.ms),

                const Spacer(flex: 2),

                // CTA Button
                OnboardingPrimaryButton(label: 'Get Started', onTap: onNext)
                    .animate(delay: 600.ms)
                    .move(begin: const Offset(0, 30), curve: _smoothSpring),

                SizedBox(height: 16.h),

                // Sign in link for returning users
                GestureDetector(
                  onTap: onSignIn,
                  child: Text(
                    'I already have an account',
                    style: AppTypography.textSmMedium.copyWith(
                      color: context.colors.accentText,
                    ),
                  ),
                ).animate(delay: 700.ms),

                SizedBox(height: 8.h),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

// ════════════════════════════════════════════════════════════════════════════
// COUNTRY STEP - Visual flag selection
// ════════════════════════════════════════════════════════════════════════════

class _CountryStep extends HookConsumerWidget {
  const _CountryStep({
    required this.countryState,
    required this.onNext,
    required this.onRetry,
    required this.topPadding,
    required this.bottomPadding,
  });

  final AsyncValue<Country> countryState;
  final VoidCallback onNext;
  final VoidCallback onRetry;
  final double topPadding;
  final double bottomPadding;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    // Tablet-specific constraints
    final horizontalPadding = ResponsiveHelper.adaptive(
      phone: 24.w,
      tablet: 32.w,
    );
    final maxWidth = ResponsiveHelper.isTablet ? 500.0 : double.infinity;

    return Center(
      child: ConstrainedBox(
        constraints: BoxConstraints(maxWidth: maxWidth),
        child: OnboardingScrollBody(
          child: Padding(
            padding: EdgeInsets.fromLTRB(
              horizontalPadding,
              topPadding + 60.h,
              horizontalPadding,
              bottomPadding + 16.h,
            ),
            child: Column(
              children: [
                const Spacer(flex: 1),

                // Globe visual with flag
                _GlobeVisual(countryState: countryState).animate().scale(
                  begin: const Offset(0.85, 0.85),
                  end: const Offset(1, 1),
                  duration: 700.ms,
                  curve: _smoothSpring,
                ),

                SizedBox(height: 40.h),

                // Title
                Text(
                      'Where are you from?',
                      textAlign: TextAlign.center,
                      style: AppTypography.displayXsBold.copyWith(
                        color: context.colors.textPrimary,
                      ),
                    )
                    .animate(delay: 200.ms)
                    .move(begin: const Offset(0, 16), curve: _smoothSpring),

                SizedBox(height: 8.h),

                Text(
                  'We\'ll show you players from your region',
                  textAlign: TextAlign.center,
                  style: AppTypography.textSmRegular.copyWith(
                    color: context.textInk(0.6),
                  ),
                ).animate(delay: 300.ms),

                SizedBox(height: 32.h),

                // Country selector card
                _CountryCard(
                      countryState: countryState,
                      onRetry: onRetry,
                      ref: ref,
                    )
                    .animate(delay: 400.ms)
                    .move(begin: const Offset(0, 20), curve: _smoothSpring),

                const Spacer(flex: 2),

                // CTA Button
                OnboardingPrimaryButton(
                      label: 'Continue',
                      onTap: countryState.isLoading ? null : onNext,
                      isLoading: countryState.isLoading,
                    )
                    .animate(delay: 550.ms)
                    .move(begin: const Offset(0, 30), curve: _smoothSpring),

                SizedBox(height: 8.h),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _GlobeVisual extends StatelessWidget {
  const _GlobeVisual({required this.countryState});

  final AsyncValue<Country> countryState;

  @override
  Widget build(BuildContext context) {
    return Container(
      width: 100.w,
      height: 100.h,
      decoration: BoxDecoration(
        shape: BoxShape.circle,
        color: context.colors.surface,
      ),
      child: countryState.when(
        loading: () => Center(
          child: SizedBox(
            width: 24.sp,
            height: 24.sp,
            child: CircularProgressIndicator(
              strokeWidth: 2,
              color: context.textInk(0.6),
            ),
          ),
        ),
        error: (_, __) =>
            Icon(Icons.public, size: 48.ic, color: context.textInk(0.5)),
        data: (country) => Center(
          child: Text(country.flagEmoji, style: TextStyle(fontSize: 48.f)),
        ),
      ),
    );
  }
}

class _CountryCard extends StatelessWidget {
  const _CountryCard({
    required this.countryState,
    required this.onRetry,
    required this.ref,
  });

  final AsyncValue<Country> countryState;
  final VoidCallback onRetry;
  final WidgetRef ref;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: EdgeInsets.all(16.sp),
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(12.br),
        color: context.colors.surface,
      ),
      child: countryState.when(
        loading: () => Row(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            SizedBox(
              width: 18.sp,
              height: 18.sp,
              child: CircularProgressIndicator(
                strokeWidth: 2,
                color: context.textInk(0.5),
              ),
            ),
            SizedBox(width: 12.w),
            Text(
              'Finding your location...',
              style: AppTypography.textSmMedium.copyWith(
                color: context.textInk(0.6),
              ),
            ),
          ],
        ),
        error: (_, __) => Row(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Text(
              'Couldn\'t detect location',
              style: AppTypography.textSmMedium.copyWith(
                color: context.textInk(0.6),
              ),
            ),
            SizedBox(width: 12.w),
            GestureDetector(
              onTap: onRetry,
              child: Text(
                'Retry',
                style: AppTypography.textSmMedium.copyWith(
                  color: context.colors.accentText,
                ),
              ),
            ),
          ],
        ),
        data: (country) => CountryDropdown(
          selectedCountryCode: country.countryCode,
          onChanged: (Country newCountry) {
            ref
                .read(countryDropdownProvider.notifier)
                .selectCountry(newCountry.countryCode);
          },
          requireAuthToChange: false,
        ),
      ),
    );
  }
}

// ════════════════════════════════════════════════════════════════════════════
// PRIMARY BUTTON
// ════════════════════════════════════════════════════════════════════════════
