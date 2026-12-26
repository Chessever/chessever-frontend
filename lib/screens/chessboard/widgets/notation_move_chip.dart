import 'package:chessever2/screens/chessboard/game_review/classification_style.dart';
import 'package:chessever2/screens/chessboard/notation/notation_token_builder.dart';
import 'package:chessever2/screens/chessboard/notation/notation_tree.dart';
import 'package:chessever2/screens/chessboard/utils/legible_ink.dart';
import 'package:chessever2/screens/chessboard/widgets/nag_display.dart';
import 'package:chessever2/services/lichess_move_annotations_service.dart';
import 'package:chessever2/theme/app_colors.dart';
import 'package:chessever2/utils/app_typography.dart';
import 'package:chessever2/utils/figurine_notation.dart';
import 'package:chessever2/utils/responsive_helper.dart';
import 'package:chessground/chessground.dart';
import 'package:flutter/material.dart';
import 'package:flutter_svg/flutter_svg.dart';

/// How the board names and draws a move annotation type.
extension LichessMoveAnnotationTypeX on LichessMoveAnnotationType {
  String get symbol {
    switch (this) {
      case LichessMoveAnnotationType.brilliant:
        return '!!';
      case LichessMoveAnnotationType.missedWin:
        return '??';
      case LichessMoveAnnotationType.goodMove:
        return '!';
      case LichessMoveAnnotationType.bestMove:
        return '!';
      case LichessMoveAnnotationType.forced:
        return '■';
      case LichessMoveAnnotationType.bookMove:
        return '';
      case LichessMoveAnnotationType.inaccuracy:
        return '?!';
      case LichessMoveAnnotationType.mistake:
        return '?';
      case LichessMoveAnnotationType.blunder:
        return '??';
    }
  }

  /// Both resolve through the shared palette in `classification_style.dart` so
  /// the board, the notation list and the Game Review recap stay in step.
  String get iconAssetPath => moveAnnotationIconAsset(this);

  Color get color => moveAnnotationColor(this);
}

/// Typography rung in the move-list ladder. Higher rungs (mainline) get
/// larger size, heavier weight, tighter tracking; deeper variations step
/// down each axis so the hierarchy is legible at a glance.
class NotationMoveLadder {
  const NotationMoveLadder({
    required this.sanSize,
    required this.sanWeight,
    required this.sanLetterSpacing,
    required this.numberSize,
    required this.numberAlpha,
  });

  final double sanSize;
  final FontWeight sanWeight;
  final double sanLetterSpacing;
  final double numberSize;
  final double numberAlpha;
}

/// Typography ladder per variation depth: the visual hierarchy that lets the
/// eye separate mainline from subline at a glance, in concert with the
/// guide-rail colors.
NotationMoveLadder notationMoveLadder(int depth, {required bool isMainline}) {
  if (isMainline || depth <= 0) {
    return NotationMoveLadder(
      sanSize: 13.sp,
      sanWeight: FontWeight.w700,
      sanLetterSpacing: -0.1,
      numberSize: 12.sp,
      numberAlpha: 0.55,
    );
  }
  if (depth == 1) {
    return NotationMoveLadder(
      sanSize: 12.5.sp,
      sanWeight: FontWeight.w600,
      sanLetterSpacing: -0.05,
      numberSize: 11.5.sp,
      numberAlpha: 0.45,
    );
  }
  if (depth == 2) {
    return NotationMoveLadder(
      sanSize: 12.sp,
      sanWeight: FontWeight.w500,
      sanLetterSpacing: 0.0,
      numberSize: 11.sp,
      numberAlpha: 0.40,
    );
  }
  return NotationMoveLadder(
    sanSize: 11.5.sp,
    sanWeight: FontWeight.w500,
    sanLetterSpacing: 0.0,
    numberSize: 10.5.sp,
    numberAlpha: 0.35,
  );
}

