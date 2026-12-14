import 'dart:async';

import 'package:app_settings/app_settings.dart';
import 'package:chessever2/screens/my_prep/models/prep_models.dart';
import 'package:chessever2/screens/my_prep/prep_profile_screen.dart';
import 'package:chessever2/screens/my_prep/widgets/prep_common.dart';
import 'package:chessever2/services/import_jobs/import_job_model.dart';
import 'package:chessever2/services/import_jobs/import_jobs_provider.dart';
import 'package:chessever2/services/import_jobs/import_progress_copy.dart';
import 'package:chessever2/theme/app_colors.dart';
import 'package:chessever2/utils/app_typography.dart';
import 'package:chessever2/utils/haptic_feedback_service.dart';
import 'package:chessever2/utils/responsive_helper.dart';
import 'package:flutter/material.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';

// The import progress surfaces (contract 5): the step track, a task row,
// the profile's job panel, the app-wide activity strip and the Downloads
// sheet. Text never shimmers; motion lives only in the track. Counts use
// tabular figures and tick to each new value. Every line is visible from
// the first frame, whatever the motion does.

PrepSource _prepSource(ImportSource source) => switch (source) {
  ImportSource.lichess => PrepSource.lichess,
  ImportSource.chesscom => PrepSource.chesscom,
  ImportSource.chessever => PrepSource.chessever,
  ImportSource.pgnFile => PrepSource.manual,
};

/// Rebuilds every second while [active], for countdowns and elapsed time.
/// A countdown is text, so it ticks under reduced motion too.
class _Ticking extends StatefulWidget {
  const _Ticking({required this.active, required this.builder});

  final bool active;
  final Widget Function(BuildContext context, int nowMs) builder;

  @override
  State<_Ticking> createState() => _TickingState();
}

class _TickingState extends State<_Ticking> {
  Timer? _timer;

  void _sync() {
    if (widget.active && _timer == null) {
      _timer = Timer.periodic(const Duration(seconds: 1), (_) {
        if (mounted) setState(() {});
      });
    } else if (!widget.active) {
      _timer?.cancel();
      _timer = null;
    }
  }

  @override
  void initState() {
    super.initState();
    _sync();
  }

  @override
  void didUpdateWidget(_Ticking oldWidget) {
    super.didUpdateWidget(oldWidget);
    _sync();
  }

  @override
  void dispose() {
    _timer?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) =>
      widget.builder(context, DateTime.now().millisecondsSinceEpoch);
}

/// Whether a line prints a clock that moves on its own: a countdown, or
/// the elapsed time of a step nothing can count (contract 3.4), or the
/// once-a-minute second line of a long collection.
bool _clocked(Iterable<ImportTask> tasks) => tasks.any((t) {
  if (t.phase == ImportPhase.paused) return t.nextTryAtMs != null;
  if (t.phase == ImportPhase.fetching) {
    return switch (t.fetchStep) {
      ImportFetchStep.gathering => true,
      ImportFetchStep.receiving => t.counts.expected == null,
      ImportFetchStep.serverPreparing || null => t.phaseStartedAtMs > 0,
      ImportFetchStep.serverQueue => false,
    };
  }
  return t.phase == ImportPhase.parsing && t.counts.expected == null;
});

final RegExp _number = RegExp(r'\d{1,3}(?:,\d{3})+|\d+');

/// A progress line whose first count ticks up to each new value instead of
/// jumping, in tabular figures so nothing beside it moves. The rest of the
/// line is plain text, shown at once.
class ImportTickingLine extends StatelessWidget {
  const ImportTickingLine(
    this.text, {
    super.key,
    required this.style,
    this.maxLines = 1,
    this.textAlign = TextAlign.start,
  });

  final String text;
  final TextStyle style;
  final int maxLines;
  final TextAlign textAlign;

