import 'dart:async';
import 'dart:math' as math;

import 'package:chessever2/repository/gamebase/collections/collections_models.dart';
import 'package:chessever2/services/review_prompt_service.dart';
import 'package:chessever2/theme/app_colors.dart';
import 'package:chessever2/theme/app_theme.dart';
import 'package:chessever2/utils/haptic_feedback_service.dart';
import 'package:chessever2/widgets/glass_dialog_route.dart';
import 'package:chessever2/widgets/paywall/collection_purchase/collection_purchase_choice.dart'
    show CollectionPurchaseCoverMark;
import 'package:chessever2/widgets/paywall/rewarded_premium/choice_plate.dart';
import 'package:chessever2/widgets/paywall/rewarded_premium/premium_marks.dart';
import 'package:flutter/material.dart';
import 'package:motor/motor.dart';

/// "It's yours." (design §7.3): the moment a bought collection is set into
/// the reader's library. The real cover settles in on a spring while the
/// ChessEver mark's four corner squares close onto its corners like photo
/// mounts. Everything is on screen from the first frame (only places
/// move), still under reduced motion, never dismissed by itself, and its one
/// action resumes what the reader was opening.
///
/// Completes once the reader takes the action.
Future<void> showCollectionCelebration(
  BuildContext context, {
  required Collection collection,
  required Widget cover,
  bool reviewPrompt = true,
}) async {
  unawaited(HapticFeedbackService.success());
  await showGlassDialog<void>(
    context: context,
    barrierDismissible: false,
    useSafeArea: false,
    scaleIn: false,
    // The stage's own scrim springs in from nothing, which leaves the white
    // type on a light page for its first frames. The celebration draws its
    // own instead (_CelebrationScrim), dark enough to read from frame 0.
    scrim: Colors.transparent,
    builder: (_) => Theme(
      // Always a dark stage: in light its ink would be ink on black.
      data: AppTheme.darkTheme,
      child: _CelebrationScrim(
        child: CollectionCelebration(collection: collection, cover: cover),
      ),
    ),
  );
  if (reviewPrompt && context.mounted) {
    try {
      unawaited(
        ReviewPromptService.instance.maybePrompt(
          context: context,
          trigger: ReviewPromptTrigger.premium,
          skipSurveyForHighRating: true,
        ),
      );
    } catch (_) {
      // A review prompt never stands between the reader and the book.
    }
  }
}

/// The celebration's black, at rest from its first frame: the secondary
/// line needs all of it to read over the lightest page, so it never springs
/// in from clear (a fade would leave the type unreadable for its first
/// frames). The cover and its mounts carry the motion.
class _CelebrationScrim extends StatelessWidget {
  const _CelebrationScrim({required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context) => ColoredBox(
    key: const ValueKey('collection_celebration_scrim'),
    color: Colors.black.withValues(alpha: 0.85),
    child: child,
  );
}

@visibleForTesting
class CollectionCelebration extends StatelessWidget {
  const CollectionCelebration({
    super.key,
    required this.collection,
    required this.cover,
  });

