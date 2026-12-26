import 'dart:async';

import 'package:app_settings/app_settings.dart';
import 'package:chessever2/services/review_prompt_service.dart';
import 'package:chessever2/utils/haptic_feedback_service.dart';
import 'package:chessever2/widgets/glass_dialog_route.dart';
import 'package:chessever2/screens/onboarding/widgets/scene_step.dart';
import 'package:chessever2/widgets/paywall/paywall_picture.dart';
import 'package:chessever2/widgets/paywall/premium_showcase.dart';
import 'package:chessever2/widgets/paywall/subscription_notice.dart'
    show TapOnce;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:url_launcher/url_launcher.dart';

/// Welcomes a new subscriber with two places to start. Call it after a
/// confirmed purchase or restore; it completes when the reader moves on, so
/// whatever they tapped before the paywall resumes then.
/// Pass [managementUrl] to send "Manage subscription" to the store's page.
Future<void> showPremiumCelebration(
  BuildContext context, {
  String? managementUrl,
}) async {
  await showGlassDialog<void>(
    context: context,
    barrierDismissible: false,
    useSafeArea: false,
    scaleIn: false,
    scrim: PremiumArt.dawn.tint,
    builder: (context) => PremiumWelcome(managementUrl: managementUrl),
  );

  if (context.mounted) {
    unawaited(
      ReviewPromptService.instance.maybePrompt(
        context: context,
        trigger: ReviewPromptTrigger.premium,
        skipSurveyForHighRating: true,
      ),
    );
  }
}

@visibleForTesting
class PremiumWelcome extends StatelessWidget {
  const PremiumWelcome({super.key, this.managementUrl});

  final String? managementUrl;

  Future<void> _manage() async {
    HapticFeedbackService.buttonPress();
    final uri = Uri.tryParse(managementUrl ?? '');
    if (uri != null && uri.hasScheme && await canLaunchUrl(uri)) {
      await launchUrl(uri, mode: LaunchMode.externalApplication);
      return;
    }
    await AppSettings.openAppSettings(type: AppSettingsType.subscriptions);
  }

  @override
  Widget build(BuildContext context) {
    final padding = MediaQuery.paddingOf(context);
    return AnnotatedRegion<SystemUiOverlayStyle>(
      value: SystemUiOverlayStyle.light,
      child: Material(
        color: PremiumArt.dawn.tint,
        child: LayoutBuilder(
          builder: (context, box) => Stack(
            children: [
              const Positioned.fill(
                child: PremiumArtBackdrop(
                  PremiumArt.dawn,
                  fadeFrom: .3,
                  fadeTo: .52,
                ),
              ),
              Positioned.fill(
                child: SingleChildScrollView(
                  child: PictureOverWords(
                    height: box.maxHeight,
                    top: padding.top + 24,
                    children: [
                      LayoutBuilder(
                        builder: (context, room) => PaywallPicture(
                          PaywallSubject.promotion,
                          room: room.biggest,
                        ),
                      ),
                      Center(
                        heightFactor: 1,
                        child: ConstrainedBox(
                          constraints: const BoxConstraints(maxWidth: 500),
                          child: Padding(
                            padding: EdgeInsets.fromLTRB(
                              16,
                              8,
                              16,
                              padding.bottom > 0 ? padding.bottom : 10,
                            ),
                            child: Column(
                              children: [
                                const PremiumHeadline(
                                  'You’ve been',
                                  'promoted.',
                                  size: 56,
                                ),
                                const SizedBox(height: 12),
                                ConstrainedBox(
                                  constraints: const BoxConstraints(
                                    maxWidth: 310,
                                  ),
                                  child: Text(
                                    'Premium is active on every device you sign '
                                    'in to. Two good places to start:',
                                    textAlign: TextAlign.center,
                                    style: PremiumInk.text(
                                      15,
                                      height: 1.4,
                                      color: PremiumInk.secondary,
                                    ),
                                  ),
                                ),
                                const SizedBox(height: 20),
                                _panel(context),
                              ],
                            ),
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _panel(BuildContext context) => DecoratedBox(
    decoration: BoxDecoration(
      color: PremiumInk.panel,
      borderRadius: BorderRadius.circular(28),
      border: Border.all(color: PremiumInk.panelEdge),
    ),
    child: Padding(
      padding: const EdgeInsets.fromLTRB(14, 14, 14, 4),
      child: Column(
        children: [
          const _FirstStep(
            icon: Icons.favorite_border_rounded,
            title: 'Follow more players',
            detail: 'Add them from any player profile.',
          ),
          const SizedBox(height: 8),
          const _FirstStep(
            icon: Icons.history_rounded,
            title: 'Replay a finished event',
            detail: 'Open Past and pick any game.',
          ),
          const SizedBox(height: 14),
          PremiumButton(
            label: 'Start exploring',
            onTap: () {
              HapticFeedbackService.buttonPress();
              Navigator.of(context).pop();
            },
          ),
          TapOnce(
            onTap: _manage,
            builder: (context, tap) => PremiumTextLink(
              'Manage subscription',
              weight: FontWeight.w500,
              color: PremiumInk.muted,
              onTap: tap,
            ),
          ),
        ],
      ),
    ),
  );
}

class _FirstStep extends StatelessWidget {
  const _FirstStep({
    required this.icon,
    required this.title,
    required this.detail,
  });

  final IconData icon;
  final String title;
  final String detail;

  @override
  Widget build(BuildContext context) => MergeSemantics(
    child: DecoratedBox(
      decoration: BoxDecoration(
        color: const Color(0x12FFFFFF),
        borderRadius: BorderRadius.circular(18),
      ),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 11),
        child: Row(
          spacing: 14,
          children: [
            DecoratedBox(
              decoration: const BoxDecoration(
                color: Color(0xFF0F3444),
                shape: BoxShape.circle,
              ),
              child: SizedBox.square(
                dimension: 40,
                child: Icon(icon, size: 21, color: const Color(0xFF5FD8F9)),
              ),
            ),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    title,
                    style: PremiumInk.text(
                      15,
                      height: 1.33,
                      weight: FontWeight.w600,
                    ),
                  ),
                  Text(
                    detail,
                    style: PremiumInk.text(
                      13.5,
                      height: 1.4,
                      color: PremiumInk.muted,
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    ),
  );
}
