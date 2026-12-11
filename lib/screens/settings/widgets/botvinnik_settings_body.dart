import 'package:chessever2/chat/botvinnik_provider.dart';
import 'package:chessever2/screens/settings/widgets/board_settings_body.dart';
import 'package:chessever2/screens/settings/widgets/settings_primitives.dart';
import 'package:chessever2/theme/app_colors.dart';
import 'package:chessever2/utils/app_typography.dart';
import 'package:chessever2/utils/responsive_helper.dart';
import 'package:chessever2/widgets/paywall/home_customization_access.dart';
import 'package:flutter/material.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';

class BotvinnikSettingsBody extends ConsumerWidget {
  const BotvinnikSettingsBody({super.key, required this.trackPersist});

  final TrackPersist trackPersist;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final enabled = ref.watch(botvinnikEnabledProvider).valueOrNull ?? true;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        SettingCard(
          child: Row(
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'Enable Botvinnik',
                      style: AppTypography.textMdMedium.copyWith(
                        color: context.colors.textPrimary,
                        fontSize: 13.f,
                      ),
                    ),
                    SizedBox(height: 4.h),
                    Text(
                      'Show the chess assistant on the home screen.',
                      style: AppTypography.textSmRegular.copyWith(
                        color: context.colors.textSecondary,
                        fontSize: 11.f,
                      ),
                    ),
                  ],
                ),
              ),
              Switch.adaptive(
                value: enabled,
                // Same thumb and track as the Auto Pin switches above it.
                thumbColor: settingsSwitchThumb(context),
                trackColor: settingsSwitchTrack(context),
                onChanged: (value) async {
                  // Hiding Botvinnik is Home customization: a reader without
                  // Premium goes through the subscription flow first, and
                  // backing out leaves it on. Turning it on is free.
                  if (!value) {
                    final allowed = await ensureHomeCustomizationAccess(
                      context,
                      ref,
                      featureId: 'hide_botvinnik',
                      returnTo: 'settings',
                    );
                    if (!context.mounted || !allowed) return;
                  }
                  trackPersist(
                    settingChanged(
                      'botvinnik_enabled',
                      value,
                      ref
                          .read(botvinnikEnabledProvider.notifier)
                          .setEnabled(value),
                    ),
                  );
                },
              ),
            ],
          ),
        ),
        SizedBox(height: 18.h),
        SettingCard(
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              // Quiet, like the note beside it. Dark has no tertiary set,
              // so colorScheme.tertiary fell back to Material's lilac.
              Icon(
                Icons.warning_amber_rounded,
                color: context.colors.iconSecondary,
              ),
              SizedBox(width: 12.w),
              Expanded(
                child: Text(
                  'Botvinnik can make mistakes. Check important information.',
                  style: AppTypography.textSmRegular.copyWith(
                    color: context.colors.textSecondary,
                    fontSize: 11.f,
                  ),
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }
}