/// The ink of a move's SAN before any NAG or annotation tints it: mainline
/// near-full ink, variation moves fading by depth (a hair brighter once
/// played, [currentPly] being the ply on the board).
Color notationMoveInk(
  BuildContext context,
  NotationDisplayToken token,
  int currentPly,
) {
  final node = token.node;
  if (node == null) {
    return context.colors.textPrimary;
  }

  if (token.pointerId == null) {
    return context.colors.textPrimary;
  }

  final isPast = currentPly >= 0 && node.ply <= currentPly;
  if (node.isMainline || token.depth <= 0) {
    return context.textInk(0.95);
  }

  // Variation moves: white with alpha that decays by depth: readable
  // hierarchy without per-line tinting (the rail carries the depth color).
  final alpha = switch (token.depth) {
    1 => isPast ? 0.85 : 0.78,
    2 => isPast ? 0.70 : 0.62,
    _ => isPast ? 0.58 : 0.50,
  };
  return context.textInk(alpha);
}

/// The Lichess or report annotation of a mainline move token, keyed by its
/// mainline index (or its one-step pointer). Variation moves have none.
LichessMoveAnnotation? notationTokenLichessAnnotation(
  NotationDisplayToken token,
  Map<int, LichessMoveAnnotation> annotations,
) {
  final node = token.node;
  if (node == null || !node.isMainline) return null;
  final moveIndex = token.moveIndex;
  if (moveIndex != null) {
    final byMoveIndex = annotations[moveIndex];
    if (byMoveIndex != null) return byMoveIndex;
  }
  // Fallback: mainline pointer head is the zero-based mainline index used by
  // report attach maps (gameReportClassificationByMoveIndex).
  final pointer = token.pointer;
  if (pointer != null && pointer.length == 1) {
    return annotations[pointer[0].toInt()];
  }
  return null;
}

/// Side of a notation chip's classification badge, before `.sp` scaling.
const double kNotationBadgeSize = 17;

/// Gap between a move's text and its classification badge, before `.sp`.
const double kNotationBadgeGap = 4;

/// The box a chip keeps for its [NotationMoveChip.mark], before `.sp`.
const double kNotationMarkSize = 11;

/// One move of the board's notation, drawn as the board draws it: the move
/// number and SAN (figurines when [useFigurine] and [pieceAssets]), NAG
/// glyphs, a Lichess or report badge, the current-move plate when
/// [isCurrent], and the blinking unseen dot when [showUnseenDot].
///
/// Provider-free. The board resolves the inputs: [nags] is the merged list it
/// shows for the move (mergeMoveNags; empty in raw PGN), [userNags] the
/// reader's own ones, [lichessAnnotation] the move's annotation as the view
/// allows it ([notationTokenLichessAnnotation]). A demo of a plain game
/// passes `token.node?.move.nags ?? const []` and nothing else.
///
/// A [key] (a GlobalKey) on the chip finds the move on screen.
///
/// [reserveBadgeSlot] keeps the classification badge's box in the chip's
/// layout whether or not a badge is drawn in it, so a badge arriving, changing
/// or leaving never changes the chip's size or the wrapping of the notation
/// after it. A live game's report reaches its moves one write at a time; its
/// mainline chips reserve the slot ([kNotationBadgeSlotWidth]).
///
/// [reserveMarkSlot] does the same for [mark], a small glyph after the move:
/// the Repertoire's notation marks its saved positions there.
class NotationMoveChip extends StatelessWidget {
  const NotationMoveChip({
    super.key,
    required this.token,
    this.currentPly = -1,
    this.isCurrent = false,
    this.showUnseenDot = false,
    this.nags = const <int>[],
    this.userNags = const <int>[],
    this.lichessAnnotation,
    this.useFigurine = true,
    this.pieceAssets,
    this.reserveBadgeSlot = false,
    this.reserveMarkSlot = false,
    this.mark,
    this.onTap,
    this.onLongPress,
  });

  final NotationDisplayToken token;
  final int currentPly;
  final bool isCurrent;
  final bool showUnseenDot;
  final List<int> nags;
  final List<int> userNags;
  final LichessMoveAnnotation? lichessAnnotation;
  final bool useFigurine;
  final PieceAssets? pieceAssets;
  final bool reserveBadgeSlot;
  final bool reserveMarkSlot;
  final Widget? mark;
  final VoidCallback? onTap;
  final VoidCallback? onLongPress;

