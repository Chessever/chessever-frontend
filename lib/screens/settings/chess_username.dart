import 'package:chessever2/screens/my_prep/widgets/prep_dialogs.dart';
import 'package:chessever2/screens/settings/friend_rewards.dart';
import 'package:chessever2/screens/settings/widgets/invite_card.dart';
import 'package:chessever2/screens/settings/widgets/settings_primitives.dart';
import 'package:chessever2/theme/app_colors.dart';
import 'package:chessever2/utils/app_typography.dart';
import 'package:chessever2/utils/haptic_feedback_service.dart';
import 'package:chessever2/utils/responsive_helper.dart';
import 'package:chessever2/widgets/alert_dialog/alert_modal.dart';
import 'package:chessever2/widgets/app_snack.dart';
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

/// The username and the name shown with it, as everybody sees them.
typedef PublicName = ({String username, String? displayName});

final chessUsernameProvider = FutureProvider.autoDispose
    .family<PublicName, String>((ref, owner) async {
      final client = Supabase.instance.client;
      if (client.auth.currentUser?.id != owner) {
        throw StateError('Account changed');
      }
      final result =
          await client.rpc('my_chess_username') as Map<String, dynamic>;
      return (
        username: result['username'] as String,
        displayName: result['displayName'] as String?,
      );
    });

String _pageTitle({required bool invites}) =>
    invites ? 'Username and invites' : 'Username';

/// Settings' way to the reader's public profile: a row like the ones under
/// it, with the username as its second line. It keeps its place and height
/// while the username is loading or could not be loaded. An account that has
/// referrals reads here that they are behind it.
class ChessUsernameRow extends ConsumerWidget {
  const ChessUsernameRow({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final owner = ref.watch(chessUsernameOwnerProvider);
    if (owner == null) return const SizedBox.shrink();
    final name = ref.watch(chessUsernameProvider(owner)).valueOrNull?.username;
    final invites = watchFriendDashboard(ref, owner) != null;
    final line = name == null ? 'Your public name and link' : '@$name';
    return Padding(
      padding: EdgeInsets.only(bottom: 14.h),
      child: SettingsNavRow(
        icon: Icons.person_outline_rounded,
        title: _pageTitle(invites: invites),
        subtitle: invites ? '$line · 100 points per friend' : line,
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
/// the profile, pass its link on. An account in the referral pilot also
/// invites friends here.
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
    final name = username?.valueOrNull?.username;
    final rewards = owner == null ? null : watchFriendDashboard(ref, owner);
    final profile = Uri.https('chessever.com', '/@$name');
    final invite = Uri.https('chessever.com', '/r/$name');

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

    void share(BuildContext button, String text) {
      final box = button.findRenderObject() as RenderBox?;
      Share.share(
        text,
        // Where the sheet points on a tablet.
        sharePositionOrigin: box == null || !box.hasSize
            ? const Rect.fromLTWH(0, 0, 1, 1)
            : box.localToGlobal(Offset.zero) & box.size,
      );
    }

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
          _pageTitle(invites: rewards != null),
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
                      name: username?.valueOrNull,
                      failed: name == null && (username?.hasError ?? false),
                      onEdit: () => showAlertModal<void>(
                        context: context,
                        child: _UsernameDialog(owner: owner, name: name!),
                      ),
                      onRetry: () =>
                          ref.invalidate(chessUsernameProvider(owner)),
                      onView: view,
                      onShare: (button) => share(button, '$profile'),
                    ),
                    if (rewards != null) ...[
                      SizedBox(height: 14.h),
                      // Without a username yet the buttons keep their places
                      // and wait.
                      InviteCard(
                        joined: rewards['joined'] as int,
                        points: rewards['balance'] as int,
                        onInvite: name == null
                            ? null
                            : (button) => share(
                                button,
                                'I use ChessEver to follow live chess '
                                'tournaments. Join me here: $invite',
                              ),
                        onCopy: name == null
                            ? null
                            : () => copy(invite, 'Invite link copied'),
                        onShowCode: name == null
                            ? null
                            : () => showInviteCode(
                                context,
                                link: invite,
                                username: name,
                              ),
                        onOpenInvites: () =>
                            openFriendPage(context, ref, owner, 'referrals'),
                      ),
                    ],
                  ],
                ),
              ),
            ),
    );
  }
}

/// The username, what can be done with the profile, and who can see it.
class _UsernameCard extends StatelessWidget {
  const _UsernameCard({
    required this.name,
    required this.failed,
    required this.onEdit,
    required this.onRetry,
    required this.onView,
    required this.onShare,
  });

