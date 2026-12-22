import 'package:app_settings/app_settings.dart';
import 'package:chessever2/revenue_cat_service/current_plan.dart';
import 'package:chessever2/revenue_cat_service/subscribe_state.dart';
import 'package:chessever2/theme/app_colors.dart';
import 'package:chessever2/utils/app_typography.dart';
import 'package:chessever2/utils/own_web_page.dart';
import 'package:chessever2/utils/responsive_helper.dart';
import 'package:flutter/material.dart';
import 'package:url_launcher/url_launcher.dart';

/// The pieces Manage subscription and the payment notice share: who bills
/// the plan, where to change it, and how both sheets look.

/// chessever.com/account: signs the reader in and opens the Stripe customer
/// portal. A web subscription does not exist in the phone's store, so its
/// billing can only be changed there.
final Uri _accountUrl = Uri.https('chessever.com', '/account');

/// The stores' own subscription pages, for a subscription billed by a store
/// other than this device's (the device's settings would open the wrong one).
final Uri _appStoreUrl = Uri.https('apps.apple.com', '/account/subscriptions');
final Uri _playUrl = Uri.https(
  'play.google.com',
  '/store/account/subscriptions',
);

/// Opens the subscriptions page of the store that bills one: [managementUrl]
/// when RevenueCat names it, else [store]'s own page. False when nothing
/// opened.
Future<bool> openStoreSubscriptions(
  PlanStore? store, {
  String? managementUrl,
}) async {
  final named = managementUrl == null ? null : Uri.tryParse(managementUrl);
  final fallback = store == PlanStore.playStore ? _playUrl : _appStoreUrl;
  for (final url in [if (named != null && named.hasScheme) named, fallback]) {
    try {
      if (await launchUrl(url, mode: LaunchMode.externalApplication)) {
        return true;
      }
    } catch (e) {
      debugPrint('Could not open the store subscriptions page: $e');
    }
  }
  return false;
}

/// Who bills a subscription, as far as its reader is concerned.
enum BillingPlace {
  appStore(
    manager: 'Apple',
    subscriptions: 'App Store subscriptions',
    where: 'in the App Store under Subscriptions, then ChessEver',
  ),
  googlePlay(
    manager: 'Google Play',
    subscriptions: 'Google Play subscriptions',
    where: 'in Google Play under Subscriptions, then ChessEver',
  ),
  web(
    manager: 'chessever.com',
    subscriptions: 'chessever.com/account',
    where: 'at chessever.com/account',
  );

  const BillingPlace({
    required this.manager,
    required this.subscriptions,
    required this.where,
  });

  final String manager;
  final String subscriptions;
  final String where;

  String get openLabel =>
      this == web ? 'Manage on chessever.com' : 'Open $subscriptions';

  /// Who bills the plan, or null when nothing says so (Premium held from the
  /// offline copy names no store).
  static BillingPlace? known(CurrentPlan? plan, SubscriptionState state) =>
      switch (plan?.store) {
        PlanStore.appStore || PlanStore.macAppStore => appStore,
        PlanStore.playStore => googlePlay,
        PlanStore.web => web,
        _ => switch (state.provider) {
          'stripe' => web,
          'apple' => appStore,
          'google' => googlePlay,
          _ => null,
        },
      };

  /// This device's store: where a subscription bought in the app lives.
  static BillingPlace ofDevice({required bool isIOS}) =>
      isIOS ? appStore : googlePlay;

  /// Opens the page that manages the subscription.
  Future<void> open({
    required String? managementUrl,
    required bool isIOS,
  }) async {
    if (this == web) {
      await openOwnWebPage(_accountUrl);
      return;
    }
    final uri = Uri.tryParse(managementUrl ?? '');
    if (uri != null && uri.hasScheme && await canLaunchUrl(uri)) {
      await launchUrl(uri, mode: LaunchMode.externalApplication);
      return;
    }
    if ((this == appStore) != isIOS) {
      await launchUrl(
        this == appStore ? _appStoreUrl : _playUrl,
        mode: LaunchMode.externalApplication,
      );
      return;
    }
    await AppSettings.openAppSettings(type: AppSettingsType.subscriptions);
  }
}

