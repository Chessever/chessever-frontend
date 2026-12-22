import 'dart:io' show Platform;

import 'package:app_settings/app_settings.dart';
import 'package:chessever2/revenue_cat_service/current_plan.dart';
import 'package:chessever2/revenue_cat_service/subscribe_state.dart';
import 'package:chessever2/theme/app_colors.dart';
import 'package:chessever2/theme/app_theme.dart';
import 'package:chessever2/utils/app_typography.dart';
import 'package:chessever2/utils/haptic_feedback_service.dart';
import 'package:chessever2/utils/responsive_helper.dart';
import 'package:chessever2/widgets/paywall/premium_paywall_sheet.dart';
import 'package:chessever2/widgets/smooth_bottom_sheet.dart';
import 'package:purchases_flutter/purchases_flutter.dart' show PackageType;
import 'package:flutter/material.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:url_launcher/url_launcher.dart';
import 'package:chessever2/utils/own_web_page.dart';

/// Bottom sheet that lets an active subscriber manage or cancel their plan.
///
/// Provider-aware, because where a subscription can be cancelled depends on
/// who bills it:
///   - **Stripe** (`provider == 'stripe'`, bought on the web/desktop): the
///     subscription does not exist in the phone's App Store / Play Store, so
///     we send the user to chessever.com/account, where they sign in and
///     cancel or manage in the Stripe customer portal.
///   - **App Store / Google Play** (`revenuecat` / `apple` / `google`): the
///     store owns the subscription. We show the exact store cancel steps and
///     deep-link into the device's subscription settings.
///   - **A gift or a grant**, and **Lifetime**: nothing bills it. We say so,
///     and that an older subscription still has to be cancelled.
///
/// This replaces the old behaviour of reusing the post-purchase celebration
/// overlay for management, which auto-dismissed and dumped Stripe users into
/// an empty native subscriptions screen ("nothing happens").
Future<void> showManageSubscriptionSheet(BuildContext context) {
  return showGlassModalBottomSheet<void>(
    context: context,
    useRootNavigator: true,
    isScrollControlled: true,
    useSafeArea: true,
    constraints: ResponsiveHelper.bottomSheetConstraints,
    builder: (_) => const _ManageSubscriptionSheet(),
  );
}

/// chessever.com/account — the web surface that signs the user in and opens
/// the Stripe customer portal with a valid web return URL.
final Uri _kAccountUrl = Uri.https('chessever.com', '/account');