  @override
  Widget build(BuildContext context) {
    final rawAnnotation = lichessAnnotation;

    // A quality glyph that has a classification badge is drawn as that badge,
    // exactly as a report verdict is: a hand-applied `!!` and an analysed one
    // are the same claim about the move, so they must not read as two
    // different things in the same list.
    //
    // `nags` is already ordered reader-first (mergeMoveNags drops the PGN's
    // verdict when the reader applied their own), so this picks their glyph.
    // `$5` (!?) and `$7` (□) have no badge and stay text; see
    // [kQualityNagClassifications].
    final badgedQualityNag = firstBadgedQualityNag(nags);
    final qualityBadgeAnnotation = badgedQualityNag == null
        ? null
        : LichessMoveAnnotation(
            type: annotationTypeForQualityNag(badgedQualityNag)!,
            comment: '',
            useClassificationIcon: true,
          );

    // Resolve the remaining NAGs into displays. Quality NAGs are highlighted
    // on the move text itself; evaluation/observation NAGs render in their
    // muted slate and never tint the SAN.
    final displayNags = <NagDisplay>[];
    NagDisplay? firstQualityNag;
    final seen = <int>{};
    for (final nag in nags) {
      if (!seen.add(nag)) continue;
      // Already spoken for by the badge: printing it again would put `!!`
      // beside its own icon. ChessEver verdict codes are badge-only too.
      if (nag == badgedQualityNag || !nagShownAsText(nag)) continue;
      final d = getNagDisplay(nag);
      if (d != null) {
        displayNags.add(d);
        if (d.isQuality) firstQualityNag ??= d;
      }
    }

    // Only quality NAGs suppress inline Lichess classification symbols.
    final annotation = qualityNagsSuppressLichess(nags) ? null : rawAnnotation;

    // Report classification icons still show when the *PGN* baked quality
    // NAGs into the move (broadcast games). The reader's own Annotate quality
    // NAG is explicit intent and overrides the report badge so board and
    // notation stay in step. The reader's glyph already resolved to a badge
    // above, so the report badge steps aside for it.
    final classificationAnnotation =
        qualityBadgeAnnotation ??
        resolveClassificationBadgeAnnotation(
          rawAnnotation: rawAnnotation,
          userNags: userNags,
        );

    final depth = token.depth;
    final isMainline = token.node?.isMainline ?? (depth <= 0);
    final ladder = notationMoveLadder(depth, isMainline: isMainline);
    final baseColor = notationMoveInk(context, token, currentPly);
    // Palette hues are tuned on black; on paper they resolve to the same hue
    // darkened to AA (identity in dark).
    final qualityColor = firstQualityNag == null
        ? null
        : nagInk(context, firstQualityNag);
    final annotationColor = annotation == null
        ? null
        : moveAnnotationInk(context, annotation.type);
    // Report classification color must tint the SAN even when author NAGs
    // suppressed the inline-annotation path above.
    final classificationColor = classificationAnnotation == null
        ? null
        : moveAnnotationInk(context, classificationAnnotation.type);
    // Badge first: it is the verdict on the move, so it owns the SAN colour.
    // A leftover text glyph ($5/$7) only tints when nothing badged it.
    // The current move sits on its own plate. On paper that plate is a hair
    // darker than the page, so coloured SAN is re-inked against it.
    final isLight = context.isLightTheme;
    final currentPlate = context.colors.accentText.withValues(
      alpha: isLight ? 0.12 : 0.24,
    );
    final plateSolid = Color.alphaBlend(
      currentPlate,
      context.colors.background,
    );
    Color onPlate(Color ink) =>
        isCurrent && isLight ? legibleHueInkOn(ink, plateSolid) : ink;
    final color = onPlate(
      classificationColor ?? qualityColor ?? annotationColor ?? baseColor,
    );

    final textStyle = AppTypography.textXsMedium.copyWith(
      color: color,
      fontSize: ladder.sanSize,
      fontWeight: isCurrent ? FontWeight.w800 : ladder.sanWeight,
      letterSpacing: ladder.sanLetterSpacing,
      height: 1.2,
    );
    final numberStyle = AppTypography.textXsMedium.copyWith(
      color: context.textInk(ladder.numberAlpha),
      fontSize: ladder.numberSize,
      fontWeight: FontWeight.w500,
      fontFeatures: const [FontFeature.tabularFigures()],
      letterSpacing: 0.0,
      height: 1.2,
    );

    // Build move text spans - either with figurine pieces or plain text
    final List<InlineSpan> moveSpans;
    if (useFigurine && pieceAssets != null) {
      moveSpans = buildFigurineSpans(
        text: token.text,
        pieceAssets: pieceAssets!,
        style: textStyle,
        pieceSize: 14.sp, // Slightly larger than text for clarity
        numberStyle: numberStyle,
      );
    } else {
      // Derive move-number prefix directly from the formatted move text
      final String fullText = token.text;
      String prefix = '';
      String body = fullText;

      final prefixRegex = RegExp(r'^(\d+\.{1,3}\s+)(.*)$');
      final match = prefixRegex.firstMatch(fullText);
      if (match != null) {
        prefix = match.group(1)!;
        body = match.group(2)!;
      }

      moveSpans = [
        if (prefix.isNotEmpty) TextSpan(text: prefix, style: numberStyle),
        TextSpan(text: body, style: textStyle),
      ];
    }

    // Determine annotation presentation: inline symbol or badge
    final annotationPres = annotation != null
        ? resolveAnnotationPresentation(annotation.type)
        : null;

    // Evaluative annotations: append colored symbol inline after the SAN text
    if (annotationPres == AnnotationPresentation.inlineSymbol &&
        annotation?.useClassificationIcon != true) {
      moveSpans.add(
        TextSpan(
          text: annotation!.type.symbol,
          style: textStyle.copyWith(
            color: onPlate(moveAnnotationInk(context, annotation.type)),
            fontWeight: FontWeight.bold,
          ),
        ),
      );
    } else if (annotation == null && displayNags.isNotEmpty) {
      // Quality glyphs (!, ??, !?, ?!, ...): bold, color-coded, hugged to SAN.
      // Eval glyphs (±, ∞, ⩲, ⩱, +-, ...): separated by a hair-space and
      // rendered in muted slate so they don't compete with quality glyphs.
      // Order: quality first, then evaluation, then observation.
      final ordered = [...displayNags]
        ..sort((a, b) {
          int rank(NagDisplay d) => switch (d.category) {
            NagCategory.quality => 0,
            NagCategory.evaluation => 1,
            NagCategory.observation => 2,
          };
          return rank(a).compareTo(rank(b));
        });
      for (final d in ordered) {
        if (d.isQuality) {
          moveSpans.add(
            TextSpan(
              text: d.symbol,
              style: textStyle.copyWith(
                color: onPlate(nagInk(context, d)),
                fontWeight: FontWeight.w800,
                letterSpacing: -0.2,
              ),
            ),
          );
        } else {
          moveSpans.add(
            TextSpan(
              text: ' ${d.symbol}',
              style: textStyle.copyWith(
                color: onPlate(nagInk(context, d)),
                fontWeight: FontWeight.w500,
                fontSize: ladder.sanSize - 0.5,
                letterSpacing: 0.0,
              ),
            ),
          );
        }
      }
    }

    // bookMove: keep the floating badge (no inline symbol available).
    // The annotation SVGs paint their own coloured disc, so these render the
    // asset at badge size with no container fill or padding. The floating
    // badge and the classification badge are two presentations of the SAME
    // annotation, so a report verdict that presents as a badge (Book) must
    // not be drawn twice.
    final Widget? annotationBadge =
        annotationPres == AnnotationPresentation.badgeOnly &&
            annotation?.useClassificationIcon != true
        ? SizedBox(
            width: 14.sp,
            height: 14.sp,
            child: RepaintBoundary(
              child: SvgPicture.asset(
                annotation!.type.iconAssetPath,
                fit: BoxFit.contain,
              ),
            ),
          )
        : null;
    // One box for the badge, empty or not: with [reserveBadgeSlot] it is laid
    // out either way, so the chip is the same size before the report reaches
    // the move, after it, and when a later report changes or drops the class.
    final Widget? classificationBadge =
        classificationAnnotation != null || reserveBadgeSlot
        ? Container(
            key: const ValueKey<String>('notation-badge-slot'),
            width: kNotationBadgeSize.sp,
            height: kNotationBadgeSize.sp,
            margin: EdgeInsets.only(left: kNotationBadgeGap.sp),
            child: classificationAnnotation == null
                ? null
                : RepaintBoundary(
                    child: SvgPicture.asset(
                      classificationAnnotation.type.iconAssetPath,
                      fit: BoxFit.contain,
                    ),
                  ),
          )
        : null;

    return GestureDetector(
      onTap: onTap,
      onLongPress: onLongPress,
      child: Stack(
        clipBehavior: Clip.none,
        children: [
          Container(
            padding: EdgeInsets.fromLTRB(
              6.sp,
              2.sp,
              reserveMarkSlot ? 2.sp : 6.sp,
              2.sp,
            ),
            decoration: BoxDecoration(
              color: isCurrent ? currentPlate : Colors.transparent,
              borderRadius: BorderRadius.circular(4.sp),
              border: Border.all(
                // The brand's "now", as on the running clock.
                color: isCurrent
                    ? context.colors.accentText
                    : Colors.transparent,
                width: 1,
              ),
            ),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Text.rich(TextSpan(children: moveSpans)),
                if (classificationBadge != null) classificationBadge,
                if (reserveMarkSlot)
                  Container(
                    width: kNotationMarkSize.sp,
                    margin: EdgeInsets.only(left: 2.sp),
                    child: mark,
                  ),
              ],
            ),
          ),
          if (showUnseenDot)
            Positioned(
              top: -2.sp,
              right: -2.sp,
              child: NotationUnseenDot(size: 6.sp),
            ),
          if (annotationBadge != null)
            Positioned(top: -4.sp, right: 10.sp, child: annotationBadge),
        ],
      ),
    );
  }
}

