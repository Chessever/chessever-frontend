import 'dart:ui' as ui;

import 'package:chessever2/theme/app_colors.dart';
import 'package:chessever2/utils/device_graphics_tier.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';

/// The frosted material floating controls are cut from: what is under them
/// shows through, blurred, behind a thin plate of the page's own tone.
///
/// It is quiet on purpose. The plate is the page colour at partial strength
/// (smoky in dark, frosted white on paper), the edge is the plate's own lit
/// rim (a hair brighter at the top, where light would catch it) rather than
/// a drawn outline, and the only shadow is a tight one-light contact shadow.
/// No glow, no tinted bloom: the control should feel like part of the page,
/// not a sticker on it.
@immutable
class GlassStyle {
  const GlassStyle({
    required this.plate,
    required this.rimTop,
    required this.rimBottom,
    required this.shadow,
    required this.ink,
    this.liftColor = const Color(0xFFFFFFFF),
  });

  /// The tint over the blurred backdrop.
  final Color plate;

  /// The rim, lit from above and fading toward the bottom.
  final Color rimTop;
  final Color rimBottom;

  /// One light: tight, short, low.
  final List<BoxShadow> shadow;

  /// Glyphs and text on the glass.
  final Color ink;

  /// What a press brightens the plate toward.
  final Color liftColor;

  /// How far the backdrop is blurred, in logical pixels of sigma.
  static const double blurSigma = 14;

  /// Effective blur sigma scaled for the device's graphics tier so budget
  /// Android hardware skips live backdrop blurs altogether.
  static double get effectiveBlurSigma => switch (DeviceGraphicsTier.current) {
    DeviceGraphicsTier.low => 0.0,
    DeviceGraphicsTier.mid => 8.0,
    DeviceGraphicsTier.high => blurSigma,
  };

  static GlassStyle of(BuildContext context) {
    final colors = context.colors;
    final isLow = DeviceGraphicsTier.isLow;
    if (context.isLightTheme) {
      return GlassStyle(
        plate: Colors.white.withValues(alpha: isLow ? 0.90 : 0.62),
        rimTop: Colors.white.withValues(alpha: 0.9),
        rimBottom: colors.textPrimary.withValues(alpha: 0.08),
        // Short and soft enough that no crescent of a second disc shows
        // under the glass on paper.
        shadow: [
          BoxShadow(
            color: colors.textPrimary.withValues(alpha: 0.07),
            blurRadius: 4,
            offset: const Offset(0, 1),
          ),
        ],
        ink: colors.textPrimary.withValues(alpha: 0.86),
      );
    }
    return GlassStyle(
      plate: Color.lerp(
        colors.background,
        colors.surface,
        0.5,
      )!.withValues(alpha: isLow ? 0.90 : 0.58),
      rimTop: Colors.white.withValues(alpha: 0.16),
      rimBottom: Colors.white.withValues(alpha: 0.04),
      shadow: const [
        BoxShadow(
          color: Color(0x40000000),
          blurRadius: 6,
          offset: Offset(0, 2),
        ),
      ],
      ink: colors.textPrimary.withValues(alpha: 0.88),
      liftColor: Colors.white.withValues(alpha: 0.9),
    );
  }
}

/// One [GlassStyle] resolved for a moment: the plate with its tint and press
/// folded in, everything scaled by a fade, and an optional solid fill laid
/// over the plate. [GlassSurface] draws it in its own box ([RenderGlass]),
/// [GlassPainter] in any shape; both go through [GlassLook.resolve], so the
/// two can never disagree by a shade.
@immutable
class GlassLook {
  const GlassLook({
    required this.plate,
    required this.rimTop,
    required this.rimBottom,
    required this.shadow,
    required this.sigma,
    this.fill,
  });

