import 'dart:math' as math;

import 'package:chessever2/providers/favorite_players_provider.dart';
import 'package:chessever2/repository/favorites/models/favorite_player.dart';
import 'package:chessever2/screens/favorites/tabs/favorites_players_tab.dart'
    show playerPhotoProvider;
import 'package:chessever2/screens/head_to_head/player_ground.dart';
import 'package:chessever2/screens/head_to_head/shirt_color.dart';
import 'package:chessever2/screens/standings/providers/player_utils_provider.dart'
    show storedFavoriteFor;
import 'package:chessever2/screens/tour_detail/games_tour/models/games_tour_model.dart';
import 'package:chessever2/theme/app_colors.dart';
import 'package:chessever2/utils/app_typography.dart';
import 'package:chessever2/utils/responsive_helper.dart';
import 'package:chessever2/utils/svg_asset.dart';
import 'package:chessever2/widgets/retrying_network_image.dart';
import 'package:chessever2/widgets/svg_widget.dart';
import 'package:flutter/material.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';

/// Slow at both ends, for anything that moves from one round to the next.
double glide(double x) {
  final t = x.clamp(0.0, 1.0);
  return t * t * (3 - 2 * t);
}

double between(double a, double b, double t) => a + (b - a) * t;

/// Fast matcher over [players]: O(1) lookup by FIDE id, falling back to
/// [storedFavoriteFor] only for name-only favorites or players without an id.
bool Function(PlayerCard player) favoritesMatcher(
  List<FavoritePlayer> players,
) {
  if (players.isEmpty) return (_) => false;
  final fideIds = <int>{};
  final nameOnly = <FavoritePlayer>[];
  for (final favorite in players) {
    final parsed = int.tryParse(favorite.fideId?.trim() ?? '');
    if (parsed != null && parsed > 0) {
      fideIds.add(parsed);
    } else {
      nameOnly.add(favorite);
    }
  }
  return (player) {
    final id = player.fideId;
    if (id != null && id > 0) {
      if (fideIds.contains(id)) return true;
      if (nameOnly.isEmpty) return false;
      return storedFavoriteFor(
            nameOnly,
            fideId: '$id',
            name: player.name,
            countryCode: player.countryCode,
          ) !=
          null;
    }
    return storedFavoriteFor(
          players,
          name: player.name,
          countryCode: player.countryCode,
        ) !=
        null;
  };
}

/// Whether the reader follows a player.
bool Function(PlayerCard player) watchFavorites(WidgetRef ref) {
  final players = ref.watch(favoritePlayersProviderNew).valueOrNull ?? const [];
  return favoritesMatcher(players);
}

/// A player's photo filling one piece of the page, their name at its foot.
class EventFace extends ConsumerWidget {
  const EventFace({
    super.key,
    required this.player,
    required this.name,
    this.note = '',
    this.faded = false,
    this.loved = false,
    this.bare = false,
  });

  final PlayerCard player;
  final String name;

  /// A line over the name, where there is room for it.
  final String note;
  final bool faded;
  final bool loved;

