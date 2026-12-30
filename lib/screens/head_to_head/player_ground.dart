import 'dart:async';
import 'dart:math' as math;

import 'package:chessever2/providers/favorite_players_provider.dart';
import 'package:chessever2/screens/favorites/tabs/favorites_players_tab.dart'
    show playerPhotoProvider;
import 'package:chessever2/screens/head_to_head/head_to_head_event.dart'
    show eventPlayerKey;
import 'package:chessever2/screens/head_to_head/shirt_color.dart';
import 'package:chessever2/screens/head_to_head/text_measure.dart';
import 'package:chessever2/screens/my_space/widgets/space_avatar.dart'
    show spaceInitials;
import 'package:chessever2/screens/search/search_page_sections.dart'
    show toggleSearchPlayerFavorite;
import 'package:chessever2/screens/standings/player_standing_model.dart';
import 'package:chessever2/screens/standings/providers/player_utils_provider.dart'
    show storedFavoriteFor;
import 'package:chessever2/screens/tour_detail/games_tour/models/games_tour_model.dart';
import 'package:chessever2/theme/app_colors.dart';
import 'package:chessever2/utils/app_typography.dart';
import 'package:chessever2/utils/responsive_helper.dart';
import 'package:chessever2/utils/svg_asset.dart';
import 'package:chessever2/widgets/federation_flag.dart';
import 'package:chessever2/widgets/retrying_network_image.dart';
import 'package:chessever2/widgets/svg_widget.dart';
import 'package:flutter/material.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';

String playerInitials(String name) => spaceInitials(name);

/// A height or a face that grows with the app's own type, so a tablet's
/// larger words keep their room.
double sized(double value) => value * (14.f / 14);

/// The whole portrait instead of the square the app's avatars cut out of its
/// middle: hair and shoulders included, and sharp when drawn large.
String wholePhoto(String url) => url.replaceFirst(
  'width=300&height=300&resize=cover',
  'width=480&height=600&resize=contain',
);

/// The ground a player stands on: the colour of their shirt, or their own
/// fallback while there is no photo. Set [whole] to false on square-avatar
/// surfaces (`FaceSquare`) so both the avatar and shirt sampler share one
/// transformed CDN image.
Color watchGround(WidgetRef ref, PlayerCard player, {bool whole = true}) {
  final url = ref.watch(playerPhotoProvider(player.fideId)).valueOrNull;
  if (url == null || url.isEmpty) return groundFor(eventPlayerKey(player));
  final photo = whole ? wholePhoto(url) : url;
  return cachedShirtColor(photo) ??
      ref.watch(shirtColorProvider(photo)).valueOrNull ??
      groundFor(eventPlayerKey(player));
}

/// One line that gets smaller before it is cut: down to [least] of its size.
class SnugText extends StatefulWidget {
  const SnugText(
    this.text, {
    super.key,
    required this.style,
    this.least = .7,
    this.align = TextAlign.start,
    this.fades = false,
  });

  final String text;
  final TextStyle style;
  final double least;
  final TextAlign align;

  /// A player's name fades at its end instead of ending in dots.
  final bool fades;

  @override
  State<SnugText> createState() => _SnugTextState();
}

class _SnugTextState extends State<SnugText> {
  final _measured = TextMeasure();

  @override
  void dispose() {
    _measured.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, box) {
      final SnugText(:text, :style, :least, :align, :fades) = widget;
      // As Text draws it: the inherited letter spacing counts too.
      final width = _measured
          .line(
            text,
            DefaultTextStyle.of(context).style.merge(style),
            direction: Directionality.of(context),
            scaler: MediaQuery.textScalerOf(context),
          )
          .width;
      final fits = width == 0 || !box.maxWidth.isFinite
          ? 1.0
          : (box.maxWidth / width).clamp(least, 1.0);
      return Text(
        text,
        maxLines: 1,
        softWrap: false,
        overflow: fades ? TextOverflow.fade : TextOverflow.ellipsis,
        textAlign: align,
        style: fits == 1
            ? style
            // A hair under the measured size: rounding must not cut it.
            : style.copyWith(fontSize: style.fontSize! * fits * .99),
      );
    },
  );
}

