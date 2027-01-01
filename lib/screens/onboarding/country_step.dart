import 'package:chessever2/providers/country_dropdown_provider.dart';
import 'package:chessever2/screens/onboarding/notification_permission_step.dart'
    show NotificationStepPlayer;
import 'package:chessever2/screens/onboarding/widgets/onboarding_player_photo.dart';
import 'package:chessever2/screens/onboarding/widgets/onboarding_ui.dart';
import 'package:chessever2/screens/onboarding/widgets/picture_step.dart';
import 'package:chessever2/screens/players/providers/player_providers.dart';
import 'package:chessever2/theme/app_colors.dart';
import 'package:chessever2/utils/country_utils.dart';
import 'package:chessever2/utils/switcher_layers.dart';
import 'package:chessever2/widgets/country_dropdown.dart';
import 'package:chessever2/widgets/federation_flag.dart';
import 'package:chessever2/widgets/flag_cloth.dart';
import 'package:chessever2/widgets/paywall/premium_showcase.dart';
import 'package:country_picker/country_picker.dart';
import 'package:chessever2/utils/adaptive_window.dart';
import 'package:flutter/material.dart';
import 'package:flutter_hooks/flutter_hooks.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';

/// Onboarding's second step: the reader's flag, and the three best players
/// who will lead the next step's list.
class OnboardingCountryStep extends HookConsumerWidget {
  const OnboardingCountryStep({
    super.key,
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
    final colors = context.colors;
    final country = countryState.valueOrNull;
    // The next step's list, asked for here: its first names show below.
    final code = country?.countryCode;
    useEffect(() {
      if (code == null) return null;
      Future.microtask(() {
        if (!context.mounted) return;
        ref.read(onboardingPlayerProvider.notifier).loadOnboardingPlayers(code);
      });
      return null;
    }, [code]);
    final fed = code == null ? null : CountryUtils.toFideCode(code);
    final rows = ref.watch(onboardingPlayerProvider).valueOrNull;
    final best = [
      for (final row in rows ?? const <Map<String, dynamic>>[])
        if (row['fed'] == fed && (row['name'] ?? '') != '')
          NotificationStepPlayer(
            name: row['name'].toString(),
            fideId: row['fideId']?.toString() ?? '',
          ),
    ].take(3).toList();
    return OnboardingPictureStep(
      ground: colors.background,
      topPadding: topPadding,
      bottomPadding: bottomPadding,
      picture: WindowSceneFill(
        child: OnboardingCountryFlag(country?.countryCode),
      ),
      children: [
        PremiumHeadline(
          'Where are',
          'you from?',
          size: 54,
          color: colors.textPrimary,
          italicColor: context.isLightTheme
              ? colors.accentText
              : PremiumInk.italic,
        ),
        const SizedBox(height: 12),
        Text(
          'Your country’s best players come first.',
          textAlign: TextAlign.center,
          style: PremiumInk.text(
            16.5,
            height: 1.44,
            color: colors.textPrimaryMuted,
          ),
        ),
        const SizedBox(height: 18),
        // Holds its place, so a new country's names never move the button.
        ConstrainedBox(
          constraints: const BoxConstraints(minHeight: 38),
          child: AnimatedSwitcher(
            layoutBuilder: switcherStack,
            duration: const Duration(milliseconds: 220),
            child: best.isEmpty
                ? const SizedBox(width: double.infinity)
                : _BestPlayers(
                    key: ValueKey(best.map((p) => p.fideId).join(',')),
                    players: best,
                  ),
          ),
        ),
        const SizedBox(height: 26),
        countryState.when(
          loading: () => const _CountryPill(name: 'Finding your country…'),
          error: (_, __) => _CountryPill(
            name: 'Could not find your country',
            action: 'Try again',
            onTap: onRetry,
          ),
          data: (country) => CountryDropdown(
            selectedCountryCode: country.countryCode,
            requireAuthToChange: false,
            onChanged: (picked) => ref
                .read(countryDropdownProvider.notifier)
                .selectCountry(picked.countryCode),
            button: _CountryPill(
              code: country.countryCode,
              name: country.name,
              action: 'Change',
            ),
          ),
        ),
        const SizedBox(height: 18),
        OnboardingPrimaryButton(
          label: 'Continue',
          onTap: countryState.isLoading ? null : onNext,
          isLoading: countryState.isLoading,
        ),
        const SizedBox(height: 10),
      ],
    );
  }
}

class _BestPlayers extends StatelessWidget {
  const _BestPlayers({super.key, required this.players});