  /// The photo alone.
  final bool bare;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final ground = watchGround(ref, player);
    return LayoutBuilder(
      builder: (context, box) {
        final width = box.maxWidth;
        final height = box.maxHeight;
        if (width < 1 || height < 1) return const SizedBox.shrink();
        final named = !bare && width >= 46 && height >= 40;
        final size = (width * .115).clamp(12.0, 20.0);
        final tall = height > width * 1.45;
        final wide = width > height * 1.3 && width >= 60;
        final noted = named && note.isNotEmpty && height >= 72 && width >= 74;
        return ClipRect(
          child: Stack(
            fit: StackFit.expand,
            children: [
              // A wide piece keeps the whole face at its right end, a tall one
              // lets the photo run out into the ground under it.
              if (wide) ...[
                ColoredBox(color: faded ? fadedGround(ground) : ground),
                Positioned(
                  right: 0,
                  width: height,
                  top: 0,
                  bottom: 0,
                  child: PlayerGround(
                    player: player,
                    ground: ground,
                    faded: faded,
                    photoHeight: height,
                    fades: false,
                  ),
                ),
                Positioned(
                  right: height * .45,
                  width: height * .57,
                  top: 0,
                  bottom: 0,
                  child: DecoratedBox(
                    decoration: BoxDecoration(
                      gradient: LinearGradient(
                        colors: [
                          faded ? fadedGround(ground) : ground,
                          ground.withValues(alpha: 0),
                        ],
                      ),
                    ),
                  ),
                ),
              ] else
                PlayerGround(
                  player: player,
                  ground: ground,
                  faded: faded,
                  photoWidth: tall
                      ? math.max(width, math.min(width * 1.4, height * .56))
                      : null,
                  photoHeight: tall ? height * .72 : height,
                  fades: tall,
                ),
              if (named)
                Positioned(
                  left: 0,
                  right: 0,
                  bottom: 0,
                  height: math.min(height, size * (noted ? 4.6 : 3.2)),
                  child: const DecoratedBox(
                    decoration: BoxDecoration(
                      gradient: LinearGradient(
                        begin: Alignment.topCenter,
                        end: Alignment.bottomCenter,
                        colors: [Color(0x000C0C0E), Color(0xDD0C0C0E)],
                      ),
                    ),
                  ),
                ),
              if (named)
                Positioned(
                  left: 7,
                  right: 4,
                  bottom: 6,
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      if (noted)
                        SnugText(
                          note,
                          least: .8,
                          style: AppTypography.textXsMedium.copyWith(
                            fontSize: math.max(12, size * .72).f,
                            height: 1.25,
                            color: Colors.white.withValues(
                              alpha: faded ? .55 : .78,
                            ),
                          ),
                        ),
                      SnugText(
                        name,
                        least: .74,
                        fades: true,
                        style: AppTypography.textXsBold.copyWith(
                          fontSize: size.f,
                          height: 1.2,
                          color: Colors.white.withValues(alpha: faded ? .6 : 1),
                        ),
                      ),
                    ],
                  ),
                ),
              if (loved && !faded)
                Positioned(
                  top: math.min(7, height * .07),
                  right: math.min(7, width * .07),
                  child: LovedMark(size: (width * .2).clamp(8.0, 18.0)),
                ),
            ],
          ),
        );
      },
    );
  }
}

/// The small red heart of a player the reader follows.
class LovedMark extends StatelessWidget {
  const LovedMark({super.key, required this.size});

  final double size;

  @override
  Widget build(BuildContext context) => SvgWidget(
    SvgAsset.favouriteRedIcon,
    width: size,
    height: size,
    preserveOriginalColors: true,
  );
}

/// The square photo at the end of a lane.
class FaceSquare extends ConsumerWidget {
  const FaceSquare({super.key, required this.player, required this.ground});

  final PlayerCard player;
  final Color ground;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final url = ref.watch(playerPhotoProvider(player.fideId)).valueOrNull;
    final initials = ColoredBox(
      color: lifted(ground),
      child: Center(
        child: FractionallySizedBox(
          widthFactor: .56,
          child: FittedBox(
            child: Text(
              playerInitials(player.name),
              textScaler: TextScaler.noScaling,
              style: AppTypography.textXsBold.copyWith(
                color: Colors.white.withValues(alpha: .6),
              ),
            ),
          ),
        ),
      ),
    );
    if (url == null || url.isEmpty) return initials;
    return LayoutBuilder(
      builder: (context, box) {
        final logicalWidth = box.maxWidth.isFinite
            ? box.maxWidth
            : MediaQuery.sizeOf(context).width;
        final physicalWidth =
            logicalWidth * MediaQuery.devicePixelRatioOf(context);
        final cacheWidth = physicalWidth <= 160
            ? 160
            : physicalWidth <= 320
            ? 320
            : 480;
        return RetryingNetworkImage(
          imageUrl: url,
          memCacheWidth: cacheWidth,
          placeholder: (_) => ColoredBox(color: ground),
          errorWidget: (_) => initials,
          imageBuilder: (context, provider) => Image(
            image: provider,
            fit: BoxFit.cover,
            alignment: const Alignment(0, -.7),
            filterQuality: FilterQuality.medium,
          ),
        );
      },
    );
  }
}