/// Grey and darker: the player who lost.
const _faded = ColorFilter.matrix([
  .186, .366, .068, 0, 0, //
  .186, .366, .068, 0, 0, //
  .186, .366, .068, 0, 0, //
  0, 0, 0, 1, 0, //
]);

/// The ground of the player who lost.
Color fadedGround(Color ground) =>
    Color.lerp(ground, const Color(0xFF1E1E21), .85)!;

/// A player's photo, whole, on the colour of their shirt. Our photos are
/// close portraits: filling a tall half would cut the face, so the photo
/// keeps the half's width and runs out into its ground.
class PlayerGround extends ConsumerWidget {
  const PlayerGround({
    super.key,
    required this.player,
    required this.ground,
    required this.photoHeight,
    this.faded = false,
    this.photoWidth,
    this.fades = true,
  });

  final PlayerCard player;
  final Color ground;

  /// The photo runs out into the ground under it; without, it fills its box.
  final bool fades;

  /// How far down the photo may reach.
  final double photoHeight;

  /// The photo's width when it is not the box's own.
  final double? photoWidth;
  final bool faded;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final url = ref.watch(playerPhotoProvider(player.fideId)).valueOrNull;
    final color = faded ? fadedGround(ground) : ground;
    return TweenAnimationBuilder<Color?>(
      tween: ColorTween(end: color),
      duration: const Duration(milliseconds: 260),
      builder: (context, shown, child) => _Ground(
        color: shown ?? color,
        child: ColoredBox(color: shown ?? color, child: child),
      ),
      child: LayoutBuilder(
        builder: (context, box) {
          final width = photoWidth ?? box.maxWidth;
          // In a tall half the photo comes a quarter closer, so that it does not
          // end far above the name.
          final height = fades
              ? math.min(photoHeight, width * 1.25 * 1.25)
              : photoHeight;
          // Where the photo would be, clear of the name: the box itself is
          // tight, so without the Align the height would not count.
          final initials = Align(
            alignment: Alignment.topCenter,
            child: SizedBox(
              height: photoHeight,
              child: Center(
                child: Text(
                  playerInitials(player.name),
                  textScaler: TextScaler.noScaling,
                  style: AppTypography.displayLgBold.copyWith(
                    fontSize: math.min(sized(64), width * .4),
                    color: Colors.white.withValues(alpha: faded ? .18 : .35),
                  ),
                ),
              ),
            ),
          );
          if (url == null || url.isEmpty) return initials;
          // The photo's own box can be shorter than the room the initials
          // stand in: they keep that room, so they do not move while it loads.
          final standing = OverflowBox(
            alignment: Alignment.topCenter,
            minHeight: photoHeight,
            maxHeight: photoHeight,
            child: initials,
          );
          return RepaintBoundary(
            child: ClipRect(
              child: OverflowBox(
                alignment: Alignment.topCenter,
                maxWidth: math.max(width, box.maxWidth),
                maxHeight: math.max(height, box.maxHeight),
                child: Align(
                  alignment: Alignment.topCenter,
                  child: SizedBox(
                    width: width,
                    height: height,
                    child: RetryingNetworkImage(
                      imageUrl: wholePhoto(url),
                      // One size whatever the width: a ground that grows or
                      // shrinks must not decode its photo again on every frame.
                      memCacheWidth: 480,
                      placeholder: (_) => standing,
                      errorWidget: (_) => standing,
                      imageBuilder: (context, provider) {
                        Widget photo = Image(
                          image: provider,
                          width: width,
                          height: height,
                          fit: BoxFit.cover,
                          alignment: const Alignment(0, -.85),
                          filterQuality: FilterQuality.medium,
                        );
                        if (faded) {
                          photo = ColorFiltered(
                            colorFilter: _faded,
                            child: photo,
                          );
                        }
                        if (!fades) return photo;
                        final ground = _Ground.of(context);
                        // The ground laid over the photo's foot looks as a mask
                        // on the photo would, without a layer for it.
                        return Stack(
                          fit: StackFit.expand,
                          children: [
                            // Clear of the edge: the shade ends between two
                            // pixels and would leave a thin line of photo there.
                            Padding(
                              padding: const EdgeInsets.only(bottom: 2),
                              child: photo,
                            ),
                            Positioned.fill(
                              child: DecoratedBox(
                                decoration: BoxDecoration(
                                  gradient: LinearGradient(
                                    begin: Alignment.topCenter,
                                    end: Alignment.bottomCenter,
                                    colors: [
                                      ground.withValues(alpha: 0),
                                      ground.withValues(alpha: 0),
                                      ground,
                                    ],
                                    stops: const [0, .6, .98],
                                  ),
                                ),
                              ),
                            ),
                          ],
                        );
                      },
                    ),
                  ),
                ),
              ),
            ),
          );
        },
      ),
    );
  }
}

