import 'dart:math' as math;

import 'package:chessever2/screens/settings/widgets/settings_primitives.dart';
import 'package:chessever2/theme/app_colors.dart';
import 'package:chessever2/utils/app_typography.dart';
import 'package:chessever2/utils/favorite_alerts.dart';
import 'package:chessever2/utils/haptic_feedback_service.dart';
import 'package:chessever2/utils/responsive_helper.dart';
import 'package:flutter/material.dart';

/// The parts of Settings > Notifications: cards of rows, a bell or a switch at
/// the end of each, and the choices under an open row. Cards, text and
/// switches are those of the other sections of Settings.

TextStyle _title(BuildContext context, {double size = 14, Color? color}) =>
    AppTypography.textMdMedium.copyWith(
      fontSize: size.f,
      height: 1.3,
      letterSpacing: 0,
      fontWeight: FontWeight.w600,
      color: color ?? context.colors.textPrimary,
    );

TextStyle _note(BuildContext context) => AppTypography.textXsRegular.copyWith(
  fontSize: 12.f,
  height: 1.3,
  letterSpacing: 0,
  color: context.colors.textSecondary,
);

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
      padding: EdgeInsets.only(top: 18.h, bottom: 12.h),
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
                Flexible(child: Text(title, style: _title(context))),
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

/// Rows on one card, a hairline between them: [SettingCard] without its
/// inset, so that a row can be tapped from edge to edge.
class NotifCard extends StatelessWidget {
  const NotifCard({super.key, required this.children});

  final List<Widget> children;

  @override
  Widget build(BuildContext context) => SettingCard(
    padding: EdgeInsets.zero,
    child: Material(
      type: MaterialType.transparency,
      borderRadius: BorderRadius.circular(17.br),
      clipBehavior: Clip.antiAlias,
      child: NotifRows(children: children),
    ),
  );
}

/// One row inside a virtualized [SliverList] that shares [NotifCard]'s
/// surface, hairline divider, and top/bottom rounded corners without wrapping
/// an unbounded column in a single [Clip.antiAlias] layer.
class NotifCardSliverItem extends StatelessWidget {
  const NotifCardSliverItem({
    super.key,
    required this.isFirst,
    required this.isLast,
    required this.child,
  });

  final bool isFirst;
  final bool isLast;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final radius = Radius.circular(18.br);
    final innerRadius = Radius.circular(17.br);
    final borderRadius = BorderRadius.vertical(
      top: isFirst ? radius : Radius.zero,
      bottom: isLast ? radius : Radius.zero,
    );
    final innerBorderRadius = BorderRadius.vertical(
      top: isFirst ? innerRadius : Radius.zero,
      bottom: isLast ? innerRadius : Radius.zero,
    );
    final borderSide = BorderSide(
      color: context.colors.divider.withValues(alpha: 0.4),
    );
    return DecoratedBox(
      decoration: BoxDecoration(
        color: context.colors.surface,
        borderRadius: borderRadius,
        border: Border(
          left: borderSide,
          right: borderSide,
          top: isFirst ? borderSide : BorderSide.none,
          bottom: isLast ? borderSide : BorderSide.none,
        ),
      ),
      child: Material(
        type: MaterialType.transparency,
        borderRadius: innerBorderRadius,
        clipBehavior: (isFirst || isLast) ? Clip.antiAlias : Clip.none,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [if (!isFirst) const _Hairline(), child],
        ),
      ),
    );
  }
}

/// Rows with a hairline between them.
class NotifRows extends StatelessWidget {
  const NotifRows({super.key, required this.children});

  final List<Widget> children;

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      for (final (index, child) in children.indexed) ...[
        if (index > 0) const _Hairline(),
        child,
      ],
    ],
  );
}

class _Hairline extends StatelessWidget {
  const _Hairline();

  @override
  Widget build(BuildContext context) => Divider(
    height: 1,
    thickness: 1,
    color: context.colors.divider.withValues(alpha: .6),
  );
}

/// A row that opens more rows under itself.
class NotifFoldRow extends StatelessWidget {
  const NotifFoldRow({
    super.key,
    required this.title,
    required this.open,
    required this.onTap,
    required this.child,
  });

