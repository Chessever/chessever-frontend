import 'dart:async';
import 'dart:math' as math;

import 'package:cached_network_image/cached_network_image.dart';
import 'package:chessever2/providers/board_settings_provider_new.dart';
import 'package:chessever2/repository/rankings/rankings_repository.dart';
import 'package:chessever2/screens/collections/collections_data.dart';
import 'package:chessever2/screens/collections/collections_screen.dart';
import 'package:chessever2/screens/favorites/tabs/favorites_players_tab.dart'
    show playerPhotoProvider;
import 'package:chessever2/screens/feed/news/feed_news.dart';
import 'package:chessever2/screens/feed/news/news_cover.dart';
import 'package:chessever2/screens/feed/news/news_reader_screen.dart';
import 'package:chessever2/screens/feed/widgets/feed_format.dart'
    show feedSurname;
import 'package:chessever2/screens/for_you/discovery/discovery_share.dart';
import 'package:chessever2/screens/for_you/discovery/likes_screen.dart';
import 'package:chessever2/screens/for_you/discovery/news_screen.dart';
import 'package:chessever2/screens/for_you/discovery/providers/discovery_hub_provider.dart';
import 'package:chessever2/screens/for_you/discovery/providers/reports_provider.dart';
import 'package:chessever2/screens/for_you/discovery/reports_screen.dart';
import 'package:chessever2/screens/for_you/discovery/versus/versus_models.dart';
import 'package:chessever2/screens/for_you/discovery/versus/versus_screen.dart';
import 'package:chessever2/screens/for_you/discovery/widgets/discovery_common.dart';
import 'package:chessever2/screens/for_you/discovery/widgets/discovery_game_cards.dart';
import 'package:chessever2/screens/rankings/rankings_screen.dart';
import 'package:chessever2/services/analytics/telemetry.dart';
import 'package:chessever2/services/analytics/telemetry_events.dart';
import 'package:chessever2/theme/app_colors.dart';
import 'package:chessever2/theme/app_theme.dart' show kGreenColor2;
import 'package:chessever2/utils/consultation_pair_registry.dart';
import 'package:chessever2/utils/haptic_feedback_service.dart';
import 'package:chessever2/utils/responsive_helper.dart';
import 'package:chessever2/widgets/discovery_dot.dart';
import 'package:chessever2/widgets/federation_flag.dart';
import 'package:chessever2/widgets/hub_context_art.dart';
import 'package:chessever2/widgets/hub_tile.dart';
import 'package:chessever2/widgets/paywall/game_report_access.dart';
import 'package:chessground/chessground.dart';
import 'package:dartchess/dartchess.dart' hide File;
import 'package:flutter/material.dart';
import 'package:flutter_svg/flutter_svg.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';

/// Discovery's six sections on one screen, each named over one picture of
/// what is in it today: the day's story across the top, then the week's most
/// liked game, the newest covers, a mistake on the board, a score and the
/// three highest-rated players. Feed is the dock's and has no section here.
///
/// The name opens the section; the picture opens the thing it shows, behind
/// the same Premium guard that thing has on its own page (the liked game has
/// none), over the section it belongs to ([_enter]): Back leaves the reader there, among more of the
/// same, and only then on Discovery. A tile whose read has no answer keeps
/// the section's artwork and opens the section.
class DiscoveryHub extends StatelessWidget {
  const DiscoveryHub({super.key});

  static double get _gap => 11.sp;
  static double get _radius => 12.br;

  @override
  Widget build(BuildContext context) {
    // The tiles are pictures of a set height with a few words on them: past
    // this the words would hide what they name.
    return MediaQuery.withClampedTextScaling(
      maxScaleFactor: 1.3,
      child: LayoutBuilder(builder: _build),
    );
  }

