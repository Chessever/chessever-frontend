import 'package:chessever2/screens/my_prep/widgets/prep_dialogs.dart';
import 'package:chessever2/screens/settings/friend_rewards.dart';
import 'package:chessever2/screens/settings/widgets/settings_primitives.dart';
import 'package:chessever2/theme/app_colors.dart';
import 'package:chessever2/utils/app_typography.dart';
import 'package:chessever2/utils/haptic_feedback_service.dart';
import 'package:chessever2/utils/responsive_helper.dart';
import 'package:chessever2/widgets/alert_dialog/alert_modal.dart';
import 'package:chessever2/widgets/app_snack.dart';
import 'package:chessever2/widgets/main_button.dart';
import 'package:chessever2/widgets/search_mode/search_mode.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_hooks/flutter_hooks.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:share_plus/share_plus.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:url_launcher/url_launcher.dart';

/// The signed-in account that has a public username, or null: the server
/// gives one to every account with a confirmed email, and to no other.
final chessUsernameOwnerProvider = Provider.autoDispose<String?>((ref) {
  final GoTrueClient auth;
  try {
    auth = Supabase.instance.client.auth;
  } catch (_) {
    return null;
  }
  String? owner() {
    final user = auth.currentUser;
    return user == null || user.isAnonymous || user.emailConfirmedAt == null
        ? null
        : user.id;
  }

  final changes = auth.onAuthStateChange.listen(
    (_) => ref.state = owner(),
    onError: (Object _) {},
  );
  ref.onDispose(changes.cancel);
  return owner();
});

final chessUsernameProvider = FutureProvider.autoDispose.family<String, String>(
  (ref, owner) async {
    final client = Supabase.instance.client;
    if (client.auth.currentUser?.id != owner) {
      throw StateError('Account changed');
    }
    final result =
        await client.rpc('my_chess_username') as Map<String, dynamic>;
    return result['username'] as String;
  },
);

/// Settings' way to the reader's public profile: a row like the ones under
/// it, with the username as its second line. It keeps its place and height
/// while the username is loading or could not be loaded.
class ChessUsernameRow extends ConsumerWidget {
  const ChessUsernameRow({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final owner = ref.watch(chessUsernameOwnerProvider);
    if (owner == null) return const SizedBox.shrink();
    final name = ref.watch(chessUsernameProvider(owner)).valueOrNull;
    return Padding(
      padding: EdgeInsets.only(bottom: 14.h),
      child: SettingsNavRow(
        icon: Icons.person_outline_rounded,
        title: 'Username',
        subtitle: name == null ? 'Your public name and link' : '@$name',
        onTap: () {
          HapticFeedbackService.navigation();
          Navigator.of(context).push(
            MaterialPageRoute<void>(builder: (_) => const ChessUsernamePage()),
          );
        },
      ),
    );
  }
}

/// The reader's public username and everything done with it: change it, see
/// the profile, pass its link on. An account in the referral pilot also has
/// its referral link and points here.
class ChessUsernamePage extends HookConsumerWidget {
  const ChessUsernamePage({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final colors = context.colors;
    final owner = ref.watch(chessUsernameOwnerProvider);
    final username = owner == null
        ? null
        : ref.watch(chessUsernameProvider(owner));
    // Opening the page is a fresh try after one that failed in Settings.
    useEffect(() {
      if (owner != null && (username?.hasError ?? false)) {
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (context.mounted) ref.invalidate(chessUsernameProvider(owner));
        });
      }
      return null;
    }, [owner]);
    final name = username?.valueOrNull;
    final rewards = owner == null ? null : watchFriendDashboard(ref, owner);
    final profile = Uri.https('chessever.com', '/@$name');

    Future<void> copy(Uri link, String said) async {
      HapticFeedbackService.selection();
      await Clipboard.setData(ClipboardData(text: link.toString()));
      if (context.mounted) showAppSnack(context, said);
    }