/// Hands [builder] a tap that opens another page. Until that page is up (the
/// store can take a second) more taps do nothing: each would open it again.
class TapOnce extends StatefulWidget {
  const TapOnce({super.key, required this.onTap, required this.builder});

  final Future<void> Function() onTap;
  final Widget Function(BuildContext context, VoidCallback tap) builder;

  @override
  State<TapOnce> createState() => _TapOnceState();
}

class _TapOnceState extends State<TapOnce> {
  bool _opening = false;

  Future<void> _tap() async {
    if (_opening) return;
    _opening = true;
    try {
      await widget.onTap();
    } finally {
      _opening = false;
    }
  }

  @override
  Widget build(BuildContext context) => widget.builder(context, _tap);
}

class SubscriptionSheetTitle extends StatelessWidget {
  const SubscriptionSheetTitle(this.text, {super.key});

  final String text;

  @override
  Widget build(BuildContext context) => Semantics(
    header: true,
    child: Text(
      text,
      style: TextStyle(
        fontFamily: 'InstrumentSerif',
        fontSize: 34.f,
        height: 1.08,
        letterSpacing: -.3,
        color: context.colors.textPrimary,
      ),
    ),
  );
}

/// The one thing the sheet is about, in a card: the state of the plan.
class SubscriptionNotice extends StatelessWidget {
  const SubscriptionNotice({
    super.key,
    required this.icon,
    required this.title,
    required this.detail,
    this.warning = false,
  });

  final IconData icon;
  final String title;
  final String detail;
  final bool warning;

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final light = context.isLightTheme;
    final ink = warning
        ? (light ? const Color(0xFF7A4B00) : const Color(0xFFF7C45C))
        : colors.accentText;
    return MergeSemantics(
      child: Container(
        width: double.infinity,
        padding: EdgeInsets.all(14.sp),
        decoration: BoxDecoration(
          color: warning
              ? (light ? const Color(0xFFFFF4DC) : const Color(0xFF251E0E))
              : colors.textPrimary.withValues(alpha: .06),
          borderRadius: BorderRadius.circular(18.br),
          border: Border.all(
            color: warning
                ? (light ? const Color(0xFFE7C67E) : const Color(0xFF5C4718))
                : colors.textPrimary.withValues(alpha: .1),
          ),
        ),
        child: Row(
          children: [
            Container(
              width: 44.sp,
              height: 44.sp,
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                color: ink.withValues(alpha: .16),
              ),
              child: Icon(icon, size: 22.ic, color: ink),
            ),
            SizedBox(width: 14.w),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    title,
                    style: AppTypography.textMdBold.copyWith(
                      color: colors.textPrimary,
                    ),
                  ),
                  SizedBox(height: 2.h),
                  Text(
                    detail,
                    style: AppTypography.textSmRegular.copyWith(
                      color: colors.textPrimary.withValues(alpha: .78),
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// The sheets' main button. It opens another page, once per [TapOnce].
class SubscriptionSheetButton extends StatelessWidget {
  const SubscriptionSheetButton({
    super.key,
    required this.label,
    required this.onTap,
  });

  final String label;
  final Future<void> Function() onTap;

  @override
  Widget build(BuildContext context) => Semantics(
    button: true,
    child: Material(
      // One solid brand fill; the ink made for it clears AA in both themes.
      color: context.colors.brand,
      shape: const StadiumBorder(),
      clipBehavior: Clip.antiAlias,
      child: TapOnce(
        onTap: onTap,
        builder: (context, tap) => InkWell(
          onTap: tap,
          child: Container(
            width: double.infinity,
            constraints: BoxConstraints(minHeight: 54.h.clamp(48, 64)),
            padding: EdgeInsets.symmetric(horizontal: 20.w, vertical: 12.h),
            alignment: Alignment.center,
            child: Text(
              label,
              textAlign: TextAlign.center,
              style: AppTypography.textMdBold.copyWith(
                color: context.colors.inkOnAccent,
              ),
            ),
          ),
        ),
      ),
    ),
  );
}