  @override
  Widget build(BuildContext context) {
    final figures = style.copyWith(
      fontFeatures: const [FontFeature.tabularFigures()],
    );
    final match = _number.firstMatch(text);
    // A percent or a clock reads better as it is; only counts tick.
    final after = match == null ? '' : text.substring(match.end);
    if (match == null ||
        after.startsWith('%') ||
        after.startsWith(':') ||
        after.startsWith(' s') ||
        after.startsWith(' min')) {
      return Text(
        text,
        maxLines: maxLines,
        overflow: TextOverflow.ellipsis,
        textAlign: textAlign,
        style: figures,
      );
    }
    final value = int.parse(match.group(0)!.replaceAll(',', ''));
    final still = MediaQuery.disableAnimationsOf(context);
    return Semantics(
      label: text,
      excludeSemantics: true,
      child: TweenAnimationBuilder<double>(
        tween: Tween<double>(end: value.toDouble()),
        duration: still ? Duration.zero : const Duration(milliseconds: 650),
        curve: Curves.easeOutCubic,
        builder: (context, shown, _) => Text(
          '${text.substring(0, match.start)}'
          '${importCount(shown.round())}'
          '$after',
          maxLines: maxLines,
          overflow: TextOverflow.ellipsis,
          textAlign: textAlign,
          style: figures,
        ),
      ),
    );
  }
}

/// One short segment per step (contract 3.2): past steps full, future steps
/// empty, the current one filling against a real total or carrying the
/// indeterminate motion. It never moves backward.
class ImportStepTrack extends StatelessWidget {
  const ImportStepTrack({
    super.key,
    required this.task,
    this.height,
    this.building = false,
    this.buildFraction,
  });

  final ImportTask task;
  final double? height;

  /// The job's own Build step (the profile's tree) is running.
  final bool building;
  final double? buildFraction;

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final steps = importStepNames(task.source).length;
    final at = importTaskStep(task, building: building);
    final current = at.complete ? steps : at.step;
    final fraction = importTaskStepFraction(
      task,
      building: building,
      buildFraction: buildFraction,
    );
    final held =
        task.phase == ImportPhase.paused || task.phase == ImportPhase.cancelled;
    final failed = task.phase == ImportPhase.failed;
    final ink = failed
        ? colors.danger
        : held
        ? colors.textSecondary
        : colors.textPrimary;
    final track = colors.textPrimary.withValues(alpha: 0.12);
    final h = height ?? 3.h;
    final moving = task.phase.isRunning || building;
    return ExcludeSemantics(
      child: Row(
        children: [
          for (var i = 0; i < steps; i++) ...[
            if (i > 0) SizedBox(width: 4.w),
            Expanded(
              child: _Segment(
                height: h,
                track: track,
                ink: ink,
                fill: i < current
                    ? 1.0
                    : i > current
                    ? 0.0
                    : fraction,
                moving: i == current && fraction == null && moving,
              ),
            ),
          ],
        ],
      ),
    );
  }
}

/// `Step 2 of 3`.
String _stepLabel(ImportTask task, {bool building = false}) {
  final steps = importStepNames(task.source).length;
  final at = importTaskStep(task, building: building);
  return 'Step ${at.step + 1} of $steps';
}

/// One segment: a determinate fill eased through a clip with stable round
/// caps (250 ms ease-out, never a scale), or, with no total, a 30% piece
/// travelling at constant speed in a 1.6 s loop. Under reduced motion that
/// piece holds still, muted.
class _Segment extends StatefulWidget {
  const _Segment({
    required this.height,
    required this.track,
    required this.ink,
    required this.fill,
    required this.moving,
  });

  final double height;
  final Color track;
  final Color ink;

  /// 0..1, or null for the indeterminate piece.
  final double? fill;
  final bool moving;

  @override
  State<_Segment> createState() => _SegmentState();
}