    Future<void> view() async {
      try {
        if (await launchUrl(profile, mode: LaunchMode.externalApplication)) {
          return;
        }
      } catch (_) {}
      if (context.mounted) {
        showAppSnack(
          context,
          'Could not open your profile. Copy the link instead.',
        );
      }
    }

    void share(BuildContext row) {
      final box = row.findRenderObject() as RenderBox?;
      Share.share(
        profile.toString(),
        // Where the sheet points on a tablet.
        sharePositionOrigin: box == null || !box.hasSize
            ? const Rect.fromLTWH(0, 0, 1, 1)
            : box.localToGlobal(Offset.zero) & box.size,
      );
    }

    // Without a username yet the rows keep their places and wait.
    VoidCallback? ready(VoidCallback action) => name == null ? null : action;

    final side = ResponsiveHelper.adaptive(phone: 20.sp, tablet: 32.sp);
    return Scaffold(
      backgroundColor: colors.background,
      appBar: AppBar(
        automaticallyImplyLeading: false,
        leadingWidth:
            SearchHeaderMetrics.leadingInset + SearchHeaderMetrics.backTarget,
        leading: const Align(
          alignment: AlignmentDirectional.centerEnd,
          child: PageBackButton(),
        ),
        title: Text(
          'Username',
          style: AppTypography.textLgMedium.copyWith(
            color: colors.textPrimary,
            fontSize: 16.f,
          ),
        ),
        backgroundColor: colors.background,
        foregroundColor: colors.textPrimary,
        centerTitle: false,
      ),
      body: owner == null
          ? null
          : Center(
              child: ConstrainedBox(
                constraints: BoxConstraints(
                  maxWidth: ResponsiveHelper.contentMaxWidth,
                ),
                child: ListView(
                  padding: EdgeInsets.fromLTRB(
                    side,
                    16.sp,
                    side,
                    16.sp + MediaQuery.viewPaddingOf(context).bottom,
                  ),
                  children: [
                    _UsernameCard(
                      name: name,
                      failed: name == null && (username?.hasError ?? false),
                      onEdit: () => showAlertModal<void>(
                        context: context,
                        child: _UsernameDialog(owner: owner, name: name!),
                      ),
                      onRetry: () =>
                          ref.invalidate(chessUsernameProvider(owner)),
                    ),
                    SizedBox(height: 24.h),
                    SettingsNavRow(
                      icon: Icons.open_in_new_rounded,
                      title: 'View profile',
                      onTap: ready(view),
                    ),
                    SizedBox(height: 14.h),
                    SettingsNavRow(
                      icon: Icons.link_rounded,
                      title: 'Copy profile link',
                      opens: false,
                      onTap: ready(() => copy(profile, 'Profile link copied')),
                    ),
                    SizedBox(height: 14.h),
                    Builder(
                      builder: (row) => SettingsNavRow(
                        icon: Icons.ios_share_rounded,
                        title: 'Share profile link',
                        opens: false,
                        onTap: ready(() => share(row)),
                      ),
                    ),
                    if (rewards != null) ...[
                      SizedBox(height: 24.h),
                      SettingsNavRow(
                        icon: Icons.person_add_alt_rounded,
                        title: 'Copy referral link',
                        opens: false,
                        onTap: ready(
                          () => copy(
                            Uri.https('chessever.com', '/r/$name'),
                            'Referral link copied',
                          ),
                        ),
                      ),
                      SizedBox(height: 14.h),
                      SettingsNavRow(
                        icon: Icons.group_outlined,
                        title: 'Referral details',
                        onTap: () =>
                            openFriendPage(context, ref, owner, 'referrals'),
                      ),
                      SizedBox(height: 14.h),
                      SettingsNavRow(
                        icon: Icons.emoji_events_outlined,
                        title: 'Gamification points',
                        subtitle: "${rewards['balance']} points",
                        onTap: () =>
                            openFriendPage(context, ref, owner, 'points'),
                      ),
                    ],
                  ],
                ),
              ),
            ),
    );
  }
}

/// The username, its Edit button and who can see it.
class _UsernameCard extends StatelessWidget {
  const _UsernameCard({
    required this.name,
    required this.failed,
    required this.onEdit,
    required this.onRetry,
  });

