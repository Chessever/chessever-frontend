import 'package:chessever2/providers/auth_state_provider.dart';
import 'package:chessever2/screens/my_space/providers/my_repertoire_provider.dart';
import 'package:chessever2/utils/haptic_feedback_service.dart';
import 'package:chessever2/widgets/app_snack.dart';
import 'package:chessever2/widgets/auth/auth_upgrade_sheet.dart';
import 'package:chessever2/widgets/event_card/smart_event_star.dart';
import 'package:chessever2/widgets/star_notifications.dart';
import 'package:flutter/material.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';

class RepertoireStar extends ConsumerStatefulWidget {
  const RepertoireStar({super.key, required this.title});

  final String title;

  @override
  ConsumerState<RepertoireStar> createState() => _RepertoireStarState();
}

class _RepertoireStarState extends ConsumerState<RepertoireStar> {
  bool _busy = false;

  Future<void> _toggle() async {
    if (_busy) return;
    setState(() => _busy = true);
    try {
      HapticFeedbackService.pin();
      if (!await requireFullAuthGuard(context) || !mounted) return;
      final account = ref.read(currentUserProvider)?.id;
      if (account == null) return;
      final provider = myRepertoireProvider(account);
      final current = ref.read(provider);
      if (current.openings.isEmpty) {
        showAppSnack(
          context,
          'Add an opening before starring your repertoire.',
        );
        return;
      }
      final enable = current.star == RepertoireStarChoice.off;
      final wantsAlerts =
          enable &&
          await askStarNotifications(
            context,
            subject: StarNotificationSubject.repertoire,
          );
      if (!mounted || ref.read(currentUserProvider)?.id != account) return;
      final container = ProviderScope.containerOf(context, listen: false);
      final messenger = ScaffoldMessenger.maybeOf(context);
      final saved = await ref
          .read(provider.notifier)
          .setStar(
            !enable
                ? RepertoireStarChoice.off
                : wantsAlerts
                ? RepertoireStarChoice.notify
                : RepertoireStarChoice.quiet,
          );
      if (!mounted || ref.read(currentUserProvider)?.id != account) return;
      if (!saved) {
        showAppSnack(
          context,
          'Could not update your repertoire star. Try again.',
          tone: AppSnackTone.danger,
        );
      } else if (wantsAlerts) {
        await activateEventStarNotifications(
          container: container,
          messenger: messenger,
        );
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final account = ref.watch(currentUserProvider.select((user) => user?.id));
    final starred =
        account != null &&
        ref.watch(
          myRepertoireProvider(
            account,
          ).select((state) => state.star != RepertoireStarChoice.off),
        );
    return SmartEventStarButton(
      title: widget.title,
      starred: starred,
      onTap: _busy ? null : _toggle,
    );
  }
}
