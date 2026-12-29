import 'dart:math' as math;

import 'package:chessever2/theme/app_colors.dart';
import 'package:chessever2/theme/app_theme.dart';
import 'package:chessever2/utils/app_typography.dart';
import 'package:chessever2/utils/favorite_alerts.dart';
import 'package:chessever2/utils/haptic_feedback_service.dart';
import 'package:chessever2/utils/responsive_helper.dart';
import 'package:flutter/material.dart';

/// The parts of the Notifications page: cards of rows, a bell or a switch at
/// the end of each, and the choices under an open row.

TextStyle _title(BuildContext context, {double size = 16, Color? color}) =>
    AppTypography.textMdMedium.copyWith(
      fontSize: size.f,
      height: 1.3,
      letterSpacing: 0,
      fontWeight: FontWeight.w600,
      color: color ?? context.colors.textPrimary,
    );

TextStyle _note(BuildContext context, {double size = 15}) =>
    AppTypography.textSmRegular.copyWith(
      fontSize: size.f,
      height: 1.3,
      letterSpacing: 0,
      color: context.colors.textSecondary,
    );

class NotifSwitch extends StatelessWidget {
  const NotifSwitch({
    super.key,
    required this.value,
    required this.label,
    required this.onChanged,
  });

  final bool value;
  final String label;

