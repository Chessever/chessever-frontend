import 'package:chessever2/services/analytics/telemetry.dart';
import 'package:chessever2/services/analytics/telemetry_events.dart';
import 'package:chessever2/theme/app_colors.dart';
import 'package:chessever2/utils/app_typography.dart';
import 'package:chessever2/utils/haptic_feedback_service.dart';
import 'package:chessever2/utils/responsive_helper.dart';
import 'package:flutter/material.dart';

class SectionLabel extends StatelessWidget {
  const SectionLabel({super.key, required this.title});

  final String title;

  @override
  Widget build(BuildContext context) {
    return Text(
      title,
      style: AppTypography.textLgMedium.copyWith(
        color: context.colors.textPrimary,
        fontSize: 14.f,
      ),
    );
  }
}

class SettingCard extends StatelessWidget {
  const SettingCard({super.key, required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: EdgeInsets.all(16.sp),
      decoration: BoxDecoration(
        color: context.colors.surface,
        borderRadius: BorderRadius.circular(18.br),
        border: Border.all(
          color: context.colors.divider.withValues(alpha: 0.4),
        ),
        boxShadow: context.isLightTheme
            ? [
                BoxShadow(
                  color: context.colors.shadow,
                  blurRadius: 8,
                  offset: const Offset(0, 1),
                ),
              ]
            : null,
      ),
      child: child,
    );
  }
}

/// A settings card that is one row: an icon on its tile, a title with an
/// optional line under it, and a chevron when it [opens] a page. The same
/// card and height as the closed sections of the Settings page.
class SettingsNavRow extends StatelessWidget {
  const SettingsNavRow({
    super.key,
    required this.icon,
    required this.title,
    required this.onTap,
    this.subtitle,
    this.opens = true,
  });

  final IconData icon;
  final String title;
  final String? subtitle;
  final bool opens;

