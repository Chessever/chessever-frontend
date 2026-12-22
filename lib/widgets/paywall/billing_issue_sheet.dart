import 'dart:async';
import 'dart:io' show Platform;

import 'package:chessever2/revenue_cat_service/current_plan.dart';
import 'package:chessever2/revenue_cat_service/subscribe_state.dart';
import 'package:chessever2/theme/app_colors.dart';
import 'package:chessever2/utils/app_typography.dart';
import 'package:chessever2/utils/responsive_helper.dart';
import 'package:chessever2/widgets/paywall/subscription_notice.dart';
import 'package:chessever2/widgets/smooth_bottom_sheet.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_hooks/flutter_hooks.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// SharedPreferences key for the "Remind me later" snooze timestamp.
const _kBillingIssueSnoozeKey = 'billing_issue_sheet_snoozed_until_ms';

/// How long to wait after the sheet closes (any way: button, swipe, barrier
/// tap) before showing it again. The popup is a nudge, not a wall —
/// surfacing it every app open would feel hostile. 24h gives the user time
/// to find their card and update it without our app interrupting them every
/// session.
const _kSnoozeDuration = Duration(hours: 24);

/// Imperatively show the billing-issue sheet. Reads provider, expiration and
/// management URL live from [subscriptionProvider]. Returns `true` if the
/// user tapped through to fix their payment method, `false` otherwise.
Future<bool> showBillingIssueSheet({required BuildContext context}) async {
  final result = await showGlassModalBottomSheet<bool>(
    context: context,
    useRootNavigator: true,
    isScrollControlled: true,
    useSafeArea: true,
    constraints: ResponsiveHelper.bottomSheetConstraints,
    builder: (_) => const _BillingIssueSheet(),
  );
  return result ?? false;
}

/// Mount this near the top of an authenticated screen (e.g. HomeScreen). It
/// silently watches the subscription provider and pops the billing-issue
/// sheet once the user enters a billing-grace window, then snoozes itself
/// for 24h after the sheet closes. The child renders unchanged.
class BillingIssueGate extends HookConsumerWidget {
  const BillingIssueGate({required this.child, super.key});

  final Widget child;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    ref.listen<SubscriptionState>(subscriptionProvider, (prev, next) {
      // Only react to transitions into the grace window — re-entering the
      // screen with the flag already set must not re-trigger the sheet.
      final wasInGrace = prev?.inBillingGracePeriod ?? false;
      if (wasInGrace) return;
      if (!next.inBillingGracePeriod) return;
      if (!next.isSubscribed) return;

      // Debug builds bypass premium gating elsewhere — keep this consistent
      // so devs aren't surprised by an unrelated popup.
      if (kDebugMode) return;

      unawaited(_maybeShow(context));
    });

    // Also surface the popup on a cold start where the flag is already set
    // when this gate mounts (e.g. user reopens the app a day after first
    // payment failure). Done once per mount via post-frame.
    final didCheckOnMount = useRef(false);
    final state = ref.read(subscriptionProvider);
    if (!didCheckOnMount.value &&
        state.isSubscribed &&
        state.inBillingGracePeriod &&
        !kDebugMode) {
      didCheckOnMount.value = true;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        unawaited(_maybeShow(context));
      });
    }

    return child;
  }

  Future<void> _maybeShow(BuildContext context) async {
    final prefs = await SharedPreferences.getInstance();
    final snoozedUntilMs = prefs.getInt(_kBillingIssueSnoozeKey) ?? 0;
    if (DateTime.now().millisecondsSinceEpoch < snoozedUntilMs) return;
    if (!context.mounted) return;
    await showBillingIssueSheet(context: context);
    // Snooze regardless of HOW the sheet closed — swipe-down and barrier
    // taps don't run the button handlers, and without this the popup would
    // re-fire on the next cold start or layout remount.
    final next = DateTime.now().add(_kSnoozeDuration).millisecondsSinceEpoch;
    await prefs.setInt(_kBillingIssueSnoozeKey, next);
  }
}

class _BillingIssueSheet extends ConsumerWidget {
  const _BillingIssueSheet();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final state = ref.watch(subscriptionProvider);
    // Whoever reported the failed payment, before the plan on show: a store
    // plan can be fine beside a web plan whose card was declined.
    final place =
        BillingPlace.known(null, state) ??
        BillingPlace.known(ref.watch(currentPlanProvider), state) ??
        BillingPlace.ofDevice(isIOS: Platform.isIOS);
    final topPadding = MediaQuery.paddingOf(context).top;

    return Padding(
      padding: EdgeInsets.only(top: topPadding + 80.h),
      // Frosted glass toned to the surface it was painted on (at 98%).
      child: GlassSheet(
        radius: 28.sp,
        tone: context.colors.surface,
        child: SafeArea(
          top: false,
          child: Padding(
            padding: EdgeInsets.fromLTRB(20.w, 12.h, 20.w, 12.h),
            child: SingleChildScrollView(
              keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Center(
                    child: Container(
                      width: 36.w,
                      height: 4.h,
                      decoration: BoxDecoration(
                        color: context.colors.textPrimary.withValues(
                          alpha: 0.2,
                        ),
                        borderRadius: BorderRadius.circular(2.br),
                      ),
                    ),
                  ),
                  SizedBox(height: 20.h),
                  const SubscriptionSheetTitle('Check your payment method'),
                  SizedBox(height: 16.h),
                  const SubscriptionNotice(
                    warning: true,
                    icon: Icons.credit_card_rounded,
                    title: 'You still have Premium',
                    detail: 'Your last payment didn’t go through.',
                  ),
                  SizedBox(height: 16.h),
                  Text(
                    billingIssueBody(place, state.expirationDate),
                    style: AppTypography.textSmRegular.copyWith(
                      color: context.colors.textPrimary.withValues(alpha: 0.78),
                      height: 1.45,
                    ),
                  ),
                  SizedBox(height: 20.h),
                  SubscriptionSheetButton(
                    label: place.openLabel,
                    onTap: () async {
                      Navigator.of(context, rootNavigator: true).pop(true);
                      await place.open(
                        managementUrl: state.managementUrl,
                        isIOS: Platform.isIOS,
                      );
                    },
                  ),
                  TextButton(
                    onPressed: () =>
                        Navigator.of(context, rootNavigator: true).pop(false),
                    style: TextButton.styleFrom(
                      minimumSize: Size(double.infinity, 48.h),
                      foregroundColor: context.colors.textPrimary.withValues(
                        alpha: 0.7,
                      ),
                    ),
                    child: Text(
                      'Remind me later',
                      style: AppTypography.textSmMedium,
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// Where to fix the payment, and until when Premium lasts without it.
@visibleForTesting
String billingIssueBody(
  BillingPlace place,
  DateTime? expiresAt, {
  DateTime? now,
}) {
  final until = expiresAt != null && expiresAt.isAfter(now ?? DateTime.now())
      ? ' after ${formatPlanDate(expiresAt)}'
      : '';
  return 'To keep access$until, update your payment method ${place.where}.';
}
