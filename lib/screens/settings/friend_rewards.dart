import 'dart:async';
import 'package:chessever2/screens/webview/app_webview_screen.dart';
import 'package:chessever2/widgets/app_snack.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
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

final _rewards = FutureProvider.autoDispose
    .family<Map<String, dynamic>, String>((ref, id) async {
      final client = Supabase.instance.client;
      if (client.auth.currentUser?.id != id) {
        throw StateError('Account changed');
      }
      final timer = Timer(const Duration(minutes: 1), ref.invalidateSelf);
      ref.onDispose(timer.cancel);
      return await client.rpc('friend_dashboard') as Map<String, dynamic>;
    });

class FriendRewards extends HookConsumerWidget {
  const FriendRewards({super.key, this.profile = false});
  final bool profile;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final auth = _availableAuth();
    useStream(useMemoized(() => auth?.onAuthStateChange, [auth]));
    final user = auth?.currentUser;
    if (user == null || user.isAnonymous || user.emailConfirmedAt == null) {
      return profile
          ? const SizedBox.shrink()
          : const ListTile(
              title: Text('Referral'),
              subtitle: Text('Sign in with a verified account to earn points.'),
            );
    }
    final query = _rewards(user.id);
    Future<void> open(String page) async {
      await Navigator.of(context).push(
        MaterialPageRoute<void>(
          builder: (_) => AppWebViewScreen(
            url: Uri.https('chessever.com', '/app/$page', {'embedded': '1'}),
            owner: user.id,
          ),
        ),
      );
      if (context.mounted) ref.invalidate(query);
    }

    return ref
        .watch(query)
        .when(
          loading: () => const ListTile(title: Text('Loading rewards…')),
          error: (_, __) => ListTile(
            title: const Text('Retry loading rewards'),
            onTap: () => ref.invalidate(query),
            trailing: const Icon(Icons.refresh),
          ),
          data: (data) {
            if (data['available'] == false) return const SizedBox.shrink();
            final link = "https://chessever.com/r/${data['code']}";
            return Column(
              children: [
                if (!profile) ...[
                  ListTile(
                    title: const Text('Referral'),
                    subtitle: Text(link),
                    trailing: IconButton(
                      tooltip: 'Copy link',
                      icon: const Icon(Icons.copy),
                      onPressed: () async {
                        await Clipboard.setData(ClipboardData(text: link));
                        if (context.mounted) {
                          showAppSnack(context, 'Referral link copied');
                        }
                      },
                    ),
                  ),
                  ListTile(
                    title: const Text('View referral details'),
                    trailing: const Icon(Icons.chevron_right),
                    onTap: () => open('referrals'),
                  ),
                ],
                ListTile(
                  leading: const Icon(Icons.emoji_events_outlined),
                  title: const Text('Gamification points'),
                  subtitle: Text("${data['balance']} points"),
                  trailing: const Icon(Icons.chevron_right),
                  onTap: () => open('points'),
                ),
              ],
            );
          },
        );
  }
}
