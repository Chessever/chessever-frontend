// The match header's time-control scorecard, rendered with real fonts in
// every case the design has to hold, and the proofs it ships on:
//
// - the header is exactly as tall as it was before the scorecard redesign
//   (the 40.6.6 caption line, reproduced below as `_PreRedesignStrip`);
// - segment scores use the main score's colours, family, weight and
//   tabular figures, one type step smaller;
// - the strip uses two text sizes on one baseline;
// - a narrow phone wraps the segments into even columns, never squeezes.
//
// To save the PNGs:
//
//   flutter test --no-pub test/match_time_control_segments_preview_test.dart \
//     --dart-define=SEGMENTS_PREVIEW_DIR=/tmp/segments/out
//
// Without SEGMENTS_PREVIEW_DIR the scenes still run and assert; nothing is
// written.
import 'dart:io';
import 'dart:ui' as ui;

import 'package:chessever2/screens/tour_detail/games_tour/utils/knockout_match_detector.dart';
import 'package:chessever2/screens/tour_detail/games_tour/utils/match_time_controls.dart';
import 'package:chessever2/screens/tour_detail/games_tour/widgets/match_header_widget.dart';
import 'package:chessever2/screens/tour_detail/games_tour/widgets/match_time_control_segments_view.dart';
import 'package:chessever2/theme/app_colors.dart';
import 'package:chessever2/theme/app_theme.dart';
import 'package:chessever2/utils/app_typography.dart';
import 'package:chessever2/utils/match_time_control_segments.dart';
import 'package:chessever2/utils/responsive_helper.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';

import 'helpers/match_scorecard_scenes.dart';

const _outDir = String.fromEnvironment('SEGMENTS_PREVIEW_DIR');
const _capture = ValueKey('segments_capture');
const _preRedesign = ValueKey('pre-redesign-strip');

Future<void> _pumpScene(
  WidgetTester tester, {
  required bool light,
  required double width,
  required Widget Function(BuildContext context) body,
}) async {
  tester.view.devicePixelRatio = 1;
  tester.view.physicalSize = Size(width, 1200);
  addTearDown(tester.view.resetDevicePixelRatio);
  addTearDown(tester.view.resetPhysicalSize);
  final palette = light ? AppColors.light : AppColors.dark;
  await tester.pumpWidget(
    ProviderScope(
      child: MaterialApp(
        debugShowCheckedModeBanner: false,
        theme: light ? AppTheme.lightTheme : AppTheme.darkTheme,
        home: Builder(
          builder: (context) {
            ResponsiveHelper.init(context);
            return Scaffold(
              backgroundColor: palette.background,
              body: SingleChildScrollView(
                padding: const EdgeInsets.all(16),
                child: Center(
                  child: RepaintBoundary(
                    key: _capture,
                    child: Container(
                      width: width - 32,
                      color: palette.background,
                      child: Builder(builder: body),
                    ),
                  ),
                ),
              ),
            );
          },
        ),
      ),
    ),
  );
  await tester.pumpAndSettle();
  // Let the flag images decode so the proofs show them.
  await tester.runAsync(
    () => Future<void>.delayed(const Duration(milliseconds: 100)),
  );
  await tester.pumpAndSettle();
  expect(tester.takeException(), isNull);
}

Future<String?> _shot(WidgetTester tester, String name, bool light) async {
  if (_outDir.isEmpty) return null;
  final path = '$_outDir/${name}_${light ? 'light' : 'dark'}.png';
  await tester.runAsync(() async {
    final boundary = tester.renderObject<RenderRepaintBoundary>(
      find.byKey(_capture),
    );
    final image = await boundary.toImage(pixelRatio: 3);
    final bytes = await image.toByteData(format: ui.ImageByteFormat.png);
    image.dispose();
    await Directory(_outDir).create(recursive: true);
    await File(path).writeAsBytes(bytes!.buffer.asUint8List());
  });
  return path;
}

List<MatchTimeControlSegment> _segmentsOf(MatchHeaderModel match) {
  return matchPlayTimeControlSegments(
    chronology: match.games,
    anchorIsWhiteById: KnockoutMatchDetector.matchPlayAnchorIsWhiteByGameId(
      match.games,
    ),
    timeControlOf: (id) => pgnTimeControlTag(
      match.games.firstWhere((game) => game.gameId == id).pgn,
    ),
  );
}

/// The match header's segment line as it shipped in 40.6.6, before the
/// scorecard redesign (commit 84f5297fb): 10 pt caption text and 12 pt
/// icons in a [Wrap]. Its height is the height the header must keep.
class _PreRedesignStrip extends StatelessWidget {
  const _PreRedesignStrip({required this.segments, this.hideScores = false});

