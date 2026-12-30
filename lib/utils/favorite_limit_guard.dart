import 'package:chessever2/revenue_cat_service/subscribe_state.dart';
import 'package:chessever2/utils/favorite_constants.dart';
import 'package:chessever2/utils/logger/logger.dart';
import 'package:chessever2/utils/user_error_message.dart';
import 'package:chessever2/widgets/app_snack.dart';
import 'package:chessever2/widgets/paywall/premium_paywall_sheet.dart';
import 'package:flutter/material.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

/// Says that a heart could not be given or taken back.
void showFavoriteFailed(BuildContext context, Object error) => showAppSnack(
  context,
  userFacingError(error, fallback: "Couldn't update your favorites."),
  tone: AppSnackTone.danger,
);

/// Checks whether the user can add another favorite player. Never throws: a
/// limit that cannot be read is said, and the answer is false.
///
/// Onboarding enforces a hard cap of [kFreeFavoriteLimit] with a friendly
/// toast that names the limit, never a paywall, because there's no account
/// yet. In-app, only paid subscriptions bypass the cap. Free and
/// rewarded users get the subscription paywall at the limit.
///
/// When [currentSelectedCount] is provided (e.g. during onboarding where
/// selections are local), it is used instead of the provider count.
Future<bool> canAddMoreFavorites(
  BuildContext context,
  WidgetRef ref, {
  bool isOnboarding = false,
  int? currentSelectedCount,
}) async {
  if (isOnboarding) {
    final currentCount = currentSelectedCount ?? 0;
    if (currentCount < kFreeFavoriteLimit) return true;

    if (context.mounted) {
      showAppSnack(
        context,
        'Free accounts follow $kFreeFavoriteLimit players. Premium removes the limit.',
      );
    }
    return false;
  }

  final isSubscribed = ref.read(subscriptionProvider).isSubscribed;
  if (isSubscribed) return true;

  // Fresh server-side count. Reading the realtime AsyncNotifier's cached
  // length lags after a just-completed INSERT and let users slip in extra
  // favorites without the paywall firing — same race that affected the
  // saved-games guard. The onboarding path passes currentSelectedCount
  // (local) and bypasses this query.
  final int currentCount;
  if (currentSelectedCount != null) {
    currentCount = currentSelectedCount;
  } else {
    final supabase = Supabase.instance.client;
    final userId = supabase.auth.currentUser?.id;
    if (userId == null) return false;
    try {
      currentCount = await supabase
          .from('user_favorite_players')
          .count(CountOption.exact)
          .eq('user_id', userId)
          .timeout(const Duration(seconds: 15));
    } catch (error, stackTrace) {
      // Most hearts ask here before their own error handling begins: without
      // a connection they did nothing at all, and said nothing.
      talker.handle(error, stackTrace);
      if (context.mounted) showFavoriteFailed(context, error);
      return false;
    }
  }

  if (currentCount < kFreeFavoriteLimit) return true;

  if (!context.mounted) return false;
  return await showPremiumPaywallSheet(
    context: context,
    allowRewarded: false,
    trigger: PaywallTrigger.favorites,
  );
}