/// A run of consecutive moves in the notation: chips wrapped onto lines.
class NotationMoveRun extends StatelessWidget {
  const NotationMoveRun({super.key, required this.children});

  final List<Widget> children;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: EdgeInsets.symmetric(vertical: 1.sp),
      child: Wrap(
        spacing: 4.sp,
        runSpacing: 3.sp,
        crossAxisAlignment: WrapCrossAlignment.center,
        children: children,
      ),
    );
  }
}

/// The notation's moves area inside its panel: [rows] (runs, variation and
/// comment blocks) inset 16 at the sides and top and 20 below, with an
/// optional [trailing] widget under them.
class NotationMovesBody extends StatelessWidget {
  const NotationMovesBody({super.key, required this.rows, this.trailing});

  final List<Widget> rows;
  final Widget? trailing;

  @override
  Widget build(BuildContext context) {
    return Container(
      alignment: Alignment.centerLeft,
      padding: EdgeInsets.fromLTRB(16.sp, 16.sp, 16.sp, 20.sp),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        mainAxisSize: MainAxisSize.min,
        children: [
          ExcludeSemantics(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              mainAxisSize: MainAxisSize.min,
              children: rows,
            ),
          ),
          if (trailing != null) trailing!,
        ],
      ),
    );
  }
}