  /// [fade] is how much of the glass is there (1 the whole material, 0
  /// nothing): it scales the plate's, rim's and shadow's alphas and the blur.
  /// [fill], at [fillAmount] of its own alpha, is laid over the plate inside
  /// the shape: the glass turning into a solid surface.
  factory GlassLook.resolve(
    GlassStyle style, {
    Color? tint,
    double lift = 0,
    double fade = 1,
    Color? fill,
    double fillAmount = 0,
  }) {
    var plate = style.plate;
    if (tint != null) plate = Color.alphaBlend(tint, plate);
    if (lift > 0) {
      plate = Color.lerp(plate, style.liftColor, 0.10 * lift.clamp(0.0, 1.0))!;
    }
    final f = fade.clamp(0.0, 1.0);
    Color scaled(Color c) => f >= 1 ? c : c.withValues(alpha: c.a * f);
    final amount = fillAmount.clamp(0.0, 1.0);
    return GlassLook(
      plate: scaled(plate),
      rimTop: scaled(style.rimTop),
      rimBottom: scaled(style.rimBottom),
      shadow: f >= 1
          ? style.shadow
          : [
              for (final s in style.shadow)
                BoxShadow(
                  color: scaled(s.color),
                  offset: s.offset,
                  blurRadius: s.blurRadius,
                  spreadRadius: s.spreadRadius,
                  blurStyle: s.blurStyle,
                ),
            ],
      sigma: GlassStyle.effectiveBlurSigma * f,
      fill: fill?.withValues(alpha: fill.a * amount),
    );
  }

  final Color plate;
  final Color rimTop;
  final Color rimBottom;
  final List<BoxShadow> shadow;

  /// The backdrop blur; 0 draws no backdrop filter at all.
  final double sigma;

  /// The solid laid over the plate, already at its strength; null for none.
  final Color? fill;

  bool get blurs => sigma > 0.01;

  @override
  bool operator ==(Object other) =>
      other is GlassLook &&
      other.plate == plate &&
      other.rimTop == rimTop &&
      other.rimBottom == rimBottom &&
      other.sigma == sigma &&
      other.fill == fill &&
      listEquals(other.shadow, shadow);

  @override
  int get hashCode => Object.hash(
    plate,
    rimTop,
    rimBottom,
    sigma,
    fill,
    Object.hashAll(shadow),
  );
}

/// A [GlassStyle] surface of [shape]: the blurred backdrop, the plate, the
/// lit rim. [tint] lays a little colour over the plate (a control that is
/// on); [lift] brightens it (a press).
///
/// [fade] takes the material away without an [Opacity] around the backdrop
/// filter: it scales the plate, rim and shadow alphas and the blur sigma
/// (and drops the filter at 0). [fill] is a solid laid over the plate at
/// [fillAmount], so a fade with a rising fill turns the glass into that
/// surface.
///
/// One render object ([RenderGlass]) draws it all. It listens to a
/// [GlassFade] above it by itself, so glass that fades (a dock leaving, a
/// button stepping back) is only painted again: nothing is built or laid out.
class GlassSurface extends StatelessWidget {
  const GlassSurface({
    super.key,
    required this.child,
    this.borderRadius,
    this.tint,
    this.lift = 0,
    this.fade = 1,
    this.fill,
    this.fillAmount = 0,
  });

  final Widget child;

  /// Null for a circle.
  final BorderRadius? borderRadius;
  final Color? tint;

  /// 0 at rest to 1 fully pressed.
  final double lift;

  /// 1 the whole glass, 0 none of it (the child stays). Multiplied by a
  /// [GlassFade] above it, which fades the child too.
  final double fade;

  /// A solid laid over the plate, at [fillAmount] of its alpha.
  final Color? fill;
  final double fillAmount;

  @override
  Widget build(BuildContext context) {
    final inherited = GlassFade.maybeOf(context);
    return _Glass(
      look: GlassLook.resolve(
        GlassStyle.of(context),
        tint: tint,
        lift: lift,
        fill: fill,
        fillAmount: fillAmount,
      ),
      borderRadius: borderRadius,
      fade: fade,
      opacity: inherited,
      // The content fades in its own layer, inside the backdrop filter: the
      // filter itself is never under an opacity.
      child: inherited == null
          ? child
          : FadeTransition(opacity: inherited, child: child),
    );
  }
}

class _Glass extends SingleChildRenderObjectWidget {
  const _Glass({
    required this.look,
    required this.borderRadius,
    required this.fade,
    required this.opacity,
    required Widget super.child,
  });

  final GlassLook look;
  final BorderRadius? borderRadius;
  final double fade;
  final Animation<double>? opacity;

  @override
  RenderGlass createRenderObject(BuildContext context) => RenderGlass(
    look: look,
    borderRadius: borderRadius,
    fade: fade,
    opacity: opacity,
  );