class _SegmentState extends State<_Segment>
    with SingleTickerProviderStateMixin {
  late final AnimationController _travel = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 1600),
  );

  void _sync(bool still) {
    if (widget.moving && !still) {
      if (!_travel.isAnimating) _travel.repeat();
    } else {
      _travel.stop();
    }
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _sync(MediaQuery.disableAnimationsOf(context));
  }

  @override
  void didUpdateWidget(_Segment oldWidget) {
    super.didUpdateWidget(oldWidget);
    _sync(MediaQuery.disableAnimationsOf(context));
  }

  @override
  void dispose() {
    _travel.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final still = MediaQuery.disableAnimationsOf(context);
    final radius = BorderRadius.circular(widget.height / 2);
    final piece = DecoratedBox(
      decoration: BoxDecoration(color: widget.ink, borderRadius: radius),
    );
    Widget body;
    if (widget.fill case final fill?) {
      body = TweenAnimationBuilder<double>(
        tween: Tween<double>(end: fill.clamp(0.0, 1.0)),
        duration: still ? Duration.zero : const Duration(milliseconds: 250),
        curve: Curves.easeOut,
        builder: (context, value, child) => Align(
          alignment: Alignment.centerLeft,
          child: FractionallySizedBox(
            widthFactor: value,
            heightFactor: 1,
            child: value <= 0 ? const SizedBox.shrink() : child,
          ),
        ),
        child: piece,
      );
    } else if (widget.moving && !still) {
      body = AnimatedBuilder(
        animation: _travel,
        builder: (context, child) => Align(
          // -1.6..1.6 starts the piece off the left edge and ends it off
          // the right, so it enters and leaves rather than bouncing.
          alignment: Alignment(-1.6 + 3.2 * _travel.value, 0),
          child: child,
        ),
        child: FractionallySizedBox(
          widthFactor: 0.3,
          heightFactor: 1,
          child: piece,
        ),
      );
    } else if (widget.moving) {
      body = Align(
        alignment: Alignment.centerLeft,
        child: FractionallySizedBox(
          widthFactor: 0.3,
          heightFactor: 1,
          child: DecoratedBox(
            decoration: BoxDecoration(
              color: widget.ink.withValues(alpha: 0.45),
              borderRadius: radius,
            ),
          ),
        ),
      );
    } else {
      body = const SizedBox.shrink();
    }
    return SizedBox(
      height: widget.height,
      child: ClipRRect(
        borderRadius: radius,
        child: DecoratedBox(
          decoration: BoxDecoration(color: widget.track),
          child: body,
        ),
      ),
    );
  }
}

/// A plain, quiet text action: tonal ink, a 44 pt target, no fill.
class _TextAction extends StatelessWidget {
  const _TextAction({
    required this.label,
    required this.onPressed,
    this.danger = false,
    super.key,
  });

  final String label;
  final VoidCallback onPressed;
  final bool danger;

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    return TextButton(
      onPressed: () {
        HapticFeedbackService.buttonPress();
        onPressed();
      },
      style: TextButton.styleFrom(
        minimumSize: const Size(44, 44),
        tapTargetSize: MaterialTapTargetSize.padded,
        padding: EdgeInsets.symmetric(horizontal: 10.w),
        foregroundColor: danger ? colors.danger : colors.textPrimary,
        textStyle: AppTypography.textSmBold,
      ),
      child: Text(label),
    );
  }
}

/// One source of a job: its bare mark, title, line, step track, `Step 2 of
/// 4`, and the one action its state has (contract 5.2).
class ImportTaskRow extends ConsumerWidget {
  const ImportTaskRow({
    super.key,
    required this.job,
    required this.task,
    required this.nowMs,
    this.onOptions,
  });

  final ImportJob job;
  final ImportTask task;
  final int nowMs;