/// A score or a result on the border between two players.
class ScorePill extends StatelessWidget {
  const ScorePill(
    this.text, {
    super.key,
    this.quiet = false,
    this.small = false,
  });

  final String text;

  /// On a piece with little room.
  final bool small;

  /// A finished result: dark, and smaller than a score that still moves.
  final bool quiet;

  @override
  Widget build(BuildContext context) => DecoratedBox(
    decoration: BoxDecoration(
      color: quiet ? const Color(0xD90C0C0E) : context.colors.brand,
      borderRadius: BorderRadius.circular(20),
    ),
    child: Padding(
      padding: quiet
          ? const EdgeInsets.symmetric(horizontal: 8, vertical: 2)
          : EdgeInsets.symmetric(
              horizontal: small ? 7 : 12,
              vertical: small ? 1 : 4,
            ),
      child: Text(
        text,
        maxLines: 1,
        textScaler: TextScaler.noScaling,
        style: AppTypography.textXsBold.copyWith(
          fontSize: quiet || small ? 12 : 16,
          height: 1.25,
          color: quiet ? Colors.white : context.colors.inkOnAccent,
        ),
      ),
    ),
  );
}

/// The slider under the page: a stop for every round, dragged or tapped.
class EventRail extends StatelessWidget {
  const EventRail({
    super.key,
    required this.labels,
    required this.at,
    required this.name,
    required this.onScrub,
    required this.onRelease,
  });

  final List<String> labels;
  final double at;

  /// What the slider moves through, for a screen reader.
  final String name;
  final ValueChanged<double> onScrub;
  final ValueChanged<int> onRelease;

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final count = labels.length - 1;
    final now = math.max(0, math.min((at + .02).floor(), count));
    if (count < 1) return const SizedBox.shrink();
    // A round without a time has an empty label, which cannot be read out.
    String said(int i) => labels[i].isEmpty ? '${i + 1}' : labels[i];
    return Semantics(
      slider: true,
      label: name,
      value: said(now),
      increasedValue: said(math.min(count, now + 1)),
      decreasedValue: said(math.max(0, now - 1)),
      onIncrease: () => onRelease(math.min(count, now + 1)),
      onDecrease: () => onRelease(math.max(0, now - 1)),
      child: ExcludeSemantics(
        child: LayoutBuilder(
          builder: (context, box) {
            const inset = 14.0;
            final width = box.maxWidth - inset * 2;
            double x(num stop) => inset + width * stop / count;
            double stopAt(double dx) =>
                ((dx - inset) / width * count).clamp(0.0, count.toDouble());
            final widest = labels.fold<int>(0, (n, l) => math.max(n, l.length));
            final room = math.max(24, widest * 7.5 + 8);
            final every = (room / (width / count)).ceil();
            bool labelled(int i) =>
                i == now ||
                i == 0 ||
                i == count ||
                i % every == 0 && count - i >= every;
            return GestureDetector(
              behavior: HitTestBehavior.opaque,
              onTapUp: (d) => onRelease(stopAt(d.localPosition.dx).round()),
              onHorizontalDragUpdate: (d) =>
                  onScrub(stopAt(d.localPosition.dx)),
              onHorizontalDragEnd: (d) => onRelease(at.round()),
              onHorizontalDragCancel: () => onRelease(at.round()),
              child: Stack(
                clipBehavior: Clip.none,
                children: [
                  Positioned.fill(
                    child: CustomPaint(
                      painter: _EventRailPainter(
                        inset: inset,
                        count: count,
                        at: at,
                        now: now,
                        every: every,
                        trackColor: colors.dividerStrong,
                        activeColor: colors.brand,
                        passedDotColor: colors.textPrimary,
                        upcomingDotColor: colors.tabInactive,
                      ),
                    ),
                  ),
                  for (var i = 0; i <= count; i++)
                    if (labelled(i) &&
                        (i == now ||
                            (x(i) - x(now)).abs() >=
                                (labels[i].length + labels[now].length) * 3.6 +
                                    8))
                      Positioned(
                        left: i == count
                            ? null
                            : i == 0
                            ? inset - 4
                            : x(i) - 40,
                        right: i == count ? inset - 4 : null,
                        width: i == 0 || i == count ? null : 80,
                        top: 28,
                        child: Text(
                          labels[i],
                          textAlign: TextAlign.center,
                          maxLines: 1,
                          softWrap: false,
                          overflow: TextOverflow.visible,
                          style: AppTypography.textXsMedium.copyWith(
                            height: 16 / 12,
                            color: i == now
                                ? colors.textPrimary
                                : colors.textSecondary,
                            fontWeight: i == now ? FontWeight.w700 : null,
                          ),
                        ),
                      ),
                ],
              ),
            );
          },
        ),
      ),
    );
  }
}

