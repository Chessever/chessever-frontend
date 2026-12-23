import 'dart:io' show Platform;

import 'package:chessever2/services/store_ratings.dart';
import 'package:flutter/material.dart';
import 'package:flutter_svg/flutter_svg.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';

/// The chess scenes behind the paywall, the welcome and the sign-up step.
/// They are dark in both themes, so what sits on them uses [PremiumInk].
enum PremiumArt {
  lineup(Color(0xFF081224)),
  fallenKing(Color(0xFF140C16)),
  board(Color(0xFF031018)),
  promoted(Color(0xFF0A1426)),

  /// One valley at sunrise, at night and at sunset, with nothing standing in
  /// it: the sign-up sets real games and players there.
  dawn(Color(0xFF0A1426)),
  night(Color(0xFF031018)),
  dusk(Color(0xFF081224));

  const PremiumArt(this.tint);

  /// The scene's darkest tone: the page under it and its fade.
  final Color tint;

  String get asset => switch (this) {
    lineup => 'assets/pngs/premium_lineup.webp',
    fallenKing => 'assets/pngs/premium_fallen.webp',
    board => 'assets/pngs/premium_board.webp',
    promoted => 'assets/pngs/premium_welcome.webp',
    dawn => 'assets/pngs/scene_dawn.webp',
    night => 'assets/pngs/scene_night.webp',
    dusk => 'assets/pngs/scene_dusk.webp',
  };
}

/// Ink for text and controls on a [PremiumArt].
abstract final class PremiumInk {
  static const primary = Colors.white;
  static const secondary = Color(0xFFD2DEE6);
  static const muted = Color(0xFFC9D6DF);
  static const italic = Color(0xFFBFEFFC);
  static const link = Color(0xFF8FE2FB);
  static const accent = Color(0xFF2CC4F2);
  static const onAccent = Color(0xFF06202B);
  static const onLight = Color(0xFF0B1A24);
  static const onLightMuted = Color(0xFF3D4F5C);
  static const gold = Color(0xFFFFC53D);
  static const outline = Color(0x47FFFFFF);
  static const panel = Color(0x17FFFFFF);
  static const panelEdge = Color(0x2EFFFFFF);
  static const inactive = Color(0xFF25303B);
  static const inactiveInk = Color(0xFFB4C1CC);

  static TextStyle text(
    double size, {
    double? height,
    FontWeight weight = FontWeight.w400,
    Color color = primary,
    double? spacing,
  }) => TextStyle(
    fontFamily: 'InterDisplay',
    fontSize: size,
    height: height,
    fontWeight: weight,
    color: color,
    letterSpacing: spacing,
  );
}

/// Fills its box with [art], sky at the top, and darkens it from [fadeFrom]
/// to [fadeTo] (shares of the height) so the text below stays readable.
class PremiumArtBackdrop extends StatelessWidget {
  const PremiumArtBackdrop(
    this.art, {
    super.key,
    this.fadeFrom = .35,
    this.fadeTo = .56,
    this.lift = 0,
  });

  final PremiumArt art;
  final double fadeFrom;
  final double fadeTo;

  /// How much of the scene's sky is cut off, as a share of the height.
  final double lift;