/// The stores' own subscription pages, for a subscription billed by a store
/// other than this device's (the device's settings would open the wrong one).
final Uri _kAppStoreSubscriptionsUrl = Uri.https(
  'apps.apple.com',
  '/account/subscriptions',
);
final Uri _kPlaySubscriptionsUrl = Uri.https(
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
  final fallback = store == PlanStore.playStore
      ? _kPlaySubscriptionsUrl
      : _kAppStoreSubscriptionsUrl;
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

/// Closes the sheet [context] is on, unless it is already closing (Done tapped
/// while the store was opening): that would close the page underneath.
void _closeIfOnTop(BuildContext context) {
  if (ModalRoute.of(context)?.isCurrent ?? false) Navigator.of(context).pop();
}

/// The plan Manage subscription offers to switch to, or null when the store
/// cannot change it here or the offering has no other plan.
@visibleForTesting
PlanType? switchTargetFor(CurrentPlan? plan, SubscriptionState state) {
  if (plan == null || !plan.canSwitch) return null;
  bool offered(PackageType type) =>
      state.products.any((package) => package.packageType == type);
  if (plan.period != PlanPeriod.annual && offered(PackageType.annual)) {
    return PlanType.annual;
  }
  if (plan.period != PlanPeriod.monthly && offered(PackageType.monthly)) {
    return PlanType.monthly;
  }
  return null;
}

class _ManageSubscriptionSheet extends ConsumerWidget {
  const _ManageSubscriptionSheet();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final state = ref.watch(subscriptionProvider);
    final plan = ref.watch(currentPlanProvider);
    final isStripe =
        plan?.store == PlanStore.web ||
        (plan?.store != PlanStore.appStore &&
            plan?.store != PlanStore.playStore &&
            plan?.store != PlanStore.macAppStore &&
            state.provider == 'stripe');
    final switchTo = switchTargetFor(plan, state);

    // Frosted glass toned to the popup surface it used to be painted on.
    return GlassSheet(
      radius: 24.br,
      tone: context.colors.popup,
      padding: EdgeInsets.fromLTRB(
        20.sp,
        12.sp,
        20.sp,
        20.sp + MediaQuery.paddingOf(context).bottom,
      ),
      child: SingleChildScrollView(
        keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Center(
              child: Container(
                width: 40.w,
                height: 4.h,
                decoration: BoxDecoration(
                  color: context.colors.divider,
                  borderRadius: BorderRadius.circular(2.br),
                ),
              ),
            ),
            SizedBox(height: 20.h),
            Text(
              'Manage subscription',
              style: AppTypography.displaySmBold.copyWith(
                color: context.colors.textPrimary,
                fontSize: 22.f,
              ),
            ),
            SizedBox(height: 8.h),
            _StatusLine(state: state, plan: plan),
            SizedBox(height: 20.h),
            if (plan != null && (plan.isLifetime || plan.isComplimentary))
              _UnbilledBody(plan: plan)
            else if (isStripe)
              const _StripeBody()
            else
              _StoreBody(plan: plan),
            if (switchTo != null) ...[
              if (plan!.switchesInStore) ...[
                SizedBox(height: 14.h),
                Text(
                  switchInStoreHint(plan),
                  style: AppTypography.textSmRegular.copyWith(
                    color: context.colors.textPrimaryMuted,
                    height: 1.45,
                  ),
                ),
              ],
              SizedBox(height: 10.h),
              _SecondaryAction(
                label: switchPlanLabel(switchTo),
                onTap: () async {
                  HapticFeedbackService.buttonPress();
                  if (plan.switchesInStore) {
                    final opened = await openStoreSubscriptions(plan.store);
                    if (opened && context.mounted) _closeIfOnTop(context);
                    return;
                  }
                  // Over this sheet, which is still here when it closes.
                  await showPremiumPlansSheet(context, select: switchTo);
                },
              ),
            ],
            SizedBox(height: 8.h),
            Center(
              child: TextButton(
                onPressed: () => Navigator.of(context).pop(),
                child: Text(
                  'Done',
                  style: AppTypography.textSmMedium.copyWith(
                    color: context.colors.textPrimaryMuted,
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

class _StatusLine extends StatelessWidget {
  const _StatusLine({required this.state, this.plan});

  final SubscriptionState state;
  final CurrentPlan? plan;

  @override
  Widget build(BuildContext context) {
    if (!state.isSubscribed) {
      return Text(
        'No active subscription',
        style: AppTypography.textSmRegular.copyWith(
          color: context.colors.textPrimaryMuted,
        ),
      );
    }
    final plan = this.plan;
    final period = plan?.periodLabel;
    final text = [
      'Premium',
      ?period,
      if (plan != null && !plan.isLifetime) ...[
        if (plan.isComplimentary)
          'Gift'
        else if (!plan.willRenew)
          'cancels at term end',
        ?plan.renewalLine,
      ],
    ].join(' · ');
    return Row(
      children: [
        Icon(
          Icons.workspace_premium_rounded,
          size: 16.ic,
          color: context.colors.accentText,
        ),
        SizedBox(width: 6.w),
        Flexible(
          child: Text(
            text,
            style: AppTypography.textSmMedium.copyWith(
              color: context.colors.textPrimary,
            ),
          ),
        ),
      ],
    );
  }
}

/// Stripe-billed: management lives on the web.
class _StripeBody extends StatelessWidget {
  const _StripeBody();

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text(
          'Your Premium plan is billed on the web. Sign in at '
          'chessever.com/account to update your payment method, download '
          'invoices, or cancel anytime. Changes sync back to the app within '
          'a few minutes.',
          style: AppTypography.textSmRegular.copyWith(
            color: context.colors.textPrimaryMuted,
            height: 1.45,
          ),
        ),
        SizedBox(height: 16.h),
        _PrimaryAction(
          icon: Icons.open_in_new_rounded,
          label: 'Manage on chessever.com',
          onTap: () async {
            HapticFeedbackService.buttonPress();
            await openOwnWebPage(_kAccountUrl);
            if (context.mounted) _closeIfOnTop(context);
          },
        ),
      ],
    );
  }
}

/// Store-billed (App Store / Google Play): management lives in the store.
class _StoreBody extends ConsumerWidget {
  const _StoreBody({this.plan});

  final CurrentPlan? plan;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    // The store that bills it, which is not always this device's.
    final store = switch (plan?.store) {
      PlanStore.appStore || PlanStore.macAppStore => PlanStore.appStore,
      PlanStore.playStore => PlanStore.playStore,
      _ => Platform.isIOS ? PlanStore.appStore : PlanStore.playStore,
    };
    final isIOS = store == PlanStore.appStore;
    final otherStore = plan != null && !plan!.isSameStore;
    final storeKnown = plan != null && plan!.store != PlanStore.unknown;
    final steps = isIOS
        ? 'To cancel, open the Settings app → tap your name at the top → '
              'Subscriptions → ChessEver → Cancel Subscription. Or tap below to '
              'jump straight there.'
        : 'To cancel, open Google Play → tap your profile icon → Payments & '
              'subscriptions → Subscriptions → ChessEver → Cancel. Or tap below '
              'to jump straight there.';

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text(
          !storeKnown
              ? 'Premium is active on this account. Manage it where you '
                    'bought it.'
              : otherStore
              ? "You're subscribed via ${isIOS ? 'App Store' : 'Google Play'}. "
                    'Manage it there.'
              : 'Your subscription is managed by ${isIOS ? 'the App Store' : 'Google Play'}.',
          style: AppTypography.textSmMedium.copyWith(
            color: context.colors.textPrimary,
          ),
        ),
        SizedBox(height: 8.h),
        Text(
          steps,
          style: AppTypography.textSmRegular.copyWith(
            color: context.colors.textPrimaryMuted,
            height: 1.45,
          ),
        ),
        SizedBox(height: 16.h),
        _PrimaryAction(
          icon: Icons.settings_outlined,
          label: 'Manage subscription',
          onTap: () async {
            HapticFeedbackService.buttonPress();
            final url = ref.read(subscriptionProvider).managementUrl;
            if (url != null && url.isNotEmpty) {
              final uri = Uri.tryParse(url);
              if (uri != null && await canLaunchUrl(uri)) {
                await launchUrl(uri, mode: LaunchMode.externalApplication);
                if (context.mounted) _closeIfOnTop(context);
                return;
              }
            }
            if (otherStore) {
              await launchUrl(
                isIOS ? _kAppStoreSubscriptionsUrl : _kPlaySubscriptionsUrl,
                mode: LaunchMode.externalApplication,
              );
            } else {
              await AppSettings.openAppSettings(
                type: AppSettingsType.subscriptions,
              );
            }
            if (context.mounted) _closeIfOnTop(context);
          },
        ),
      ],
    );
  }
}

/// Lifetime, a gift or a grant: it never bills, but it does not cancel an App
/// Store or Google Play subscription either, and the app cannot tell whether
/// one still bills: say so, and always lead to the store's subscriptions.
class _UnbilledBody extends ConsumerWidget {
  const _UnbilledBody({required this.plan});

  final CurrentPlan plan;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text(
          plan.isLifetime
              ? 'Your Lifetime plan includes every Premium plan and never '
                    'renews.'
              : 'Your Premium was a gift. It is not billed and does not renew.',
          style: AppTypography.textSmMedium.copyWith(
            color: context.colors.textPrimary,
          ),
        ),
        SizedBox(height: 8.h),
        Text(
          'It does not cancel a monthly or annual subscription you started '
          'earlier. If you still have one, cancel it where you bought it, or '
          'it keeps renewing.',
          style: AppTypography.textSmRegular.copyWith(
            color: context.colors.textPrimaryMuted,
            height: 1.45,
          ),
        ),
        SizedBox(height: 16.h),
        _PrimaryAction(
          icon: Icons.open_in_new_rounded,
          label: 'Check store subscriptions',
          onTap: () async {
            HapticFeedbackService.buttonPress();
            final opened = await openStoreSubscriptions(
              plan.deviceStore,
              managementUrl: ref.read(subscriptionProvider).managementUrl,
            );
            if (opened && context.mounted) _closeIfOnTop(context);
          },
        ),
      ],
    );
  }
}