  Widget _build(BuildContext context, BoxConstraints box) {
    final width = box.maxWidth - 2 * hubGutter;
    final half = (width - _gap) / 2;
    final tile = half * 0.8;
    Widget pair(Widget left, Widget right) => Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        SizedBox(width: half, child: left),
        SizedBox(width: _gap),
        SizedBox(width: half, child: right),
      ],
    );
    return Padding(
      padding: EdgeInsets.symmetric(horizontal: hubGutter),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          _NewsTile(height: width * (ResponsiveHelper.isTablet ? 0.39 : 0.438)),
          pair(
            _LikedTile(height: tile),
            _CollectionsTile(width: half, height: tile),
          ),
          pair(
            _AnalysisTile(width: half, height: tile),
            _HeadToHeadTile(height: tile),
          ),
          _RankingsTile(height: tile),
        ],
      ),
    );
  }
}

// ----------------------------------------------------------------- pieces

/// A tap on a section: `Content Card Opened`, its name ([content] false) or
/// what it shows.
void _log(String tile, int position, {required bool content}) =>
    Telemetry.log(TelemetryEvents.contentCardOpened, {
      'card_type': 'tile',
      'list': 'discovery',
      'tile': tile,
      'position': position,
      'source': content ? 'content' : 'title',
    });

/// Puts the reader inside [section] at once, for the thing about to open over
/// it, and answers with a context in there: opened from that, a game gives
/// the section its live updates back when it closes. The section slides away
/// like any page when they leave it.
Future<BuildContext> _enter(
  BuildContext context,
  Widget section, {
  String? name,
}) {
  final entered = Completer<BuildContext>();
  unawaited(
    Navigator.of(context).push(
      _EnteredRoute(
        settings: RouteSettings(name: name),
        builder: (inside) {
          if (!entered.isCompleted) entered.complete(inside);
          return section;
        },
      ),
    ),
  );
  return entered.future;
}

class _EnteredRoute extends MaterialPageRoute<void> {
  _EnteredRoute({required super.builder, super.settings});

  @override
  Duration get transitionDuration => Duration.zero;
}

/// A section: its name, which opens it, over what it shows.
class _Section extends StatelessWidget {
  const _Section({
    required this.tile,
    required this.position,
    required this.title,
    required this.onOpen,
    required this.child,
    this.share,
    this.trailing,
  });

  final String tile;
  final int position;
  final String title;
  final VoidCallback onOpen;
  final Widget child;

  /// Held, the name lifts into the section's own menu (open, share a link).
  final DiscoveryShareDestination? share;

  /// Stands at the end of the name's line.
  final Widget? trailing;

  @override
  Widget build(BuildContext context) {
    void open() {
      _log(tile, position, content: false);
      onOpen();
    }

    final name = Semantics(
      button: true,
      label: title,
      excludeSemantics: true,
      onTap: open,
      child: GestureDetector(
        key: ValueKey('discovery_${tile}_title'),
        behavior: HitTestBehavior.opaque,
        onTap: open,
        child: ConstrainedBox(
          constraints: BoxConstraints(minHeight: 36.sp),
          child: Row(
            children: [
              Expanded(
                child: Row(
                  children: [
                    Flexible(
                      child: FittedBox(
                        fit: BoxFit.scaleDown,
                        child: Text(
                          title,
                          maxLines: 1,
                          style: discoveryType(
                            context,
                            DiscoveryType.title,
                          ).copyWith(fontSize: 16.f),
                        ),
                      ),
                    ),
                    Icon(
                      Icons.chevron_right_rounded,
                      size: 20.ic,
                      color: context.colors.textTertiary,
                    ),
                  ],
                ),
              ),
              ?trailing,
            ],
          ),
        ),
      ),
    );
    final share = this.share;
    return DiscoveryDotAnchor(
      id: 'discovery.tile.$tile',
      offset: const Offset(-12, 12),
      // The tile opens a page, so a bubble would point at nothing.
      message: DiscoveryDotMessage.snack,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        mainAxisSize: MainAxisSize.min,
        children: [
          // Closer to its own picture than to the one above it.
          if (position > 0) SizedBox(height: 12.sp),
          if (share == null)
            name
          else
            DiscoveryTileShare(component: share, onOpen: open, child: name),
          child,
        ],
      ),
    );
  }
}