  /// Null while there is nothing to act on; the row dims and keeps its place.
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final radius = BorderRadius.circular(20.br);
    final subtitle = this.subtitle;
    final ink = onTap == null ? context.textInk(0.4) : colors.textPrimary;
    return MergeSemantics(
      child: Semantics(
        button: true,
        enabled: onTap != null,
        child: DecoratedBox(
          decoration: BoxDecoration(
            borderRadius: radius,
            boxShadow: context.isLightTheme
                ? [
                    BoxShadow(
                      color: colors.shadow,
                      blurRadius: 8,
                      offset: const Offset(0, 1),
                    ),
                  ]
                : null,
          ),
          child: Material(
            color: colors.surface,
            shape: RoundedRectangleBorder(
              borderRadius: radius,
              side: BorderSide(color: colors.divider.withValues(alpha: 0.4)),
            ),
            clipBehavior: Clip.antiAlias,
            child: InkWell(
              onTap: onTap,
              child: Padding(
                // Plus the border, which here takes no room of its own.
                padding: EdgeInsets.symmetric(
                  horizontal: 16.sp + 1,
                  vertical: 14.sp + 1,
                ),
                child: Row(
                  children: [
                    Container(
                      width: 40.w,
                      height: 40.h,
                      decoration: BoxDecoration(
                        color: colors.surfaceRecessed,
                        borderRadius: BorderRadius.circular(12.br),
                      ),
                      child: Icon(
                        icon,
                        color: onTap == null ? ink : colors.iconPrimary,
                        size: 22.ic,
                      ),
                    ),
                    SizedBox(width: 14.w),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Text(
                            title,
                            style: AppTypography.textMdMedium.copyWith(
                              color: ink,
                              fontSize: 14.f,
                              fontWeight: FontWeight.w600,
                              height: subtitle == null ? null : 18 / 14,
                            ),
                          ),
                          if (subtitle != null)
                            Text(
                              subtitle,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: AppTypography.textXsRegular.copyWith(
                                color: colors.textSecondary,
                                height: 16 / 12,
                              ),
                            ),
                        ],
                      ),
                    ),
                    if (opens) ...[
                      SizedBox(width: 8.w),
                      Icon(
                        Icons.chevron_right_rounded,
                        color: colors.textTertiary,
                        size: 24.ic,
                      ),
                    ],
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// One of a [PlateButtonPair]'s buttons. [onTap] is handed the button's own
/// context, which is where a share sheet points on a tablet. Null dims it.
typedef PlateButton = ({
  IconData icon,
  String label,
  void Function(BuildContext button)? onTap,
});

/// Two quiet buttons of equal width and height, side by side on a card.
class PlateButtonPair extends StatelessWidget {
  const PlateButtonPair({
    super.key,
    required this.first,
    required this.second,
    this.background,
    this.ink,
  });

  final PlateButton first;
  final PlateButton second;

  /// The theme's recessed surface and text colour unless the card has its own.
  final Color? background;
  final Color? ink;

  @override
  Widget build(BuildContext context) {
    final background = this.background ?? context.colors.surfaceRecessed;
    final ink = this.ink ?? context.colors.textPrimary;
    Widget button(PlateButton button) => Expanded(
      child: Builder(
        builder: (context) => FilledButton(
          onPressed: button.onTap == null ? null : () => button.onTap!(context),
          style: FilledButton.styleFrom(
            backgroundColor: background,
            foregroundColor: ink,
            disabledBackgroundColor: background.withValues(
              alpha: background.a * 0.5,
            ),
            disabledForegroundColor: ink.withValues(alpha: 0.4),
            minimumSize: const Size(64, 46),
            padding: EdgeInsets.symmetric(horizontal: 10.w, vertical: 8.h),
            shape: const StadiumBorder(),
            textStyle: AppTypography.textSmSemiBold.copyWith(height: 1.25),
          ),
          child: Row(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              Icon(button.icon, size: 20.ic),
              SizedBox(width: 8.w),
              Flexible(child: Text(button.label)),
            ],
          ),
        ),
      ),
    );
    return IntrinsicHeight(
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          button(first),
          SizedBox(width: 10.w),
          button(second),
        ],
      ),
    );
  }
}

/// Thumb for every settings switch (board, engine). Dark mode keeps the
/// historic cyan thumb (accentText is kPrimaryColor there). On paper a cyan
/// thumb over a faint cyan track reads ~2.3:1 / ~1.35:1, so light mode puts a
/// white thumb on a solid accent-text track instead. The OFF thumb is always
/// grey, so ON and OFF never share a colour.
WidgetStateProperty<Color?> settingsSwitchThumb(BuildContext context) {
  final colors = context.colors;
  final isLight = context.isLightTheme;
  return WidgetStateProperty.resolveWith((states) {
    if (states.contains(WidgetState.selected)) {
      return isLight ? colors.surface : colors.accentText;
    }
    // Full-strength grey on paper: at 0.6 it fell to ~2.4:1 on the track.
    return isLight
        ? colors.textSecondary
        : colors.textSecondary.withValues(alpha: 0.6);
  });
}

/// Track for every settings switch (board, engine). Light ON is the solid
/// accent-text teal (~7:1 on the card); dark keeps the historic 35% cyan.
WidgetStateProperty<Color?> settingsSwitchTrack(BuildContext context) {
  final colors = context.colors;
  final isLight = context.isLightTheme;
  return WidgetStateProperty.resolveWith((states) {
    if (states.contains(WidgetState.selected)) {
      return isLight
          ? colors.accentText
          : colors.accentText.withValues(alpha: 0.35);
    }
    return colors.divider.withValues(alpha: 0.5);
  });
}

/// A settings row that opens a picker: its title (and an optional caption
/// under it), the current value, and a chevron. Shared by Settings ›
/// Customization's Start screen and Collection stories.
class SettingsPickerRow extends StatelessWidget {
  const SettingsPickerRow({
    super.key,
    required this.title,
    required this.value,
    required this.onTap,
    this.caption,
  });

  final String title;
  final String value;
  final VoidCallback onTap;
  final String? caption;

  @override
  Widget build(BuildContext context) {
    return InkWell(
      onTap: () {
        HapticFeedbackService.cardTap();
        onTap();
      },
      child: Padding(
        padding: EdgeInsets.symmetric(vertical: 10.h),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          mainAxisSize: MainAxisSize.min,
          children: [
            Row(
              children: [
                Expanded(
                  child: Text(
                    title,
                    style: AppTypography.textSmMedium.copyWith(
                      color: context.colors.textPrimary,
                    ),
                  ),
                ),
                SizedBox(width: 12.w),
                Text(
                  value,
                  style: AppTypography.textSmRegular.copyWith(
                    color: context.colors.textSecondary,
                  ),
                ),
                SizedBox(width: 4.w),
                Icon(
                  Icons.chevron_right_rounded,
                  size: 20.ic,
                  color: context.colors.textSecondary,
                ),
              ],
            ),
            if (caption != null) ...[
              SizedBox(height: 4.h),
              Text(
                caption!,
                style: AppTypography.textXsRegular.copyWith(
                  color: context.colors.textSecondary,
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }
}

/// Logs `Setting Changed` for one persisted preference and hands back its
/// save, so a call site reads `trackPersist(settingChanged('sound', v, save))`.
/// [key] is a fixed snake_case id; [value] an enum, bool or number.
Future<void> settingChanged(String key, Object? value, Future<void> persist) {
  Telemetry.log(TelemetryEvents.settingChanged, {
    'setting_key': key,
    'value': ?_settingValue(value),
    'method': 'settings',
  });
  return persist;
}

Object? _settingValue(Object? value) {
  if (value == null || value is bool || value is num) return value;
  if (value is Enum) return value.name;
  return null;
}
