import 'dart:async';
import 'package:chessever2/screens/webview/app_webview_screen.dart';
import 'package:chessever2/theme/app_colors.dart';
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
  const FriendRewards({super.key, this.profile = false}) : _inline = false;
  const FriendRewards.menu({super.key}) : profile = true, _inline = true;

  final bool _inline;
  final bool profile;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final auth = _availableAuth();
    useStream(useMemoized(() => auth?.onAuthStateChange, [auth]));
    final user = auth?.currentUser;
    if (user == null || user.isAnonymous || user.emailConfirmedAt == null) {
      return const SizedBox.shrink();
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

    // A pilot: only an account the server says is in it sees anything, so not
    // while that is unknown either. A failed read asks again within a minute,
    // and what is on screen stays through a refresh.
    final data = ref.watch(query).valueOrNull;
    if (data == null || data['available'] == false) {
      return const SizedBox.shrink();
    }
    if (_inline) {
      final balance = data['balance'];
      return Semantics(
        container: true,
        button: true,
        label: '$balance ChessEver points, view history',
        excludeSemantics: true,
        onTap: () => open('points'),
        child: InkWell(
          onTap: () => open('points'),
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
          title: const Text('ChessEver points'),
          subtitle: Text("${data['balance']} points"),
          trailing: const Icon(Icons.chevron_right),
          onTap: () => open('points'),
        ),
      ],
    );
  }
}

void refreshFriendRewards(WidgetRef ref) => ref.invalidate(_rewards);
