import 'dart:io' show Platform;

import 'package:chessever2/e2e/e2e_ids.dart';
import 'package:chessever2/screens/onboarding/notification_permission_step.dart';
import 'package:chessever2/utils/responsive_helper.dart';
import 'package:chessever2/utils/svg_asset.dart';
import 'package:chessever2/widgets/federation_flag.dart';
import 'package:chessever2/widgets/paywall/premium_showcase.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_svg/flutter_svg.dart';

/// Onboarding's last step for a reader without an account: the players and
/// the country they just chose, and the buttons that keep them.
class OnboardingAccountStep extends StatefulWidget {
  const OnboardingAccountStep({
    super.key,
    required this.players,
    required this.selectedCount,
    required this.countryCode,
    required this.topPadding,
    required this.bottomPadding,
    required this.onGoogle,
    required this.onApple,
    required this.onHaveAccount,
    required this.onNotNow,
    this.showApple,
  });

  /// The chosen players whose names are known; [selectedCount] counts all.
  final List<NotificationStepPlayer> players;
  final int selectedCount;
  final String? countryCode;
  final double topPadding;
  final double bottomPadding;

  /// Sign in here. They complete when the attempt is over, however it went.
  final Future<void> Function() onGoogle;
  final Future<void> Function() onApple;
  final VoidCallback onHaveAccount;

  /// Enters the app as a guest. Guests get the same free account as everyone
  /// else; we ask again on day 7 and require an account on day 28.
  final VoidCallback onNotNow;

  /// Sign in with Apple exists on iOS only; tests may decide.
  final bool? showApple;

  @override
  State<OnboardingAccountStep> createState() => _OnboardingAccountStepState();
}

class _OnboardingAccountStepState extends State<OnboardingAccountStep> {
  bool _signingIn = false;