  final List<MatchTimeControlSegment> segments;
  final bool hideScores;

  @override
  Widget build(BuildContext context) {
    final style = AppTypography.textXsMedium.copyWith(
      fontSize: 10.sp,
      fontWeight: FontWeight.w600,
      letterSpacing: 0.2,
      color: context.textInk(0.45),
      fontFeatures: const [FontFeature.tabularFigures()],
    );
    return Wrap(
      crossAxisAlignment: WrapCrossAlignment.center,
      spacing: 12.w,
      runSpacing: 2.h,
      children: [
        for (final segment in segments)
          Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(matchTempoIcon(segment.tempo), size: 12.sp),
              SizedBox(width: 2.w),
              Text(segment.label, maxLines: 1, style: style),
              if (!hideScores && segment.finishedGames > 0) ...[
                SizedBox(width: 5.w),
                Text(matchSegmentScoreLabel(segment), style: style),
              ],
            ],
          ),
      ],
    );
  }
}

/// The header, and under it (outside the capture's header) the pre-redesign
/// line at the width the header gives its strip.
Widget _headerScene(
  BuildContext context,
  MatchHeaderModel match, {
  bool hideScores = false,
}) {
  return LayoutBuilder(
    builder: (context, constraints) {
      final stripWidth = constraints.maxWidth - 2 * 16.sp - 3.w - 12.w;
      return Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          MatchHeader(match: match, hideScores: hideScores),
          Offstage(
            child: Align(
              alignment: Alignment.topLeft,
              child: SizedBox(
                key: _preRedesign,
                width: stripWidth,
                child: _PreRedesignStrip(
                  segments: _segmentsOf(match),
                  hideScores: hideScores,
                ),
              ),
            ),
          ),
        ],
      );
    },
  );
}

