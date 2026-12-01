import 'package:chessever2/screens/feed/news/news_models.dart';
import 'package:chessever2/screens/feed/news/news_reader_screen.dart';
import 'package:chessever2/screens/learn/stage/learn_stage.dart';
import 'package:flutter/material.dart';

/// News: the real reader, two real articles side by side in a PageView the
/// stage drives, as the News pager holds them. The hand swipes to the next
/// story and back.
///
/// The reference scene for the others: real widgets built once, moved from
/// [LearnSceneDriver.t] through a controller, the hand placed from the same
/// timings.
class LearnNewsScene extends LearnLiveScene {
  const LearnNewsScene();

  static final List<FeedNews> _articles = [
    FeedNews(
      id: -101,
      title: "Morphy's Opera Game, move by move",
      summary: 'Paris, 1858: seventeen moves in a box at the opera.',
      content:
          'Paul Morphy played the Duke of Brunswick and Count Isouard in '
          'their box at the Paris Opera, during a performance of The Barber '
          'of Seville. Seventeen moves later he mated with a rook on d8.\n\n'
          'Every piece Morphy moved went forward with tempo. It is still the '
          'first game most coaches show.',
      publishedAt: DateTime.utc(2026, 11, 2),
    ),
    FeedNews(
      id: -102,
      title: 'The Immortal Game at 175',
      summary: 'London, 1851: Anderssen gives up both rooks and the queen.',
      content:
          'Adolf Anderssen sacrificed a bishop, both rooks and his queen '
          'against Lionel Kieseritzky, then mated with his three remaining '
          'minor pieces.\n\n'
          'It was a casual game, played between rounds of the first '
          'international tournament.',
      publishedAt: DateTime.utc(2026, 10, 28),
    ),
  ];

  @override
  double canvasHeight(double width) => width * 1.1;

  @override
  Alignment get focus => Alignment.topCenter;

  @override
  double get stillAt => 0.5;

  /// Out to the next story, then back to the first.
  static double _out(double t) => learnSpan(t, 0.12, 0.46);
  static double _back(double t) => learnSpan(t, 0.64, 0.9);

  @override
  Widget build(BuildContext context, LearnSceneDriver driver) =>
      _NewsPages(driver: driver, articles: _articles);

  @override
  LearnHand hand(double t, LearnFinder find) {
    final size = find.canvas;
    if (size.isEmpty) return LearnHand.none;
    final y = size.height * 0.58;
    final right = Offset(size.width * 0.84, y);
    final left = Offset(size.width * 0.2, y);
    final touch =
        LearnHands.drag(t, right, left, start: 0.12, end: 0.46, leave: 0.5) ??
        LearnHands.drag(t, left, right, start: 0.64, end: 0.9, leave: 0.94);
    return LearnHand([?touch]);
  }
}

class _NewsPages extends StatefulWidget {
  const _NewsPages({required this.driver, required this.articles});

  final LearnSceneDriver driver;
  final List<FeedNews> articles;

  @override
  State<_NewsPages> createState() => _NewsPagesState();
}

class _NewsPagesState extends State<_NewsPages> {
  late final LearnFollow _offset = LearnFollow(
    widget.driver.t,
    (t) => LearnNewsScene._out(t) - LearnNewsScene._back(t),
  );

  @override
  void dispose() {
    _offset.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => LearnPages(
    offset: _offset,
    children: [
      for (final news in widget.articles)
        NewsReaderScreen(
          key: ValueKey(news.key),
          news: news,
          showRelatedArticles: false,
        ),
    ],
  );
}
