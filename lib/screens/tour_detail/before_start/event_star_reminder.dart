import 'dart:async';

import 'package:chessever2/providers/event_mute_provider.dart';
import 'package:chessever2/providers/favorite_events_provider.dart';
import 'package:chessever2/providers/notification_permission_provider.dart';
import 'package:chessever2/providers/notification_preferences_provider.dart';
import 'package:chessever2/providers/starred_events_provider.dart';
import 'package:chessever2/repository/favorites/models/favorite_event.dart';
import 'package:chessever2/repository/supabase/group_broadcast/group_broadcast.dart';
import 'package:chessever2/screens/group_event/model/tour_event_card_model.dart';
import 'package:chessever2/screens/tour_detail/before_start/event_schedule.dart';
import 'package:chessever2/theme/app_colors.dart';
import 'package:chessever2/utils/favorite_alerts.dart';
import 'package:chessever2/utils/app_typography.dart';
import 'package:chessever2/utils/event_time_control.dart';
import 'package:chessever2/utils/responsive_helper.dart';
import 'package:chessever2/utils/svg_asset.dart';
import 'package:chessever2/utils/user_error_message.dart';
import 'package:chessever2/widgets/app_button.dart';
import 'package:chessever2/widgets/app_snack.dart';
import 'package:chessever2/widgets/event_card/event_context_menu.dart';
import 'package:chessever2/widgets/star_notifications.dart';
import 'package:chessever2/widgets/svg_widget.dart';
import 'package:flutter/material.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';

/// What stands between a starred event and its alerts.
enum StarAlertsHold {
  /// Nothing: an alert when each round starts.
  none,

  /// The phone does not let ChessEver notify.
  phone,

  /// The reader's own choice: "Just star", a muted event, or starred-event
  /// alerts switched off for the account.
  choice,

  /// Alerts are on, except for a time control the event is played at.
  timeControl,
}

/// The time controls whose alerts the star brings: those of the schedule, or
/// the event's own where no clock or name says, as the alerts themselves do.
Set<TimeControlBucket> starAlertKinds(
  List<EventScheduleLane> lanes,
  String? eventTimeControl,
) {
  final kinds = {
    for (final lane in lanes)
      for (final day in lane.days) ?day.kind,
  };
  return lanes.isEmpty || kinds.isNotEmpty
      ? kinds
      : {?timeControlBucketFor(eventTimeControl)};
}

/// When the alerts of an event come, in a few words.
@visibleForTesting
String starAlertsNote(EventAlerts alerts) {
  final reminder = '${alerts.reminder} min before each round';
  if (alerts.start) {
    return alerts.reminder > 0
        ? '$reminder, and when it starts'
        : 'When each round starts';
  }
  if (!alerts.result) return reminder;
  return alerts.reminder > 0
      ? '$reminder, and its result'
      : 'When each round ends';
}

@visibleForTesting
({StarAlertsHold hold, Set<TimeControlBucket> silent}) resolveStarAlerts({
  required FavoriteEvent star,
  required bool muted,
  required bool? permission,
  required NotificationPreferences? preferences,
  required Set<TimeControlBucket> kinds,
}) {
  final silent = {
    // An event with its own alerts stands above the account's time controls.
    if (preferences != null && ownEventAlerts(star) == null)
      for (final kind in kinds)
        if (!switch (kind) {
          TimeControlBucket.classical => preferences.seClassical,
          TimeControlBucket.rapid => preferences.seRapid,
          TimeControlBucket.blitz => preferences.seBlitz,
        })
          kind,
  };
  final StarAlertsHold hold;
  if (permission == false) {
    // Unknown (null) is not a refusal: say nothing until the phone answers.
    hold = StarAlertsHold.phone;
  } else if (!starNotificationsEnabled(star) ||
      eventAlertsOf(star, preferences).isQuiet ||
      muted ||
      preferences?.favoriteEventAlerts == false) {
    hold = StarAlertsHold.choice;
  } else {
    hold = silent.isEmpty ? StarAlertsHold.none : StarAlertsHold.timeControl;
  }
  return (hold: hold, silent: silent);
}

/// "Star and remind me", and once starred whether the alerts will come. The
/// tap is the answer to the alerts question, so only the phone's own
/// permission question can follow it.
class EventStarReminder extends ConsumerStatefulWidget {
  const EventStarReminder({
    super.key,
    required this.broadcast,
    required this.kinds,
    this.heart = false,
  });

  final GroupBroadcast broadcast;

  /// Drawn with a heart, as following somebody is everywhere else, and in
  /// those words.
  final bool heart;

  /// The time controls the event is played at.
  final Set<TimeControlBucket> kinds;

  @override
  ConsumerState<EventStarReminder> createState() => _EventStarReminderState();
}

class _EventStarReminderState extends ConsumerState<EventStarReminder> {
  bool _busy = false;