/// The picture half of a section: presses in, opens what it shows.
class _Picture extends StatelessWidget {
  const _Picture({
    required this.tile,
    required this.position,
    required this.label,
    required this.onTap,
    required this.height,
    required this.child,
  });

  final String tile;
  final int position;
  final String label;
  final VoidCallback onTap;
  final double height;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    void open() {
      _log(tile, position, content: true);
      onTap();
    }

    return Semantics(
      button: true,
      label: label,
      excludeSemantics: true,
      onTap: open,
      child: HubTilePress(
        key: ValueKey('discovery_${tile}_tile'),
        onTap: open,
        child: SizedBox(
          height: height,
          child: ClipRRect(
            borderRadius: BorderRadius.circular(DiscoveryHub._radius),
            child: ColoredBox(color: context.colors.surface, child: child),
          ),
        ),
      ),
    );
  }
}

/// The section's artwork, where a read has no answer; nothing while it is
/// still on its way.
class _Art extends StatelessWidget {
  const _Art(this.scene, {required this.waiting});
  final HubScene scene;
  final bool waiting;

  @override
  Widget build(BuildContext context) =>
      waiting ? const SizedBox.expand() : HubSceneBackdrop(scene: scene);
}

/// A player's photo filling its box, the flag when there is none.
class _Portrait extends ConsumerWidget {
  const _Portrait({required this.fideId, required this.federation});
  final int? fideId;
  final String? federation;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final photo = ref.watch(playerPhotoProvider(fideId)).valueOrNull;
    final flag = Padding(
      padding: EdgeInsets.all(12.sp),
      child: FederationFlag.contained(federation: federation),
    );
    return ColoredBox(
      color: context.colors.surfaceRecessed,
      child: photo == null || photo.isEmpty
          ? flag
          : CachedNetworkImage(
              imageUrl: photo,
              memCacheWidth:
                  (MediaQuery.sizeOf(context).width *
                          0.5 *
                          MediaQuery.devicePixelRatioOf(context))
                      .ceil()
                      .clamp(64, 512),
              fit: BoxFit.cover,
              alignment: const Alignment(0, -0.7),
              fadeInDuration: const Duration(milliseconds: 180),
              placeholder: (_, _) => const SizedBox.expand(),
              errorWidget: (_, _, _) => flag,
            ),
    );
  }
}

/// Darkens the foot of a picture for the words on it.
class _Scrim extends StatelessWidget {
  const _Scrim({required this.child, this.top = 0});
  final Widget child;
  final double top;

  @override
  Widget build(BuildContext context) => DecoratedBox(
    decoration: const BoxDecoration(
      gradient: LinearGradient(
        begin: Alignment.topCenter,
        end: Alignment.bottomCenter,
        colors: [Color(0x00000000), Color(0x9E000000), Color(0xEB000000)],
        stops: [0, 0.36, 1],
      ),
    ),
    child: Padding(
      padding: EdgeInsets.only(top: top),
      child: child,
    ),
  );
}

/// One line of words along the foot of a picture, set smaller when long.
class _Caption extends StatelessWidget {
  const _Caption(this.text);
  final InlineSpan text;

  /// How much of the picture's foot the words take.
  static double height(BuildContext context) =>
      12.sp + MediaQuery.textScalerOf(context).scale(14.f) * 1.25;

  @override
  Widget build(BuildContext context) => Positioned(
    left: 0,
    right: 0,
    bottom: 0,
    child: _Scrim(
      top: 22.sp,
      child: Padding(
        padding: EdgeInsets.fromLTRB(10.sp, 0, 10.sp, 9.sp),
        child: FittedBox(
          fit: BoxFit.scaleDown,
          alignment: Alignment.centerLeft,
          child: Text.rich(
            text,
            maxLines: 1,
            style: discoveryType(
              context,
              DiscoveryType.title,
              color: kHubTileOnMedia,
            ).copyWith(fontSize: 14.f, height: 1.25),
          ),
        ),
      ),
    ),
  );
}

