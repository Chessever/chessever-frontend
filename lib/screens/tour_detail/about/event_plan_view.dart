import 'package:chessever2/repository/supabase/event_hub/event_rules_repository.dart';
import 'package:chessever2/screens/head_to_head/player_ground.dart'
    show SnugText;
import 'package:chessever2/screens/tour_detail/about/event_plan.dart';
import 'package:chessever2/screens/tour_detail/about/event_rules.dart';
import 'package:chessever2/screens/tour_detail/about/event_sheets.dart';
import 'package:chessever2/theme/app_colors.dart';
import 'package:chessever2/utils/app_typography.dart';
import 'package:chessever2/utils/responsive_helper.dart';
import 'package:chessever2/widgets/smooth_bottom_sheet.dart';
import 'package:flutter/material.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';

/// The stages of an event in one line on its page, the one on now marked, and
/// how it is played under it. A tap explains the whole of it.
class EventPlanStrip extends ConsumerWidget {
  const EventPlanStrip({
    super.key,
    required this.plan,
    required this.event,
    required this.tour,
    required this.onTap,
  });

  final EventPlan plan;
  final String? event;
  final String tour;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final colors = context.colors;
    final around = plan.around;
    final line = plan.line(
      rules: plan.brief.isNotEmpty
          ? null
          : ref
                .watch(eventRulesProvider((event: event, tour: tour)))
                .valueOrNull,
    );
    return Semantics(
      button: true,
      label: 'How it works: ${plan.summary}. $line',
      child: ExcludeSemantics(
        child: Material(
          color: colors.surface,
          borderRadius: BorderRadius.circular(12),
          child: InkWell(
            onTap: onTap,
            borderRadius: BorderRadius.circular(12),
            child: Padding(
              padding: const EdgeInsets.fromLTRB(12, 9, 12, 9),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                mainAxisSize: MainAxisSize.min,
                children: [
                  FittedBox(
                    fit: BoxFit.scaleDown,
                    alignment: Alignment.centerLeft,
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        for (final (i, stage) in around.indexed) ...[
                          if (i > 0)
                            Padding(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 6,
                              ),
                              child: Icon(
                                Icons.chevron_right_rounded,
                                size: 16,
                                color: colors.textTertiary,
                              ),
                            ),
                          PlanMark(stage.state),
                          const SizedBox(width: 6),
                          Text(
                            stage.name,
                            style: AppTypography.textSmMedium.copyWith(
                              height: 20 / 14,
                              fontWeight: stage.state == PlanState.now
                                  ? FontWeight.w700
                                  : FontWeight.w500,
                              color: stage.state == PlanState.now
                                  ? colors.textPrimary
                                  : colors.textPrimaryMuted,
                            ),
                          ),
                        ],
                      ],
                    ),
                  ),
                  const SizedBox(height: 3),
                  Row(
                    children: [
                      Expanded(
                        child: SnugText(
                          line,
                          least: .8,
                          style: AppTypography.textSmRegular.copyWith(
                            fontSize: 13.f,
                            height: 18 / 13,
                            color: colors.textSecondary,
                          ),
                        ),
                      ),
                      const SizedBox(width: 10),
                      Text(
                        'How it works',
                        style: AppTypography.textSmMedium.copyWith(
                          fontSize: 13.f,
                          height: 18 / 13,
                          color: colors.accentText,
                        ),
                      ),
                    ],
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// Over, on now, or still to come.
class PlanMark extends StatelessWidget {
  const PlanMark(this.state, {super.key});

  final PlanState state;

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    return SizedBox(
      width: 14,
      height: 20,
      child: Center(
        child: switch (state) {
          PlanState.done => Icon(
            Icons.check_rounded,
            size: 14,
            color: colors.textSecondary,
          ),
          PlanState.now => CircleAvatar(
            radius: 4.5,
            backgroundColor: colors.brand,
          ),
          PlanState.next => Container(
            width: 9,
            height: 9,
            decoration: BoxDecoration(
              shape: BoxShape.circle,
              border: Border.all(color: colors.textTertiary, width: 1.5),
            ),
          ),
        },
      ),
    );
  }
}

/// How the event works: its stages as a path in whole sentences, then what a
/// level match, the clock, the points and so on mean here, one titled point
/// each.
Future<void> showEventPlan(
  BuildContext context, {
  required EventPlan plan,
  required String? event,
  required String tour,
}) => showGlassModalBottomSheet<void>(
  context: context,
  useSafeArea: true,
  isScrollControlled: true,
  builder: (_) => EventPlanSheet(plan: plan, event: event, tour: tour),
);

class EventPlanSheet extends ConsumerWidget {
  const EventPlanSheet({
    super.key,
    required this.plan,
    required this.event,
    required this.tour,
  });

  final EventPlan plan;
  final String? event;
  final String tour;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final colors = context.colors;
    final written = ref
        .watch(eventRulesProvider((event: event, tour: tour)))
        .valueOrNull;
    final (:stages, :rules) = plan.explained(written ?? '');

    return EventSheet(
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(18, 18, 18, 20),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(
                'How it works',
                style: AppTypography.textLgBold.copyWith(
                  color: colors.textPrimary,
                ),
              ),
              const SizedBox(height: 16),
              for (final (i, stage) in stages.indexed)
                _Stage(stage, last: i == stages.length - 1),
              if (rules.isNotEmpty) ...[
                Padding(
                  padding: const EdgeInsets.only(top: 18, bottom: 16),
                  child: Divider(height: 1, color: colors.divider),
                ),
                EventRulePoints(rules),
              ],
            ],
          ),
        ),
      ],
    );
  }
}

