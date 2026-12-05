import 'dart:math' as math;

import 'package:cached_network_image/cached_network_image.dart';
import 'package:chessever2/providers/auth_state_provider.dart'
    show profileAvatarUrlProvider;
import 'package:chessever2/screens/my_prep/models/prep_models.dart';
import 'package:chessever2/screens/my_prep/widgets/prep_common.dart';
import 'package:chessever2/screens/my_profile/my_profile_screen.dart'
    show myProfileIdentityProvider;
import 'package:chessever2/screens/my_space/widgets/space_avatar.dart';
import 'package:chessever2/theme/app_colors.dart';
import 'package:chessever2/utils/responsive_helper.dart';
import 'package:chessever2/widgets/hub_tile.dart';
import 'package:flutter/material.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';

enum SpacePersonalKind { games, repertoire }

/// The illustrated personal cards use the same size and label baselines as
/// the other hub tiles.
class SpacePersonalShortcut extends StatelessWidget {
  const SpacePersonalShortcut({
    super.key,
    required this.kind,
    required this.onTap,
    this.mine,
  });

  final SpacePersonalKind kind;
  final VoidCallback onTap;
  final PrepProfile? mine;

  @override
  Widget build(BuildContext context) {
    final games = kind == SpacePersonalKind.games;
    return HubTile(
      title: games ? 'My Games' : 'Repertoire',
      caption: games ? 'ChessEver, Chess.com, Lichess' : 'Your opening lines',
      captionContent: games ? const _GamesSourceMarks() : null,
      ramp: false,
      artwork: _PersonalBackdrop(games: games, mine: mine),
      onTap: onTap,
    );
  }
}

class _GamesSourceMarks extends StatelessWidget {
  const _GamesSourceMarks();

  @override
  Widget build(BuildContext context) => Row(
    mainAxisSize: MainAxisSize.min,
    spacing: 7.sp,
    children: [
      // These are supported sources, not the user's connected accounts.
      for (final source in [
        PrepSource.chessever,
        PrepSource.chesscom,
        PrepSource.lichess,
      ])
        PrepSourceMark(source: source, size: 14.sp),
    ],
  );
}

class _PersonalBackdrop extends StatelessWidget {
  const _PersonalBackdrop({required this.games, this.mine});

  final bool games;
  final PrepProfile? mine;

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final light = context.isLightTheme;
    final ink = games ? colors.accentText : colors.brandMuted;
    final ground = light ? colors.surface : kHubTileInk;
    final glow = Color.lerp(ground, ink, light ? .17 : .26)!;
    return IgnorePointer(
      child: DecoratedBox(
        decoration: BoxDecoration(
          gradient: LinearGradient(
            begin: Alignment.topRight,
            end: Alignment.bottomLeft,
            colors: [glow, ground, ground],
            stops: const [0, .82, 1],
          ),
        ),
        child: CustomPaint(
          painter: _BoardGrain(
            colors.iconPrimary.withValues(alpha: light ? .15 : .23),
          ),
          child: LayoutBuilder(
            builder: (context, bounds) {
              final side = math.min(64.sp, bounds.maxWidth * .43);
              return Padding(
                padding: EdgeInsetsDirectional.only(top: 7.sp, end: 13.sp),
                child: Align(
                  alignment: AlignmentDirectional.topEnd,
                  child: games
                      ? _GamesPortrait(mine: mine, side: side)
                      : SizedBox(
                          width: side,
                          height: 45.sp,
                          child: CustomPaint(
                            painter: _RepertoireArt(
                              ink,
                              hubTileOnTile(context),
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
  }
}

class _GamesPortrait extends ConsumerWidget {
  const _GamesPortrait({required this.mine, required this.side});
  final PrepProfile? mine;
  final double side;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final colors = context.colors;
    final urls = [ref.watch(profileAvatarUrlProvider), mine?.avatarUrl]
        .whereType<String>()
        .map((s) => s.trim())
        .where((s) => s.isNotEmpty)
        .toSet()
        .toList();
    final name = ref.watch(myProfileIdentityProvider).displayName ?? mine?.name;
    final inside = math.max(0.0, side - 2);
    final Widget empty = name == null || name.trim().isEmpty
        ? Icon(
            Icons.person_rounded,
            size: inside * .52,
            color: colors.iconSecondary,
          )
        : SpacePlayerAvatar(size: inside, name: name);
    Widget photo(int index) => index >= urls.length
        ? empty
        : CachedNetworkImage(
            imageUrl: urls[index],
            fit: BoxFit.cover,
            memCacheWidth: math.max(
              1,
              (inside * MediaQuery.devicePixelRatioOf(context)).round(),
            ),
            placeholder: (_, _) => empty,
            errorWidget: (_, _, _) => photo(index + 1),
          );
    return Container(
      width: side,
      height: side,
      decoration: BoxDecoration(
        shape: BoxShape.circle,
        color: colors.surfaceRecessed,
        border: Border.all(color: colors.accentText.withValues(alpha: .54)),
      ),
      child: ClipOval(child: photo(0)),
    );
  }
}

class _BoardGrain extends CustomPainter {
  const _BoardGrain(this.ink);
  final Color ink;

  @override
  void paint(Canvas canvas, Size size) {
    canvas.save();
    canvas.clipRect(Offset.zero & size);
    const unit = 15.0;
    for (var row = 0; row < 5; row++) {
      final y = row * unit - 9.0;
      for (var col = -1; col < 10; col++) {
        if ((row + col).isOdd) continue;
        final x = col * unit + size.width * .14 + (4 - row) * 7;
        final path = Path()
          ..moveTo(x, y)
          ..relativeLineTo(unit, 0)
          ..relativeLineTo(-7, unit)
          ..relativeLineTo(-unit, 0)
          ..close();
        canvas.drawPath(
          path,
          Paint()..color = ink.withValues(alpha: ink.a * (1 - row * .20)),
        );
      }
    }
    canvas.restore();
  }

  @override
  bool shouldRepaint(_BoardGrain oldDelegate) => ink != oldDelegate.ink;
}

class _RepertoireArt extends CustomPainter {
  const _RepertoireArt(this.accent, this.ink);
  final Color accent;
  final Color ink;

  @override
  void paint(Canvas canvas, Size size) {
    canvas.save();
    canvas.translate(size.width / 2, size.height / 2);
    canvas.scale(math.min(size.width / 60, size.height / 42));
    final branch = Path()
      ..moveTo(-22, 0)
      ..lineTo(-9, 0)
      ..cubicTo(0, 0, 2, -13, 12, -13)
      ..moveTo(-9, 0)
      ..lineTo(22, 0)
      ..moveTo(-9, 0)
      ..cubicTo(0, 0, 2, 13, 12, 13);
    final main = Color.lerp(ink, accent, .35)!;
    canvas.drawPath(
      branch,
      Paint()
        ..color = main.withValues(alpha: .78)
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.7
        ..strokeCap = StrokeCap.round,
    );
    for (final (x, y, side, opacity) in [
      (-24.0, 0.0, 10.0, 1.0),
      (14.0, -13.0, 8.0, .72),
      (24.0, 0.0, 10.0, .9),
      (14.0, 13.0, 8.0, .68),
    ]) {
      canvas.drawRRect(
        RRect.fromRectAndRadius(
          Rect.fromCenter(center: Offset(x, y), width: side, height: side),
          const Radius.circular(1.8),
        ),
        Paint()..color = main.withValues(alpha: opacity),
      );
    }
    canvas.restore();
  }

  @override
  bool shouldRepaint(_RepertoireArt oldDelegate) =>
      accent != oldDelegate.accent || ink != oldDelegate.ink;
}