// ------------------------------------------------------------------- news

class _NewsTile extends ConsumerWidget {
  const _NewsTile({required this.height});
  final double height;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final news = ref.watch(feedNewsProvider);
    final story = leadStory(news.valueOrNull ?? const []);
    void openAll() => unawaited(NewsScreen.open(context));
    return _Section(
      tile: 'news',
      position: 0,
      title: 'News',
      share: DiscoveryShareDestination.news,
      onOpen: openAll,
      child: _Picture(
        tile: 'news',
        position: 0,
        height: height,
        label: story == null ? 'News' : story.title,
        onTap: story == null
            ? openAll
            : () async {
                HapticFeedbackService.cardTap();
                final inside = await _enter(
                  context,
                  const NewsScreen(),
                  name: '/news',
                );
                if (!inside.mounted) return;
                unawaited(NewsReaderScreen.open(inside, story));
              },
        child: story == null
            ? _Art(HubScene.news, waiting: news.isLoading)
            : Stack(
                fit: StackFit.expand,
                children: [
                  NewsCover(imageUrl: story.imageUrl, fadeBottom: 0),
                  Positioned(
                    left: 0,
                    right: 0,
                    bottom: 0,
                    child: _Scrim(
                      top: 36.sp,
                      child: Padding(
                        padding: EdgeInsets.fromLTRB(14.sp, 0, 14.sp, 12.sp),
                        child: Text(
                          storyHeadline(story.title),
                          maxLines: 3,
                          overflow: TextOverflow.ellipsis,
                          style: discoveryType(
                            context,
                            DiscoveryType.title,
                            color: kHubTileOnMedia,
                          ).copyWith(fontSize: 18.f, height: 1.2),
                        ),
                      ),
                    ),
                  ),
                ],
              ),
      ),
    );
  }
}

// ------------------------------------------------------------- most liked

class _LikedTile extends ConsumerWidget {
  const _LikedTile({required this.height});
  final double height;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final liked = ref.watch(discoveryLikedLeadProvider);
    final entry = liked.valueOrNull;
    final players = [?entry?.game.whitePlayer, ?entry?.game.blackPlayer];
    void openAll() => unawaited(LikesScreen.open(context));

    Future<void> openGame() async {
      HapticFeedbackService.cardTap();
      final inside = await _enter(context, const LikesScreen());
      // Free for everyone ([isFreeLikedGame]).
      if (!inside.mounted || !context.mounted) return;
      openDiscoveryGame(
        inside,
        ref,
        [entry!.game],
        0,
        teachDiscoveryLikes: true,
      );
    }

    return _Section(
      tile: 'likes',
      position: 1,
      title: 'Most liked',
      share: DiscoveryShareDestination.likes,
      trailing: entry == null ? null : _Hearts(entry.likes),
      onOpen: openAll,
      child: _Picture(
        tile: 'likes',
        position: 1,
        height: height,
        label: entry == null
            ? 'Most liked'
            : '${entry.game.whitePlayer.name} against '
                  '${entry.game.blackPlayer.name}, ${entry.likes} likes',
        onTap: entry == null ? openAll : () => unawaited(openGame()),
        child: entry == null
            ? _Art(HubScene.mostLiked, waiting: liked.isLoading)
            : Stack(
                fit: StackFit.expand,
                children: [
                  Row(
                    children: [
                      for (final (index, player) in players.indexed) ...[
                        if (index > 0) SizedBox(width: 2.sp),
                        Expanded(
                          child: SizedBox(
                            height: double.infinity,
                            child: _Portrait(
                              fideId: player.fideId,
                              federation: player.federation,
                            ),
                          ),
                        ),
                      ],
                    ],
                  ),
                  _Caption(
                    TextSpan(
                      text: [
                        for (final player in players)
                          resolveConsultationPair(
                                player,
                                entry.game.tourId,
                              )?.shortLabel ??
                              feedSurname(player.name),
                      ].join(' – '),
                    ),
                  ),
                ],
              ),
      ),
    );
  }
}