  final List<NotificationStepPlayer> players;

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final names = [for (final p in players) p.shortName];
    return Row(
      mainAxisAlignment: MainAxisAlignment.center,
      children: [
        ExcludeSemantics(
          child: SizedBox(
            width: 38.0 + 25 * (players.length - 1),
            height: 38,
            child: Stack(
              children: [
                for (final (i, p) in players.indexed.toList().reversed)
                  Positioned(
                    left: 25.0 * i,
                    child: Container(
                      padding: const EdgeInsets.all(2),
                      decoration: BoxDecoration(
                        color: colors.background,
                        shape: BoxShape.circle,
                      ),
                      child: OnboardingPlayerPhoto(p, size: 34),
                    ),
                  ),
              ],
            ),
          ),
        ),
        const SizedBox(width: 10),
        Flexible(
          child: Text(
            names.length < 2
                ? names.join()
                : '${names.sublist(0, names.length - 1).join(', ')} and ${names.last}',
            style: PremiumInk.text(
              14.5,
              height: 1.3,
              weight: FontWeight.w500,
              color: colors.textPrimary,
            ),
          ),
        ),
      ],
    );
  }
}

class _CountryPill extends StatelessWidget {
  const _CountryPill({required this.name, this.code, this.action, this.onTap});

  final String name;
  final String? code;
  final String? action;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final pill = DecoratedBox(
      decoration: ShapeDecoration(
        color: colors.surface,
        shape: StadiumBorder(side: BorderSide(color: colors.dividerStrong)),
      ),
      child: ConstrainedBox(
        constraints: const BoxConstraints(minHeight: 56),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 8),
          child: Row(
            children: [
              if (code case final code?) ...[
                FederationFlag(
                  federation: code,
                  width: 29,
                  height: 20,
                  borderRadius: BorderRadius.circular(3.5),
                ),
                const SizedBox(width: 12),
              ],
              Expanded(
                child: Text(
                  name,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: PremiumInk.text(
                    16,
                    weight: FontWeight.w500,
                    color: colors.textPrimary,
                  ),
                ),
              ),
              if (action case final action?) ...[
                const SizedBox(width: 10),
                Text(
                  action,
                  style: PremiumInk.text(
                    14.5,
                    weight: FontWeight.w700,
                    color: colors.accentText,
                  ),
                ),
              ],
            ],
          ),
        ),
      ),
    );
    if (onTap == null) return pill;
    return Semantics(
      button: true,
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: onTap,
        child: pill,
      ),
    );
  }
}

/// The country step's flag over the top half, also painted behind the
/// window's side columns. [countryCode] is null until a country is known.
class OnboardingCountryFlag extends StatelessWidget {
  const OnboardingCountryFlag(this.countryCode, {super.key});

  final String? countryCode;

  @override
  Widget build(BuildContext context) {
    final code = countryCode;
    return LayoutBuilder(
      builder: (context, box) {
        // Under the words, not above them: only a hint of it.
        final ink = Colors.white.withValues(
          alpha: OnboardingPictureStep.isShort(box.maxHeight) ? .28 : 1,
        );
        return Align(
          alignment: Alignment.topCenter,
          child: SizedBox(
            // Less in a wide, low window (iPhone Duo open), clear of the
            // words. Whole, or the fade leaves its last row as a line.
            height:
                (box.maxHeight * (box.maxWidth > box.maxHeight ? .36 : .5))
                    .floorToDouble(),
            width: double.infinity,
            child: ShaderMask(
              blendMode: BlendMode.dstIn,
              shaderCallback: (box) => LinearGradient(
                begin: Alignment.topCenter,
                end: Alignment.bottomCenter,
                stops: const [0, .6, 1],
                colors: [ink, ink, ink.withValues(alpha: 0)],
              ).createShader(box),
              child: Stack(
                fit: StackFit.expand,
                children: [
                  if (code == null)
                    ColoredBox(color: context.colors.surface)
                  else
                    FlagCloth(code, depth: 1.25),
                  // The step bar and the clock stay readable on any flag.
                  const DecoratedBox(
                    decoration: BoxDecoration(
                      gradient: LinearGradient(
                        begin: Alignment.topCenter,
                        end: Alignment.bottomCenter,
                        stops: [0, .2, .42],
                        colors: [
                          Color(0xC7000000),
                          Color(0x85000000),
                          Color(0x00000000),
                        ],
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
        );
      },
    );
  }
}