  /// Null keeps it still and dims it.
  final ValueChanged<bool>? onChanged;

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final onChanged = this.onChanged;
    return Semantics(
      toggled: value,
      enabled: onChanged != null,
      label: label,
      excludeSemantics: true,
      onTap: onChanged == null ? null : () => onChanged(!value),
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: onChanged == null
            ? null
            : () {
                HapticFeedbackService.selection();
                onChanged(!value);
              },
        child: Padding(
          padding: EdgeInsets.symmetric(vertical: 9.sp),
          child: Opacity(
            opacity: onChanged == null ? .4 : 1,
            child: AnimatedContainer(
              duration: const Duration(milliseconds: 180),
              width: 50.sp,
              height: 30.sp,
              padding: EdgeInsets.all(3.sp),
              alignment: value ? Alignment.centerRight : Alignment.centerLeft,
              decoration: BoxDecoration(
                color: value
                    ? colors.accentText
                    : colors.textTertiary.withValues(alpha: .55),
                borderRadius: BorderRadius.circular(15.sp),
              ),
              child: Container(
                width: 24.sp,
                height: 24.sp,
                decoration: const BoxDecoration(
                  color: kWhiteColor,
                  shape: BoxShape.circle,
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// A section's heading with its mark, and an optional line under it.
class NotifHeading extends StatelessWidget {
  const NotifHeading({
    super.key,
    required this.mark,
    required this.title,
    this.note,
  });

  final Widget mark;
  final String title;
  final String? note;

  @override
  Widget build(BuildContext context) {
    final note = this.note;
    return Padding(
      padding: EdgeInsets.fromLTRB(4.sp, 20.sp, 4.sp, 10.sp),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Semantics(
            header: true,
            child: Row(
              children: [
                SizedBox.square(
                  dimension: 20.sp,
                  child: Center(child: mark),
                ),
                SizedBox(width: 9.sp),
                Flexible(child: Text(title, style: _title(context, size: 17))),
              ],
            ),
          ),
          if (note != null) ...[
            SizedBox(height: 3.sp),
            Text(note, style: _note(context)),
          ],
        ],
      ),
    );
  }
}

/// Rows on one card, a hairline between them.
class NotifCard extends StatelessWidget {
  const NotifCard({super.key, required this.children});

  final List<Widget> children;

  @override
  Widget build(BuildContext context) => Material(
    color: context.colors.surface,
    borderRadius: BorderRadius.circular(18.br),
    clipBehavior: Clip.antiAlias,
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        for (final (index, child) in children.indexed) ...[
          if (index > 0)
            Divider(
              height: 1,
              thickness: 1,
              color: context.colors.divider.withValues(alpha: .6),
            ),
          child,
        ],
      ],
    ),
  );
}

/// One player or event: tap the row for its choices, the bell to turn it on
/// or off.
class NotifBellRow extends StatelessWidget {
  const NotifBellRow({
    super.key,
    required this.face,
    required this.name,
    required this.summary,
    required this.on,
    required this.loud,
    required this.open,
    required this.onOpen,
    required this.onBell,
    required this.choices,
  });

  final Widget face;
  final String name;

  /// What differs from the usual alerts; nothing when empty.
  final String summary;
  final bool on;

  /// Every game rings: the bell shows its waves.
  final bool loud;
  final bool open;
  final VoidCallback onOpen;
  final VoidCallback onBell;

  /// Null where the bell is the only choice: the row does not open.
  final Widget? choices;

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final opens = choices != null;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          children: [
            Expanded(
              child: Semantics(
                button: opens,
                expanded: opens ? open : null,
                child: InkWell(
                  onTap: !opens
                      ? null
                      : () {
                          HapticFeedbackService.selection();
                          onOpen();
                        },
                  child: ConstrainedBox(
                    constraints: BoxConstraints(minHeight: 64.sp),
                    child: Padding(
                      padding: EdgeInsets.fromLTRB(14.sp, 6.sp, 0, 6.sp),
                      child: Row(
                        children: [
                          SizedBox.square(dimension: 40.sp, child: face),
                          SizedBox(width: 12.sp),
                          Expanded(
                            child: Column(
                              mainAxisSize: MainAxisSize.min,
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Row(
                                  children: [
                                    Flexible(
                                      child: Text(
                                        name,
                                        maxLines: 2,
                                        overflow: TextOverflow.ellipsis,
                                        style: _title(
                                          context,
                                          color: on
                                              ? null
                                              : colors.textSecondary,
                                        ),
                                      ),
                                    ),
                                    if (opens) ...[
                                      SizedBox(width: 3.sp),
                                      AnimatedRotation(
                                        turns: open ? .5 : 0,
                                        duration: const Duration(
                                          milliseconds: 180,
                                        ),
                                        child: Icon(
                                          Icons.expand_more_rounded,
                                          size: 18.ic,
                                          color: colors.textTertiary,
                                        ),
                                      ),
                                    ],
                                  ],
                                ),
                                if (summary.isNotEmpty)
                                  Text(
                                    summary,
                                    maxLines: 2,
                                    overflow: TextOverflow.ellipsis,
                                    style: _note(context),
                                  ),
                              ],
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
              ),
            ),
            NotifBell(name: name, on: on, loud: loud, onTap: onBell),
          ],
        ),
        AnimatedSize(
          duration: MediaQuery.disableAnimationsOf(context)
              ? Duration.zero
              : const Duration(milliseconds: 200),
          curve: Curves.easeOutCubic,
          alignment: Alignment.topCenter,
          child: open && opens
              ? choices
              : const SizedBox(width: double.infinity),
        ),
      ],
    );
  }
}

/// The bell itself, alone on a page or at the end of a [NotifBellRow].
class NotifBell extends StatelessWidget {
  const NotifBell({
    super.key,
    required this.name,
    required this.on,
    required this.onTap,
    this.loud = false,
  });

  final String name;
  final bool on;
  final bool loud;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => Semantics(
    enabled: true,
    toggled: on,
    label: 'Notifications for $name',
    excludeSemantics: true,
    onTap: onTap,
    child: InkResponse(
      radius: 26.sp,
      onTap: () {
        HapticFeedbackService.selection();
        onTap();
      },
      child: SizedBox(
        width: 56.sp,
        height: 56.sp,
        child: Icon(
          !on
              ? Icons.notifications_off_outlined
              : loud
              ? Icons.notifications_active_rounded
              : Icons.notifications_rounded,
          size: 26.ic,
          color: on ? context.colors.accentText : context.colors.textTertiary,
        ),
      ),
    ),
  );
}

/// What starred events send, as buttons: Start, Result and Reminder, and how
/// long before while the reminder is on.
List<({String? title, List<List<NotifChoice>> rows})> eventAlertGroups(
  EventAlerts alerts, {
  String? title,
  required ValueChanged<EventAlerts> onChoose,
}) {
  NotifChoice choice(String label, bool on, EventAlerts next) =>
      (label: label, on: on, onTap: () => onChoose(next));
  return [
    (
      title: title,
      rows: [
        [
          choice('Start', alerts.start, alerts.copyWith(start: !alerts.start)),
          choice(
            'Result',
            alerts.result,
            alerts.copyWith(result: !alerts.result),
          ),
          choice(
            'Reminder',
            alerts.reminder > 0,
            alerts.copyWith(
              reminder: alerts.reminder > 0 ? 0 : kDefaultReminderMinutes,
            ),
          ),
        ],
      ],
    ),
    if (alerts.reminder > 0)
      (
        title: 'Remind me before it starts',
        rows: [
          [
            for (final minutes in kReminderMinutes)
              choice(
                '$minutes min',
                alerts.reminder == minutes,
                alerts.copyWith(reminder: minutes),
              ),
          ],
        ],
      ),
  ];
}

typedef NotifChoice = ({String label, bool on, VoidCallback onTap});

/// The choices of one open row: a line of text, then equal buttons.
class NotifChoices extends StatelessWidget {
  const NotifChoices({
    super.key,
    required this.groups,
    this.footer,
    this.inset = true,
  });

  final List<({String? title, List<List<NotifChoice>> rows})> groups;
  final Widget? footer;

  /// Whether it keeps the room of a card's rows around itself.
  final bool inset;

  @override
  Widget build(BuildContext context) => Padding(
    padding: inset
        ? EdgeInsets.fromLTRB(14.sp, 2.sp, 14.sp, 16.sp)
        : EdgeInsets.zero,
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        for (final (index, group) in groups.indexed) ...[
          if (index > 0) SizedBox(height: 14.sp),
          if (group.title case final title?)
            Padding(
              padding: EdgeInsets.symmetric(horizontal: 2.sp),
              child: Text(title, style: _note(context)),
            ),
          for (final row in group.rows) ...[
            SizedBox(height: 8.sp),
            Row(
              children: [
                for (final (index, choice) in row.indexed) ...[
                  if (index > 0) SizedBox(width: 8.sp),
                  Expanded(child: _ChoiceButton(choice)),
                ],
              ],
            ),
          ],
        ],
        ?footer,
      ],
    ),
  );
}

class _ChoiceButton extends StatelessWidget {
  const _ChoiceButton(this.choice);

  final NotifChoice choice;

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final light = context.isLightTheme;
    final fill = !choice.on
        ? (light ? colors.surfaceElevated : colors.surfaceRecessed)
        : light
        ? colors.accentText
        : Color.alphaBlend(
            colors.accentText.withValues(alpha: .28),
            colors.surface,
          );
    final ink = !choice.on
        ? colors.textSecondary
        : light
        ? colors.surface
        : const Color(0xFFA6E8FB);
    return Semantics(
      button: true,
      toggled: choice.on,
      child: Material(
        color: fill,
        borderRadius: BorderRadius.circular(13.br),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: () {
            HapticFeedbackService.selection();
            choice.onTap();
          },
          child: ConstrainedBox(
            constraints: BoxConstraints(minHeight: math.max(44, 46.sp)),
            child: Padding(
              padding: EdgeInsets.symmetric(horizontal: 4.sp),
              child: Center(
                // Three to a row: a narrow phone or large text shrinks the
                // words rather than cutting them.
                child: FittedBox(
                  fit: BoxFit.scaleDown,
                  child: Row(
                    children: [
                      if (choice.on) ...[
                        Icon(Icons.check_rounded, size: 17.ic, color: ink),
                        SizedBox(width: 4.sp),
                      ],
                      Text(
                        choice.label,
                        style: _title(context, size: 15, color: ink),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// A title, a line under it, and a switch.
class NotifSwitchRow extends StatelessWidget {
  const NotifSwitchRow({
    super.key,
    required this.title,
    required this.note,
    required this.value,
    required this.onChanged,
  });

  final String title;
  final String note;
  final bool value;
  final ValueChanged<bool>? onChanged;

  @override
  Widget build(BuildContext context) => ConstrainedBox(
    constraints: BoxConstraints(minHeight: 64.sp),
    child: Padding(
      padding: EdgeInsets.fromLTRB(14.sp, 6.sp, 14.sp, 6.sp),
      child: Row(
        children: [
          Expanded(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(title, style: _title(context)),
                Text(note, style: _note(context)),
              ],
            ),
          ),
          SizedBox(width: 10.sp),
          NotifSwitch(value: value, label: title, onChanged: onChanged),
        ],
      ),
    ),
  );
}

/// A row that leads somewhere: a page, a sheet, or an empty section's way in.
class NotifLinkRow extends StatelessWidget {
  const NotifLinkRow({
    super.key,
    required this.title,
    required this.onTap,
    this.note,
    this.add = false,
  });

  final String title;
  final String? note;
  final bool add;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final note = this.note;
    return Semantics(
      button: true,
      child: InkWell(
        onTap: () {
          HapticFeedbackService.navigation();
          onTap();
        },
        child: ConstrainedBox(
          constraints: BoxConstraints(minHeight: (note == null ? 54 : 68).sp),
          child: Padding(
            padding: EdgeInsets.fromLTRB(14.sp, 6.sp, 12.sp, 6.sp),
            child: Row(
              children: [
                if (add) ...[
                  CircleAvatar(
                    radius: 20.sp,
                    backgroundColor: context.isLightTheme
                        ? colors.surfaceElevated
                        : colors.surfaceRecessed,
                    child: Icon(
                      Icons.add_rounded,
                      size: 22.ic,
                      color: colors.accentText,
                    ),
                  ),
                  SizedBox(width: 12.sp),
                ],
                Expanded(
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(title, style: _title(context)),
                      if (note != null) Text(note, style: _note(context)),
                    ],
                  ),
                ),
                Icon(
                  Icons.chevron_right_rounded,
                  size: 24.ic,
                  color: colors.textTertiary,
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// A quiet button in the accent's ink, as wide as its card.
class NotifTextButton extends StatelessWidget {
  const NotifTextButton({super.key, required this.label, required this.onTap});

  final String label;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => Semantics(
    button: true,
    child: InkWell(
      onTap: () {
        HapticFeedbackService.selection();
        onTap();
      },
      child: ConstrainedBox(
        constraints: BoxConstraints(minHeight: math.max(44, 50.sp)),
        child: Center(
          child: Text(
            label,
            style: _title(context, color: context.colors.accentText),
          ),
        ),
      ),
    ),
  );
}
