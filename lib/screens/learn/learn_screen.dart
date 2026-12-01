import 'dart:async';
import 'dart:math' as math;

import 'package:chessever2/screens/feed/news/news_rich_blocks.dart'
    show NewsOutArrow, NewsPressable, NewsSectionHeading;
import 'package:chessever2/screens/for_you/discovery/news_screen.dart'
    show newsGridMetrics;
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
import 'package:flutter/material.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';

/// Learn: the things ChessEver does that are easy to miss, because they
/// need a swipe, a hold or a few screens to reach. Each lesson plays the
/// gesture on the app's own widgets, says it in a few lines, and has a
/// "Show me" that opens the place and does it there.
///
/// Laid out as the News page: the page's own title, a lead lesson opened
/// up, then every other lesson as a card in News's grid, by where it lives.
/// A card's demo flies into its lesson, and lessons page sideways as News
/// articles do.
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
  /// One per list, as News keeps one per grid: the same lesson in another
  /// list never shares a flight.
  final Object _heroScope = Object();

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
      body: LayoutBuilder(
        builder: (context, constraints) {
          final scaler = MediaQuery.textScalerOf(context);
          final grid = newsGridMetrics(
            constraints.maxWidth - hubGutter * 2,
            scaler,
          );
          final side = (constraints.maxWidth - grid.width) / 2;
          final cardWidth =
              (grid.width - grid.spacing * (grid.columns - 1)) / grid.columns;
          final cardHeight = LearnLessonCard.extent(
            cardWidth,
            scaler,
            compact: grid.compact,
          );
          return CustomScrollView(
            slivers: [
              SliverPadding(
                padding: EdgeInsets.fromLTRB(side, 8, side, 0),
                sliver: SliverToBoxAdapter(
                  child: _LeadLesson(lesson: lead, heroScope: _heroScope),
                ),
              ),
              for (final area in LearnArea.values)
                if (lessons.any((l) => l.area == area && l != lead)) ...[
                  SliverPadding(
                    padding: EdgeInsets.fromLTRB(side, 40, side, 14),
                    sliver: SliverToBoxAdapter(
                      // The lead's own area continues under it.
                      child: NewsSectionHeading(
                        text: area == lead.area ? area.moreLabel : area.label,
                      ),
                    ),
                  ),
                  SliverPadding(
                    padding: EdgeInsets.symmetric(horizontal: side),
                    sliver: SliverGrid.builder(
                      gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
                        crossAxisCount: grid.columns,
                        crossAxisSpacing: grid.spacing,
                        mainAxisSpacing: grid.spacing,
                        // One height for every card: titles, words and Show
                        // me line up across a row whatever their length.
                        mainAxisExtent: cardHeight,
                      ),
                      itemCount: lessons
                          .where((l) => l.area == area && l != lead)
                          .length,
                      itemBuilder: (context, i) {
                        final lesson = lessons
                            .where((l) => l.area == area && l != lead)
                            .elementAt(i);
                        return LearnLessonCard(
                          key: ValueKey('learn-card-${lesson.id}'),
                          lesson: lesson,
                          compact: grid.compact,
                          heroScope: _heroScope,
                        );
                      },
                    ),
                  ),
                ],
              SliverToBoxAdapter(
                child: SizedBox(
                  height: 32 + MediaQuery.paddingOf(context).bottom,
                ),
              ),
            ],
          );
        },
      ),
    );
  }
}

/// The first lesson, opened up: its demo, headline, line and Show me.
class _LeadLesson extends StatelessWidget {
  const _LeadLesson({required this.lesson, required this.heroScope});

