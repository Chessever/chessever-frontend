import 'package:chessever2/providers/auth_state_provider.dart';
import 'package:chessever2/services/analytics/telemetry.dart';
import 'package:chessever2/services/analytics/telemetry_events.dart';
import 'package:chessever2/screens/my_space/providers/my_repertoire_provider.dart';
import 'package:chessever2/screens/my_space/providers/repertoire_positions_provider.dart';
import 'package:chessever2/utils/haptic_feedback_service.dart';
import 'package:chessever2/widgets/alert_dialog/alert_modal.dart';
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

  /// Notify me is offered only where the server can keep the promise. A
  /// server without Repertoire alerts gets the plain star, as before the
  /// question existed. An unknown answer still asks: a failed Notify me
  /// says so and leaves the star off. Only a true answer is cached, so a
  /// session that probed before the server gained alerts asks again on
  /// the next tap instead of never offering Notify me.
  Future<bool> _alertsAvailable(String account) async {
    if (ref.read(repertoireAlertsAvailableProvider) == true) return true;
    final answer = await ref.read(repertoireAlertProbeProvider)(account);
    if (!mounted) return false;
    if (answer == true) {
      ref.read(repertoireAlertsAvailableProvider.notifier).state = true;
    }
    return answer ?? true;
  }

  /// A quiet star predates the server asking: its tap offers the choice
  /// it never got. Notify me upgrades it; the other button takes the
  /// star off, as a tap on a starred repertoire always did.
  Future<bool> _askUpgradeNotifications() async {
    return await showSmoothConfirmDialog(
          context: context,
          title: 'Get notifications for this repertoire?',
          confirmText: 'Notify me',
          cancelText: 'Turn off star',
        ) ==
        true;
  }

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
      if (current.openings.isEmpty &&
          ref.read(repertoirePositionsProvider(account)).isEmpty) {
        showAppSnack(
          context,
          'Save an opening or a position before starring your repertoire.',
        );
        return;
      }
      final enable = current.star == RepertoireStarChoice.off;
      final upgrade = current.star == RepertoireStarChoice.quiet;
      final notify =
          (enable &&
              await _alertsAvailable(account) &&
              mounted &&
              await askStarNotifications(
                context,
                subject: StarNotificationSubject.repertoire,
              )) ||
          (upgrade &&
              await _alertsAvailable(account) &&
              mounted &&
              await _askUpgradeNotifications());
      if (!mounted || ref.read(currentUserProvider)?.id != account) return;
      if (ref.read(provider).star != current.star) return;
      final choice = notify
          ? RepertoireStarChoice.notify
          : enable
          ? RepertoireStarChoice.quiet
          : RepertoireStarChoice.off;
      final saved = await ref.read(provider.notifier).setStar(choice);
      if (!mounted || ref.read(currentUserProvider)?.id != account) return;
      if (!saved) {
        showAppSnack(
          context,
          notify
              ? 'Could not turn on repertoire notifications. Try again or choose Just star.'
              : 'Could not update your repertoire star. Try again.',
          tone: AppSnackTone.danger,
        );
        return;
      }
      Telemetry.log(TelemetryEvents.repertoireStarToggled, {
        'is_starred': choice != RepertoireStarChoice.off,
        'star_choice': choice.name,
      });
      // A yes only reaches the reader if the account switch and this
      // device's permission allow it; that path shows its own hint when
      // the device refuses.
      if (notify) {
        await makeRepertoireStarReachable(
          container: ProviderScope.containerOf(context, listen: false),
          messenger: ScaffoldMessenger.maybeOf(context),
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
