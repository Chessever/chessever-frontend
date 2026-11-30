import 'dart:async';

import 'package:chessever2/screens/feed/news/news_rich_blocks.dart'
    show NewsOutArrow, NewsPressable, NewsSectionHeading;
import 'package:chessever2/screens/learn/learn_gesture.dart';
import 'package:chessever2/screens/learn/learn_lessons.dart';
import 'package:chessever2/screens/learn/learn_models.dart';
import 'package:chessever2/services/analytics/analytics_service.dart';
import 'package:chessever2/theme/app_colors.dart';
import 'package:chessever2/utils/app_typography.dart';
import 'package:chessever2/utils/haptic_feedback_service.dart';
import 'package:chessever2/widgets/app_snack.dart';
import 'package:chessever2/widgets/home_top_bar.dart' show PageTitle;
import 'package:chessever2/widgets/hub_tile.dart' show hubGutter;
import 'package:chessever2/widgets/search_mode/search_mode.dart'
    show PageBackButton, SearchHeaderMetrics;
import 'package:flutter/material.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';

/// Learn: the things ChessEver does that are easy to miss, because they
/// need a swipe, a hold or a few screens to reach. Each lesson shows the
/// gesture on a loop, says it in a few lines, and has a "Show me" that
/// opens the place and does it there.
///
/// Laid out in the News reader's language: the page's own title, a lead
/// lesson with its demo, then the rest by where they live.
class LearnScreen extends StatelessWidget {
  const LearnScreen({super.key});

  static Future<void> open(BuildContext context) {
    unawaited(AnalyticsService.instance.trackEvent('Learn Opened'));
    return Navigator.of(context).push(
      MaterialPageRoute<void>(
        settings: const RouteSettings(name: '/learn'),
        builder: (_) => const LearnScreen(),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final lessons = learnLessons;
    final lead = lessons.first;
    return Scaffold(
      backgroundColor: colors.background,
      appBar: AppBar(
        title: const PageTitle('Learn'),
        centerTitle: true,
        backgroundColor: colors.background,
        foregroundColor: colors.iconPrimary,
        surfaceTintColor: Colors.transparent,
        elevation: 0,
        scrolledUnderElevation: 0,
      ),
      body: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 680),
          child: ListView(
            padding: EdgeInsets.fromLTRB(
              hubGutter,
              8,
              hubGutter,
              32 + MediaQuery.paddingOf(context).bottom,
            ),
            children: [
              _LeadLesson(lesson: lead),
              for (final area in LearnArea.values)
                if (lessons.any((l) => l.area == area && l != lead)) ...[
                  const SizedBox(height: 36),
                  // The lead's own area continues under it.
                  NewsSectionHeading(
                    text: area == lead.area ? area.moreLabel : area.label,
                  ),
                  const SizedBox(height: 12),
                  for (final (i, lesson)
                      in lessons
                          .where((l) => l.area == area && l != lead)
                          .indexed) ...[
                    if (i > 0) const SizedBox(height: 2),
                    LearnLessonRow(lesson: lesson),
                  ],
                ],
            ],
          ),
        ),
      ),
    );
  }
}

/// The first lesson, opened up: its demo, headline, line and Show me.
class _LeadLesson extends StatelessWidget {
  const _LeadLesson({required this.lesson});

  final LearnLesson lesson;

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    void open() => LearnLessonScreen.open(context, lesson);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Semantics(
          button: true,
          label: '${lesson.title}. ${lesson.summary}',
          excludeSemantics: true,
          onTap: open,
          child: NewsPressable(
            onTap: open,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                LearnGestureStage(
                  gesture: lesson.gesture,
                  scene: lesson.scene,
                  height: 224,
                ),
                const SizedBox(height: 16),
                Text(
                  lesson.title,
                  style: AppTypography.textXlBold.copyWith(
                    color: colors.textPrimary,
                    height: 1.25,
                  ),
                ),
                const SizedBox(height: 8),
                Text(
                  lesson.summary,
                  style: AppTypography.textMdRegular.copyWith(
                    color: colors.textSecondary,
                    height: 1.5,
                  ),
                ),
              ],
            ),
          ),
        ),
        const SizedBox(height: 16),
        LearnShowMeButton(lesson: lesson),
      ],
    );
  }
}

/// A lesson in the list: its mark, title and line, and a Show me that
/// skips the lesson and goes straight there. The row opens the lesson.
class LearnLessonRow extends StatelessWidget {
  const LearnLessonRow({super.key, required this.lesson});

  final LearnLesson lesson;

  /// The title's line height: the mark and Show me centre on its first line.
  static const double _titleLineHeight = 1.35;

