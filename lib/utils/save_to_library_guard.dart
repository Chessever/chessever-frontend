import 'dart:async';

import 'package:chessever2/repository/library/models/library_folder.dart';
import 'package:chessever2/revenue_cat_service/subscribe_state.dart';
import 'package:chessever2/repository/library/library_repository.dart';
import 'package:chessever2/screens/library/providers/library_folders_provider.dart';
import 'package:chessever2/utils/library_utils.dart';
import 'package:chessever2/utils/logger/logger.dart';
import 'package:chessever2/utils/user_error_message.dart';
import 'package:chessever2/widgets/app_snack.dart';
import 'package:chessever2/widgets/paywall/premium_paywall_sheet.dart';
import 'package:flutter/material.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';

/// A limit is being looked up on the server for a tap. The next tap waits for
/// its answer: two quick ones used to pass the check side by side, save the
/// game twice and close a second screen.
bool _checkingLimit = false;

/// Reads what a limit is measured against, for one tap at a time. Null for the
/// second of two taps, and when the server cannot be reached, which is said.
Future<T?> _readForLimit<T>(
  BuildContext context,
  Future<T> Function() read,
) async {
  if (_checkingLimit) return null;
  _checkingLimit = true;
  try {
    // A request on a dead line can hang for minutes, and no tap would do
    // anything until it gave up.
    return await read().timeout(const Duration(seconds: 15));
  } catch (error, stackTrace) {
    talker.handle(error, stackTrace);
    if (context.mounted) {
      showAppSnack(
        context,
        userFacingError(
          error,
          fallback: 'Could not reach your library. Please try again.',
        ),
        tone: AppSnackTone.danger,
      );
    }
    return null;
  } finally {
    _checkingLimit = false;
  }
}

/// Whether the user is allowed to save [gamesToAdd] more games to their library.
///
/// Paid subscribers always pass. Free and rewarded users are capped at
/// [kFreeSavedGamesLimit]
/// total saved games across every database; when adding [gamesToAdd] would
/// push the total above the cap, the paywall is shown and the future resolves
/// to whether the user subscribed during that sheet.
///
/// [gamesToAdd] is the count being added in this operation (1 for a single
/// save, N for a bulk/import action). The lookup uses the nearest
/// [ProviderScope] so this can be called from places that don't have a
/// `WidgetRef` (e.g. top-level `showXxxSheet` functions).
///
/// The count comes from a **fresh server-side COUNT** rather than the cached
/// realtime stream provider. The stream lags behind a just-completed save by
/// the round-trip time of Supabase realtime, which let free users squeak in
/// an 11th game without the paywall firing.
///
/// Never throws. The second of two quick taps gets false, and so does a phone
/// without a connection, after a message that says so.
Future<bool> canSaveMoreGames(
  BuildContext context, {
  int gamesToAdd = 1,
}) async {
  final container = ProviderScope.containerOf(context, listen: false);

  if (container.read(subscriptionProvider).isSubscribed) return true;

  final repository = container.read(libraryRepositoryProvider);
  final currentCount = await _readForLimit(
    context,
    repository.getTotalAnalysisCountForCurrentUser,
  );
  if (currentCount == null) return false;
  if (currentCount + gamesToAdd <= kFreeSavedGamesLimit) return true;

  if (!context.mounted) return false;
  return await showPremiumPaywallSheet(
    context: context,
    allowRewarded: false,
    trigger: PaywallTrigger.database,
  );
}

/// Whether the user may create another database: always with a subscription,
/// up to [kFreeBookCreationLimit] of their own without. Past it the paywall
/// opens and the answer is false. Never throws, as [canSaveMoreGames].
///
/// [folders] reads the user's folders; the live list by default.
Future<bool> canCreateMoreDatabases(
  BuildContext context, {
  Future<List<LibraryFolder>> Function()? folders,
}) async {
  final container = ProviderScope.containerOf(context, listen: false);
  if (container.read(subscriptionProvider).isSubscribed) return true;

  final nodes = await _readForLimit<List<LibraryFolder>>(
    context,
    folders ?? () => container.read(libraryFoldersStreamProvider.future),
  );
  if (nodes == null) return false;
  if (ownedDatabaseCount(nodes) < kFreeBookCreationLimit) return true;

  if (!context.mounted) return false;
  await showPremiumPaywallSheet(
    context: context,
    allowRewarded: false,
    trigger: PaywallTrigger.database,
  );
  return false;
}
