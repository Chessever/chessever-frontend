import 'dart:math' as math;

import 'package:chessever2/theme/app_colors.dart';
import 'package:chessever2/utils/adaptive_window.dart';
import 'package:chessever2/utils/responsive_helper.dart';
import 'package:chessever2/widgets/paywall/premium_showcase.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';

/// A step set in a scene, dark in both themes: its words rest on the bottom
/// edge in portrait and sit beside [picture] in wide landscape, so the one
/// never covers or hides the other.
class OnboardingSceneStep extends StatelessWidget {
  const OnboardingSceneStep({
    super.key,
    required this.art,
    required this.picture,
    required this.topPadding,
    required this.bottomPadding,
    required this.children,
    this.sides = 24,
    this.topReserve = 34,
    this.pictureTopReserve,
    this.minPictureHeight = 0,
  });

  /// Wide landscape viewport where picture and copy read side-by-side instead
  /// of squeezing vertically into a short ribbon.
  static bool isSideBySide(Size size) =>
      size.width >= 520 && size.width > size.height * 1.05;

  /// Compact vertical viewport (iPhone Duo folded, iPhone SE, budget phones,
  /// or phone landscape) where tighter copy rhythm keeps the visual framed.
  static bool isCompactHeight(Size size) => size.height < 740;

  final PremiumArt art;

  /// Draws into the room it is given, which can be next to nothing on a small
  /// phone or with large text.
  final Widget Function(BuildContext context, Size room) picture;
  final double topPadding;
  final double bottomPadding;
  final double sides;

  /// Space reserved above the stacked layout (or the right column in
  /// side-by-side mode) for persistent chrome such as the progress bar or
  /// close button.
  final double topReserve;

  /// Optional override for the left picture pane's top reserve in side-by-side
  /// mode. Defaults to [topReserve].
  final double? pictureTopReserve;

  /// Minimum height granted to [picture] in stacked portrait mode so the scene
  /// visual stays visible when scrolling on short windows or large text scales.
  final double minPictureHeight;

  final List<Widget> children;

  @override
  Widget build(BuildContext context) => AnnotatedRegion<SystemUiOverlayStyle>(
    value: SystemUiOverlayStyle.light,
    child: LayoutBuilder(
      builder: (context, box) {
        final viewport = box.biggest;
        final sideBySide = isSideBySide(viewport);
        final compact = isCompactHeight(viewport);

        return Stack(
          children: [
            Positioned.fill(
              child: WindowSceneFill(child: OnboardingSceneArt(art)),
            ),
            if (sideBySide)
              Positioned.fill(
                child: IgnorePointer(
                  child: DecoratedBox(
                    decoration: BoxDecoration(
                      gradient: LinearGradient(
                        begin: Alignment.centerLeft,
                        end: Alignment.centerRight,
                        stops: const [0.0, 0.36, 0.54, 1.0],
                        colors: [
                          art.tint.withValues(alpha: 0.0),
                          art.tint.withValues(alpha: 0.18),
                          art.tint.withValues(alpha: 0.68),
                          art.tint.withValues(alpha: 0.86),
                        ],
                      ),
                    ),
                  ),
                ),
              ),
            Positioned.fill(
              child: sideBySide
                  ? _buildSideBySide(context, viewport)
                  : _buildStacked(box.maxHeight, compact),
            ),
          ],
        );
      },
    ),
  );

  Widget _buildStacked(double maxHeight, bool compact) => SingleChildScrollView(
    child: PictureOverWords(
      height: maxHeight,
      top: topPadding + topReserve,
      minPictureHeight: minPictureHeight,
      children: [
        LayoutBuilder(
          builder: (context, room) => picture(context, room.biggest),
        ),
        Center(
          heightFactor: 1,
          child: ConstrainedBox(
            constraints: BoxConstraints(
              maxWidth: ResponsiveHelper.isTablet ? 500 : double.infinity,
            ),
            child: Padding(
              padding: EdgeInsets.fromLTRB(
                sides,
                compact ? 6 : 10,
                sides,
                bottomPadding,
              ),
              child: Column(children: children),
            ),
          ),
        ),
      ],
    ),
  );

