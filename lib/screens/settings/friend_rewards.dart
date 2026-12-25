import 'dart:async';
import 'package:chessever2/screens/webview/app_webview_screen.dart';
import 'package:chessever2/theme/app_colors.dart';
import 'package:flutter/material.dart';
import 'package:flutter_hooks/flutter_hooks.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

GoTrueClient? _availableAuth() {
  try {
    return Supabase.instance.client.auth;
  } catch (_) {
    return null;
  }
}

final friendDashboardProvider = FutureProvider.autoDispose
    .family<Map<String, dynamic>, String>((ref, id) async {
      final client = Supabase.instance.client;
      if (client.auth.currentUser?.id != id) {
        throw StateError('Account changed');
      }
      final timer = Timer(const Duration(minutes: 1), ref.invalidateSelf);
      ref.onDispose(timer.cancel);
      return await client.rpc('friend_dashboard') as Map<String, dynamic>;
    });

/// The referral pilot's numbers for [owner], or null for an account that is
/// not in it.
///
/// A pilot: only an account the server says is in it sees anything, so not
/// while that is unknown either. A failed read asks again within a minute,
/// and what is on screen stays through a refresh.
Map<String, dynamic>? watchFriendDashboard(WidgetRef ref, String owner) {
  final data = ref.watch(friendDashboardProvider(owner)).valueOrNull;
  return data == null || data['available'] == false ? null : data;
}

/// Opens the website's [page] ('referrals', 'points') for [owner].
Future<void> openFriendPage(
  BuildContext context,
  WidgetRef ref,
  String owner,
  String page,
) async {
  await Navigator.of(context).push(
    MaterialPageRoute<void>(
      builder: (_) => AppWebViewScreen(
        url: Uri.https('chessever.com', '/app/$page', {'embedded': '1'}),
        owner: owner,
      ),
    ),
  );
  if (context.mounted) ref.invalidate(friendDashboardProvider(owner));
}

/// The reader's points on the Profile pages, in the [row] that page's own
/// rows are drawn with. The referral link and its details are in Settings, on
/// the page behind Username.
class FriendRewards extends HookConsumerWidget {
  const FriendRewards({
    super.key,
    required Widget Function(String, String, VoidCallback) row,
  }) : row = row;
  const FriendRewards.menu({super.key}) : row = null;

  final Widget Function(String title, String points, VoidCallback onTap)? row;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final auth = _availableAuth();
    useStream(useMemoized(() => auth?.onAuthStateChange, [auth]));
    final user = auth?.currentUser;
    if (user == null || user.isAnonymous || user.emailConfirmedAt == null) {
      return const SizedBox.shrink();
    }
    final data = watchFriendDashboard(ref, user.id);
    if (data == null) return const SizedBox.shrink();
    void openPoints() => openFriendPage(context, ref, user.id, 'points');
    final row = this.row;
    if (row == null) {
      final balance = data['balance'];
      return Semantics(
        container: true,
        button: true,
        label: '$balance ChessEver points, view history',
        excludeSemantics: true,
        onTap: openPoints,
        child: InkWell(
          onTap: openPoints,
          borderRadius: BorderRadius.circular(16),
          child: ConstrainedBox(
            constraints: const BoxConstraints(minWidth: 44, minHeight: 44),
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 8),
              child: FittedBox(
                fit: BoxFit.scaleDown,
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Icon(
                      Icons.toll_rounded,
                      color: context.colors.titleAccent,
                      size: 20,
                    ),
                    const SizedBox(width: 4),
                    Text(
                      '$balance',
                      style: TextStyle(
                        color: context.colors.textPrimary,
                        fontWeight: FontWeight.w600,
                        fontSize: 16,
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
    return row('ChessEver points', "${data['balance']} points", openPoints);
  }
}

void refreshFriendRewards(WidgetRef ref) =>
    ref.invalidate(friendDashboardProvider);