/// How many liked it, beside the section's name.
class _Hearts extends StatelessWidget {
  const _Hearts(this.count);
  final int count;

  @override
  Widget build(BuildContext context) => Padding(
    padding: EdgeInsets.only(right: 2.sp),
    child: Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Icon(Icons.favorite_rounded, size: 16.ic, color: context.colors.danger),
        SizedBox(width: 4.sp),
        Text(
          '$count',
          style: discoveryType(
            context,
            DiscoveryType.body,
            weight: FontWeight.w700,
            tabular: true,
          ),
        ),
      ],
    ),
  );
}

// ------------------------------------------------------------ collections

class _CollectionsTile extends ConsumerWidget {
  const _CollectionsTile({required this.width, required this.height});
  final double width;
  final double height;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final list = ref.watch(discoveryShelfProvider);
    final shown = (list.valueOrNull ?? const <Collection>[]).take(3).toList();
    void openAll() => unawaited(CollectionsScreen.open(context));
    return _Section(
      tile: 'collections',
      position: 2,
      title: 'Collections',
      share: DiscoveryShareDestination.collections,
      onOpen: openAll,
      child: _Picture(
        tile: 'collections',
        position: 2,
        height: height,
        label: [
          'Collections',
          for (final collection in shown) collection.title,
        ].join(', '),
        onTap: openAll,
        child: shown.isEmpty
            ? _Art(HubScene.collections, waiting: list.isLoading)
            : _Covers(shown, width: width, height: height),
      ),
    );
  }
}

/// The first of [collections] standing in front, the next two leaning behind
/// it in its shade.
class _Covers extends StatelessWidget {
  const _Covers(this.collections, {required this.width, required this.height});
  final List<Collection> collections;
  final double width;
  final double height;

  @override
  Widget build(BuildContext context) {
    Widget cover(Collection collection, double side, {bool behind = false}) {
      final pixels = (side * MediaQuery.devicePixelRatioOf(context)).round();
      final picture = CollectionCover(
        collection: collection,
        cacheWidth: pixels,
      );
      return ClipRRect(
        borderRadius: BorderRadius.circular(4.br),
        child: SizedBox(
          width: side,
          height: side * 1.5,
          child: behind
              ? ColorFiltered(
                  colorFilter: const ColorFilter.mode(
                    Color(0x73000000),
                    BlendMode.srcATop,
                  ),
                  child: picture,
                )
              : picture,
        ),
      );
    }

    final front = width * 0.46;
    final back = width * 0.4;
    return Stack(
      children: [
        for (final (index, collection) in collections.skip(1).indexed)
          Positioned(
            left: index == 0 ? width * 0.05 : null,
            right: index == 0 ? null : width * 0.05,
            top: height * 0.21,
            child: Transform.rotate(
              angle: index == 0 ? -0.14 : 0.14,
              child: cover(collection, back, behind: true),
            ),
          ),
        Positioned(
          left: (width - front) / 2,
          top: height * 0.09,
          child: DecoratedBox(
            decoration: const BoxDecoration(
              boxShadow: [
                BoxShadow(
                  color: Color(0xB3000000),
                  blurRadius: 20,
                  offset: Offset(0, 4),
                ),
              ],
            ),
            child: cover(collections.first, front),
          ),
        ),
      ],
    );
  }
}

// --------------------------------------------------------------- analysis

class _AnalysisTile extends ConsumerWidget {
  const _AnalysisTile({required this.width, required this.height});
  final double width;
  final double height;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final read = ref.watch(discoveryMissProvider);
    final miss = read.valueOrNull;
    void openAll() => unawaited(ReportsScreen.open(context));

    Future<void> openGame() async {
      HapticFeedbackService.cardTap();
      final inside = await _enter(context, const ReportsScreen());
      if (!inside.mounted || !await ensureGameReportAccess(inside)) return;
      if (!inside.mounted || !context.mounted) return;
      openDiscoveryGame(
        inside,
        ref,
        [miss!.game],
        0,
        initialMoveIndexByGameId: reportBoardMovesBeforeMoment({
          miss.game.gameId: miss.move.ply,
        }),
      );
    }

