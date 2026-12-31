import 'dart:async';
import 'dart:math' as math;

import 'package:chessever2/screens/feed/news/news_rich_blocks.dart'
    show NewsOutArrow, NewsPressable, NewsSectionHeading;
import 'package:chessever2/screens/learn/learn_demo.dart';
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
import 'package:chessever2/widgets/page_turns.dart';
import 'package:flutter/material.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';

/// What the "How to?" page is called, in the app bar and on the Profile
/// hub row that opens it. The code keeps the name Learn, and so do its
/// analytics events.
const String learnPageTitle = 'How to?';

/// How to?: the things ChessEver does that are easy to miss, because they
/// need a swipe, a hold or a few screens to reach.
///
/// Built to be read at a glance: one lesson plays at the top, then every
/// lesson is a one-line bullet, its gesture mark as the bullet, grouped by
/// where it lives. A row opens its lesson, which plays the gesture, lists
/// its steps as bullets and has a "Show me" that goes there. Lessons page
/// sideways as News articles do.
class LearnScreen extends StatefulWidget {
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
  State<LearnScreen> createState() => _LearnScreenState();
}

class _LearnScreenState extends State<LearnScreen> {
  /// One per list: the lead's demo flies into its lesson.
  final Object _heroScope = Object();

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final lessons = learnLessons;
    final lead = lessons.first;
    final gutter = hubGutter;
    return Scaffold(
      backgroundColor: colors.background,
      appBar: AppBar(
        title: const PageTitle(learnPageTitle),
        centerTitle: true,
        backgroundColor: colors.background,
        foregroundColor: colors.iconPrimary,
        surfaceTintColor: Colors.transparent,
        elevation: 0,
        scrolledUnderElevation: 0,
      ),
      body: ListView(
        padding: EdgeInsets.fromLTRB(
          gutter,
          8,
          gutter,
          32 + MediaQuery.paddingOf(context).bottom,
        ),
        children: [
          Center(
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 680),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  _LeadLesson(lesson: lead, heroScope: _heroScope),
                  for (final area in LearnArea.values)
                    if (lessons.any((l) => l.area == area && l != lead)) ...[
                      const SizedBox(height: 32),
                      // The lead's own area continues under it.
                      NewsSectionHeading(
                        text: area == lead.area ? area.moreLabel : area.label,
                      ),
                      const SizedBox(height: 12),
                      LearnLessonGroup(
                        lessons: [
                          for (final l in lessons)
                            if (l.area == area && l != lead) l,
                        ],
                      ),
                    ],
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }
}

/// The first lesson, playing: its demo and its one line under it. The
/// only moving thing on the page.
class _LeadLesson extends StatelessWidget {
  const _LeadLesson({required this.lesson, required this.heroScope});

  final LearnLesson lesson;
  final Object heroScope;

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    void open() => LearnLessonPager.open(context, lesson, heroScope: heroScope);
    return Semantics(
      button: true,
      label: lesson.title,
      excludeSemantics: true,
      onTap: open,
      child: NewsPressable(
        onTap: open,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            LearnDemo(
              lesson: lesson,
              heroScope: heroScope,
              maxHeight: math.max(
                200,
                MediaQuery.sizeOf(context).height * 0.34,
              ),
            ),
            const SizedBox(height: 14),
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Expanded(
                  child: Text(
                    lesson.title,
                    style: AppTypography.textLgBold.copyWith(
                      color: colors.textPrimary,
                      height: 1.3,
                    ),
                  ),
                ),
                const SizedBox(width: 12),
                SizedBox(
                  // Centred on the title's first line.
                  height:
                      MediaQuery.textScalerOf(
                        context,
                      ).scale(AppTypography.textLgBold.fontSize ?? 18) *
                      1.3,
                  child: Center(
                    child: NewsOutArrow(color: colors.textSecondary, size: 12),
                  ),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

/// A run of lessons as one panel of bullet rows, no rules between them.
class LearnLessonGroup extends StatelessWidget {
  const LearnLessonGroup({super.key, required this.lessons, this.onOpen});

  final List<LearnLesson> lessons;

  /// Opens a lesson; by default as its own lesson pager.
  final ValueChanged<LearnLesson>? onOpen;

  @override
  Widget build(BuildContext context) {
    return Material(
      color: context.colors.surface,
      borderRadius: BorderRadius.circular(12),
      clipBehavior: Clip.antiAlias,
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 6),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            for (final lesson in lessons)
              LearnLessonRow(
                key: ValueKey('learn-row-${lesson.id}'),
                lesson: lesson,
                onOpen: onOpen == null ? null : () => onOpen!(lesson),
              ),
          ],
        ),
      ),
    );
  }
}

/// One lesson as a bullet: its gesture mark, then its title. The row
/// opens the lesson.
class LearnLessonRow extends StatelessWidget {
  const LearnLessonRow({super.key, required this.lesson, this.onOpen});

  final LearnLesson lesson;

  /// Opens the lesson; by default as its own lesson pager.
  final VoidCallback? onOpen;

  /// The title's line height: the mark and chevron centre on its first line.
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
    void open() => (onOpen ?? () => LearnLessonPager.open(context, lesson))();
    return Semantics(
      button: true,
      label: lesson.title,
      excludeSemantics: true,
      onTap: open,
      child: InkWell(
        onTap: open,
        child: ConstrainedBox(
          constraints: const BoxConstraints(minHeight: 52),
          child: Padding(
            padding: const EdgeInsets.fromLTRB(16, 13, 14, 13),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                SizedBox(
                  height: line,
                  width: 22,
                  child: Center(child: LearnGestureMark(lesson.gesture)),
                ),
                const SizedBox(width: 14),
                Expanded(
                  child: Text(
                    lesson.title,
                    style: AppTypography.textMdBold.copyWith(
                      fontWeight: FontWeight.w600,
                      color: colors.textPrimary,
                      height: _titleLineHeight,
                    ),
                  ),
                ),
                const SizedBox(width: 10),
                SizedBox(
                  height: line,
                  child: Center(
                    child: Icon(
                      Icons.chevron_right_rounded,
                      size: 20,
                      color: colors.textSecondary,
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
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
            color: colors.brand,
            borderRadius: BorderRadius.circular(999),
          ),
          child: ConstrainedBox(
            constraints: const BoxConstraints(minHeight: 52),
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 22, vertical: 14),
              child: Row(
                children: [
                  Expanded(
                    child: Text(
                      _busy ? 'Opening…' : 'Show me',
                      style: AppTypography.textMdBold.copyWith(
                        color: colors.inkOnAccent,
                      ),
                    ),
                  ),
                  if (_busy)
                    SizedBox.square(
                      dimension: 14,
                      child: CircularProgressIndicator(
                        strokeWidth: 1.6,
                        color: colors.inkOnAccent,
                      ),
                    )
                  else
                    NewsOutArrow(color: colors.inkOnAccent, size: 14),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// The lessons, paged sideways as the News reader pages its articles. Only
/// the lesson in view owns its flight and runs its demo: its neighbours are
/// built ahead, still.
class LearnLessonPager extends StatefulWidget {
  const LearnLessonPager({
    super.key,
    required this.initialIndex,
    this.heroScope,
  });

  final int initialIndex;
  final Object? heroScope;

  static bool _opening = false;

  static Future<void> open(
    BuildContext context,
    LearnLesson lesson, {
    Object? heroScope,
  }) async {
    // One tap opens one lesson, however fast the second comes.
    if (_opening) return;
    _opening = true;
    unawaited(HapticFeedbackService.navigation());
    _trackLesson(lesson, from: 'list');
    try {
      final index = learnLessons.indexWhere((l) => l.id == lesson.id);
      final route = MaterialPageRoute<void>(
        settings: RouteSettings(name: '/learn/${lesson.id}'),
        builder: (_) => LearnLessonPager(
          initialIndex: math.max(0, index),
          heroScope: heroScope,
        ),
      );
      final shown = Navigator.of(context).push(route);
      _opening = false;
      await shown;
    } finally {
      _opening = false;
    }
  }

  static void _trackLesson(LearnLesson lesson, {required String from}) =>
      unawaited(
        AnalyticsService.instance.trackEvent(
          'Learn Lesson Opened',
          properties: {'lesson': lesson.id, 'from': from},
        ),
      );

  @override
  State<LearnLessonPager> createState() => _LearnLessonPagerState();
}

class _LearnLessonPagerState extends State<LearnLessonPager> {
  late int _index = widget.initialIndex;
  late final PageController _pages = PageController(
    initialPage: widget.initialIndex,
  );
  final _turns = PageTurns();

  @override
  void dispose() {
    _turns.dispose();
    _pages.dispose();
    super.dispose();
  }

  void _changed(int index) {
    if (index == _index) return;
    setState(() => _index = index);
    LearnLessonPager._trackLesson(learnLessons[index], from: 'swipe');
  }

  void _openLesson(LearnLesson lesson) {
    final index = learnLessons.indexWhere((l) => l.id == lesson.id);
    if (index < 0 || !_pages.hasClients) return;
    unawaited(HapticFeedbackService.navigation());
    if (MediaQuery.disableAnimationsOf(context) || (index - _index).abs() > 1) {
      _pages.jumpToPage(index);
    } else {
      unawaited(
        _turns.to(
          _pages,
          index,
          duration: const Duration(milliseconds: 360),
          curve: Curves.easeOutCubic,
        ),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final lessons = learnLessons;
    return _turns.shield(
      child: PageView.builder(
        controller: _pages,
        // The next lesson is laid out before the swipe lands on it.
        allowImplicitScrolling: true,
        onPageChanged: _changed,
        itemCount: lessons.length,
        findChildIndexCallback: (key) {
          if (key is! ValueKey<String>) return null;
          final i = lessons.indexWhere((l) => 'learn-page-${l.id}' == key.value);
          return i < 0 ? null : i;
        },
        itemBuilder: (context, index) => TickerMode(
          enabled: index == _index,
          child: HeroMode(
            enabled: index == _index,
            child: LearnLessonScreen(
              key: ValueKey('learn-page-${lessons[index].id}'),
              lesson: lessons[index],
              heroScope: widget.heroScope,
              onOpenLesson: _openLesson,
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
  const LearnLessonScreen({
    super.key,
    required this.lesson,
    this.heroScope,
    this.onOpenLesson,
  });

  final LearnLesson lesson;
  final Object? heroScope;

  /// Opens another lesson in the pager this one sits in.
  final ValueChanged<LearnLesson>? onOpenLesson;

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
        key: PageStorageKey('learn-lesson-${lesson.id}'),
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
                      LearnDemo(
                        lesson: lesson,
                        heroScope: heroScope,
                        maxHeight: math.max(
                          220,
                          MediaQuery.sizeOf(context).height * 0.42,
                        ),
                      ),
                      const SizedBox(height: 20),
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
                      const SizedBox(height: 10),
                      Text(
                        lesson.summary,
                        style: AppTypography.textMdRegular.copyWith(
                          color: colors.textSecondary,
                          height: 1.5,
                        ),
                      ),
                      const SizedBox(height: 22),
                      for (final (i, step) in lesson.steps.indexed) ...[
                        if (i > 0) const SizedBox(height: 12),
                        _StepBullet(step: step),
                      ],
                      const SizedBox(height: 22),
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
                      const SizedBox(height: 16),
                      LearnShowMeButton(lesson: lesson),
                      if (more.isNotEmpty) ...[
                        const SizedBox(height: 36),
                        NewsSectionHeading(text: lesson.area.moreLabel),
                        const SizedBox(height: 12),
                        LearnLessonGroup(lessons: more, onOpen: onOpenLesson),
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

/// One step of a lesson as a bullet: what to do in bold, then what it does.
class _StepBullet extends StatelessWidget {
  const _StepBullet({required this.step});

  final LearnStep step;

  static const double _lineHeight = 1.5;

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final style = AppTypography.textMdRegular.copyWith(
      color: colors.textPrimary,
      height: _lineHeight,
    );
    final line =
        MediaQuery.textScalerOf(context).scale(style.fontSize ?? 16) *
        _lineHeight;
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        SizedBox(
          // Centred on the step's first line.
          height: line,
          width: 22,
          child: const Center(child: LearnStepBullet()),
        ),
        const SizedBox(width: 12),
        Expanded(
          child: Text.rich(
            TextSpan(
              children: [
                TextSpan(
                  text: '${step.lead} ',
                  style: const TextStyle(fontWeight: FontWeight.w700),
                ),
                TextSpan(
                  text: step.text,
                  style: TextStyle(color: colors.textSecondary),
                ),
              ],
            ),
            style: style,
          ),
        ),
      ],
    );
  }
}