/// A stage on the path from the first round to the title.
class _Stage extends StatelessWidget {
  const _Stage(this.stage, {required this.last});

  final PlanStage stage;
  final bool last;

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    return IntrinsicHeight(
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          SizedBox(
            width: 18,
            child: Column(
              children: [
                const SizedBox(height: 1),
                PlanMark(stage.state),
                if (!last)
                  Expanded(
                    child: Container(
                      width: 1.5,
                      margin: const EdgeInsets.symmetric(vertical: 3),
                      color: colors.divider,
                    ),
                  ),
              ],
            ),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Padding(
              padding: EdgeInsets.only(bottom: last ? 0 : 16),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Flexible(
                        child: Text(
                          stage.name,
                          style: AppTypography.textMdMedium.copyWith(
                            height: 22 / 16,
                            fontWeight: stage.state == PlanState.now
                                ? FontWeight.w700
                                : FontWeight.w600,
                            color: colors.textPrimary,
                          ),
                        ),
                      ),
                      if (stage.status.isNotEmpty) ...[
                        const SizedBox(width: 8),
                        Text(
                          stage.status,
                          style: AppTypography.textSmMedium.copyWith(
                            color: colors.accentText,
                          ),
                        ),
                      ],
                    ],
                  ),
                  if (stage.text.isNotEmpty)
                    Padding(
                      padding: const EdgeInsets.only(top: 1),
                      child: Text(stage.text, style: _saying(colors)),
                    ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }
}

TextStyle _saying(AppColors colors) => AppTypography.textSmRegular.copyWith(
  height: 20 / 14,
  color: colors.textPrimaryMuted,
);

/// The rules, one titled point under the other.
class EventRulePoints extends StatelessWidget {
  const EventRulePoints(this.rules, {super.key});

  final List<EventRule> rules;

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        for (final (i, rule) in rules.indexed)
          Padding(
            padding: EdgeInsets.only(top: i == 0 ? 0 : 16),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                SizedBox(
                  width: 18,
                  height: 20,
                  child: Icon(
                    _iconOf(rule.topic),
                    size: 17,
                    color: colors.textSecondary,
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        rule.title,
                        style: AppTypography.textSmMedium.copyWith(
                          height: 20 / 14,
                          fontWeight: FontWeight.w600,
                          color: colors.textPrimary,
                        ),
                      ),
                      const SizedBox(height: 1),
                      _Saying(rule.text),
                    ],
                  ),
                ),
              ],
            ),
          ),
      ],
    );
  }

  static IconData _iconOf(RuleTopic topic) => switch (topic) {
    RuleTopic.games => Icons.grid_on_rounded,
    RuleTopic.win => Icons.emoji_events_outlined,
    RuleTopic.level => Icons.drag_handle_rounded,
    RuleTopic.clock => Icons.schedule_rounded,
    RuleTopic.points => Icons.add_circle_outline_rounded,
    RuleTopic.draws => Icons.handshake_outlined,
    RuleTopic.late => Icons.timer_off_outlined,
    RuleTopic.teams => Icons.groups_outlined,
    RuleTopic.entry => Icons.how_to_reg_outlined,
    RuleTopic.days => Icons.calendar_today_rounded,
    RuleTopic.prizes => Icons.payments_outlined,
    RuleTopic.next => Icons.arrow_upward_rounded,
    RuleTopic.hall => Icons.phonelink_erase_rounded,
    RuleTopic.other => Icons.info_outline_rounded,
  };
}

/// A few sentences; the rest of a long point opens with "More".
class _Saying extends StatefulWidget {
  const _Saying(this.text);

  final String text;

  @override
  State<_Saying> createState() => _SayingState();
}

class _SayingState extends State<_Saying> {
  static const _enough = 190;
  bool _open = false;

  String get _first {
    if (widget.text.length <= _enough + 60) return widget.text;
    final ends = RegExp(
      r'[.!?](?=\s+[A-Z0-9])',
    ).allMatches(widget.text).map((match) => match.end);
    final fit = ends.where((end) => end <= _enough).lastOrNull;
    return widget.text.substring(
      0,
      fit ?? ends.firstOrNull ?? widget.text.length,
    );
  }

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final first = _first;
    final more = !_open && first.length < widget.text.length;
    final said = Text.rich(
      TextSpan(
        text: more ? first : widget.text,
        children: [
          if (more)
            TextSpan(
              text: '  More',
              style: TextStyle(
                color: colors.accentText,
                fontWeight: FontWeight.w500,
              ),
            ),
        ],
      ),
      style: _saying(colors),
    );
    return more
        ? GestureDetector(
            behavior: HitTestBehavior.opaque,
            onTap: () => setState(() => _open = true),
            child: said,
          )
        : said;
  }
}