  /// Opens the source's own screen for Change username / Download options.
  final VoidCallback? onOptions;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final colors = context.colors;
    final action = importTaskAction(task);
    final failed = task.phase == ImportPhase.failed;
    final line = importTaskLine(
      task,
      nowMs: nowMs,
      building: job.building,
      buildFraction: job.buildFraction,
      buildLine: kImportBuildLinePhone,
    );
    final secondLine = importTaskSecondLine(task, nowMs: nowMs);
    return Padding(
      padding: EdgeInsets.symmetric(vertical: 10.h),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Padding(
            padding: EdgeInsets.only(top: 2.h),
            child: PrepSourceMark(source: _prepSource(task.source), size: 20),
          ),
          SizedBox(width: 12.w),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Row(
                  children: [
                    Expanded(
                      child: Text(
                        importTaskTitle(task),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: AppTypography.textSmBold.copyWith(
                          color: colors.textPrimary,
                        ),
                      ),
                    ),
                    SizedBox(width: 8.w),
                    Text(
                      _stepLabel(task, building: job.building),
                      style: AppTypography.textXsRegular.copyWith(
                        color: colors.textSecondary,
                        fontFeatures: const [FontFeature.tabularFigures()],
                      ),
                    ),
                  ],
                ),
                SizedBox(height: 4.h),
                Semantics(
                  liveRegion: task.phase.isRunning,
                  child: ImportTickingLine(
                    line,
                    maxLines: 2,
                    style: AppTypography.textXsRegular.copyWith(
                      color: failed ? colors.danger : colors.textSecondary,
                    ),
                  ),
                ),
                if (secondLine != null) ...[
                  SizedBox(height: 2.h),
                  Text(
                    secondLine,
                    style: AppTypography.textXsRegular.copyWith(
                      color: colors.textTertiary,
                    ),
                  ),
                ],
                SizedBox(height: 8.h),
                ImportStepTrack(
                  task: task,
                  building: job.building,
                  buildFraction: job.buildFraction,
                ),
              ],
            ),
          ),
          if (action != ImportTaskAction.none) ...[
            SizedBox(width: 4.w),
            _TextAction(
              key: ValueKey('import_task_${task.accountKey}_${action.name}'),
              label: importTaskActionLabel(action),
              danger: action == ImportTaskAction.stop,
              onPressed: () {
                if (action == ImportTaskAction.downloadOptions ||
                    action == ImportTaskAction.seePremium) {
                  onOptions?.call();
                  return;
                }
                ref
                    .read(importJobsProvider.notifier)
                    .act(job.profileId, task.accountKey, action);
              },
            ),
          ],
        ],
      ),
    );
  }
}

/// Whether ChessEver may notify, for the "Notify me" offer.
final importNotificationsGrantedProvider = FutureProvider.autoDispose<bool>(
  (ref) => ref.read(importNotificationPermissionProvider).granted(),
);

/// "Want a notification when it's done?" with `Notify me`: once a job has
/// run 20 s, when the system has not allowed notifications yet, and once
/// per job (contract 5.2). Never at launch.
class _NotifyOffer extends ConsumerWidget {
  const _NotifyOffer({required this.job, required this.nowMs});

  final ImportJob job;
  final int nowMs;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    if (!job.isOpen ||
        job.extra['noticeOffered'] == true ||
        nowMs - job.createdAtMs < 20000) {
      return const SizedBox.shrink();
    }
    final granted = ref.watch(importNotificationsGrantedProvider).valueOrNull;
    if (granted != false) return const SizedBox.shrink();
    final colors = context.colors;
    return Padding(
      padding: EdgeInsets.only(top: 4.h),
      child: Row(
        children: [
          Expanded(
            child: Text(
              "Want a notification when it's done?",
              style: AppTypography.textXsRegular.copyWith(
                color: colors.textSecondary,
              ),
            ),
          ),
          _TextAction(
            key: const ValueKey('import_notify_me'),
            label: 'Notify me',
            onPressed: () async {
              final jobs = ref.read(importJobsProvider.notifier);
              jobs.noticeOffered(job.id);
              jobs.wantNotice(job.id);
              final allowed = await ref
                  .read(importNotificationPermissionProvider)
                  .request();
              if (!allowed) {
                // The system will not ask again: its own switch is the way.
                unawaited(
                  AppSettings.openAppSettings(
                    type: AppSettingsType.notification,
                  ),
                );
              }
              ref.invalidate(importNotificationsGrantedProvider);
            },
          ),
        ],
      ),
    );
  }
}

String _startedAgo(ImportJob job, int nowMs) {
  final minutes = (nowMs - job.createdAtMs) ~/ 60000;
  if (minutes < 1) return 'Started just now';
  if (minutes < 60) return 'Started $minutes min ago';
  final hours = minutes ~/ 60;
  return 'Started $hours h ago';
}

/// A job's whole block: title, job line, when it started, a row per source
/// and the notification offer. Shared by the profile panel and the sheet.
class ImportJobBlock extends StatelessWidget {
  const ImportJobBlock({
    super.key,
    required this.job,
    required this.nowMs,
    this.showTitle = true,
    this.onOptions,
  });