  @override
  void updateRenderObject(BuildContext context, RenderGlass renderObject) {
    renderObject
      ..look = look
      ..borderRadius = borderRadius
      ..fade = fade
      ..opacity = opacity;
  }
}

/// [GlassSurface]'s material in its own box: the contact shadow, the blurred
/// backdrop, the plate, the fill, the child and the lit rim, in that order.
///
/// It is handed the whole material ([look], unfaded) and scales it by [fade]
/// times [opacity] where it paints, exactly as [GlassLook.resolve] would. A
/// step of [opacity] therefore costs a repaint and nothing else, and what
/// does not change with it is kept between paints: the clip's and the
/// backdrop's layers, and the rim's gradient, which fades by its paint's
/// alpha.
class RenderGlass extends RenderProxyBox {
  RenderGlass({
    required this._look,
    this._borderRadius,
    this._fade = 1,
    this._opacity,
  });

  GlassLook _look;
  set look(GlassLook value) {
    if (value == _look) return;
    _look = value;
    markNeedsPaint();
  }

  /// Null for a circle (an oval in a box that is not square).
  BorderRadius? _borderRadius;
  set borderRadius(BorderRadius? value) {
    if (value == _borderRadius) return;
    _borderRadius = value;
    markNeedsPaint();
  }

  double _fade;
  set fade(double value) {
    if (value == _fade) return;
    _fade = value;
    _onFade();
  }

  Animation<double>? _opacity;
  set opacity(Animation<double>? value) {
    // An equal animation reads the same source: the one listened to stays.
    if (value == _opacity) return;
    if (attached) {
      _opacity?.removeListener(_onFade);
      value?.addListener(_onFade);
    }
    _opacity = value;
    _onFade();
  }

  /// How much of the material is there now.
  double get _shown {
    final inherited = _opacity?.value.clamp(0.0, 1.0) ?? 1.0;
    return (_fade * inherited).clamp(0.0, 1.0);
  }

  /// [_shown] at the last paint.
  double? _painted;

  void _onFade() {
    if (_shown != _painted) markNeedsPaint();
  }

  @override
  void attach(PipelineOwner owner) {
    super.attach(owner);
    _opacity?.addListener(_onFade);
    // In case it moved while nothing listened.
    _onFade();
  }

  @override
  void detach() {
    _opacity?.removeListener(_onFade);
    super.detach();
  }

  final LayerHandle<ContainerLayer> _clip = LayerHandle<ContainerLayer>();
  final LayerHandle<BackdropFilterLayer> _frost =
      LayerHandle<BackdropFilterLayer>();

  @override
  void dispose() {
    _clip.layer = null;
    _frost.layer = null;
    super.dispose();
  }

  // Also with the blur gone, as a BackdropFilter does, so a fade reaching 0
  // changes no compositing above it.
  @override
  bool get alwaysNeedsCompositing => child != null;

  // The plate takes every touch in the box, and a circle's those inside it.
  @override
  bool hitTest(BoxHitTestResult result, {required Offset position}) {
    if (_borderRadius == null) {
      if (size.isEmpty) return false;
      final dx = position.dx / size.width - 0.5;
      final dy = position.dy / size.height - 0.5;
      if (dx * dx + dy * dy > 0.25) return false;
    }
    return super.hitTest(result, position: position);
  }

  @override
  bool hitTestSelf(Offset position) => true;

  @override
  Rect? describeApproximatePaintClip(RenderObject child) => Offset.zero & size;

  @override
  void paint(PaintingContext context, Offset offset) {
    if (child == null) return;
    final shown = _painted = _shown;
    _paintShadow(context.canvas, offset & size, shown);
    final box = Offset.zero & size;
    final radius = _borderRadius;
    final old = _clip.layer;
    if (radius == null) {
      _clip.layer = context.pushClipPath(
        needsCompositing,
        offset,
        box,
        _ovalFor(box),
        _paintFrost,
        oldLayer: old is ClipPathLayer ? old : null,
      );
    } else {
      final shape = _rounded(radius, box);
      _clip.layer = context.pushClipRRect(
        needsCompositing,
        offset,
        box,
        shape,
        _paintFrost,
        oldLayer: old is ClipRRectLayer ? old : null,
      );
    }
    _paintRim(context.canvas, offset, shown);
  }