  static double titleLine(BuildContext context) =>
      MediaQuery.textScalerOf(
        context,
      ).scale(AppTypography.textMdBold.fontSize ?? 16) *
      _titleLineHeight;

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final line = titleLine(context);
    void open() => LearnLessonScreen.open(context, lesson);
    return DecoratedBox(
      decoration: BoxDecoration(
        color: colors.surface,
        borderRadius: BorderRadius.circular(4),
      ),
      child: ConstrainedBox(
        constraints: const BoxConstraints(minHeight: 72),
        // Both halves fill the row: Show me is a full-height target, and
        // its words sit on the title's first line on every row.
        child: IntrinsicHeight(
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Expanded(
                child: Semantics(
                  button: true,
                  label: '${lesson.title}. ${lesson.summary}',
                  excludeSemantics: true,
                  onTap: open,
                  child: NewsPressable(
                    onTap: open,
                    child: Padding(
                      padding: const EdgeInsets.fromLTRB(16, 14, 8, 14),
                      child: Row(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          SizedBox(
                            // Centred on the title's first line.
                            height: line,
                            child: Center(
                              child: LearnGestureMark(lesson.gesture),
                            ),
                          ),
                          const SizedBox(width: 14),
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  lesson.title,
                                  style: AppTypography.textMdBold.copyWith(
                                    color: colors.textPrimary,
                                    height: _titleLineHeight,
                                  ),
                                ),
                                const SizedBox(height: 3),
                                Text(
                                  lesson.summary,
                                  maxLines: 2,
                                  overflow: TextOverflow.ellipsis,
                                  style: AppTypography.textSmRegular.copyWith(
                                    color: colors.textSecondary,
                                    height: 1.4,
                                  ),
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
              _RowShowMe(lesson: lesson, line: line),
            ],
          ),
        ),
      ),
    );
  }
}

/// The row's own way there: two words and the out arrow, at the row's end.
class _RowShowMe extends ConsumerStatefulWidget {
  const _RowShowMe({required this.lesson, required this.line});

  final LearnLesson lesson;

  /// The title's first line, which the words share.
  final double line;

  @override
  ConsumerState<_RowShowMe> createState() => _RowShowMeState();
}

class _RowShowMeState extends ConsumerState<_RowShowMe> {
  bool _busy = false;

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    return Semantics(
      button: true,
      label: 'Show me: ${widget.lesson.title}',
      excludeSemantics: true,
      onTap: _busy ? null : _go,
      child: NewsPressable(
        onTap: _go,
        child: ConstrainedBox(
          constraints: const BoxConstraints(minWidth: 48),
          child: Padding(
            padding: const EdgeInsets.fromLTRB(8, 14, 16, 14),
            child: Align(
              alignment: Alignment.topRight,
              child: SizedBox(
                height: widget.line,
                // Quiet ink, as News's own out-links: the row's title
                // leads, and the way there follows it.
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(
                      _busy ? 'Opening…' : 'Show me',
                      style: AppTypography.textSmSemiBold.copyWith(
                        color: _busy
                            ? colors.textSecondary
                            : colors.textPrimary,
                      ),
                    ),
                    const SizedBox(width: 6),
                    NewsOutArrow(color: colors.textSecondary, size: 11),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }

  Future<void> _go() async {
    if (_busy) return;
    setState(() => _busy = true);
    try {
      await runLearnShowMe(context, ref, widget.lesson, from: 'list');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }
}

/// Runs [lesson]'s Show me once, with its haptic, its record and a quiet
/// apology if the place could not be opened.
Future<void> runLearnShowMe(
  BuildContext context,
  WidgetRef ref,
  LearnLesson lesson, {
  required String from,
}) async {
  unawaited(HapticFeedbackService.navigation());
  unawaited(
    AnalyticsService.instance.trackEvent(
      'Learn Show Me',
      properties: {'lesson': lesson.id, 'from': from},
    ),
  );
  final messenger = ScaffoldMessenger.maybeOf(context);
  try {
    await lesson.showMe(context, ref);
  } catch (error) {
    debugPrint('[Learn] show me ${lesson.id} failed: $error');
    if (messenger != null) {
      showAppSnackOn(
        messenger,
        "Couldn't open that right now. Try again.",
        tone: AppSnackTone.danger,
      );
    }
  }
}

/// The lesson's way there, full width: the reader's solid ink button, as
/// at the foot of a partner's article.
class LearnShowMeButton extends ConsumerStatefulWidget {
  const LearnShowMeButton({super.key, required this.lesson});

  final LearnLesson lesson;

  @override
  ConsumerState<LearnShowMeButton> createState() => _LearnShowMeButtonState();
}

class _LearnShowMeButtonState extends ConsumerState<LearnShowMeButton> {
  bool _busy = false;

  Future<void> _go() async {
    if (_busy) return;
    setState(() => _busy = true);
    try {
      await runLearnShowMe(context, ref, widget.lesson, from: 'lesson');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    return Semantics(
      button: true,
      label: 'Show me',
      excludeSemantics: true,
      onTap: _busy ? null : _go,
      child: NewsPressable(
        onTap: _go,
        child: DecoratedBox(
          decoration: BoxDecoration(
            color: colors.textPrimary,
            borderRadius: BorderRadius.circular(4),
          ),
          child: ConstrainedBox(
            constraints: const BoxConstraints(minHeight: 52),
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
              child: Row(
                children: [
                  Expanded(
                    child: Text(
                      _busy ? 'Opening…' : 'Show me',
                      style: AppTypography.textMdBold.copyWith(
                        color: colors.textInverse,
                      ),
                    ),
                  ),
                  if (_busy)
                    SizedBox.square(
                      dimension: 14,
                      child: CircularProgressIndicator(
                        strokeWidth: 1.6,
                        color: colors.textInverse,
                      ),
                    )
                  else
                    NewsOutArrow(color: colors.textInverse, size: 14),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// One lesson, read like a News article: the demo where the cover goes,
/// where it lives, the headline, its line, the steps, the way there and
/// the rest of its area.
class LearnLessonScreen extends StatelessWidget {
  const LearnLessonScreen({super.key, required this.lesson});

  final LearnLesson lesson;

  static Future<void> open(BuildContext context, LearnLesson lesson) {
    unawaited(HapticFeedbackService.navigation());
    unawaited(
      AnalyticsService.instance.trackEvent(
        'Learn Lesson Opened',
        properties: {'lesson': lesson.id},
      ),
    );
    return Navigator.of(context).push(
      MaterialPageRoute<void>(
        settings: RouteSettings(name: '/learn/${lesson.id}'),
        builder: (_) => LearnLessonScreen(lesson: lesson),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final more = learnLessons
        .where((l) => l.area == lesson.area && l.id != lesson.id)
        .toList();
    final gutter = hubGutter + 4;
    return Scaffold(
      backgroundColor: colors.background,
      body: CustomScrollView(
        slivers: [
          SliverAppBar(
            pinned: true,
            backgroundColor: colors.background,
            surfaceTintColor: Colors.transparent,
            scrolledUnderElevation: 0,
            elevation: 0,
            automaticallyImplyLeading: false,
            toolbarHeight: 52,
            leadingWidth:
                SearchHeaderMetrics.leadingInset +
                SearchHeaderMetrics.backTarget,
            leading: Padding(
              padding: EdgeInsetsDirectional.only(
                start: SearchHeaderMetrics.leadingInset,
              ),
              child: const Align(
                alignment: AlignmentDirectional.centerStart,
                child: PageBackButton(),
              ),
            ),
          ),
          SliverPadding(
            padding: EdgeInsets.fromLTRB(
              gutter,
              4,
              gutter,
              32 + MediaQuery.paddingOf(context).bottom,
            ),
            sliver: SliverToBoxAdapter(
              child: Center(
                child: ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: 680),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      LearnGestureStage(
                        gesture: lesson.gesture,
                        scene: lesson.scene,
                        height: 236,
                      ),
                      const SizedBox(height: 20),
                      Text(
                        lesson.area.label,
                        style: AppTypography.textSmMedium.copyWith(
                          color: colors.textSecondary,
                        ),
                      ),
                      const SizedBox(height: 10),
                      Semantics(
                        header: true,
                        child: Text(
                          lesson.title,
                          style: AppTypography.displayXsBold.copyWith(
                            color: colors.textPrimary,
                            height: 1.18,
                            letterSpacing: -0.2,
                          ),
                        ),
                      ),
                      const SizedBox(height: 14),
                      Text(
                        lesson.summary,
                        style: AppTypography.textLgRegular.copyWith(
                          color: colors.textSecondary,
                          height: 1.5,
                        ),
                      ),
                      const SizedBox(height: 24),
                      for (final (i, step) in lesson.steps.indexed) ...[
                        if (i > 0) const SizedBox(height: 14),
                        Text.rich(
                          TextSpan(
                            children: [
                              TextSpan(
                                text: '${step.lead} ',
                                style: const TextStyle(
                                  fontWeight: FontWeight.w700,
                                ),
                              ),
                              TextSpan(text: step.text),
                            ],
                          ),
                          style: AppTypography.textMdRegular.copyWith(
                            color: colors.textPrimary,
                            height: 1.6,
                          ),
                        ),
                      ],
                      const SizedBox(height: 24),
                      Text.rich(
                        TextSpan(
                          children: [
                            TextSpan(
                              text: 'Where  ',
                              style: TextStyle(
                                color: colors.textSecondary,
                                fontWeight: FontWeight.w500,
                              ),
                            ),
                            TextSpan(text: lesson.where),
                          ],
                        ),
                        style: AppTypography.textSmMedium.copyWith(
                          color: colors.textPrimary,
                          height: 1.5,
                        ),
                      ),
                      const SizedBox(height: 20),
                      LearnShowMeButton(lesson: lesson),
                      if (more.isNotEmpty) ...[
                        const SizedBox(height: 40),
                        NewsSectionHeading(text: lesson.area.moreLabel),
                        const SizedBox(height: 12),
                        for (final (i, other) in more.indexed) ...[
                          if (i > 0) const SizedBox(height: 2),
                          LearnLessonRow(lesson: other),
                        ],
                      ],
                    ],
                  ),
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}
