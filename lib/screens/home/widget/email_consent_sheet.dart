import 'dart:async';

import 'package:chessever2/e2e/e2e_config.dart';
import 'package:chessever2/providers/email_choice_provider.dart';
import 'package:chessever2/screens/home/widget/bottom_nav_bar.dart';
import 'package:chessever2/screens/onboarding/email_choice_step.dart';
import 'package:chessever2/screens/onboarding/widgets/scene_step.dart';
import 'package:chessever2/services/deep_link_service.dart';
import 'package:chessever2/services/email_consent_prompt.dart';
import 'package:chessever2/services/in_app_messaging/picture.dart';
import 'package:chessever2/services/in_app_messaging/surface.dart';
import 'package:chessever2/services/launch_prompts.dart';
import 'package:chessever2/utils/adaptive_window.dart';
import 'package:chessever2/widgets/app_snack.dart';
import 'package:chessever2/widgets/paywall/premium_showcase.dart';
import 'package:chessever2/widgets/phone_update_route_observer.dart';
import 'package:flutter/material.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';

/// Watches Home for a calm moment to offer the emails at: the reader is back
/// from an event or a player, or back on the Home tab. Never on arrival.
class EmailConsentMoments {
  EmailConsentMoments(this._context, this._ref);

  final BuildContext _context;
  final WidgetRef _ref;

  /// Since Home first opened in this launch.
  static final _sinceLaunch = Stopwatch();

  static const _home = PhoneUpdateRouteObserver.homeRoute;

  /// The pages that show what the emails are about ([InAppMessageRoutes.screen]).
  static const _chessPages = {
    'tournament',
    'smart-event',
    'player',
    'scorecard',
    'events',
    'favorites',
  };

  /// The way back to Home has to finish first.
  static const _settle = Duration(milliseconds: 700);

  bool _visited = false;
  Timer? _timer;

  void start() {
    if (E2eConfig.suppressInterruptivePrompts) return;
    _sinceLaunch.start();
    inAppMessageRoutes.changes.addListener(_routeChanged);
  }

  void dispose() {
    inAppMessageRoutes.changes.removeListener(_routeChanged);
    _timer?.cancel();
  }

  void _routeChanged() {
    final routes = inAppMessageRoutes;
    if (routes.page?.settings.name != _home) {
      _visited = _visited || _chessPages.contains(routes.screen);
    } else if (_visited && routes.isPageCurrent) {
      _visited = false;
      _consider(EmailPromptTrigger.routeReturn);
    }
  }

  /// The reader tapped their way back to the Home tab.
  void returnedToHomeTab() => _consider(EmailPromptTrigger.tabReturn);

  void _consider(EmailPromptTrigger trigger) {
    if (E2eConfig.suppressInterruptivePrompts ||
        _sinceLaunch.elapsed < trigger.afterLaunch ||
        LaunchPrompts.any ||
        !_context.mounted ||
        !emailConsentPrompt.mayOffer) {
      return;
    }
    final section = _ref.read(selectedBottomNavBarItemProvider);
    _timer?.cancel();
    _timer = Timer(_settle, () => unawaited(_offer(trigger, section)));
  }

  Future<void> _offer(EmailPromptTrigger trigger, BottomNavBarItem section) =>
      emailConsentPrompt.offer(
        trigger,
        calm: () => _isCalm(section),
        show: () {
          LaunchPrompts.shown(LaunchPrompt.email);
          return showEmailConsent(_context);
        },
        onSaved: (yes) {
          if (!_context.mounted) return;
          _ref.invalidate(emailTopicsProvider);
          if (!yes || ModalRoute.of(_context)?.isCurrent != true) return;
          showAppSnack(
            _context,
            'You are in. You can adjust email topics anytime in Settings.',
            tone: AppSnackTone.success,
          );
        },
      );

  /// Home is in view with nothing over it, on the section the reader came
  /// back to, and nothing else has asked them anything in this launch.
  bool _isCalm(BottomNavBarItem section) {
    if (!_context.mounted) return false;
    final routes = inAppMessageRoutes;
    final links = DeepLinkService.instance;
    return WidgetsBinding.instance.lifecycleState ==
            AppLifecycleState.resumed &&
        ModalRoute.of(_context)?.isCurrent == true &&
        routes.isPageCurrent &&
        routes.page?.settings.name == _home &&
        View.of(_context).viewInsets.bottom == 0 &&
        !links.hadDestination &&
        !links.mayBeOpening &&
        !routes.hadSignIn &&
        !FullScreenAds.opened &&
        !LaunchPrompts.any &&
        // A chat or a clip playing is no pause.
        PhoneUpdateRouteObserver.homeSectionSafe.value &&
        _ref.read(selectedBottomNavBarItemProvider) == section;
  }
}

/// True for yes, false for no, null when it was closed without an answer.
Future<bool?> showEmailConsent(BuildContext context) =>
    Navigator.of(context, rootNavigator: true).push<bool>(
      MaterialPageRoute(
        fullscreenDialog: true,
        builder: (_) => const EmailConsentScreen(),
      ),
    );

/// Onboarding's email step on its own, with a way out that is no answer.
class EmailConsentScreen extends StatelessWidget {
  const EmailConsentScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final padding = MediaQuery.paddingOf(context);
    // Once: a second tap while this leaves would close Home under it.
    void close([bool? yes]) {
      if (!context.mounted || ModalRoute.of(context)?.isCurrent != true) return;
      Navigator.of(context).pop(yes);
    }

    return WindowScene(
      scene: const OnboardingSceneArt(PremiumArt.dusk),
      child: Scaffold(
        backgroundColor: PremiumArt.dusk.tint,
        body: Stack(
          children: [
            Positioned.fill(
              child: EmailChoiceStep(
                topPadding: padding.top,
                bottomPadding: padding.bottom,
                showStepBar: false,
                onAnswer: (yes) async => close(yes),
              ),
            ),
            Positioned(
              top: padding.top,
              right: 12,
              child: IconButton(
                onPressed: close,
                style: IconButton.styleFrom(
                  // 40 to see, 48 to tap.
                  fixedSize: const Size.square(40),
                  tapTargetSize: MaterialTapTargetSize.padded,
                  visualDensity: VisualDensity.standard,
                  backgroundColor: PremiumArt.dusk.tint.withValues(alpha: .35),
                  foregroundColor: PremiumInk.primary,
                ),
                icon: const Icon(
                  Icons.close_rounded,
                  size: 22,
                  semanticLabel: 'Close',
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