  Widget _buildSideBySide(BuildContext context, Size viewport) {
    final leftReserve = pictureTopReserve ?? topReserve;
    final picturePane = Padding(
      padding: EdgeInsets.fromLTRB(sides, topPadding + leftReserve, 8, bottomPadding),
      child: LayoutBuilder(
        builder: (context, room) => picture(context, room.biggest),
      ),
    );
    final wordsPane = LayoutBuilder(
      builder: (context, pane) => SingleChildScrollView(
        padding: EdgeInsets.fromLTRB(8, topPadding + topReserve, sides, bottomPadding),
        child: ConstrainedBox(
          constraints: BoxConstraints(
            minHeight: math.max(
              0.0,
              pane.maxHeight - topPadding - topReserve - bottomPadding,
            ),
          ),
          child: Center(
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 460),
              child: Column(mainAxisSize: MainAxisSize.min, children: children),
            ),
          ),
        ),
      ),
    );

    final fold = AdaptiveWindow.verticalFoldOf(context);
    final leading = fold?.leadingExtentFrom(0);
    final trailing = fold?.trailingStart;
    if (fold != null &&
        leading != null &&
        trailing != null &&
        leading >= 220 &&
        viewport.width - trailing >= 240) {
      return Row(
        children: [
          SizedBox(width: leading, child: picturePane),
          SizedBox(width: trailing - leading),
          Expanded(child: wordsPane),
        ],
      );
    }

    return Center(
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 1060),
        child: Row(
          children: [
            Expanded(flex: 10, child: picturePane),
            const SizedBox(width: 16),
            Expanded(flex: 11, child: wordsPane),
          ],
        ),
      ),
    );
  }
}

/// A scene step's art, also painted behind the window's side columns.
class OnboardingSceneArt extends StatelessWidget {
  const OnboardingSceneArt(this.art, {super.key});

  final PremiumArt art;

  @override
  Widget build(BuildContext context) =>
      PremiumArtBackdrop(art, fadeFrom: .3, fadeTo: .56);
}

/// Two children: the words, as high as they like and at the end of [height],
/// and before them the picture in the room that is left under [top]. Higher
/// than [height] when the words (or [minPictureHeight]) need it.
class PictureOverWords extends MultiChildRenderObjectWidget {
  const PictureOverWords({
    super.key,
    required this.height,
    required this.top,
    this.minPictureHeight = 0,
    required super.children,
  });

  final double height;
  final double top;
  final double minPictureHeight;

  @override
  RenderObject createRenderObject(BuildContext context) =>
      _RenderPictureOverWords(height, top, minPictureHeight);

  @override
  void updateRenderObject(
    BuildContext context,
    _RenderPictureOverWords renderObject,
  ) => renderObject.update(height, top, minPictureHeight);
}

class _RenderPictureOverWords extends RenderBox
    with
        ContainerRenderObjectMixin<RenderBox, MultiChildLayoutParentData>,
        RenderBoxContainerDefaultsMixin<RenderBox, MultiChildLayoutParentData> {
  _RenderPictureOverWords(this._height, this._top, this._minPictureHeight);

  double _height;
  double _top;
  double _minPictureHeight;

  void update(double height, double top, double minPictureHeight) {
    if (height == _height &&
        top == _top &&
        minPictureHeight == _minPictureHeight) {
      return;
    }
    _height = height;
    _top = top;
    _minPictureHeight = minPictureHeight;
    markNeedsLayout();
  }

  @override
  void setupParentData(RenderBox child) {
    if (child.parentData is! MultiChildLayoutParentData) {
      child.parentData = MultiChildLayoutParentData();
    }
  }

  @override
  void performLayout() {
    final width = constraints.maxWidth;
    final picture = firstChild!;
    final words = lastChild!;
    words.layout(BoxConstraints.tightFor(width: width), parentUsesSize: true);
    final room = math.max(_minPictureHeight, _height - _top - words.size.height);
    picture.layout(BoxConstraints.tight(Size(width, room)));
    (picture.parentData! as MultiChildLayoutParentData).offset = Offset(
      0,
      _top,
    );
    (words.parentData! as MultiChildLayoutParentData).offset = Offset(
      0,
      _top + room,
    );
    size = constraints.constrain(Size(width, _top + room + words.size.height));
  }

  @override
  bool hitTestChildren(BoxHitTestResult result, {required Offset position}) =>
      defaultHitTestChildren(result, position: position);

  @override
  void paint(PaintingContext context, Offset offset) =>
      defaultPaint(context, offset);
}

/// The dark card in which a scene shows the app's own things: a board, a
/// player.
class SceneCard extends StatelessWidget {
  const SceneCard({super.key, this.padding, required this.child});

  final EdgeInsets? padding;
  final Widget child;

  @override
  Widget build(BuildContext context) => Container(
    padding: padding,
    clipBehavior: Clip.antiAlias,
    decoration: BoxDecoration(
      color: AppColors.dark.background,
      borderRadius: BorderRadius.circular(16),
      boxShadow: const [
        BoxShadow(
          color: Color(0x80000000),
          blurRadius: 30,
          offset: Offset(0, 14),
        ),
      ],
    ),
    child: child,
  );
}

/// The sentence under a scene's heading.
class SceneSentence extends StatelessWidget {
  const SceneSentence(this.text, {super.key});

  final String text;

  @override
  Widget build(BuildContext context) => ConstrainedBox(
    constraints: const BoxConstraints(maxWidth: 320),
    child: Text(
      text,
      textAlign: TextAlign.center,
      style: PremiumInk.text(
        16.5,
        height: 1.44,
        color: const Color(0xFFE3EEF4),
      ),
    ),
  );
}
