import 'dart:async';

import 'package:chessever2/e2e/e2e_config.dart';
import 'package:chessever2/providers/email_choice_provider.dart';
import 'package:chessever2/screens/home/widget/bottom_nav_bar.dart';
import 'package:chessever2/services/deep_link_service.dart';
import 'package:chessever2/services/email_consent_prompt.dart';
import 'package:chessever2/services/in_app_messaging/picture.dart';
import 'package:chessever2/services/in_app_messaging/surface.dart';
import 'package:chessever2/services/launch_prompts.dart';
import 'package:chessever2/theme/app_colors.dart';
import 'package:chessever2/utils/app_typography.dart';
import 'package:chessever2/utils/responsive_helper.dart';
import 'package:chessever2/widgets/app_snack.dart';
import 'package:chessever2/widgets/even_lines.dart';
import 'package:chessever2/widgets/phone_update_route_observer.dart';
import 'package:chessever2/widgets/smooth_bottom_sheet.dart';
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
          return showEmailConsentSheet(_context);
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
Future<bool?> showEmailConsentSheet(BuildContext context) =>
    showSmoothBottomSheet<bool>(
      context: context,
      builder: (_) => const EmailConsentSheet(),
    );

/// What would come by email, and two answers of one size.
class EmailConsentSheet extends StatelessWidget {
  const EmailConsentSheet({super.key});

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    void answer(bool yes) => Navigator.of(context).pop(yes);
    return SingleChildScrollView(
      child: Center(
        heightFactor: 1,
        child: ConstrainedBox(
          // A phone on its side is wider than words should run.
          constraints: const BoxConstraints(maxWidth: 500),
          child: Padding(
            padding: EdgeInsets.fromLTRB(24.sp, 10.sp, 24.sp, 14.sp),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Semantics(
                  header: true,
                  child: Text(
                    'Get your chess week by email',
                    style: AppTypography.textXlBold.copyWith(
                      color: colors.textPrimary,
                    ),
                  ),
                ),
                SizedBox(height: 4.sp),
                Align(
                  alignment: Alignment.centerLeft,
                  child: EvenLines(
                    TextSpan(
                      text: 'We keep it quiet and worth opening:',
                      style: AppTypography.textMdRegular.copyWith(
                        color: context.textInk(.72),
                      ),
                    ),
                  ),
                ),
                SizedBox(height: 16.sp),
                const _Topic(
                  'Sunday recap:',
                  'how your favorite players did that week',
                ),
                SizedBox(height: 10.sp),
                const _Topic(
                  'ChessEver updates:',
                  'major events, new features, and Premium perks',
                ),
                SizedBox(height: 22.sp),
                _Answer(
                  label: 'Yes, send them',
                  filled: true,
                  onTap: () => answer(true),
                ),
                SizedBox(height: 10.sp),
                _Answer(label: 'No thanks', onTap: () => answer(false)),
                SizedBox(height: 14.sp),
                Center(
                  child: EvenLines(
                    TextSpan(
                      text:
                          'Change or stop anytime in Settings, or from any email.',
                      style: AppTypography.textXsRegular.copyWith(
                        color: context.textInk(.72),
                      ),
                    ),
                    align: TextAlign.center,
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _Topic extends StatelessWidget {
  const _Topic(this.what, this.rest);

  final String what;
  final String rest;

  @override
  Widget build(BuildContext context) {
    final style = AppTypography.textMdRegular.copyWith(
      color: context.colors.textPrimary,
    );
    // The mark stands on the first line's middle, whatever the text size.
    final line = MediaQuery.textScalerOf(context).scale(style.fontSize!);
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        SizedBox(
          height: line * style.height!,
          child: Icon(
            Icons.check_rounded,
            size: line * 1.25,
            color: context.colors.accentText,
          ),
        ),
        SizedBox(width: 10.sp),
        Expanded(
          child: Align(
            alignment: Alignment.centerLeft,
            child: EvenLines(
              TextSpan(
                text: '$what ',
                style: AppTypography.textMdBold.copyWith(
                  color: context.colors.textPrimary,
                ),
                children: [TextSpan(text: rest, style: style)],
              ),
            ),
          ),
        ),
      ],
    );
  }
}

/// Yes and no differ in fill alone: one size, one shape, one weight.
class _Answer extends StatelessWidget {
  const _Answer({
    required this.label,
    required this.onTap,
    this.filled = false,
  });

  final String label;
  final VoidCallback onTap;
  final bool filled;

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final ink = filled ? colors.inkOnAccent : colors.textPrimary;
    return FilledButton(
      onPressed: onTap,
      style: FilledButton.styleFrom(
        minimumSize: const Size.fromHeight(52),
        padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 8),
        elevation: 0,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(14.br),
        ),
        backgroundColor: filled ? colors.brand : Colors.transparent,
        foregroundColor: ink,
        side: BorderSide(
          color: filled
              ? colors.brand
              : colors.textPrimary.withValues(alpha: .5),
          width: 1.5,
        ),
      ),
      child: Text(
        label,
        textAlign: TextAlign.center,
        style: AppTypography.textMdBold.copyWith(color: ink),
      ),
    );
  }
}