  final String? name;
  final bool failed;
  final VoidCallback onEdit;
  final VoidCallback onRetry;

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final name = this.name;
    return SettingCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(
                child: Text(
                  name != null
                      ? '@$name'
                      : failed
                      ? 'Could not load your username.'
                      : 'Loading…',
                  style:
                      (name != null
                              ? AppTypography.textLgBold
                              : AppTypography.textSmMedium)
                          .copyWith(
                            color: name != null
                                ? colors.textPrimary
                                : colors.textSecondary,
                          ),
                ),
              ),
              SizedBox(width: 12.w),
              FilledButton(
                onPressed: name != null
                    ? onEdit
                    : failed
                    ? onRetry
                    : null,
                style: mainButtonStyle(
                  context,
                  minimumSize: const Size(64, 44),
                ),
                child: Text(failed ? 'Retry' : 'Edit'),
              ),
            ],
          ),
          SizedBox(height: 10.h),
          Text(
            'Your name and username are public.',
            style: AppTypography.textXsRegular.copyWith(
              color: colors.textSecondary,
              height: 16 / 12,
            ),
          ),
        ],
      ),
    );
  }
}

class _UsernameDialog extends HookConsumerWidget {
  const _UsernameDialog({required this.owner, required this.name});

  final String owner;
  final String name;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final colors = context.colors;
    final input = useTextEditingController(text: name);
    final saving = useState(false);
    final problem = useState<String?>(null);

    Future<void> save() async {
      if (saving.value) return;
      final value = input.text.trim().toLowerCase().replaceFirst(
        RegExp(r'^@'),
        '',
      );
      if (!RegExp(r'^[a-z][a-z0-9_]{2,23}$').hasMatch(value)) {
        problem.value =
            'Use 3–24 letters (a–z), numbers or underscores. Start with a letter.';
        return;
      }
      saving.value = true;
      problem.value = null;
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
        ref.invalidate(chessUsernameProvider(owner));
        refreshFriendRewards(ref);
        Navigator.of(context).pop();
        return;
      } on PostgrestException catch (e) {
        if (!context.mounted) return;
        problem.value = switch (e.code) {
          '23505' => 'That username is taken. Try another.',
          '22023' => 'That username is reserved. Try another.',
          'P0001' => 'Too many username changes. Try again later.',
          _ => 'Could not save your username. Please try again.',
        };
      } catch (_) {
        if (!context.mounted) return;
        problem.value = 'Could not save your username. Please try again.';
      }
      saving.value = false;
    }

    return PopScope(
      canPop: !saving.value,
      child: PrepDialogCard(
        icon: Icon(
          Icons.alternate_email_rounded,
          color: colors.textPrimary,
          size: 22.sp,
        ),
        title: 'Username',
        subtitle: watchFriendDashboard(ref, owner) == null
            ? null
            : 'Old referral links keep working.',
        children: [
          TextField(
            controller: input,
            enabled: !saving.value,
            autofocus: true,
            autocorrect: false,
            enableSuggestions: false,
            textInputAction: TextInputAction.done,
            onSubmitted: (_) => save(),
            style: AppTypography.textMdMedium.copyWith(
              color: colors.textPrimary,
            ),
            cursorColor: colors.accentText,
            decoration: prepInputDecoration(
              context,
              hint: 'username',
            ).copyWith(prefixText: '@'),
          ),
          if (problem.value case final text?) ...[
            SizedBox(height: 10.h),
            Semantics(
              liveRegion: true,
              child: Text(
                text,
                style: AppTypography.textXsRegular.copyWith(
                  color: colors.danger,
                  height: 16 / 12,
                ),
              ),
            ),
          ],
          SizedBox(height: 24.h),
          PrepDialogActions(
            confirmLabel: 'Save',
            busy: saving.value,
            onConfirm: saving.value ? null : save,
            onCancel: () => Navigator.of(context).maybePop(),
          ),
        ],
      ),
    );
  }
}