/// The ground under a photo as it stands now, on its way from one colour to
/// the next: the photo runs out into this very colour.
class _Ground extends InheritedWidget {
  const _Ground({required this.color, required super.child});

  final Color color;

  static Color of(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<_Ground>()!.color;

  @override
  bool updateShouldNotify(_Ground old) => old.color != color;
}

/// Name over flag, title and rating.
class PlayerNameplate extends StatelessWidget {
  const PlayerNameplate({
    super.key,
    required this.player,
    required this.name,
    this.right = false,
    this.faded = false,
  });

  final PlayerCard player;
  final String name;
  final bool right;
  final bool faded;

  @override
  Widget build(BuildContext context) {
    final ink = Colors.white.withValues(alpha: faded ? .6 : 1);
    final federation = player.countryCode.trim().isNotEmpty
        ? player.countryCode
        : player.federation;
    final about = [
      if (player.title.isNotEmpty) player.title,
      if (player.rating > 0) '${player.rating}',
    ].join(' ');
    return Column(
      crossAxisAlignment: right
          ? CrossAxisAlignment.end
          : CrossAxisAlignment.start,
      children: [
        SnugText(
          name,
          least: .62,
          fades: true,
          align: right ? TextAlign.end : TextAlign.start,
          style: AppTypography.textLgBold.copyWith(height: 22 / 18, color: ink),
        ),
        const SizedBox(height: 1),
        Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            if (federation.trim().isNotEmpty) ...[
              FederationFlag(
                federation: federation,
                width: sized(16),
                height: sized(12),
                borderRadius: BorderRadius.circular(1.5),
              ),
              const SizedBox(width: 6),
            ],
            Flexible(
              child: Text(
                about,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: AppTypography.textXsMedium.copyWith(
                  fontSize: 13.f,
                  height: 18 / 13,
                  color: ink.withValues(alpha: faded ? .5 : .75),
                ),
              ),
            ),
          ],
        ),
      ],
    );
  }
}

/// The heart that follows a player, as everywhere in the app.
class PlayerHeart extends ConsumerStatefulWidget {
  const PlayerHeart({super.key, required this.player});

  final PlayerCard player;

  @override
  ConsumerState<PlayerHeart> createState() => _PlayerHeartState();
}

class _PlayerHeartState extends ConsumerState<PlayerHeart> {
  bool? _tapped;

  @override
  void didUpdateWidget(PlayerHeart old) {
    super.didUpdateWidget(old);
    if (old.player.fideId != widget.player.fideId ||
        old.player.name != widget.player.name) {
      _tapped = null;
    }
  }