  final Collection collection;
  final Widget cover;

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final size = MediaQuery.sizeOf(context);
    // About 180 pt tall, less on a short screen so the copy and the action
    // always fit under it.
    final coverHeight = math.min(180.0, size.height * 0.32);
    return Material(
      type: MaterialType.transparency,
      child: SafeArea(
        child: Center(
          child: SingleChildScrollView(
            padding: const EdgeInsets.symmetric(horizontal: 28, vertical: 24),
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 340),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  _MountedCover(
                    cover: cover,
                    kind: collection.kind,
                    height: coverHeight,
                  ),
                  const SizedBox(height: 32),
                  Semantics(
                    header: true,
                    namesRoute: true,
                    child: Text(
                      "It's yours.",
                      textAlign: TextAlign.center,
                      style: premiumPopupType(
                        28,
                        1.2,
                        FontWeight.w700,
                        colors.textPrimary,
                      ),
                    ),
                  ),
                  const SizedBox(height: 8),
                  Text(
                    collection.title,
                    textAlign: TextAlign.center,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: premiumPopupType(
                      17,
                      1.3,
                      FontWeight.w600,
                      colors.textPrimary,
                    ),
                  ),
                  const SizedBox(height: 6),
                  Text(
                    'On your phone, desktop and the web.',
                    textAlign: TextAlign.center,
                    style: premiumPopupType(
                      15,
                      1.4,
                      FontWeight.w400,
                      colors.textSecondary,
                    ),
                  ),
                  const SizedBox(height: 28),
                  ChoicePlate(
                    label: 'Open the collection',
                    glyph: ChoiceGlyph.mount,
                    tone: ChoicePlateTone.upgrade(context.colors),
                    onTap: () => Navigator.of(context).pop(),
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

/// The cover and its four mounts. One spring carries both from 1 (the
/// cover 16 pt low and turned -2 degrees, the squares a few points out along
/// their diagonals) to 0, at rest: the cover settles as the mounts close on
/// it, and the bouncy spring gives each a little give on landing.
class _MountedCover extends StatelessWidget {
  const _MountedCover({
    required this.cover,
    required this.kind,
    required this.height,
  });

  final Widget cover;
  final CollectionKind kind;
  final double height;

  /// A mount's side, and how far it reaches past the cover's corner at rest.
  static const double _mount = 18;
  static const double _overhang = 6;

  /// How far out each mount starts along its diagonal.
  static const double _open = 14;

  @override
  Widget build(BuildContext context) {
    final still = MediaQuery.disableAnimationsOf(context);
    final width = height * CollectionPurchaseCoverMark.aspectOf(kind);
    final frame = Size(width + 2 * _overhang, height + 2 * _overhang);
    return SingleMotionBuilder(
      key: const ValueKey('collection_celebration_cover'),
      motion: kMarkAssembleMotion,
      value: 0.0,
      from: still ? null : 1.0,
      active: !still,
      builder: (context, t, child) {
        final spread = t * _open;
        Widget mount(Alignment corner) => Positioned(
          left: corner.x < 0 ? -spread : null,
          right: corner.x > 0 ? -spread : null,
          top: corner.y < 0 ? -spread : null,
          bottom: corner.y > 0 ? -spread : null,
          child: const _Mount(size: _mount),
        );
        return SizedBox.fromSize(
          size: frame,
          child: Stack(
            clipBehavior: Clip.none,
            children: [
              Positioned(
                left: _overhang,
                top: _overhang,
                width: width,
                height: height,
                child: Transform.translate(
                  offset: Offset(0, 16 * t),
                  child: Transform.rotate(
                    angle: -2 * math.pi / 180 * t,
                    child: child,
                  ),
                ),
              ),
              mount(Alignment.topLeft),
              mount(Alignment.topRight),
              mount(Alignment.bottomLeft),
              mount(Alignment.bottomRight),
            ],
          ),
        );
      },
      child: DecoratedBox(
        // One tight shadow cast down from above, no bloom.
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(6),
          boxShadow: [
            BoxShadow(
              color: Colors.black.withValues(alpha: 0.6),
              blurRadius: 6,
              offset: const Offset(0, 4),
            ),
          ],
        ),
        child: ClipRRect(
          borderRadius: BorderRadius.circular(6),
          child: ExcludeSemantics(child: cover),
        ),
      ),
    );
  }
}

/// One of the mark's corner squares in its cyan, rounded as the mark's are.
class _Mount extends StatelessWidget {
  const _Mount({required this.size});

  final double size;

  @override
  Widget build(BuildContext context) => SizedBox.square(
    dimension: size,
    child: DecoratedBox(
      decoration: BoxDecoration(
        color: kMarkCyan,
        borderRadius: BorderRadius.circular(size * 0.12),
      ),
    ),
  );
}
