import 'dart:io' show Platform;

import 'package:chessever2/revenue_cat_service/current_plan.dart';
import 'package:chessever2/revenue_cat_service/subscribe_state.dart';
import 'package:chessever2/theme/app_colors.dart';
import 'package:chessever2/utils/app_typography.dart';
import 'package:chessever2/utils/haptic_feedback_service.dart';
import 'package:chessever2/utils/responsive_helper.dart';
import 'package:chessever2/widgets/paywall/premium_paywall_sheet.dart';
import 'package:chessever2/widgets/paywall/subscription_notice.dart';
import 'package:chessever2/widgets/smooth_bottom_sheet.dart';
import 'package:purchases_flutter/purchases_flutter.dart' show PackageType;
import 'package:flutter/material.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';

/// Bottom sheet that lets an active subscriber manage or cancel their plan.
///
/// Provider-aware, because where a subscription can be cancelled depends on
/// who bills it:
///   - **Stripe** (`provider == 'stripe'`, bought on the web/desktop): the
///     subscription does not exist in the phone's App Store / Play Store, so
///     we send the user to chessever.com/account, where they sign in and
///     cancel or manage in the Stripe customer portal.
///   - **App Store / Google Play** (`revenuecat` / `apple` / `google`): the
///     store owns the subscription. We name the store and open its
///     subscriptions.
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
            const SubscriptionSheetTitle('Manage subscription'),
            SizedBox(height: 16.h),
            _Status(state: state, plan: plan),
            SizedBox(height: 16.h),
            if (plan?.isLifetime ?? false)
              const _LifetimeBody()
            else if (plan?.store == PlanStore.promotional)
              const _GrantBody()
            else
              _BilledBody(plan: plan),
            if (switchTo != null) ...[
              SizedBox(height: 10.h),
              _SecondaryAction(
                label: switchPlanLabel(switchTo),
                onTap: () async {
                  HapticFeedbackService.buttonPress();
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

/// The plan and what happens to it next.
class _Status extends StatelessWidget {
  const _Status({required this.state, this.plan});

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
    final expiry = state.expirationDate;
    final period = plan?.periodLabel;
    final head = period == null ? 'Premium' : 'Premium · $period';
    final (icon, title, detail) = switch (plan?.isLifetime ?? false) {
      true => (Icons.workspace_premium_outlined, head, 'Nothing renews.'),
      false when !state.willRenew => (
        Icons.event_outlined,
        expiry == null ? head : 'Premium until ${formatPlanDate(expiry)}',
        plan?.store == PlanStore.promotional
            ? 'No charges.'
            : 'Renewal is off. No more charges.',
      ),
      false => (
        Icons.event_repeat_outlined,
        head,
        expiry == null ? 'Active' : 'Renews ${formatPlanDate(expiry)}',
      ),
    };
    return SubscriptionNotice(icon: icon, title: title, detail: detail);
  }
}

/// A recurring plan: who bills it and how to change it there.
class _BilledBody extends ConsumerWidget {
  const _BilledBody({this.plan});

  final CurrentPlan? plan;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final state = ref.watch(subscriptionProvider);
    final isIOS = Platform.isIOS;
    final place = BillingPlace.of(plan, state, isIOS: isIOS);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text(
          manageSubscriptionBody(
            place,
            ending: state.isSubscribed && !state.willRenew,
            dated: state.expirationDate != null,
          ),
          style: AppTypography.textSmRegular.copyWith(
            color: context.colors.textPrimaryMuted,
            height: 1.45,
          ),
        ),
        SizedBox(height: 20.h),
        SubscriptionSheetButton(
          label: place.openLabel,
          onTap: () async {
            HapticFeedbackService.buttonPress();
            await place.open(managementUrl: state.managementUrl, isIOS: isIOS);
            if (context.mounted) Navigator.of(context).pop();
          },
        ),
      ],
    );
  }
}

/// What the reader can do: turn renewal back on once it is [ending], else
/// change or cancel the plan.
@visibleForTesting
String manageSubscriptionBody(
  BillingPlace place, {
  required bool ending,
  bool dated = true,
}) {
  if (ending) {
    final keep = dated ? 'To keep Premium after that date' : 'To keep Premium';
    return switch (place) {
      BillingPlace.web =>
        'Your plan is billed on the web. $keep, turn renewal back on at '
            'chessever.com/account.',
      _ =>
        '${place.manager} manages this plan. $keep, turn renewal back on in '
            'your ${place.subscriptions}.',
    };
  }
  return switch (place) {
    BillingPlace.web =>
      'Your plan is billed on the web. Sign in at chessever.com/account to '
          'update your payment method, download invoices or cancel anytime. '
          'Changes reach the app within a few minutes.',
    BillingPlace.appStore =>
      'Apple manages this plan. To change or cancel it, open your App Store '
          'subscriptions and choose ChessEver.',
    BillingPlace.googlePlay =>
      'Google Play manages this plan. To change or cancel it, open your '
          'Google Play subscriptions and choose ChessEver.',
  };
}

/// Premium that was given, not bought: there is no store page to open.
class _GrantBody extends StatelessWidget {
  const _GrantBody();

  @override
  Widget build(BuildContext context) => Text(
    'Premium was added to your account, not bought in a store, so there’s '
    'nothing to manage or cancel.',
    style: AppTypography.textSmRegular.copyWith(
      color: context.colors.textPrimaryMuted,
      height: 1.45,
    ),
  );
}

/// Lifetime: nothing renews and nothing needs cancelling.
class _LifetimeBody extends StatelessWidget {
  const _LifetimeBody();

  @override
  Widget build(BuildContext context) {
    return Text(
      'Your Lifetime plan includes every Premium plan. Nothing renews, so '
      "there's nothing to manage or cancel.",
      style: AppTypography.textSmRegular.copyWith(
        color: context.colors.textPrimaryMuted,
        height: 1.45,
      ),
    );
  }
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
      child: GestureDetector(
        onTap: onTap,
        child: Container(
          padding: EdgeInsets.symmetric(horizontal: 20.sp, vertical: 13.sp),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(27.br),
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