  final PublicName? name;
  final bool failed;
  final VoidCallback onEdit;
  final VoidCallback onRetry;
  final VoidCallback onView;
  final void Function(BuildContext button) onShare;

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final name = this.name;
    final handle = name?.username;
    final under = name != null
        ? name.displayName
        : failed
        ? 'Check your connection.'
        // Holds the line, so nothing moves when the name arrives.
        : ' ';
    return SettingCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      handle != null
                          ? '@$handle'
                          : failed
                          ? 'Could not load your username.'
                          : 'Loading…',
                      style: handle != null
                          ? AppTypography.textLgBold.copyWith(
                              color: colors.textPrimary,
                              // A long one still fits on a line.
                              fontSize: handle.length > 18 ? 15.f : null,
                            )
                          : AppTypography.textSmMedium.copyWith(
                              color: failed
                                  ? colors.textPrimary
                                  : colors.textSecondary,
                            ),
                    ),
                    if (under != null)
                      Text(
                        under,
                        style: AppTypography.textSmRegular.copyWith(
                          color: colors.textSecondary,
                          height: 1.35,
                        ),
                      ),
                  ],
                ),
              ),
              SizedBox(width: 12.w),
              TextButton(
                onPressed: name != null
                    ? onEdit
                    : failed
                    ? onRetry
                    : null,
                style: TextButton.styleFrom(
                  foregroundColor: colors.accentText,
                  disabledForegroundColor: context.textInk(0.4),
                  minimumSize: const Size(44, 44),
                  padding: const EdgeInsets.symmetric(horizontal: 8),
                  textStyle: AppTypography.textSmSemiBold,
                ),
                child: Text(failed && name == null ? 'Retry' : 'Edit'),
              ),
            ],
          ),
          SizedBox(height: 14.h),
          PlateButtonPair(
            first: (
              icon: Icons.visibility_outlined,
              label: 'View profile',
              onTap: name == null ? null : (_) => onView(),
            ),
            second: (
              icon: Icons.ios_share_rounded,
              label: 'Share profile',
              onTap: name == null ? null : onShare,
            ),
          ),
          SizedBox(height: 14.h),
          Text(
            'Anyone can see your name and username.',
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
    useListenable(input);
    final typed = input.text.trim().toLowerCase().replaceFirst(
      RegExp(r'^@'),
      '',
    );
    final wellFormed = RegExp(r'^[a-z][a-z0-9_]{2,23}$').hasMatch(typed);
    final canSave = wellFormed && typed != name && !saving.value;
    final warning =
        problem.value ??
        (wellFormed || typed.length < 3
            ? null
            : 'Use 3–24 letters (a–z), numbers or underscores. '
                  'Start with a letter.');

    Future<void> save() async {
      if (!canSave) return;
      saving.value = true;
      problem.value = null;
      try {
        final client = Supabase.instance.client;
        if (client.auth.currentUser?.id != owner) {
          throw StateError('Account changed');
        }
        await client.rpc(
          'my_chess_username',
          params: {'p_username': typed, 'p_expected_owner': owner},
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
        title: 'Change username',
        children: [
          TextField(
            controller: input,
            enabled: !saving.value,
            autofocus: true,
            autocorrect: false,
            enableSuggestions: false,
            textInputAction: TextInputAction.done,
            onChanged: (_) => problem.value = null,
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
          if (warning != null) ...[
            SizedBox(height: 10.h),
            Semantics(
              liveRegion: true,
              child: Text(
                warning,
                style: AppTypography.textXsRegular.copyWith(
                  color: colors.danger,
                  height: 16 / 12,
                ),
              ),
            ),
          ],
          SizedBox(height: 12.h),
          // The server resolves a profile by its current name only, and an
          // invite by every name the account ever had.
          Text(
            watchFriendDashboard(ref, owner) == null
                ? 'Old links to your profile will stop working.'
                : 'Invites you already sent keep working. Old links to your '
                      'profile will stop working.',
            style: AppTypography.textXsRegular.copyWith(
              color: colors.textSecondary,
              height: 16 / 12,
            ),
          ),
          SizedBox(height: 22.h),
          PrepDialogActions(
            confirmLabel: 'Save',
            busy: saving.value,
            onConfirm: canSave ? save : null,
            onCancel: () => Navigator.of(context).maybePop(),
          ),
        ],
      ),
    );
  }
}