  final ImportJob job;
  final int nowMs;
  final bool showTitle;
  final void Function(ImportTask task)? onOptions;

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (showTitle)
          Text(
            importJobTitle(job),
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: AppTypography.textMdBold.copyWith(color: colors.textPrimary),
          ),
        SizedBox(height: 2.h),
        ImportTickingLine(
          importJobLine(job, nowMs: nowMs, buildLine: kImportBuildLinePhone),
          maxLines: 2,
          style: AppTypography.textSmRegular.copyWith(
            color: job.state == ImportJobState.failed
                ? colors.danger
                : colors.textSecondary,
          ),
        ),
        if (job.isOpen)
          Padding(
            padding: EdgeInsets.only(top: 2.h),
            child: Text(
              _startedAgo(job, nowMs),
              style: AppTypography.textXsRegular.copyWith(
                color: colors.textTertiary,
              ),
            ),
          ),
        _NotifyOffer(job: job, nowMs: nowMs),
        SizedBox(height: 4.h),
        for (final task in job.tasks)
          ImportTaskRow(
            key: ValueKey('import_row_${task.accountKey}'),
            job: job,
            task: task,
            nowMs: nowMs,
            onOptions: onOptions == null ? null : () => onOptions!(task),
          ),
      ],
    );
  }
}

/// The profile's job panel (contract 5.1, 5.2, 5.4): above the games list,
/// never over it. While the job runs it shows every source; when it ends
/// the line reads its result for 6 s with a light haptic, then the panel
/// folds away. A job that ended before the profile opened shows nothing.
class ImportJobPanel extends ConsumerStatefulWidget {
  const ImportJobPanel({
    super.key,
    required this.profileId,
    this.padding,
    this.onOptions,
  });

  final String profileId;
  final EdgeInsetsGeometry? padding;
  final void Function(ImportTask task)? onOptions;

  @override
  ConsumerState<ImportJobPanel> createState() => _ImportJobPanelState();
}

class _ImportJobPanelState extends ConsumerState<ImportJobPanel> {
  late final ImportJobsNotifier _jobs = ref.read(importJobsProvider.notifier);
  String? _endedJob;
  Timer? _fold;

  @override
  void initState() {
    super.initState();
    _jobs.viewing(widget.profileId, true);
  }