class _EventRailPainter extends CustomPainter {
  const _EventRailPainter({
    required this.inset,
    required this.count,
    required this.at,
    required this.now,
    required this.every,
    required this.trackColor,
    required this.activeColor,
    required this.passedDotColor,
    required this.upcomingDotColor,
  });

  final double inset;
  final int count;
  final double at;
  final int now;
  final int every;
  final Color trackColor;
  final Color activeColor;
  final Color passedDotColor;
  final Color upcomingDotColor;

  static final Paint _trackPaint = Paint();
  static final Paint _activePaint = Paint();
  static final Paint _passedDotPaint = Paint();
  static final Paint _upcomingDotPaint = Paint();

  bool _labelled(int i) =>
      i == now || i == 0 || i == count || i % every == 0 && count - i >= every;

  @override
  void paint(Canvas canvas, Size size) {
    final width = size.width - inset * 2;
    if (width <= 0 || count < 1) return;

    double x(num stop) => inset + width * stop / count;

    _trackPaint.color = trackColor;
    canvas.drawRect(Rect.fromLTWH(inset, 15, width, 2), _trackPaint);

    _activePaint.color = activeColor;
    final activeWidth = width * at / count;
    if (activeWidth > 0) {
      canvas.drawRect(Rect.fromLTWH(inset, 15, activeWidth, 2), _activePaint);
    }

    _passedDotPaint.color = passedDotColor;
    _upcomingDotPaint.color = upcomingDotColor;
    for (var i = 0; i <= count; i++) {
      if (count <= 30 || _labelled(i)) {
        canvas.drawCircle(
          Offset(x(i), 16),
          3,
          i <= at + .02 ? _passedDotPaint : _upcomingDotPaint,
        );
      }
    }

    canvas.drawCircle(Offset(x(at), 16), 9, _activePaint);
  }

  @override
  bool shouldRepaint(_EventRailPainter old) =>
      old.at != at ||
      old.count != count ||
      old.now != now ||
      old.every != every ||
      old.inset != inset ||
      old.trackColor != trackColor ||
      old.activeColor != activeColor ||
      old.passedDotColor != passedDotColor ||
      old.upcomingDotColor != upcomingDotColor;
}

/// What every moment of the event page has in common: the event's name, two
/// lines of words, the picture, and what can be done under it.
class EventPageFrame extends StatelessWidget {
  const EventPageFrame({
    super.key,
    required this.title,
    required this.words,
    this.onDetails,
    required this.ground,
    this.caption,
    this.action,
    this.foot,
    this.clearCorner = false,
    this.plan,
  });

  final String title;
  final (String, String) words;
  final VoidCallback? onDetails;
  final Widget ground;

  /// "During round 7", the round in the page's stronger ink.
  final (String, String)? caption;
  final (String, VoidCallback)? action;

  /// The slider, or a button.
  final Widget? foot;

  /// The floating button of the event sits in the bottom right corner.
  final bool clearCorner;

  /// How the event is played, under the words.
  final Widget? plan;