  @override
  Widget build(BuildContext context) {
    final player = widget.player;
    // Whether they are followed, and no more: another player's heart changes
    // the list without building this one again.
    final followed = favoritePlayersProviderNew.select(
      (favorites) => favorites.maybeWhen(
        data: (players) =>
            storedFavoriteFor(
              players,
              fideId: player.fideId?.toString(),
              name: player.name,
              countryCode: player.countryCode,
            ) !=
            null,
        orElse: () => false,
        skipLoadingOnRefresh: true,
        skipLoadingOnReload: true,
      ),
    );
    final stored = ref.watch(followed);
    // The stored answer has caught up with the tap; the watch above builds.
    ref.listen(followed, (_, next) {
      if (_tapped == next) _tapped = null;
    });
    final on = _tapped ?? stored;

    Future<void> toggle() async {
      setState(() => _tapped = !on);
      await toggleSearchPlayerFavorite(
        context,
        ref,
        PlayerStandingModel(
          countryCode: player.countryCode,
          title: player.title.isEmpty ? null : player.title,
          name: player.name,
          score: player.rating,
          scoreChange: 0,
          matchScore: null,
          fideId: player.fideId,
          gamebasePlayerId: player.gamebasePlayerId,
        ),
        isFavorite: stored,
        analyticsSource: 'head_to_head',
      );
      if (mounted) setState(() => _tapped = null);
    }

    return Semantics(
      button: true,
      toggled: on,
      label: on
          ? 'Remove ${player.name} from favorites'
          : 'Add ${player.name} to favorites',
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: () => unawaited(toggle()),
        child: ExcludeSemantics(
          child: SizedBox.square(
            dimension: 48,
            child: Center(
              child: DecoratedBox(
                // A light photo behind a white outline needs its shade.
                decoration: const BoxDecoration(
                  shape: BoxShape.circle,
                  boxShadow: [
                    BoxShadow(color: Color(0x66000000), blurRadius: 14),
                  ],
                ),
                child: SvgWidget(
                  on ? SvgAsset.favouriteRedIcon : SvgAsset.favouriteIcon2,
                  height: 22,
                  width: 22,
                  preserveOriginalColors: on,
                  colorFilter: on
                      ? null
                      : const ColorFilter.mode(Colors.white, BlendMode.srcIn),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// A result over the photos; with [onTap], a small button.
class ResultPill extends StatelessWidget {
  const ResultPill({super.key, required this.text, this.onTap});

  final String text;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) => Semantics(
    button: onTap != null,
    child: GestureDetector(
      onTap: onTap,
      child: TweenAnimationBuilder<double>(
        key: ValueKey(text),
        tween: Tween(begin: .6, end: 1),
        duration: MediaQuery.disableAnimationsOf(context)
            ? Duration.zero
            : const Duration(milliseconds: 380),
        curve: Curves.easeOutBack,
        builder: (context, scale, child) =>
            Transform.scale(scale: scale, child: child),
        child: Container(
          padding: EdgeInsets.symmetric(
            horizontal: 14,
            vertical: onTap == null ? 4 : 9,
          ),
          decoration: BoxDecoration(
            color: const Color(0xFF0C0C0E),
            borderRadius: BorderRadius.circular(20),
          ),
          child: Text(
            text,
            style: AppTypography.textMdBold.copyWith(
              fontSize: onTap == null ? 16.f : 14.f,
              height: 20 / 16,
              color: Colors.white,
            ),
          ),
        ),
      ),
    ),
  );
}

class PlayButton extends StatelessWidget {
  const PlayButton({
    super.key,
    required this.playing,
    required this.label,
    required this.onPressed,
  });

  final bool playing;
  final String label;
  final VoidCallback onPressed;

  @override
  Widget build(BuildContext context) => Semantics(
    button: true,
    label: playing ? 'Pause' : label,
    child: GestureDetector(
      onTap: onPressed,
      child: CircleAvatar(
        radius: sized(23),
        backgroundColor: context.colors.brand,
        child: Icon(
          playing ? Icons.pause_rounded : Icons.play_arrow_rounded,
          size: sized(28),
          color: context.colors.inkOnAccent,
        ),
      ),
    ),
  );
}