  final LearnLesson lesson;
  final Object heroScope;

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    void open() => LearnLessonPager.open(context, lesson, heroScope: heroScope);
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
                LearnDemo(
                  lesson: lesson,
                  heroScope: heroScope,
                  maxHeight: math.max(
                    220,
                    MediaQuery.sizeOf(context).height * 0.42,
                  ),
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

/// A lesson in News's grid: its live demo where a story's cover goes, its
/// title in the slot a headline takes, and Show me on the card's bottom
/// edge where a story's date sits.
class LearnLessonCard extends StatelessWidget {
  const LearnLessonCard({
    super.key,
    required this.lesson,
    required this.compact,
    this.heroScope,
  });

  final LearnLesson lesson;
  final bool compact;
  final Object? heroScope;

  static const double _titleSize = 15;
  static const double _wideTitleSize = 18;
  static const double _summarySize = 14;

  /// The Show me line: its words, and a target tall enough to press.
  static double showMeExtent(TextScaler scaler) =>
      math.max(44, scaler.scale(13) * 1.4 + 20);

  /// The card's height at [cardWidth]: every slot reserved, so cards in a
  /// row share one grid.
  static double extent(
    double cardWidth,
    TextScaler scaler, {
    required bool compact,
  }) => compact
      ? cardWidth * 3 / 4 +
            12 +
            scaler.scale(_titleSize) * 1.3 * 3 +
            4 +
            showMeExtent(scaler)
      : cardWidth * 9 / 16 +
            16 +
            scaler.scale(_wideTitleSize) * 1.3 * 2 +
            8 +
            scaler.scale(_summarySize) * 1.5 * 2 +
            4 +
            showMeExtent(scaler);

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final scaler = MediaQuery.textScalerOf(context);
    void open() => LearnLessonPager.open(context, lesson, heroScope: heroScope);
    return Material(
      color: colors.surface,
      borderRadius: BorderRadius.circular(12),
      clipBehavior: Clip.antiAlias,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Expanded(
            child: Semantics(
              button: true,
              label: '${lesson.title}. ${lesson.summary}',
              excludeSemantics: true,
              onTap: open,
              child: InkWell(
                onTap: open,
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    LearnDemo(
                      lesson: lesson,
                      heroScope: heroScope,
                      aspectRatio: compact ? 4 / 3 : 16 / 9,
                      radius: 0,
                    ),
                    Padding(
                      padding: EdgeInsets.fromLTRB(
                        compact ? 12 : 16,
                        compact ? 12 : 16,
                        compact ? 12 : 16,
                        0,
                      ),
                      child: compact
                          ? SizedBox(
                              height: scaler.scale(_titleSize) * 1.3 * 3,
                              child: Text(
                                lesson.title,
                                maxLines: 3,
                                overflow: TextOverflow.ellipsis,
                                style: AppTypography.textMdBold.copyWith(
                                  fontSize: _titleSize,
                                  height: 1.3,
                                  color: colors.textPrimary,
                                ),
                              ),
                            )
                          : Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                SizedBox(
                                  height:
                                      scaler.scale(_wideTitleSize) * 1.3 * 2,
                                  child: Text(
                                    lesson.title,
                                    maxLines: 2,
                                    overflow: TextOverflow.ellipsis,
                                    style: AppTypography.textLgBold.copyWith(
                                      fontSize: _wideTitleSize,
                                      height: 1.3,
                                      color: colors.textPrimary,
                                    ),
                                  ),
                                ),
                                const SizedBox(height: 8),
                                SizedBox(
                                  height: scaler.scale(_summarySize) * 1.5 * 2,
                                  child: Text(
                                    lesson.summary,
                                    maxLines: 2,
                                    overflow: TextOverflow.ellipsis,
                                    style: AppTypography.textSmRegular.copyWith(
                                      fontSize: _summarySize,
                                      height: 1.5,
                                      color: colors.textSecondary,
                                    ),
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
          _CardShowMe(lesson: lesson, inset: compact ? 12 : 16),
        ],
      ),
    );
  }
}

/// The card's own way there, on its bottom edge in quiet ink.
class _CardShowMe extends ConsumerStatefulWidget {
  const _CardShowMe({required this.lesson, required this.inset});

  final LearnLesson lesson;
  final double inset;

  @override
  ConsumerState<_CardShowMe> createState() => _CardShowMeState();
}

class _CardShowMeState extends ConsumerState<_CardShowMe> {
  bool _busy = false;

  Future<void> _go() async {
    if (_busy) return;
    setState(() => _busy = true);
    try {
      await runLearnShowMe(context, ref, widget.lesson, from: 'list');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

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
        child: SizedBox(
          height: LearnLessonCard.showMeExtent(
            MediaQuery.textScalerOf(context),
          ),
          child: Padding(
            padding: EdgeInsets.symmetric(horizontal: widget.inset),
            child: Row(
              children: [
                Flexible(
                  child: Text(
                    _busy ? 'Opening…' : 'Show me',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: AppTypography.textSmSemiBold.copyWith(
                      fontSize: 13,
                      height: 1.4,
                      color: _busy ? colors.textSecondary : colors.textPrimary,
                    ),
                  ),
                ),
                const SizedBox(width: 6),
                NewsOutArrow(color: colors.textSecondary, size: 10),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// A lesson in the list: its mark, title and line, and a Show me that
/// skips the lesson and goes straight there. The row opens the lesson.
class LearnLessonRow extends StatelessWidget {
  const LearnLessonRow({super.key, required this.lesson, this.onOpen});

  final LearnLesson lesson;

  /// Opens the lesson; by default as its own lesson pager.
  final VoidCallback? onOpen;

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
    void open() => (onOpen ?? () => LearnLessonPager.open(context, lesson))();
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

  @override
  void dispose() {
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
        _pages.animateToPage(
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
    return PageView.builder(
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
                          236,
                          MediaQuery.sizeOf(context).height * 0.5,
                        ),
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
                          LearnLessonRow(
                            lesson: other,
                            onOpen: onOpenLesson == null
                                ? null
                                : () => onOpenLesson!(other),
                          ),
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
