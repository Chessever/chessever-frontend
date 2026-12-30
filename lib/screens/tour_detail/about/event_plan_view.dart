import 'package:chessever2/repository/supabase/event_hub/event_rules_repository.dart';
import 'package:chessever2/screens/head_to_head/player_ground.dart'
    show SnugText;
import 'package:chessever2/screens/tour_detail/about/event_plan.dart';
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

/// How the event works: every stage in whole sentences, what happens when it
/// is level, the clock, and the rules as written for the event.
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
    final rules = ref
        .watch(eventRulesProvider((event: event, tour: tour)))
        .valueOrNull;

    Widget entry({
      required Widget mark,
      required String title,
      required String text,
      String status = '',
      bool strong = false,
    }) => Padding(
      padding: const EdgeInsets.symmetric(vertical: 8),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Padding(padding: const EdgeInsets.only(top: 1), child: mark),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Flexible(
                      child: Text(
                        title,
                        style: AppTypography.textMdMedium.copyWith(
                          height: 22 / 16,
                          fontWeight: strong
                              ? FontWeight.w700
                              : FontWeight.w600,
                          color: colors.textPrimary,
                        ),
                      ),
                    ),
                    if (status.isNotEmpty) ...[
                      const SizedBox(width: 8),
                      Text(
                        status,
                        style: AppTypography.textSmMedium.copyWith(
                          color: colors.accentText,
                        ),
                      ),
                    ],
                  ],
                ),
                if (text.isNotEmpty)
                  Padding(
                    padding: const EdgeInsets.only(top: 2),
                    child: Text(
                      text,
                      style: AppTypography.textSmRegular.copyWith(
                        height: 20 / 14,
                        color: colors.textPrimaryMuted,
                      ),
                    ),
                  ),
              ],
            ),
          ),
        ],
      ),
    );
    Widget sign(IconData icon) => SizedBox(
      width: 14,
      height: 20,
      child: Icon(icon, size: 16, color: colors.textSecondary),
    );

    return EventSheet(
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(18, 18, 18, 20),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                'How it works',
                style: AppTypography.textLgBold.copyWith(
                  color: colors.textPrimary,
                ),
              ),
              const SizedBox(height: 8),
              for (final stage in plan.stages)
                entry(
                  mark: PlanMark(stage.state),
                  title: stage.name,
                  text: stage.text,
                  status: stage.status,
                  strong: stage.state == PlanState.now,
                ),
              if (plan.level.isNotEmpty)
                entry(
                  mark: sign(Icons.drag_handle_rounded),
                  title: 'If a match is level',
                  text: plan.level,
                ),
              if (plan.clock.isNotEmpty)
                entry(
                  mark: sign(Icons.schedule_rounded),
                  title: 'Time for each player',
                  text: plan.clock,
                ),
              if (rules != null) ...[
                Padding(
                  padding: const EdgeInsets.symmetric(vertical: 10),
                  child: Divider(height: 1, color: colors.divider),
                ),
                Text(
                  'The rules',
                  style: AppTypography.textMdMedium.copyWith(
                    fontWeight: FontWeight.w600,
                    color: colors.textPrimary,
                  ),
                ),
                const SizedBox(height: 6),
                Text(
                  rules,
                  style: AppTypography.textSmRegular.copyWith(
                    height: 21 / 14,
                    color: colors.textPrimaryMuted,
                  ),
                ),
              ],
            ],
          ),
        ),
      ],
    );
  }
}
