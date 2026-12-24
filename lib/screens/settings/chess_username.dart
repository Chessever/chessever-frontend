import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_hooks/flutter_hooks.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:url_launcher/url_launcher.dart';
import 'friend_rewards.dart' show refreshFriendRewards;

GoTrueClient? _auth() {
  try {
    return Supabase.instance.client.auth;
  } catch (_) {
    return null;
  }
}

final _identity = FutureProvider.autoDispose.family<String, String>((
  ref,
  owner,
) async {
  final client = Supabase.instance.client;
  if (client.auth.currentUser?.id != owner) throw StateError('Account changed');
  final result = await client.rpc('my_chess_username') as Map<String, dynamic>;
  return result['username'] as String;
});

class ChessUsernameSettings extends HookConsumerWidget {
  const ChessUsernameSettings({super.key});
  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final auth = _auth();
    useStream(useMemoized(() => auth?.onAuthStateChange, [auth]));
    final user = auth?.currentUser;
    if (user == null || user.isAnonymous || user.emailConfirmedAt == null) {
      return const SizedBox.shrink();
    }
    final query = _identity(user.id);
    return ref
        .watch(query)
        .when(
          loading: () => const SizedBox.shrink(),
          error: (_, __) =>
              _action('Retry loading username', () => ref.invalidate(query)),
          data: (name) => _Editor(
            key: ValueKey((user.id, name)),
            owner: user.id,
            name: name,
          ),
        );
  }
}

class _Editor extends HookConsumerWidget {
  const _Editor({super.key, required this.owner, required this.name});
  final String owner;
  final String name;
  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final editing = useState(false);
    final saving = useState(false);
    final input = useTextEditingController(text: name);
    final message = useState<String?>(null);
    final profile = Uri.https('chessever.com', '/@$name');
    final invite = Uri.https('chessever.com', '/r/$name');
    Future<void> copy(Uri url) async {
      await Clipboard.setData(ClipboardData(text: url.toString()));
      if (context.mounted) {
        message.value = url == profile
            ? 'Profile link copied.'
            : 'Referral link copied.';
      }
    }

    Future<void> save() async {
      final value = input.text.trim().toLowerCase().replaceFirst(
        RegExp(r'^@'),
        '',
      );
      if (!RegExp(r'^[a-z][a-z0-9_]{2,23}$').hasMatch(value)) {
        message.value =
            'Use 3–24 letters (a–z), numbers or underscores. Start with a letter.';
        return;
      }
      if (saving.value) return;
      saving.value = true;
      message.value = null;
      try {
        final client = Supabase.instance.client;
        if (client.auth.currentUser?.id != owner) {
          throw StateError('Account changed');
        }
        await client.rpc(
          'my_chess_username',
          params: {'p_username': value, 'p_expected_owner': owner},
        );
        if (!context.mounted) return;
        editing.value = false;
        ref.invalidate(_identity(owner));
        refreshFriendRewards(ref);
      } on PostgrestException catch (e) {
        if (context.mounted) {
          message.value = switch (e.code) {
            '23505' => 'That username is taken. Try another.',
            '22023' => 'That username is reserved. Try another.',
            'P0001' => 'Too many username changes. Try again later.',
            _ => 'Could not save your username. Please try again.',
          };
        }
      } catch (_) {
        if (context.mounted) {
          message.value = 'Could not save your username. Please try again.';
        }
      } finally {
        if (context.mounted) saving.value = false;
      }
    }

    final caption = TextStyle(
      color: Theme.of(context).colorScheme.onSurfaceVariant,
      fontSize: 13,
      height: 1.45,
    );
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            'ChessEver username',
            style: TextStyle(
              color: Theme.of(context).colorScheme.onSurface,
              fontWeight: FontWeight.w600,
              fontSize: 15,
            ),
          ),
          const SizedBox(height: 6),
          if (editing.value) ...[
            Text(
              'Your display name and @username are public. Old referral links keep working.',
              style: caption,
            ),
            const SizedBox(height: 10),
            TextField(
              controller: input,
              enabled: !saving.value,
              autocorrect: false,
              enableSuggestions: false,
              decoration: const InputDecoration(
                prefixText: '@',
                labelText: 'Username',
                border: OutlineInputBorder(),
              ),
              onSubmitted: (_) => save(),
            ),
            const SizedBox(height: 10),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                _action(
                  saving.value ? 'Saving…' : 'Save username',
                  saving.value ? null : save,
                  primary: true,
                ),
                _action(
                  'Cancel',
                  saving.value
                      ? null
                      : () {
                          message.value = null;
                          editing.value = false;
                        },
                ),
              ],
            ),
          ] else ...[
            Text(
              '@$name',
              style: TextStyle(
                color: Theme.of(context).colorScheme.onSurface,
                fontWeight: FontWeight.w600,
                fontSize: 18,
              ),
            ),
            const SizedBox(height: 4),
            Text('Your display name and username are public.', style: caption),
            const SizedBox(height: 10),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                _action('Edit', () {
                  input.text = name;
                  message.value = null;
                  editing.value = true;
                }),
                _action('View profile', () async {
                  try {
                    if (await launchUrl(
                      profile,
                      mode: LaunchMode.externalApplication,
                    )) {
                      return;
                    }
                  } catch (_) {}
                  if (context.mounted) {
                    message.value =
                        'Could not open your profile. Copy the link instead.';
                  }
                }),
                _action('Copy profile link', () => copy(profile)),
                _action('Copy referral link', () => copy(invite)),
              ],
            ),
          ],
          if (message.value != null) ...[
            const SizedBox(height: 8),
            Semantics(
              liveRegion: true,
              child: Text(message.value!, style: caption),
            ),
          ],
        ],
      ),
    );
  }
}

Widget _action(String label, VoidCallback? onPress, {bool primary = false}) =>
    primary
    ? FilledButton(onPressed: onPress, child: Text(label))
    : TextButton(onPressed: onPress, child: Text(label));