  Path? _oval;
  Rect? _ovalBox;
  Path _ovalFor(Rect box) {
    if (box != _ovalBox) {
      _ovalBox = box;
      _oval = Path()..addOval(box);
    }
    return _oval!;
  }

  /// [box] with its corners rounded, by no more than it has room for: a
  /// capsule that changes height keeps its round ends on one radius.
  static RRect _rounded(BorderRadius radius, Rect box) =>
      radius.toRRect(box).scaleRadii();

  static Color _scaled(Color color, double f) =>
      f >= 1 ? color : color.withValues(alpha: color.a * f);

  /// The contact shadow sits outside the clip, drawn from the shape itself.
  void _paintShadow(Canvas canvas, Rect rect, double shown) {
    if (shown <= 0) return;
    for (final shadow in _look.shadow) {
      final paint = shadow.toPaint()..color = _scaled(shadow.color, shown);
      final bounds = rect.shift(shadow.offset).inflate(shadow.spreadRadius);
      final radius = _borderRadius;
      if (radius == null) {
        canvas.drawCircle(bounds.center, bounds.shortestSide / 2, paint);
      } else {
        canvas.drawRRect(_rounded(radius, bounds), paint);
      }
    }
  }

  void _paintFrost(PaintingContext context, Offset offset) {
    final sigma = _look.sigma * _painted!;
    if (sigma <= 0.01) {
      _frost.layer = null;
      _paintPlate(context, offset);
      return;
    }
    final layer = _frost.layer ??= BackdropFilterLayer();
    layer.filter = ui.ImageFilter.blur(sigmaX: sigma, sigmaY: sigma);
    context.pushLayer(layer, _paintPlate, offset);
  }

  void _paintPlate(PaintingContext context, Offset offset) {
    if (size > Size.zero) {
      final rect = offset & size;
      context.canvas.drawRect(
        rect,
        Paint()..color = _scaled(_look.plate, _painted!),
      );
      // At its own strength, whatever the fade: the glass turning solid.
      final fill = _look.fill;
      if (fill != null) context.canvas.drawRect(rect, Paint()..color = fill);
    }
    super.paint(context, offset);
  }

  ui.Shader? _rim;
  (Size, Color, Color)? _rimOf;

  void _paintRim(Canvas canvas, Offset offset, double shown) {
    final top = _look.rimTop;
    final bottom = _look.rimBottom;
    if (shown <= 0 || size.isEmpty || (top.a <= 0 && bottom.a <= 0)) return;
    final box = Offset.zero & size;
    final key = (size, top, bottom);
    if (key != _rimOf) {
      _rimOf = key;
      _rim = _rimGradient(top, bottom).createShader(box);
    }
    final paint = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1
      ..shader = _rim
      // Only the alpha counts over a shader.
      ..color = Color.fromRGBO(0, 0, 0, shown);
    // The gradient is made for the box itself, so it outlives a move of it.
    canvas
      ..save()
      ..translate(offset.dx, offset.dy);
    final radius = _borderRadius;
    if (radius == null) {
      canvas.drawCircle(box.center, size.shortestSide / 2 - 0.5, paint);
    } else {
      canvas.drawRRect(_rounded(radius, box).deflate(0.5), paint);
    }
    canvas.restore();
  }

  @override
  void debugFillProperties(DiagnosticPropertiesBuilder properties) {
    super.debugFillProperties(properties);
    properties
      ..add(DiagnosticsProperty<BorderRadius>('borderRadius', _borderRadius))
      ..add(DoubleProperty('fade', _fade))
      ..add(DiagnosticsProperty<Animation<double>>('opacity', _opacity));
  }
}

/// A fade every [GlassSurface] under it takes on: a floating control
/// stepping back as another takes the stage.
///
/// An [Opacity] (or a `FadeTransition`) around glass puts its backdrop
/// filter inside an offscreen layer with nothing behind it to blur, so the
/// frost drops out the frame the fade starts. Under a [GlassFade] each
/// [GlassSurface] instead scales its own material (plate, rim, shadow, blur)
/// by [opacity] and fades only its content. Anything a control draws beside
/// its glass (a count on its shoulder) fades with [GlassFade.content].
class GlassFade extends InheritedWidget {
  const GlassFade({super.key, required this.opacity, required super.child});

  /// 1 the glass in full, 0 none of it.
  final Animation<double> opacity;