/// The notation panel's recessed surface, rounded at the top.
class NotationPanelSurface extends StatelessWidget {
  const NotationPanelSurface({super.key, required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context) {
    return Container(
      decoration: BoxDecoration(
        color: context.colors.surfaceRecessed.withValues(alpha: 0.3),
        borderRadius: BorderRadius.only(
          topLeft: Radius.circular(12.sp),
          topRight: Radius.circular(12.sp),
        ),
      ),
      child: child,
    );
  }
}

/// The notation of a game's main line as the board's panel draws it, for a
/// game with no comments or variations to show (those blocks stay with the
/// board): every move and ellipsis token of [tree]'s main line in one
/// [NotationMoveRun] of [NotationMoveChip]s, in [NotationMovesBody], on
/// [NotationPanelSurface].
///
/// [currentPointerId] is the move on the board
/// (NotationPointer.encode of its pointer; `'0'` is the first move).
/// [moveKeys] puts a key on the chips whose pointer ids it names, so a demo
/// can find a move. [lichessAnnotations] are keyed by mainline index.
/// Provider-free and not scrollable: the caller sizes and clips it.
class NotationMainlinePanel extends StatelessWidget {
  const NotationMainlinePanel({
    super.key,
    required this.tree,
    this.currentPointerId,
    this.useFigurine = true,
    this.pieceAssets,
    this.lichessAnnotations = const <int, LichessMoveAnnotation>{},
    this.moveKeys = const <String, Key>{},
    this.trailing,
  });