  @override
  void dispose() {
    _fold?.cancel();
    _jobs.viewing(widget.profileId, false);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    ref.listen(importJobForProfileProvider(widget.profileId), (before, job) {
      if (job == null || before == null || before.id != job.id) return;
      if (before.isOpen && !job.isOpen) {
        ImportJobsNotifier.panelHaptic();
        setState(() => _endedJob = job.id);
        _fold?.cancel();
        _fold = Timer(const Duration(seconds: 6), () {
          if (mounted) setState(() => _endedJob = null);
        });
      }
    });
    final job = ref.watch(importJobForProfileProvider(widget.profileId));
    final show = job != null && (job.isOpen || job.id == _endedJob);
    final colors = context.colors;
    if (!show) return const SizedBox(width: double.infinity);
    return _SettleIn(
      child: Padding(
        padding: widget.padding ?? EdgeInsets.fromLTRB(16.w, 8.h, 16.w, 4.h),
        child: DecoratedBox(
          key: const ValueKey('import_job_panel'),
          decoration: BoxDecoration(
            color: colors.surface,
            borderRadius: BorderRadius.circular(14.br),
          ),
          child: Padding(
            padding: EdgeInsets.fromLTRB(16.w, 14.h, 8.w, 6.h),
            child: _Ticking(
              active: job.isOpen && _clocked(job.tasks),
              builder: (context, nowMs) => ImportJobBlock(
                job: job,
                nowMs: nowMs,
                onOptions: widget.onOptions,
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// Arrives with a short upward settle of its paint offset (never its
/// opacity or its layout), so a panel or strip is readable from its first
/// frame and nothing around it is laid out twice. Still under reduced
/// motion.
class _SettleIn extends StatelessWidget {
  const _SettleIn({required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context) {
    if (MediaQuery.disableAnimationsOf(context)) return child;
    return TweenAnimationBuilder<double>(
      tween: Tween<double>(begin: 8, end: 0),
      duration: const Duration(milliseconds: 260),
      curve: Curves.easeOutCubic,
      builder: (context, dy, child) =>
          Transform.translate(offset: Offset(0, dy), child: child),
      child: child,
    );
  }
}

/// The app-wide activity strip (contract 5.1): the job line with the step
/// track along its top edge, for jobs the reader cannot see from where
/// they are. A tap opens the Downloads sheet. A job that ends shows
/// `Ready · N games` for 6 s, then the strip goes.
class ImportActivityStrip extends ConsumerStatefulWidget {
  const ImportActivityStrip({super.key, this.margin});

  final EdgeInsetsGeometry? margin;

  @override
  ConsumerState<ImportActivityStrip> createState() =>
      _ImportActivityStripState();
}

class _ImportActivityStripState extends ConsumerState<ImportActivityStrip> {
  final Map<String, Timer> _lingering = {};

  @override
  void dispose() {
    for (final timer in _lingering.values) {
      timer.cancel();
    }
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    ref.listen<List<ImportJob>>(importJobsProvider, (before, after) {
      final was = {
        for (final job in before ?? const <ImportJob>[])
          if (job.isOpen) job.id,
      };
      for (final job in after) {
        if (!job.isOpen && was.contains(job.id) && job.userVisible) {
          _lingering[job.id]?.cancel();
          _lingering[job.id] = Timer(const Duration(seconds: 6), () {
            if (mounted) setState(() => _lingering.remove(job.id));
          });
        }
      }
    });
    final jobs = ref.watch(importJobsProvider);
    final jobsNotifier = ref.read(importJobsProvider.notifier);
    final shown = [
      for (final job in jobs)
        if (job.userVisible &&
            (job.isOpen || _lingering.containsKey(job.id)) &&
            // Hidden on the screen that already shows the job's panel.
            !jobsNotifier.isViewing(job.profileId))
          job,
    ];
    if (shown.isEmpty) return const SizedBox(width: double.infinity);
    return _SettleIn(
      child: Padding(
        padding: widget.margin ?? EdgeInsets.zero,
        child: _Ticking(
          active: shown.any((j) => j.isOpen && _clocked(j.tasks)),
          builder: (context, nowMs) => _StripBody(jobs: shown, nowMs: nowMs),
        ),
      ),
    );
  }
}

class _StripBody extends StatelessWidget {
  const _StripBody({required this.jobs, required this.nowMs});

  final List<ImportJob> jobs;
  final int nowMs;

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final job = jobs.first;
    final lead = job.tasks.firstWhere(
      (t) => t.phase.isRunning,
      orElse: () => job.tasks.isEmpty
          ? const ImportTask(
              id: '',
              source: ImportSource.pgnFile,
              accountKey: '',
              label: '',
              phase: ImportPhase.queued,
            )
          : job.tasks.first,
    );
    final title = jobs.length == 1
        ? importJobTitle(job)
        : '${jobs.length} downloads';
    final line = importJobLine(
      job,
      nowMs: nowMs,
      buildLine: kImportBuildLinePhone,
    );
    return Material(
      color: colors.popup,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(14.br),
      ),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        key: const ValueKey('import_activity_strip'),
        onTap: () {
          HapticFeedbackService.buttonPress();
          showImportDownloadsSheet(context);
        },
        child: Semantics(
          button: true,
          label: '$title. $line. Opens downloads.',
          excludeSemantics: true,
          child: Padding(
            padding: EdgeInsets.fromLTRB(14.w, 10.h, 10.w, 10.h),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                ImportStepTrack(
                  task: lead,
                  height: 2.5.h,
                  building: job.building,
                  buildFraction: job.buildFraction,
                ),
                SizedBox(height: 9.h),
                Row(
                  children: [
                    PrepSourceMarks(
                      sources: {
                        for (final t in job.tasks) _prepSource(t.source),
                      },
                      size: 16,
                    ),
                    SizedBox(width: 10.w),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Text(
                            title,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: AppTypography.textSmBold.copyWith(
                              color: colors.textPrimary,
                            ),
                          ),
                          ImportTickingLine(
                            line,
                            style: AppTypography.textXsRegular.copyWith(
                              color: colors.textSecondary,
                            ),
                          ),
                        ],
                      ),
                    ),
                    Icon(
                      Icons.keyboard_arrow_up_rounded,
                      size: 20.ic,
                      color: colors.iconSecondary,
                    ),
                  ],
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// The Downloads sheet (contract 5.1, 5.2): running and held jobs, then
/// the last 7 days' with their final line and `Open`.
Future<void> showImportDownloadsSheet(BuildContext context) {
  final colors = context.colors;
  return showModalBottomSheet<void>(
    context: context,
    useRootNavigator: true,
    isScrollControlled: true,
    useSafeArea: true,
    backgroundColor: colors.popup,
    shape: RoundedRectangleBorder(
      borderRadius: BorderRadius.vertical(top: Radius.circular(20.br)),
    ),
    builder: (_) => const ImportDownloadsSheet(),
  );
}

class ImportDownloadsSheet extends ConsumerWidget {
  const ImportDownloadsSheet({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final colors = context.colors;
    final jobs = [
      for (final job in ref.watch(importJobsProvider))
        if (job.userVisible) job,
    ];
    final running = [
      for (final job in jobs)
        if (job.isOpen) job,
    ];
    final recent = [
      for (final job in jobs)
        if (!job.isOpen) job,
    ];
    void open(ImportJob job) {
      Navigator.of(context).pop();
      unawaited(PrepProfileScreen.open(context, job.profileId));
    }

    return ConstrainedBox(
      constraints: BoxConstraints(
        maxHeight: MediaQuery.sizeOf(context).height * 0.85,
      ),
      child: _Ticking(
        active: running.any((j) => _clocked(j.tasks)),
        builder: (context, nowMs) => ListView(
          shrinkWrap: true,
          padding: EdgeInsets.fromLTRB(16.w, 18.h, 8.w, 24.h),
          children: [
            Padding(
              padding: EdgeInsets.only(right: 8.w, bottom: 8.h),
              child: Text(
                'Downloads',
                style: AppTypography.textLgBold.copyWith(
                  color: colors.textPrimary,
                ),
              ),
            ),
            if (jobs.isEmpty)
              Padding(
                padding: EdgeInsets.symmetric(vertical: 24.h),
                child: Text(
                  'Nothing is downloading.',
                  style: AppTypography.textSmRegular.copyWith(
                    color: colors.textSecondary,
                  ),
                ),
              ),
            for (final job in running)
              Padding(
                padding: EdgeInsets.only(top: 12.h, bottom: 8.h),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    ImportJobBlock(
                      job: job,
                      nowMs: nowMs,
                      onOptions: (_) => open(job),
                    ),
                    Align(
                      alignment: Alignment.centerRight,
                      child: _TextAction(
                        label: 'Open',
                        onPressed: () => open(job),
                      ),
                    ),
                  ],
                ),
              ),
            if (recent.isNotEmpty) ...[
              Padding(
                padding: EdgeInsets.only(top: 16.h, bottom: 4.h),
                child: Text(
                  'Recent',
                  style: AppTypography.textSmBold.copyWith(
                    color: colors.textSecondary,
                  ),
                ),
              ),
              for (final job in recent)
                Row(
                  key: ValueKey('import_recent_${job.id}'),
                  children: [
                    Expanded(
                      child: Padding(
                        padding: EdgeInsets.symmetric(vertical: 8.h),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              importJobTitle(job),
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: AppTypography.textSmBold.copyWith(
                                color: colors.textPrimary,
                              ),
                            ),
                            Text(
                              importJobLine(
                                job,
                                nowMs: nowMs,
                                buildLine: kImportBuildLinePhone,
                              ),
                              maxLines: 2,
                              overflow: TextOverflow.ellipsis,
                              style: AppTypography.textXsRegular.copyWith(
                                color:
                                    job.state == ImportJobState.failed ||
                                        job.state == ImportJobState.partial
                                    ? colors.danger
                                    : colors.textSecondary,
                                fontFeatures: const [
                                  FontFeature.tabularFigures(),
                                ],
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                    _TextAction(label: 'Open', onPressed: () => open(job)),
                  ],
                ),
            ],
          ],
        ),
      ),
    );
  }
}

/// A hub tile's caption while its job runs, or [fallback] (contract 5.1:
/// the My Games tile's caption becomes the job line).
String importTileCaption(
  List<ImportJob> jobs, {
  required bool mine,
  required String fallback,
}) {
  for (final job in jobs) {
    if (job.userVisible &&
        job.isOpen &&
        (job.profileKind == ImportProfileKind.mine) == mine) {
      return importJobLine(
        job,
        nowMs: DateTime.now().millisecondsSinceEpoch,
        buildLine: kImportBuildLinePhone,
      );
    }
  }
  return fallback;
}
