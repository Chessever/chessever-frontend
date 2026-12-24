import 'dart:async';
import 'package:chessever2/screens/webview/app_webview_screen.dart';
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

/// The reader's points on the Profile pages. The referral link and its
/// details are in Settings, on the page behind Username.
class FriendRewards extends HookConsumerWidget {
  const FriendRewards({super.key});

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
    return ListTile(
      leading: const Icon(Icons.emoji_events_outlined),
      title: const Text('Gamification points'),
      subtitle: Text("${data['balance']} points"),
      trailing: const Icon(Icons.chevron_right),
      onTap: () => openFriendPage(context, ref, user.id, 'points'),
    );
  }
}

void refreshFriendRewards(WidgetRef ref) =>
    ref.invalidate(friendDashboardProvider);