  Future<void> _run(Future<void> Function() action) async {
    if (_busy) return;
    setState(() => _busy = true);
    try {
      await action();
    } catch (error) {
      if (mounted) {
        showAppSnack(
          context,
          userFacingError(
            error,
            fallback: 'Could not change notifications. Try again.',
          ),
          tone: AppSnackTone.danger,
        );
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _toggleStar() => _run(
    () => toggleEventFavorite(
      context: context,
      ref: ref,
      model: GroupEventCardModel.fromGroupBroadcast(widget.broadcast, const []),
      notify: true,
    ),
  );

  Future<void> _turnOn(
    FavoriteEvent star,
    StarAlertsHold hold,
    Set<TimeControlBucket> silent,
  ) => _run(() async {
    if (hold != StarAlertsHold.timeControl) {
      await turnOnEventStarAlerts(
        container: ProviderScope.containerOf(context, listen: false),
        star: star,
        groupBroadcastId: widget.broadcast.id,
      );
      return;
    }
    final settings = ref.read(notificationPreferencesProvider.notifier);
    for (final kind in silent) {
      await switch (kind) {
        TimeControlBucket.classical => settings.setSeClassical(true),
        TimeControlBucket.rapid => settings.setSeRapid(true),
        TimeControlBucket.blitz => settings.setSeBlitz(true),
      };
    }
  });

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final id = widget.broadcast.id;
    final heart = widget.heart;
    final stars = ref.watch(favoriteEventsProvider);
    // Not drawn as unstarred while the stars are still being read.
    if (!stars.hasValue && stars.isLoading) return SizedBox(height: 52.h);
    final star = eventStarFor(
      stars.valueOrNull ?? const [],
      id: id,
      name: widget.broadcast.name,
    );

    if (star == null) {
      final ink = colors.inkOnAccent;
      return Semantics(
        button: true,
        label: heart ? 'Follow this event' : 'Star and remind me',
        excludeSemantics: true,
        onTap: _busy ? null : () => unawaited(_toggleStar()),
        child: AppButton(
          text: heart ? 'Follow this event' : 'Star and remind me',
          isLoading: _busy,
          icon: SvgWidget(
            heart ? SvgAsset.favouriteIcon2 : SvgAsset.starIcon,
            height: 20.sp,
            width: 20.sp,
            colorFilter: ColorFilter.mode(ink, BlendMode.srcIn),
          ),
          onPressed: () => unawaited(_toggleStar()),
        ),
      );
    }

    final preferences = ref.watch(notificationPreferencesProvider).valueOrNull;
    final (:hold, :silent) = resolveStarAlerts(
      star: star,
      muted: ref.watch(eventMuteProvider(id)).valueOrNull ?? false,
      permission: ref.watch(notificationPermissionProvider).valueOrNull,
      preferences: preferences,
      kinds: widget.kinds,
    );
    final starred = heart ? 'Following' : 'Starred';
    final kindNames = [
      for (final kind in TimeControlBucket.values)
        if (silent.contains(kind))
          '${kind.name[0].toUpperCase()}${kind.name.substring(1)}',
    ].join(' and ');
    final (title, note) = switch (hold) {
      StarAlertsHold.none => (
        '$starred. Alerts on',
        starAlertsNote(eventAlertsOf(star, preferences)),
      ),
      StarAlertsHold.phone => (
        '$starred. No alerts yet',
        'Notifications are off on this phone',
      ),
      StarAlertsHold.choice => (
        '$starred. No alerts yet',
        'Alerts are off for this event',
      ),
      StarAlertsHold.timeControl =>
        silent.length == widget.kinds.length
            ? ('$starred. No alerts yet', '$kindNames alerts are off')
            : ('$starred. Alerts on', '$kindNames alerts are off'),
    };
    final on = hold == StarAlertsHold.none;
    return Container(
      constraints: BoxConstraints(minHeight: 52.h),
      padding: EdgeInsets.symmetric(horizontal: 4.sp, vertical: 2.h),
      decoration: BoxDecoration(
        color: colors.surface,
        borderRadius: BorderRadius.circular(12.br),
        border: Border.all(color: colors.divider),
      ),
      child: Row(
        children: [
          IconButton(
            tooltip: heart ? 'Unfollow' : 'Remove star',
            onPressed: _busy ? null : () => unawaited(_toggleStar()),
            constraints: const BoxConstraints.tightFor(width: 44, height: 44),
            padding: EdgeInsets.zero,
            icon: SvgWidget(
              heart ? SvgAsset.favouriteRedIcon : SvgAsset.starFilledIcon,
              height: 20.sp,
              width: 20.sp,
              preserveOriginalColors: true,
            ),
          ),
          SizedBox(width: 4.sp),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  title,
                  style: AppTypography.textSmMedium.copyWith(
                    color: colors.textPrimary,
                  ),
                ),
                Text(
                  note,
                  style: AppTypography.textXsRegular.copyWith(
                    color: colors.textPrimaryMuted,
                  ),
                ),
              ],
            ),
          ),
          TextButton(
            style: TextButton.styleFrom(
              foregroundColor: on ? colors.textPrimaryMuted : colors.accentText,
              minimumSize: const Size(44, 44),
              padding: EdgeInsets.symmetric(horizontal: 12.sp),
              textStyle: AppTypography.textSmMedium,
            ),
            onPressed: _busy
                ? null
                : () => unawaited(
                    on ? _toggleStar() : _turnOn(star, hold, silent),
                  ),
            child: Text(
              on
                  ? heart
                        ? 'Unfollow'
                        : 'Unstar'
                  : 'Turn on',
            ),
          ),
        ],
      ),
    );
  }
}