  final String title;
  final bool open;
  final VoidCallback onTap;
  final Widget child;

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      Semantics(
        button: true,
        expanded: open,
        child: InkWell(
          onTap: () {
            HapticFeedbackService.selection();
            onTap();
          },
          child: ConstrainedBox(
            constraints: BoxConstraints(minHeight: 54.sp),
            child: Padding(
              padding: EdgeInsets.symmetric(horizontal: 14.sp),
              child: Row(
                children: [
                  Expanded(child: Text(title, style: _title(context))),
                  _FoldMark(open: open),
                ],
              ),
            ),
          ),
        ),
      ),
      AnimatedSize(
        duration: MediaQuery.disableAnimationsOf(context)
            ? Duration.zero
            : const Duration(milliseconds: 200),
        curve: Curves.easeOutCubic,
        alignment: Alignment.topCenter,
        child: open
            ? Column(children: [const _Hairline(), child])
            : const SizedBox(width: double.infinity),
      ),
    ],
  );
}

class _FoldMark extends StatelessWidget {
  const _FoldMark({required this.open});

  final bool open;

  @override
  Widget build(BuildContext context) => AnimatedRotation(
    turns: open ? .5 : 0,
    duration: const Duration(milliseconds: 180),
    child: Icon(
      Icons.expand_more_rounded,
      size: 18.ic,
      color: context.colors.textTertiary,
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
    this.choices,
    this.choicesBuilder,
    this.expandable = true,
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

  /// Lazy builder invoked only when [open] is true.
  final WidgetBuilder? choicesBuilder;

  /// Whether [choicesBuilder] can open this row.
  final bool expandable;

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final opens = choices != null || (expandable && choicesBuilder != null);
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
                                      _FoldMark(open: open),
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
              ? (choices ?? choicesBuilder!(context))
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

/// What one favorite player sends, as buttons, wherever it is chosen: the
/// kinds of games, what else comes with them, and the reminder.
List<({String? title, List<List<NotifChoice>> rows})> playerAlertGroups(
  PlayerAlerts alerts, {
  required String name,
  required bool offersEveryGame,
  required ValueChanged<PlayerAlerts> onChoose,
}) {
  NotifChoice choice(String label, bool on, PlayerAlerts next) =>
      (label: label, on: on, onTap: () => onChoose(next));
  return [
    (
      title: 'Tell me when $name plays',
      rows: [
        [
          choice(
            'Classical',
            alerts.classical,
            alerts.copyWith(classical: !alerts.classical),
          ),
          choice('Rapid', alerts.rapid, alerts.copyWith(rapid: !alerts.rapid)),
          choice('Blitz', alerts.blitz, alerts.copyWith(blitz: !alerts.blitz)),
        ],
      ],
    ),
    (
      title: 'Also send me',
      rows: [
        [
          choice(
            'Result',
            alerts.result,
            alerts.copyWith(result: !alerts.result),
          ),
          choice('News', alerts.news, alerts.copyWith(news: !alerts.news)),
        ],
        [
          if (offersEveryGame)
            choice(
              'Every game',
              alerts.everyGame,
              alerts.copyWith(everyGame: !alerts.everyGame),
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
                        style: _title(context, size: 13, color: ink),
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

/// A title, a line under it, and the switch of every section of Settings.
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

  /// Null keeps it still and dims it.
  final ValueChanged<bool>? onChanged;

  @override
  Widget build(BuildContext context) {
    final onChanged = this.onChanged;
    return MergeSemantics(
      child: ConstrainedBox(
        constraints: BoxConstraints(minHeight: 60.sp),
        child: Padding(
          padding: EdgeInsets.fromLTRB(14.sp, 8.sp, 10.sp, 8.sp),
          child: Row(
            children: [
              Expanded(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(title, style: _title(context)),
                    SizedBox(height: 2.sp),
                    Text(note, style: _note(context)),
                  ],
                ),
              ),
              SizedBox(width: 10.sp),
              Switch.adaptive(
                value: value,
                thumbColor: settingsSwitchThumb(context),
                trackColor: settingsSwitchTrack(context),
                onChanged: onChanged == null
                    ? null
                    : (on) {
                        HapticFeedbackService.selection();
                        onChanged(on);
                      },
              ),
            ],
          ),
        ),
      ),
    );
  }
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
