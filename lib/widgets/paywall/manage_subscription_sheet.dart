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
/// It leads with the state of the plan, then says what can be done about it.
/// Provider-aware, because where a subscription can be cancelled depends on
/// who bills it:
///   - **Stripe** (`provider == 'stripe'`, bought on the web/desktop): the
///     subscription does not exist in the phone's App Store / Play Store, so
///     we send the user to chessever.com/account, where they sign in and
///     cancel or manage in the Stripe customer portal.
///   - **App Store / Google Play** (`revenuecat` / `apple` / `google`): the
///     store owns the subscription. We name it and open its subscriptions.
///   - **A gift or a grant**, and **Lifetime**: nothing bills it. We say so,
///     and that an older subscription still has to be cancelled.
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
            _Status(plan: plan),
            SizedBox(height: 16.h),
            if (plan != null && (plan.isLifetime || plan.isComplimentary))
              _UnbilledBody(plan: plan)
            else
              _BilledBody(plan: plan),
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

/// The plan and what happens to it next.
class _Status extends StatelessWidget {
  const _Status({this.plan});

  /// Null without Premium.
  final CurrentPlan? plan;

  @override
  Widget build(BuildContext context) {
    final plan = this.plan;
    if (plan == null) {
      return Text(
        'No active subscription',
        style: AppTypography.textSmRegular.copyWith(
          color: context.colors.textPrimaryMuted,
        ),
      );
    }
    final (title, detail) = planStatus(plan);
    return SubscriptionNotice(
      icon: plan.isLifetime
          ? Icons.workspace_premium_outlined
          : plan.isComplimentary
          ? Icons.card_giftcard_rounded
          : plan.willRenew
          ? Icons.event_repeat_outlined
          : Icons.event_outlined,
      title: title,
      detail: detail,
    );
  }
}

/// The two lines of the plan's state. They read the plan's own dates, never
/// the account's: a gift or a web plan beside it can last longer, and a failed
/// payment the store is still retrying is not a cancelled plan.
@visibleForTesting
(String title, String detail) planStatus(CurrentPlan plan) {
  final period = plan.periodLabel;
  final head = period == null ? 'Premium' : 'Premium · $period';
  if (plan.isLifetime) return (head, 'Never renews.');
  final renewal = plan.renewalLine;
  if (plan.isComplimentary) return (head, ['Gift', ?renewal].join(' · '));
  // Nothing says who bills it, so nothing can be said about its charges.
  if (plan.willRenew || plan.store == PlanStore.unknown) {
    return (head, renewal ?? 'Active');
  }
  final ends = plan.expiresAt;
  if (ends == null) return (head, 'Renewal is off. No more charges.');
  final until = plan.accessUntil;
  return until != null && until.difference(ends) > const Duration(days: 1)
      ? (head, '$renewal. Renewal is off.')
      : (
          'Premium until ${formatPlanDate(ends)}',
          'Renewal is off. No more charges.',
        );
}

/// A recurring plan: who bills it and how to change it there.
class _BilledBody extends ConsumerWidget {
  const _BilledBody({this.plan});

  final CurrentPlan? plan;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final state = ref.watch(subscriptionProvider);
    final plan = this.plan;
    final isIOS = switch (plan?.deviceStore) {
      PlanStore.appStore || PlanStore.macAppStore => true,
      PlanStore.playStore => false,
      _ => Platform.isIOS,
    };
    final known = BillingPlace.known(plan, state);
    final place = known ?? BillingPlace.ofDevice(isIOS: isIOS);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text(
          known == null
              ? 'Premium is active on this account. Manage it where you '
                    'bought it.'
              : manageSubscriptionBody(
                  known,
                  ending: plan != null && !plan.willRenew,
                  dated: plan?.expiresAt != null,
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
            if (context.mounted) _closeIfOnTop(context);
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

/// Lifetime, a gift or a grant: it never bills, but it does not cancel an App
/// Store or Google Play subscription either, and the app cannot tell whether
/// one still bills: say so, and always lead to the store's subscriptions.
class _UnbilledBody extends ConsumerWidget {
  const _UnbilledBody({required this.plan});

  final CurrentPlan plan;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final style = AppTypography.textSmRegular.copyWith(
      color: context.colors.textPrimaryMuted,
      height: 1.45,
    );
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text(
          plan.isLifetime
              ? 'Your Lifetime plan includes every Premium plan and never '
                    'renews.'
              : 'Your Premium was a gift. It is not billed and does not renew.',
          style: style,
        ),
        SizedBox(height: 8.h),
        Text(
          'It does not cancel a monthly or annual subscription you started '
          'earlier. If you still have one, cancel it where you bought it, or '
          'it keeps renewing.',
          style: style,
        ),
        SizedBox(height: 20.h),
        SubscriptionSheetButton(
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

/// The outlined button under the primary one ("Switch to annual").
class _SecondaryAction extends StatelessWidget {
  const _SecondaryAction({required this.label, required this.onTap});

  final String label;
  final Future<void> Function() onTap;

  @override
  Widget build(BuildContext context) {
    return Semantics(
      button: true,
      child: TapOnce(
        onTap: onTap,
        builder: (context, tap) => GestureDetector(
          onTap: tap,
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
      ),
    );
  }
}