  Future<void> _signIn(Future<void> Function() attempt) async {
    if (_signingIn) return;
    HapticFeedback.mediumImpact();
    setState(() => _signingIn = true);
    try {
      await attempt();
    } finally {
      if (mounted) setState(() => _signingIn = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final picked = widget.selectedCount > 0;
    return AnnotatedRegion<SystemUiOverlayStyle>(
      value: SystemUiOverlayStyle.light,
      child: LayoutBuilder(
        builder: (context, box) {
          // Names float over the kings only where the art is in full view.
          final roomy =
              box.maxHeight >= 780 &&
              box.maxWidth < 500 &&
              MediaQuery.textScalerOf(context).scale(10) < 11.5;
          return Stack(
            children: [
              Positioned.fill(
                child: PremiumArtBackdrop(
                  PremiumArt.lineup,
                  fadeFrom: roomy ? .38 : .2,
                  fadeTo: roomy ? .6 : .42,
                ),
              ),
              if (roomy) ..._names(box),
              Positioned.fill(
                child: Center(
                  child: ConstrainedBox(
                    constraints: BoxConstraints(
                      maxWidth: ResponsiveHelper.isTablet
                          ? 500
                          : double.infinity,
                    ),
                    // Rests on the bottom edge, and scrolls when a short window
                    // or larger text needs more.
                    child: SingleChildScrollView(
                      child: ConstrainedBox(
                        constraints: BoxConstraints(minHeight: box.maxHeight),
                        child: Padding(
                          padding: EdgeInsets.fromLTRB(
                            20,
                            widget.topPadding + 56,
                            20,
                            widget.bottomPadding + 4,
                          ),
                          child: Column(
                            mainAxisAlignment: MainAxisAlignment.end,
                            children: [
                              PremiumHeadline(
                                picked ? 'Your lineup' : 'Your chess',
                                picked ? 'is ready.' : 'on every device.',
                                size: picked ? 56 : 50,
                              ),
                              const SizedBox(height: 10),
                              ConstrainedBox(
                                constraints: const BoxConstraints(
                                  maxWidth: 320,
                                ),
                                child: Text(
                                  picked
                                      ? 'Sign up free to keep your players and '
                                            'get notified when they play.'
                                      : 'Sign up free to follow players and get '
                                            'notified when they play.',
                                  textAlign: TextAlign.center,
                                  style: PremiumInk.text(
                                    16,
                                    height: 1.44,
                                    color: const Color(0xFFE3EEF4),
                                  ),
                                ),
                              ),
                              const SizedBox(height: 20),
                              _kept(picked),
                              const SizedBox(height: 20),
                              AbsorbPointer(
                                absorbing: _signingIn,
                                child: AnimatedOpacity(
                                  opacity: _signingIn ? .55 : 1,
                                  duration: const Duration(milliseconds: 150),
                                  child: _actions(),
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
              ),
            ],
          );
        },
      ),
    );
  }

  Widget _actions() {
    Widget provider(String icon, String label, Future<void> Function() onTap) =>
        PremiumButton(
          label: label,
          color: PremiumInk.primary,
          ink: PremiumInk.onLight,
          leading: SvgPicture.asset(icon, width: 22, height: 22),
          onTap: () => _signIn(onTap),
        );
    return Column(
      children: [
        provider(SvgAsset.googleIcon, 'Continue with Google', widget.onGoogle),
        if (widget.showApple ?? Platform.isIOS) ...[
          const SizedBox(height: 10),
          provider(SvgAsset.appleIcon, 'Continue with Apple', widget.onApple),
        ],
        const SizedBox(height: 12),
        Text(
          'Free. No card needed.',
          textAlign: TextAlign.center,
          style: PremiumInk.text(
            13.5,
            height: 1.4,
            color: PremiumInk.secondary,
          ),
        ),
        Row(
          children: [
            Expanded(
              child: PremiumTextLink(
                'I have an account',
                size: 15,
                onTap: widget.onHaveAccount,
              ),
            ),
            Expanded(
              child: PremiumTextLink(
                key: e2eKey(E2eIds.onboardingNotNowButton),
                'Not now',
                size: 15,
                weight: FontWeight.w500,
                color: PremiumInk.secondary,
                onTap: widget.onNotNow,
              ),
            ),
          ],
        ),
      ],
    );
  }

  /// What the account keeps: the players, the country, every device.
  Widget _kept(bool picked) {
    Widget item(Widget mark, String label) => Expanded(
      child: MergeSemantics(
        child: Column(
          children: [
            SizedBox(height: 34, child: Center(child: mark)),
            const SizedBox(height: 4),
            Text(
              label,
              textAlign: TextAlign.center,
              style: PremiumInk.text(
                13,
                height: 1.3,
                color: PremiumInk.secondary,
              ),
            ),
          ],
        ),
      ),
    );
    final country = widget.countryCode;
    // Three narrow columns: past this size the words would break mid-word.
    return MediaQuery.withClampedTextScaling(
      maxScaleFactor: 1.3,
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        spacing: 8,
        children: [
          if (picked)
            item(
              FittedBox(
                child: Text(
                  '${widget.selectedCount}',
                  style: const TextStyle(
                    fontFamily: 'InstrumentSerif',
                    fontSize: 34,
                    height: 1,
                    color: PremiumInk.primary,
                  ),
                ),
              ),
              widget.selectedCount == 1
                  ? 'favorite player'
                  : 'favorite players',
            ),
          if (country != null && country.isNotEmpty)
            item(
              FederationFlag(
                federation: country,
                width: 40,
                height: 27,
                borderRadius: BorderRadius.circular(5),
              ),
              'your countrymen',
            ),
          item(
            const Icon(Icons.sync_rounded, size: 31, color: PremiumInk.primary),
            'sync everywhere',
          ),
        ],
      ),
    );
  }

  /// Up to three names over the kings, the first pick in the middle.
  List<Widget> _names(BoxConstraints box) {
    // The scene's kings, as shares of the art.
    const spots = [(.5, .095), (.205, .152), (.797, .168)];
    final drop = (widget.topPadding - 24).clamp(0.0, 40.0);
    return [
      for (final (index, player) in widget.players.take(3).indexed)
        Positioned(
          left: box.maxWidth * spots[index].$1 - 80,
          top: box.maxHeight * spots[index].$2 + drop,
          width: 160,
          child: Center(child: _NameTag(player, first: index == 0)),
        ),
    ];
  }
}

class _NameTag extends StatelessWidget {
  const _NameTag(this.player, {required this.first});

  final NotificationStepPlayer player;
  final bool first;

  @override
  Widget build(BuildContext context) => Container(
    padding: const EdgeInsets.fromLTRB(4, 4, 12, 4),
    decoration: BoxDecoration(
      color: first ? PremiumInk.primary : const Color(0xB8050B11),
      borderRadius: BorderRadius.circular(17),
      border: Border.all(
        color: first ? PremiumInk.primary : PremiumInk.outline,
      ),
    ),
    child: Row(
      mainAxisSize: MainAxisSize.min,
      spacing: 7,
      children: [
        ExcludeSemantics(
          child: CircleAvatar(
            radius: 12,
            backgroundColor: first
                ? PremiumInk.accent
                : const Color(0xFF2A3A5C),
            child: Text(
              player.initials,
              style: PremiumInk.text(
                10,
                weight: FontWeight.w700,
                color: first ? PremiumInk.onAccent : PremiumInk.primary,
              ),
            ),
          ),
        ),
        Flexible(
          child: Text(
            player.shortName,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: PremiumInk.text(
              13,
              height: 1.2,
              weight: FontWeight.w600,
              color: first ? PremiumInk.onLight : PremiumInk.primary,
            ),
          ),
        ),
      ],
    ),
  );
}