/// A button that opens another page. Until that page is up (the store can
/// take a second) more taps do nothing: each would open it again.
class _TapOnce extends StatefulWidget {
  const _TapOnce({required this.onTap, required this.child});

  final Future<void> Function() onTap;
  final Widget child;

  @override
  State<_TapOnce> createState() => _TapOnceState();
}

class _TapOnceState extends State<_TapOnce> {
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
  Widget build(BuildContext context) =>
      GestureDetector(onTap: _tap, child: widget.child);
}

/// The outlined button under the primary one ("Switch to annual").
class _SecondaryAction extends StatelessWidget {
  const _SecondaryAction({required this.label, required this.onTap});

  final String label;
  final Future<void> Function() onTap;

  @override
  Widget build(BuildContext context) {
    return Semantics(
      button: true,
      child: _TapOnce(
        onTap: onTap,
        child: Container(
          padding: EdgeInsets.symmetric(horizontal: 20.sp, vertical: 13.sp),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(10.br),
            border: Border.all(color: context.colors.divider),
          ),
          child: Text(
            label,
            textAlign: TextAlign.center,
            style: AppTypography.textSmMedium.copyWith(
              color: context.colors.textPrimary,
              fontWeight: FontWeight.w600,
            ),
          ),
        ),
      ),
    );
  }
}

class _PrimaryAction extends StatelessWidget {
  const _PrimaryAction({
    required this.icon,
    required this.label,
    required this.onTap,
  });

  final IconData icon;
  final String label;
  final Future<void> Function() onTap;

  @override
  Widget build(BuildContext context) {
    return _TapOnce(
      onTap: onTap,
      child: Container(
        padding: EdgeInsets.symmetric(horizontal: 20.sp, vertical: 14.sp),
        decoration: BoxDecoration(
          color: kPrimaryColor,
          borderRadius: BorderRadius.circular(10.br),
        ),
        child: Row(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Icon(icon, size: 18.ic, color: kBlackColor),
            SizedBox(width: 8.w),
            Flexible(
              child: Text(
                label,
                textAlign: TextAlign.center,
                style: AppTypography.textSmMedium.copyWith(
                  color: kBlackColor,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