    final name = miss == null
        ? ''
        : resolveConsultationPair(miss.player, miss.game.tourId)?.shortLabel ??
              feedSurname(miss.player.name);
    return _Section(
      tile: 'reports',
      position: 3,
      title: 'Analysis',
      share: DiscoveryShareDestination.reports,
      onOpen: openAll,
      child: _Picture(
        tile: 'reports',
        position: 3,
        height: height,
        label: miss == null ? 'Analysis' : '$name missed ${miss.move.bestSan}',
        onTap: miss == null ? openAll : () => unawaited(openGame()),
        child: miss == null
            ? _Art(HubScene.reports, waiting: read.isLoading)
            : Stack(
                children: [
                  _MissBoard(
                    move: miss.move,
                    width: width,
                    height: height,
                    foot: _Caption.height(context),
                  ),
                  _Caption(
                    TextSpan(
                      text: '$name missed ',
                      children: [
                        TextSpan(
                          text: miss.move.bestSan,
                          style: const TextStyle(color: kGreenColor2),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
      ),
    );
  }
}

/// A close-up of the position after the mistake, `??` on it and an arrow
/// along the move that was better. Both stand clear of the [foot] the words
/// take; the board is shown smaller, down to its full width, when they are
/// far apart.
class _MissBoard extends ConsumerWidget {
  const _MissBoard({
    required this.move,
    required this.width,
    required this.height,
    required this.foot,
  });
  final MissedMove move;
  final double width;
  final double height;
  final double foot;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final settings =
        ref.watch(boardSettingsProviderNew).valueOrNull ??
        const BoardSettingsNew();
    final played = Move.parse(move.playedUci);
    final best = Move.parse(move.bestUci);
    if (played is! NormalMove || best is! NormalMove) {
      return const SizedBox.shrink();
    }
    final seen = [played.to, best.from, best.to];
    final files = [for (final square in seen) square.file.value]..sort();
    final rows = [for (final square in seen) 7 - square.rank.value]..sort();
    // Squares across the tile: few enough to read, enough to hold them all.
    final clear = (height - foot) / width;
    final across = [
      5.6,
      files.last - files.first + 1.4,
      (rows.last - rows.first + 1) / clear,
    ].reduce(math.max).clamp(5.6, 8.0);
    final down = across * clear;
    final left = ((files.first + files.last + 1 - across) / 2).clamp(
      0.0,
      8 - across,
    );
    final top = ((rows.first + rows.last + 1 - down) / 2).clamp(0.0, 8 - down);
    final square = width / across;
    final size = 8 * square;
    final badge = square * 0.72;
    return Positioned(
      left: -left * square,
      top: -top * square,
      width: size,
      height: size,
      child: Stack(
        children: [
          StaticChessboard(
            size: size,
            orientation: Side.white,
            fen: move.fen,
            lastMove: played,
            shapes: {
              Arrow(color: kGreenColor2, orig: best.from, dest: best.to),
            },
            settings: StaticChessboardSettings(
              colorScheme: settings.colorScheme,
              pieceAssets: settings.pieceAssets,
            ),
          ),
          Positioned(
            left: ((played.to.file.value + 1) * square - badge * 0.62).clamp(
              0,
              size - badge,
            ),
            top: ((7 - played.to.rank.value) * square - badge * 0.38).clamp(
              0,
              size - badge,
            ),
            // Drawn as it is: the shared SVG widget tints icons to the
            // theme's ink, which would fill this one in.
            child: SvgPicture.asset(
              'assets/svgs/blunder.svg',
              width: badge,
              height: badge,
            ),
          ),
        ],
      ),
    );
  }
}

// ----------------------------------------------------------- head to head

class _HeadToHeadTile extends ConsumerWidget {
  const _HeadToHeadTile({required this.height});
  final double height;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final read = ref.watch(discoveryMatchupProvider);
    final matchup = read.valueOrNull;
    // The picture opens the two players on it.
    void open() =>
        unawaited(VersusScreen.open(context, featured: matchup?.pair));

    Widget face(VersusSide side) => ClipOval(
      child: SizedBox.square(
        dimension: height * 0.45,
        child: _Portrait(fideId: side.fideId, federation: side.federation),
      ),
    );

    return _Section(
      tile: 'versus',
      position: 4,
      title: 'Head to Head',
      // The title opens the page itself: two empty sides to fill.
      onOpen: () => unawaited(VersusScreen.open(context)),
      child: _Picture(
        tile: 'versus',
        position: 4,
        height: height,
        label: matchup == null
            ? 'Head to Head'
            : '${feedSurname(matchup.pair.a.name)} '
                  '${versusPoints(matchup.aPoints)}, '
                  '${feedSurname(matchup.pair.b.name)} '
                  '${versusPoints(matchup.bPoints)}, '
                  '${matchup.games} games',
        onTap: open,
        child: matchup == null
            ? _Art(HubScene.versus, waiting: read.isLoading)
            : Padding(
                padding: EdgeInsets.fromLTRB(12.sp, 12.sp, 12.sp, 10.sp),
                child: Column(
                  children: [
                    Row(
                      mainAxisAlignment: MainAxisAlignment.spaceEvenly,
                      children: [face(matchup.pair.a), face(matchup.pair.b)],
                    ),
                    SizedBox(height: 6.sp),
                    Expanded(
                      child: FittedBox(
                        fit: BoxFit.scaleDown,
                        child: Column(
                          children: [
                            Text.rich(
                              TextSpan(
                                children: [
                                  TextSpan(
                                    text: versusPoints(matchup.aPoints),
                                  ),
                                  const TextSpan(text: ' – '),
                                  TextSpan(
                                    text: versusPoints(matchup.bPoints),
                                  ),
                                ],
                              ),
                              maxLines: 1,
                              style: discoveryType(
                                context,
                                DiscoveryType.display,
                                tabular: true,
                              ),
                            ),
                            Text(
                              '${feedSurname(matchup.pair.a.name)} – '
                              '${feedSurname(matchup.pair.b.name)}',
                              maxLines: 1,
                              style: discoveryType(
                                context,
                                DiscoveryType.meta,
                                color: context.colors.textSecondary,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ],
                ),
              ),
      ),
    );
  }
}

// --------------------------------------------------------------- rankings

/// The three highest-rated players, across the foot of the page.
class _RankingsTile extends ConsumerWidget {
  const _RankingsTile({required this.height});
  final double height;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final read = ref.watch(rankingsPodiumProvider);
    final podium = read.valueOrNull ?? const <RankedPlayer>[];
    void open() => unawaited(RankingsScreen.open(context));
    return _Section(
      tile: 'rankings',
      position: 5,
      title: 'Rankings',
      onOpen: open,
      child: _Picture(
        tile: 'rankings',
        position: 5,
        height: height,
        label: [
          'Rankings',
          for (final player in podium)
            '${feedSurname(player.name)} ${player.rating}',
        ].join(', '),
        onTap: open,
        child: podium.isEmpty
            ? read.isLoading
                  ? const SizedBox.expand()
                  : Icon(
                      Icons.leaderboard_outlined,
                      size: 40.ic,
                      color: context.colors.textTertiary,
                    )
            : Row(
                children: [
                  for (final (index, player) in podium.indexed) ...[
                    if (index > 0) SizedBox(width: 2.sp),
                    Expanded(
                      child: Stack(
                        fit: StackFit.expand,
                        children: [
                          _Portrait(
                            fideId: player.fideId,
                            federation: player.federation,
                          ),
                          _Caption(
                            TextSpan(
                              text: '${feedSurname(player.name)} ',
                              children: [
                                TextSpan(
                                  text: '${player.rating ?? ''}',
                                  style: const TextStyle(
                                    fontWeight: FontWeight.w400,
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ],
                      ),
                    ),
                  ],
                ],
              ),
      ),
    );
  }
}