  static Animation<double>? maybeOf(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<GlassFade>()?.opacity;

  /// [child], drawn outside any glass, fading with the [GlassFade] above
  /// [context] (as it is with none).
  static Widget content(BuildContext context, Widget child) {
    final opacity = maybeOf(context);
    return opacity == null
        ? child
        : FadeTransition(opacity: opacity, child: child);
  }

  @override
  bool updateShouldNotify(GlassFade oldWidget) => oldWidget.opacity != opacity;
}

/// [GlassSurface]'s material drawn at paint time, for a shape only known
/// then (a surface in flight between two laid-out boxes).
///
/// Layers are pushed (a clip, the backdrop filter), so the render object
/// calling it must report `alwaysNeedsCompositing` while it does.
abstract final class GlassPainter {
  /// Paints [look] in [shape] (paint coordinates).
  ///
  /// [excluding] leaves a rectangle out (another painter draws the glass
  /// there); [within] draws only inside one. Both cut on hard pixel edges, so
  /// two painters given the same rectangle, one as [excluding] and one as
  /// [within], meet with no seam. The contact shadow is drawn only when
  /// [shadow] is true, and never inside [excluding].
  static void paint(
    PaintingContext context, {
    required RRect shape,
    required GlassLook look,
    required Rect bounds,
    Rect? excluding,
    Rect? within,
    bool shadow = true,
  }) {
    final outside = excluding == null ? null : _minus(bounds, excluding);
    if (shadow && look.shadow.any((s) => s.color.a > 0)) {
      final canvas = context.canvas;
      canvas.save();
      if (outside != null) canvas.clipPath(outside, doAntiAlias: false);
      if (within != null) canvas.clipRect(within, doAntiAlias: false);
      for (final s in look.shadow) {
        if (s.color.a <= 0) continue;
        canvas.drawRRect(
          shape.shift(s.offset).inflate(s.spreadRadius),
          s.toPaint(),
        );
      }
      canvas.restore();
    }

    void material(PaintingContext context, Offset _) {
      final area = shape.outerRect;
      void plate(PaintingContext context, Offset _) {
        final canvas = context.canvas;
        if (look.plate.a > 0) {
          canvas.drawRect(area, Paint()..color = look.plate);
        }
        final fill = look.fill;
        if (fill != null && fill.a > 0) {
          canvas.drawRect(area, Paint()..color = fill);
        }
      }

      if (look.blurs) {
        context.pushLayer(
          BackdropFilterLayer(
            filter: ui.ImageFilter.blur(sigmaX: look.sigma, sigmaY: look.sigma),
          ),
          plate,
          Offset.zero,
        );
      } else {
        plate(context, Offset.zero);
      }
      paintGlassRim(context.canvas, shape, look.rimTop, look.rimBottom);
    }

    void shaped(PaintingContext context, Offset _) => context.pushClipRRect(
      true,
      Offset.zero,
      shape.outerRect,
      shape,
      material,
    );

    if (outside != null) {
      context.pushClipPath(
        true,
        Offset.zero,
        bounds.expandToInclude(excluding!),
        outside,
        shaped,
        clipBehavior: Clip.hardEdge,
      );
    } else if (within != null) {
      context.pushClipRect(true, Offset.zero, within, shaped);
    } else {
      shaped(context, Offset.zero);
    }
  }

  /// [bounds] with [hole] cut out.
  static Path _minus(Rect bounds, Rect hole) => Path()
    ..fillType = PathFillType.evenOdd
    ..addRect(bounds.expandToInclude(hole))
    ..addRect(hole);
}

/// The lit rim of a glass [shape]: a hairline lit from above, fading toward
/// the bottom.
void paintGlassRim(Canvas canvas, RRect shape, Color top, Color bottom) {
  if (top.a <= 0 && bottom.a <= 0) return;
  final rect = shape.outerRect;
  final paint = Paint()
    ..style = PaintingStyle.stroke
    ..strokeWidth = 1
    ..shader = _rimGradient(top, bottom).createShader(rect);
  canvas.drawRRect(shape.deflate(0.5), paint);
}

LinearGradient _rimGradient(Color top, Color bottom) => LinearGradient(
  begin: Alignment.topCenter,
  end: Alignment.bottomCenter,
  colors: [top, bottom],
);