  /// Below this the page scrolls instead of squeezing its picture.
  static double get leastHeight => sized(430);

  /// How far the page follows a larger text setting.
  static const double _largestText = 1.15;

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final corner = clearCorner ? 72.0 : 0.0;
    final safe = MediaQuery.viewPaddingOf(context).bottom;
    // The headline and two lines under it grow with the reader's text: in a
    // fixed height the last line was cut through the middle.
    final wordsHeight = math.max(
      sized(66),
      MediaQuery.textScalerOf(
        context,
      ).clamp(maxScaleFactor: _largestText).scale(sized(66)),
    );
    final page = Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        SizedBox(
          height: math.max(40, sized(40)),
          child: Padding(
            padding: const EdgeInsets.only(left: 18, right: 6),
            child: Row(
              children: [
                Expanded(
                  child: Text(
                    title,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: AppTypography.textSmMedium.copyWith(
                      color: colors.textSecondary,
                    ),
                  ),
                ),
                if (onDetails case final onDetails?)
                  _Link('Details', onDetails),
              ],
            ),
          ),
        ),
        Padding(
          padding: const EdgeInsets.fromLTRB(18, 0, 18, 10),
          child: SizedBox(
            height: wordsHeight,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                SnugText(
                  words.$1,
                  least: .64,
                  style: AppTypography.textXlBold.copyWith(
                    fontSize: 22.f,
                    height: 28 / 22,
                    color: colors.textPrimary,
                  ),
                ),
                Flexible(
                  child: Text(
                    words.$2,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: AppTypography.textSmRegular.copyWith(
                      height: 18 / 14,
                      color: colors.textPrimaryMuted,
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
        if (plan case final plan?)
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 0, 16, 12),
            child: plan,
          ),
        Expanded(child: ground),
        if (caption != null || action != null)
          SizedBox(
            // Without a slider the row itself makes room for the button.
            height: foot == null && clearCorner ? 76 : math.max(42, sized(42)),
            child: Padding(
              padding: EdgeInsets.only(
                left: 18,
                right: foot == null ? corner : 6,
              ),
              child: Row(
                children: [
                  Expanded(
                    child: caption == null
                        ? const SizedBox.shrink()
                        : Text.rich(
                            TextSpan(
                              text: caption!.$1,
                              children: [
                                TextSpan(
                                  text: caption!.$2,
                                  style: TextStyle(
                                    color: colors.textPrimary,
                                    fontWeight: FontWeight.w600,
                                  ),
                                ),
                              ],
                            ),
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: AppTypography.textSmRegular.copyWith(
                              color: colors.textSecondary,
                            ),
                          ),
                  ),
                  if (action case (final label, final onTap))
                    _Link(label, onTap),
                ],
              ),
            ),
          )
        else
          const SizedBox(height: 12),
        if (foot case final foot?)
          Padding(
            padding: EdgeInsets.only(left: 16, right: 16 + corner, bottom: 8),
            child: ConstrainedBox(
              constraints: BoxConstraints(minHeight: math.max(50, sized(50))),
              child: foot,
            ),
          ),
        SizedBox(height: safe),
      ],
    );
    return MediaQuery.withClampedTextScaling(
      maxScaleFactor: _largestText,
      child: LayoutBuilder(
        builder: (context, box) {
          final least =
              leastHeight + wordsHeight - sized(66) + (plan == null ? 0 : 74);
          return box.maxHeight >= least
              ? page
              : SingleChildScrollView(
                  child: SizedBox(height: least, child: page),
                );
        },
      ),
    );
  }
}

class _Link extends StatelessWidget {
  const _Link(this.label, this.onTap);

  final String label;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => TextButton(
    onPressed: onTap,
    style: TextButton.styleFrom(
      padding: const EdgeInsets.symmetric(horizontal: 12),
      minimumSize: const Size(44, 40),
      tapTargetSize: MaterialTapTargetSize.shrinkWrap,
    ),
    child: Text(
      label,
      style: AppTypography.textSmMedium.copyWith(
        color: context.colors.accentText,
      ),
    ),
  );
}