/// Every text paragraph under [finder], with its global alphabetic baseline
/// and the style of each run of text in it.
List<({double baseline, List<TextStyle> styles})> _paragraphs(
  WidgetTester tester,
  Finder finder,
) {
  final out = <({double baseline, List<TextStyle> styles})>[];
  for (final element
      in find
          .descendant(of: finder, matching: find.byType(RichText))
          .evaluate()) {
    final paragraph = element.renderObject! as RenderParagraph;
    // Icon glyphs are text too; skip them, they are checked on their own.
    final widget = element.widget as RichText;
    if (widget.text.style?.fontFamily == 'MaterialIcons') continue;
    final baseline = paragraph
        .localToGlobal(
          Offset(
            0,
            paragraph.getDryBaseline(
                  paragraph.constraints,
                  TextBaseline.alphabetic,
                ) ??
                0,
          ),
        )
        .dy;
    final styles = <TextStyle>[];
    void visit(InlineSpan span, TextStyle inherited) {
      final style = inherited.merge(span.style);
      if (span is TextSpan) {
        if ((span.text ?? '').isNotEmpty) styles.add(style);
        for (final child in span.children ?? const <InlineSpan>[]) {
          visit(child, style);
        }
      }
    }

    visit(widget.text, const TextStyle());
    out.add((baseline: baseline, styles: styles));
  }
  return out;
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUpAll(loadScorecardFonts);
  setUp(resetMatchTimeControlCacheForTesting);

  final scenes = <String, (MatchHeaderModel Function(), bool)>{
    'two_segments': (twoSegmentMatch, false),
    'three_segments': (threeSegmentMatch, false),
    'long_scores': (longScoreMatch, false),
    'long_scores_three': (() => longScoreMatch(threeSegments: true), false),
    'live_segment': (liveSegmentMatch, false),
    'no_spoilers': (threeSegmentMatch, true),
    'one_clock': (oneClockMatch, false),
  };

  for (final light in [false, true]) {
    final theme = light ? 'light' : 'dark';
    for (final width in [375.0, 900.0]) {
      final label = width == 375.0 ? 'phone' : 'wide';
      for (final MapEntry(key: name, value: (build, hideScores))
          in scenes.entries) {
        testWidgets('header scene $name, $theme, $label', (tester) async {
          final match = build();
          await _pumpScene(
            tester,
            light: light,
            width: width,
            body: (context) =>
                _headerScene(context, match, hideScores: hideScores),
          );
          await _shot(tester, 'match_header_${name}_$label', light);

          final header = find.byType(MatchHeader);
          final strip = find.byType(MatchSegmentStrip);
          final headerHeight = tester.getSize(header).height;

          if (name == 'one_clock') {
            expect(strip, findsNothing);
            expect(find.byType(MatchSegmentDivider), findsNothing);
            return;
          }
          expect(strip, findsOneWidget);
          final lineHeight = matchSegmentStripHeight(tester.element(strip));

          // The pre-redesign height: the same header at one clock, plus
          // the 8 pt gap and the 40.6.6 segment line at this width.
          final preStripHeight = tester
              .getSize(find.byKey(_preRedesign, skipOffstage: false))
              .height;
          resetMatchTimeControlCacheForTesting();
          final baseline = oneClockMatch();
          await _pumpScene(
            tester,
            light: light,
            width: width,
            body: (context) =>
                _headerScene(context, baseline, hideScores: hideScores),
          );
          final oneClockHeight = tester.getSize(header).height;
          final preRedesignHeight =
              oneClockHeight + ResponsiveHelper.height(8) + preStripHeight;
          final wraps = name == 'long_scores_three' && width == 375.0;
          if (!wraps) {
            expect(
              headerHeight,
              closeTo(preRedesignHeight, 0.01),
              reason: 'the header keeps its pre-redesign height',
            );
          } else {
            // Three 24-game segments do not fit a 375 pt phone at the new
            // sizes: they wrap into even columns, one extra line.
            expect(
              headerHeight,
              closeTo(
                preRedesignHeight + ResponsiveHelper.height(4) + lineHeight,
                0.01,
              ),
            );
          }
        });
      }
    }

    testWidgets('scorecard typography and colours, $theme', (tester) async {
      final match = twoSegmentMatch();
      late BuildContext context;
      await _pumpScene(
        tester,
        light: light,
        width: 375,
        body: (ctx) {
          context = ctx;
          return _headerScene(ctx, match);
        },
      );
      final colors = context.colors;
      final strip = find.byType(MatchSegmentStrip);

      // Main score: 4.5 trails (danger), 9.5 leads (accentText).
      final mainScores = [
        for (final text in ['4.5', '9.5'])
          tester
              .widget<Text>(
                find.descendant(
                  of: find.byType(MatchHeader),
                  matching: find.text(text),
                ),
              )
              .style!,
      ];
      expect(mainScores[0].color, colors.danger);
      expect(mainScores[1].color, colors.accentText);

      final paragraphs = _paragraphs(tester, strip);
      // Per cell: label paragraph, then score paragraph.
      expect(paragraphs, hasLength(4));
      final labels = [paragraphs[0], paragraphs[2]];
      final scores = [paragraphs[1], paragraphs[3]];

      // One baseline across the whole strip.
      for (final paragraph in paragraphs.skip(1)) {
        expect(paragraph.baseline, closeTo(paragraphs.first.baseline, 0.01));
      }

      // Two sizes in the strip: the label step and the score step.
      final sizes = {
        for (final paragraph in paragraphs)
          for (final style in paragraph.styles) style.fontSize,
      };
      expect(sizes, {
        AppTypography.textXxsMedium.fontSize,
        AppTypography.textXsBold.fontSize,
      });

      // Segment score: main score's family, weight and figures, one step
      // smaller.
      final mainStyle = matchScoreTextStyle();
      for (final score in scores) {
        expect(score.styles, hasLength(3));
        for (final style in score.styles) {
          expect(style.fontFamily, mainStyle.fontFamily);
          expect(style.fontSize, AppTypography.textXsBold.fontSize);
          expect(style.fontSize, lessThan(mainStyle.fontSize!));
          expect(style.fontFeatures!.map((f) => f.feature), contains('tnum'));
        }
        expect(score.styles[0].fontWeight, mainStyle.fontWeight);
        expect(score.styles[2].fontWeight, mainStyle.fontWeight);
        // Side colours exactly as the main score: player 1 trails both
        // segments (2–5, 2.5–4.5), so red then the neutral dash then cyan.
        expect(score.styles[0].color, mainScores[0].color);
        expect(score.styles[1].color, colors.textSecondary);
        expect(score.styles[2].color, mainScores[1].color);
      }
      expect(mainStyle.fontFeatures!.map((f) => f.feature), contains('tnum'));

      // Label: one secondary style, its icon at the label's size and ink.
      for (final label in labels) {
        expect(label.styles, hasLength(1));
        expect(
          label.styles.single.fontSize,
          AppTypography.textXxsMedium.fontSize,
        );
        expect(label.styles.single.fontWeight, FontWeight.w500);
        expect(label.styles.single.color, colors.textSecondary);
      }
      for (final icon in tester.widgetList<Icon>(
        find.descendant(of: strip, matching: find.byType(Icon)),
      )) {
        expect(icon.size, AppTypography.textXxsMedium.fontSize);
        expect(icon.color, colors.textSecondary);
      }
      expect(
        wcagContrast(colors.textSecondary, colors.surface),
        greaterThanOrEqualTo(4.5),
      );

      // No container: nothing paints behind a finished match's segments.
      expect(
        find.descendant(
          of: strip,
          matching: find.byWidgetPredicate(
            (widget) =>
                widget is DecoratedBox &&
                widget.decoration is BoxDecoration &&
                (widget.decoration as BoxDecoration).color != null,
          ),
        ),
        findsNothing,
      );
    });

    testWidgets('a level segment stays neutral on both sides, $theme', (
      tester,
    ) async {
      final match = sceneMatch([
        (clock: '300+1', results: '10'),
        (clock: '180+1', results: '11'),
      ]);
      late BuildContext context;
      await _pumpScene(
        tester,
        light: light,
        width: 375,
        body: (ctx) {
          context = ctx;
          return _headerScene(ctx, match);
        },
      );
      final scores = _paragraphs(tester, find.byType(MatchSegmentStrip));
      final level = scores[1].styles;
      expect(level[0].color, context.colors.textPrimary);
      expect(level[2].color, context.colors.textPrimary);
      final ahead = scores[3].styles;
      expect(ahead[0].color, context.colors.accentText);
      expect(ahead[2].color, context.colors.danger);
    });

    testWidgets('the live segment carries the only tonal fill, $theme', (
      tester,
    ) async {
      await _pumpScene(
        tester,
        light: light,
        width: 375,
        body: (context) => _headerScene(context, liveSegmentMatch()),
      );
      Iterable<BoxDecoration> fills(String clock) => tester
          .widgetList<DecoratedBox>(
            find.descendant(
              of: find.byKey(ValueKey('match-segment-cell-$clock')),
              matching: find.byType(DecoratedBox),
            ),
          )
          .map((box) => box.decoration)
          .whereType<BoxDecoration>()
          .where((decoration) => decoration.color != null);
      expect(fills('300+1'), isEmpty);
      expect(fills('180+1'), isEmpty);
      expect(fills('60+1'), hasLength(1));
    });

    testWidgets('a narrow phone wraps evenly instead of squeezing, $theme', (
      tester,
    ) async {
      await _pumpScene(
        tester,
        light: light,
        width: 375,
        body: (context) =>
            _headerScene(context, longScoreMatch(threeSegments: true)),
      );
      final rects = [
        for (final clock in ['300+1', '180+1', '60+1'])
          tester.getRect(find.byKey(ValueKey('match-segment-cell-$clock'))),
      ];
      // Two even columns: 5+1 and 3+1, then 1+1 under 5+1.
      expect(rects[1].top, closeTo(rects[0].top, 0.01));
      expect(rects[2].left, closeTo(rects[0].left, 0.01));
      expect(rects[2].top, greaterThan(rects[0].bottom));
      for (final rect in rects) {
        expect(rect.width, closeTo(rects.first.width, 0.01));
        expect(
          rect.height,
          closeTo(
            matchSegmentStripHeight(
              tester.element(find.byType(MatchSegmentStrip)),
            ),
            0.01,
          ),
        );
      }
      // Nothing scales down: every score keeps its size.
      expect(find.byType(FittedBox), findsNothing);
    });

    for (final width in [375.0, 900.0]) {
      final label = width == 375.0 ? 'phone' : 'wide';
      testWidgets('game-list dividers, $theme, $label', (tester) async {
        final match = threeSegmentMatch();
        final segments = _segmentsOf(match);
        await _pumpScene(
          tester,
          light: light,
          width: width,
          body: (context) => Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              MatchHeader(match: match),
              const SizedBox(height: 8),
              for (final segment in segments.reversed) ...[
                MatchSegmentDivider(segment: segment),
                const _FakeGameCard(),
                const SizedBox(height: 8),
              ],
              MatchSegmentDivider(segment: segments.first, hideScore: true),
            ],
          ),
        );
        await _shot(tester, 'match_dividers_$label', light);
        final divider = find.byType(MatchSegmentDivider).first;
        final paragraphs = _paragraphs(tester, divider);
        expect(paragraphs, hasLength(2));
        expect(paragraphs[1].baseline, closeTo(paragraphs[0].baseline, 0.01));
        expect(
          paragraphs[0].styles.single.fontSize,
          AppTypography.textXxsMedium.fontSize,
        );
        expect(
          paragraphs[1].styles.first.fontSize,
          AppTypography.textXsBold.fontSize,
        );
      });
    }
  }
}

class _FakeGameCard extends StatelessWidget {
  const _FakeGameCard();

  @override
  Widget build(BuildContext context) {
    return Container(
      height: 48,
      decoration: BoxDecoration(
        color: context.colors.surface,
        borderRadius: BorderRadius.circular(10.br),
      ),
      padding: const EdgeInsets.symmetric(horizontal: 14),
      alignment: Alignment.centerLeft,
      child: Text(
        'Game card',
        style: TextStyle(color: context.colors.textSecondary, fontSize: 13),
      ),
    );
  }
}