  final NotationTree tree;
  final String? currentPointerId;
  final bool useFigurine;
  final PieceAssets? pieceAssets;
  final Map<int, LichessMoveAnnotation> lichessAnnotations;
  final Map<String, Key> moveKeys;
  final Widget? trailing;

  @override
  Widget build(BuildContext context) {
    final pointerMap = <String, NotationMoveNode>{};
    final tokens = buildNotationTokens(
      tree.mainline,
      depth: 0,
      startingPly: tree.startingPly,
      pointerMap: pointerMap,
      forcedOpenIds: const <String>{},
      variationComments: const <String, String>{},
      lichessAnnotations: lichessAnnotations,
      collapsedVariationIds: const <String>{},
      expandedVariationIds: const <String>{},
    );
    final currentPly = currentPointerId == null
        ? -1
        : (pointerMap[currentPointerId]?.ply ?? -1);
    final chips = <Widget>[
      for (final token in tokens)
        if (token.type == NotationTokenType.move ||
            token.type == NotationTokenType.ellipsis)
          NotationMoveChip(
            key: token.pointerId == null ? null : moveKeys[token.pointerId],
            token: token,
            currentPly: currentPly,
            isCurrent:
                token.pointerId != null && token.pointerId == currentPointerId,
            nags: token.node?.move.nags ?? const <int>[],
            lichessAnnotation: notationTokenLichessAnnotation(
              token,
              lichessAnnotations,
            ),
            useFigurine: useFigurine,
            pieceAssets: pieceAssets,
          ),
    ];
    return NotationPanelSurface(
      child: NotationMovesBody(
        rows: [if (chips.isNotEmpty) NotationMoveRun(children: chips)],
        trailing: trailing,
      ),
    );
  }
}

/// How many times an unseen-move mark blinks before it holds steady (each
/// count is one fade, in or out).
const int kUnseenMoveBlinks = 6;

/// The blinking red dot on the last move while moves are unseen. Steady
/// under reduced motion.
class NotationUnseenDot extends StatefulWidget {
  const NotationUnseenDot({super.key, this.size = 8.0});

  final double size;

  @override
  State<NotationUnseenDot> createState() => _NotationUnseenDotState();
}

class _NotationUnseenDotState extends State<NotationUnseenDot>
    with SingleTickerProviderStateMixin {
  late AnimationController _controller;
  late Animation<double> _animation;

  @override
  void initState() {
    super.initState();
    _controller = AnimationController(
      duration: const Duration(milliseconds: 800),
      vsync: this,
    );
    _animation = Tween<double>(
      begin: 0.3,
      end: 1.0,
    ).animate(CurvedAnimation(parent: _controller, curve: Curves.easeInOut));
  }

  bool _blinkStarted = false;
  bool _disposed = false;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    // Reduced motion keeps the dot steady.
    if (MediaQuery.disableAnimationsOf(context)) {
      _controller.value = 1;
    } else if (!_blinkStarted) {
      // A few blinks catch the eye, then it holds steady. Blinking for as
      // long as moves were unseen (most of a live game) drew a frame every
      // vsync, and with a video on screen each of those recomposites it.
      _blinkStarted = true;
      _controller
          .repeat(reverse: true, count: kUnseenMoveBlinks)
          .whenCompleteOrCancel(() {
            if (!_disposed) _controller.animateTo(1);
          });
    }
  }

  @override
  void dispose() {
    _disposed = true;
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    // The blink is a layer opacity: no frame of it rebuilds, lays out or
    // repaints anything. Rebuilt on every frame, the dot scheduled the page's
    // LayoutBuilder layout and repainted the page and the whole notation
    // (about 1,160 paints a frame) for as long as moves were unseen.
    return RepaintBoundary(
      child: FadeTransition(
        opacity: _animation,
        child: Container(
          width: widget.size,
          height: widget.size,
          decoration: BoxDecoration(
            color: context.isLightTheme ? context.colors.danger : Colors.red,
            shape: BoxShape.circle,
            boxShadow: context.isLightTheme
                ? null
                : [
                    BoxShadow(
                      color: Colors.red.withValues(alpha: 0.5),
                      blurRadius: 4,
                      spreadRadius: 1,
                    ),
                  ],
          ),
        ),
      ),
    );
  }
}