  @override
  Widget build(BuildContext context) => ExcludeSemantics(
    child: LayoutBuilder(
      builder: (context, box) => ClipRect(
        child: Stack(
          children: [
            Positioned.fill(child: ColoredBox(color: art.tint)),
            Positioned(
              left: 0,
              right: 0,
              top: -box.maxHeight * lift,
              bottom: 0,
              child: Image.asset(
                art.asset,
                fit: BoxFit.cover,
                alignment: Alignment.topCenter,
              ),
            ),
            Positioned.fill(
              child: DecoratedBox(
                decoration: BoxDecoration(
                  gradient: LinearGradient(
                    begin: Alignment.topCenter,
                    end: Alignment.bottomCenter,
                    stops: [0, .13, fadeFrom, fadeTo, 1],
                    colors: [
                      art.tint.withValues(alpha: .3),
                      art.tint.withValues(alpha: 0),
                      art.tint.withValues(alpha: 0),
                      art.tint.withValues(alpha: .8),
                      art.tint.withValues(alpha: .94),
                    ],
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    ),
  );
}

/// Two serif lines, the second one italic.
class PremiumHeadline extends StatelessWidget {
  const PremiumHeadline(
    this.first,
    this.second, {
    super.key,
    required this.size,
    this.color = PremiumInk.primary,
    this.italicColor = PremiumInk.italic,
    this.align = TextAlign.center,
  });

  final String first;
  final String second;
  final double size;
  final Color color;
  final Color italicColor;
  final TextAlign align;

  @override
  Widget build(BuildContext context) => Semantics(
    header: true,
    child: Text.rich(
      TextSpan(
        text: '$first\n',
        children: [
          TextSpan(
            text: second,
            style: TextStyle(fontStyle: FontStyle.italic, color: italicColor),
          ),
        ],
      ),
      textAlign: align,
      style: TextStyle(
        fontFamily: 'InstrumentSerif',
        fontSize: size,
        height: 1,
        letterSpacing: -size * .01,
        color: color,
      ),
    ),
  );
}

/// The solid button that moves the reader on.
class PremiumButton extends StatelessWidget {
  const PremiumButton({
    super.key,
    required this.label,
    required this.onTap,
    this.busy = false,
    this.color = PremiumInk.accent,
    this.ink = PremiumInk.onAccent,
    this.leading,
    this.height = 54,
  });

  final String label;

  /// Null draws the inactive face.
  final VoidCallback? onTap;
  final bool busy;
  final Color color;
  final Color ink;
  final Widget? leading;
  final double height;

  @override
  Widget build(BuildContext context) {
    final live = onTap != null || busy;
    return Semantics(
      button: true,
      enabled: onTap != null && !busy,
      child: Material(
        color: live ? color : PremiumInk.inactive,
        shape: const StadiumBorder(),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: busy ? null : onTap,
          child: ConstrainedBox(
            constraints: BoxConstraints(
              minHeight: height,
              minWidth: double.infinity,
            ),
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 10),
              child: Center(
                widthFactor: 1,
                heightFactor: 1,
                child: busy
                    ? SizedBox.square(
                        dimension: 22,
                        child: CircularProgressIndicator(
                          strokeWidth: 2.5,
                          color: ink,
                        ),
                      )
                    : Row(
                        mainAxisSize: MainAxisSize.min,
                        spacing: 10,
                        children: [
                          ?leading,
                          Flexible(
                            child: Text(
                              label,
                              textAlign: TextAlign.center,
                              style: PremiumInk.text(
                                17,
                                height: 1.2,
                                weight: FontWeight.w700,
                                color: live ? ink : PremiumInk.inactiveInk,
                              ),
                            ),
                          ),
                        ],
                      ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// A quiet text action with a full-size touch target.
class PremiumTextLink extends StatelessWidget {
  const PremiumTextLink(
    this.label, {
    super.key,
    required this.onTap,
    this.size = 14,
    this.weight = FontWeight.w600,
    this.color = PremiumInk.link,
    this.semanticLabel,
    this.chevron = false,
  });

  final String label;
  final VoidCallback? onTap;
  final double size;
  final FontWeight weight;
  final Color color;
  final String? semanticLabel;
  final bool chevron;

  @override
  Widget build(BuildContext context) => Semantics(
    button: true,
    enabled: onTap != null,
    child: Material(
      type: MaterialType.transparency,
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(22),
        child: ConstrainedBox(
          constraints: const BoxConstraints(minHeight: 44, minWidth: 44),
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 8),
            child: Center(
              widthFactor: 1,
              heightFactor: 1,
              child: Row(
                mainAxisSize: MainAxisSize.min,
                spacing: 2,
                children: [
                  Flexible(
                    child: Text(
                      label,
                      semanticsLabel: semanticLabel,
                      textAlign: TextAlign.center,
                      style: PremiumInk.text(
                        size,
                        height: 1.25,
                        weight: weight,
                        color: color,
                      ),
                    ),
                  ),
                  if (chevron)
                    Icon(Icons.chevron_right_rounded, size: 18, color: color),
                ],
              ),
            ),
          ),
        ),
      ),
    ),
  );
}

/// The stores' averages with their review counts. An iPhone shows only the
/// App Store: Apple does not allow another store's name in an app.
class StoreRatingsPill extends ConsumerWidget {
  const StoreRatingsPill({super.key, this.appStoreOnly});

  /// Follows the device unless a test decides.
  final bool? appStoreOnly;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final ratings = ref.watch(storeRatingsProvider).valueOrNull;
    if (ratings == null) return const SizedBox.shrink();
    final iosOnly = appStoreOnly ?? Platform.isIOS;
    final stores = [
      if (ratings.appStore case final rating?)
        _Store('assets/svgs/apple_logo.svg', 'App Store', rating, 'ratings'),
      if (ratings.googlePlay case final rating? when !iosOnly)
        _Store('assets/svgs/google_play.svg', 'Google Play', rating, 'reviews'),
    ];
    if (stores.isEmpty) return const SizedBox.shrink();
    return Center(
      child: DecoratedBox(
        decoration: BoxDecoration(
          color: const Color(0x9E050B11),
          borderRadius: BorderRadius.circular(30),
          border: Border.all(color: const Color(0x24FFFFFF)),
        ),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 9),
          child: FittedBox(
            fit: BoxFit.scaleDown,
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                for (final (index, store) in stores.indexed) ...[
                  if (index > 0)
                    Container(
                      width: 1,
                      height: 30,
                      margin: const EdgeInsets.symmetric(horizontal: 16),
                      color: PremiumInk.outline,
                    ),
                  store,
                ],
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _Store extends StatelessWidget {
  const _Store(this.icon, this.name, this.rating, this.noun);

  final String icon;
  final String name;
  final StoreRating rating;
  final String noun;

  @override
  Widget build(BuildContext context) {
    final score = rating.score.toStringAsFixed(1);
    return Semantics(
      label: '$score out of 5 on $name, ${rating.count} $noun',
      excludeSemantics: true,
      child: Row(
        mainAxisSize: MainAxisSize.min,
        spacing: 9,
        children: [
          SvgPicture.asset(
            icon,
            width: 25,
            height: 25,
            colorFilter: const ColorFilter.mode(
              PremiumInk.primary,
              BlendMode.srcIn,
            ),
          ),
          Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisSize: MainAxisSize.min,
            spacing: 3,
            children: [
              CustomPaint(
                size: const Size(84, 16),
                painter: _StarsPainter(rating.score / 5),
              ),
              Text.rich(
                TextSpan(
                  text: score,
                  style: const TextStyle(fontWeight: FontWeight.w700),
                  children: [
                    TextSpan(
                      text: ' · ${rating.count} $noun',
                      style: const TextStyle(fontWeight: FontWeight.w400),
                    ),
                  ],
                ),
                style: PremiumInk.text(13, height: 1.3),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

/// Five stars filled to the exact average, not to the nearest half.
class _StarsPainter extends CustomPainter {
  const _StarsPainter(this.share);

  final double share;

  @override
  void paint(Canvas canvas, Size size) {
    final star = Path()
      ..moveTo(12, 2.6)
      ..relativeLineTo(2.95, 6)
      ..relativeLineTo(6.6, .95)
      ..relativeLineTo(-4.8, 4.65)
      ..relativeLineTo(1.15, 6.6)
      ..lineTo(12, 17.7)
      ..relativeLineTo(-5.9, 3.1)
      ..relativeLineTo(1.15, -6.6)
      ..lineTo(2.45, 9.55)
      ..relativeLineTo(6.6, -.95)
      ..close();
    final step = size.width / 5;
    final all = Path();
    for (var i = 0; i < 5; i++) {
      all.addPath(
        star.transform(
          (Matrix4.identity()
                ..translateByDouble(i * step, 0, 0, 1)
                ..scaleByDouble(size.height / 24, size.height / 24, 1, 1))
              .storage,
        ),
        Offset.zero,
      );
    }
    canvas
      ..drawPath(all, Paint()..color = const Color(0x52FFFFFF))
      ..save()
      ..clipRect(Rect.fromLTWH(0, 0, size.width * share, size.height))
      ..drawPath(all, Paint()..color = PremiumInk.gold)
      ..restore();
  }

  @override
  bool shouldRepaint(_StarsPainter old) => old.share != share;
}

/// Everything Premium adds, grouped by what the reader does with it.
const kPremiumBenefits = [
  (
    'Follow',
    [
      'Unlimited favorite players',
      'Every game from finished events',
      'No ads',
      'A home screen arranged your way',
    ],
  ),
  (
    'Study',
    [
      'Detailed game reports',
      'Opponent preparation, with unlimited Prep profiles',
      'Opening explorer past move 10',
      'Build opening trees',
    ],
  ),
  (
    'Keep',
    [
      'Sync up to 100,000 games',
      'PGN import and copy',
      'Premium collections in the app',
      'One plan for phone, tablet, desktop and web',
    ],
  ),
];

/// The whole list, over the paywall that opened it.
class PremiumBenefitsPanel extends StatelessWidget {
  const PremiumBenefitsPanel({
    super.key,
    required this.color,
    required this.onClose,
  });

  final Color color;
  final VoidCallback onClose;

  @override
  Widget build(BuildContext context) => DecoratedBox(
    decoration: BoxDecoration(
      color: color,
      borderRadius: const BorderRadius.vertical(top: Radius.circular(28)),
      border: const Border(top: BorderSide(color: PremiumInk.panelEdge)),
    ),
    child: SafeArea(
      top: false,
      minimum: const EdgeInsets.only(bottom: 16),
      child: Padding(
        padding: const EdgeInsets.fromLTRB(24, 12, 24, 0),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              children: [
                Expanded(
                  child: Semantics(
                    header: true,
                    child: const Text(
                      'Everything in Premium',
                      style: TextStyle(
                        fontFamily: 'InstrumentSerif',
                        fontSize: 30,
                        height: 1.15,
                        color: PremiumInk.primary,
                      ),
                    ),
                  ),
                ),
                IconButton(
                  onPressed: onClose,
                  tooltip: 'Close list',
                  icon: const Icon(
                    Icons.close_rounded,
                    size: 20,
                    color: PremiumInk.primary,
                  ),
                ),
              ],
            ),
            Flexible(
              child: SingleChildScrollView(
                padding: const EdgeInsets.symmetric(vertical: 10),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    for (final (group, items) in kPremiumBenefits) ...[
                      Padding(
                        padding: const EdgeInsets.only(top: 8, bottom: 2),
                        child: Text(
                          group,
                          style: PremiumInk.text(
                            13,
                            weight: FontWeight.w700,
                            color: const Color(0xFF7FDDF9),
                          ),
                        ),
                      ),
                      for (final item in items)
                        Padding(
                          padding: const EdgeInsets.symmetric(vertical: 5),
                          child: Row(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            spacing: 10,
                            children: [
                              const Padding(
                                padding: EdgeInsets.only(top: 1),
                                child: Icon(
                                  Icons.check_rounded,
                                  size: 19,
                                  color: Color(0xFF4FD2F7),
                                ),
                              ),
                              Expanded(
                                child: Text(
                                  item,
                                  style: PremiumInk.text(15, height: 1.35),
                                ),
                              ),
                            ],
                          ),
                        ),
                    ],
                  ],
                ),
              ),
            ),
            const SizedBox(height: 6),
            PremiumButton(label: 'Back to plans', onTap: onClose),
          ],
        ),
      ),
    ),
  );
}
