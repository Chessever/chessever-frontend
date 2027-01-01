import 'dart:async';
import 'dart:collection';
import 'dart:math' as math;

import 'package:chessever2/main.dart' show routeObserver;
import 'package:chessever2/providers/favorite_players_provider.dart';
import 'package:chessever2/providers/game_list_live_first_provider.dart';
import 'package:chessever2/providers/live_game_ids_provider.dart'
    show LiveGameIdsNotifier;
import 'package:chessever2/repository/favorites/models/favorite_player.dart';
import 'package:chessever2/screens/chessboard/provider/game_pgn_stream_provider.dart';
import 'package:chessever2/screens/chessboard/widgets/chess_board_from_fen_new.dart';
import 'package:chessever2/screens/favorites/story/favorite_stories_provider.dart';
import 'package:chessever2/screens/favorites/story/favorite_story.dart';
import 'package:chessever2/screens/favorites/story/live_story.dart';
import 'package:chessever2/screens/favorites/story/player_bell.dart';
import 'package:chessever2/screens/favorites/story/score_strip.dart';
import 'package:chessever2/screens/favorites/story/story_face.dart';
import 'package:chessever2/screens/favorites/story/story_text.dart';
import 'package:chessever2/screens/favorites/widgets/collection_inks.dart';
import 'package:chessever2/screens/tour_detail/games_tour/models/games_tour_model.dart';
import 'package:chessever2/theme/app_colors.dart';
import 'package:chessever2/utils/app_typography.dart';
import 'package:chessever2/utils/haptic_feedback_service.dart';
import 'package:chessever2/utils/responsive_helper.dart';
import 'package:chessever2/utils/text_scale.dart';
import 'package:chessever2/widgets/federation_flag.dart';
import 'package:chessever2/widgets/paywall/past_game_access.dart';
import 'package:dartchess/dartchess.dart';
import 'package:flutter/material.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:intl/intl.dart' show DateFormat, Intl;

/// One followed player up close: their last games on a board, one score per
/// game. The other favorites are a swipe away.
Route<void> favoritePlayerCardsRoute({
  required List<FavoriteStory> stories,
  required FavoriteStory first,
  required LiveGamesBatchKey liveBatch,
  required void Function(BuildContext context, List<StoryGame> games, int index)
  onOpenGame,
  required void Function(BuildContext context, FavoriteStory story) onProfile,
  required Future<bool> Function(BuildContext context, FavoriteStory story)
  onRemove,
}) => PageRouteBuilder<void>(
  settings: const RouteSettings(name: 'favorite_player_cards'),
  transitionDuration: const Duration(milliseconds: 220),
  reverseTransitionDuration: const Duration(milliseconds: 180),
  pageBuilder: (_, _, _) => FavoritePlayerCards(
    stories: stories,
    first: first,
    liveBatch: liveBatch,
    onOpenGame: onOpenGame,
    onProfile: onProfile,
    onRemove: onRemove,
  ),
  transitionsBuilder: (context, animation, _, child) {
    final curve = CurvedAnimation(
      parent: animation,
      curve: Curves.easeOutCubic,
      reverseCurve: Curves.easeInCubic,
    );
    final fade = FadeTransition(opacity: curve, child: child);
    if (MediaQuery.disableAnimationsOf(context)) return fade;
    return ScaleTransition(
      scale: Tween(begin: .94, end: 1.0).animate(curve),
      child: fade,
    );
  },
);

class FavoritePlayerCards extends ConsumerStatefulWidget {
  const FavoritePlayerCards({
    super.key,
    required this.stories,
    required this.first,
    required this.liveBatch,
    required this.onOpenGame,
    required this.onProfile,
    required this.onRemove,
  });

  final List<FavoriteStory> stories;
  final FavoriteStory first;
  final LiveGamesBatchKey liveBatch;
  final void Function(BuildContext context, List<StoryGame> games, int index)
  onOpenGame;
  final void Function(BuildContext context, FavoriteStory story) onProfile;

  /// True when the player was taken off the list.
  final Future<bool> Function(BuildContext context, FavoriteStory story)
  onRemove;

  @override
  ConsumerState<FavoritePlayerCards> createState() =>
      _FavoritePlayerCardsState();
}

class _FavoritePlayerCardsState extends ConsumerState<FavoritePlayerCards>
    with RouteAware {
  /// The players in the order they were in when the card opened: news that
  /// arrives meanwhile changes a card, never which one is next.
  late final List<FavoriteStory> _stories = [
    for (final story in widget.stories)
      if (story.games.isNotEmpty) story,
  ];
  PageController? _pages;
  double? _fraction;
  final CoveredLiveGamesPoll _poll = CoveredLiveGamesPoll();
  LiveGameIdsNotifier? _coveredPoll;
  bool _covered = false;
  bool _subscribed = false;

  /// Remembers each player's selected game across PageView recycling so
  /// [_PlayerCard] does not need [AutomaticKeepAliveClientMixin].
  final Map<Object, String> _selectedGameByPlayer = {};

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_subscribed) return;
    final route = ModalRoute.of(context);
    if (route == null) return;
    _subscribed = true;
    routeObserver.subscribe(this, route);
  }

  @override
  void didPush() {
    _coveredPoll = null;
    _poll.uncover(ref, favoriteStoryLivePoll(ref));
  }

  @override
  void didPushNext() {
    final poll = favoriteStoryLivePoll(ref);
    _coveredPoll = poll;
    _poll.cover(ref, poll);
    if (mounted) setState(() => _covered = true);
  }

  @override
  void didPopNext() {
    // Back from a board: games may have started or ended meanwhile.
    _coveredPoll = null;
    _poll.uncover(ref, favoriteStoryLivePoll(ref), ask: true);
    if (mounted) setState(() => _covered = false);
  }

  @override
  void dispose() {
    if (_subscribed) routeObserver.unsubscribe(this);
    if (_covered) {
      _coveredPoll?.visible = true;
      _coveredPoll = null;
    }
    _pages?.dispose();
    super.dispose();
  }

  PageController _controller(double fraction) {
    if (_pages case final pages? when _fraction == fraction) return pages;
    final page = _pages?.hasClients ?? false
        ? _pages!.page!.round()
        : math.max(0, _stories.indexOf(widget.first));
    final old = _pages;
    if (old != null) {
      WidgetsBinding.instance.addPostFrameCallback((_) => old.dispose());
    }
    _fraction = fraction;
    return _pages = PageController(
      initialPage: page,
      viewportFraction: fraction,
    );
  }

  @override
  Widget build(BuildContext context) {
    // What the page knows now, for each player shown.
    final loaded = ref.watch(favoriteStoriesProvider).valueOrNull;
    final fresh = {
      for (final story in loaded?.stories ?? const <FavoriteStory>[])
        if (story.games.isNotEmpty) story.player.fideId: story,
    };
    final batch = loaded?.liveBatch ?? widget.liveBatch;
    final width = MediaQuery.sizeOf(context).width;
    final cardWidth = math.min(width - 48.sp, 400.sp);
    final gap = 8.sp;
    return Scaffold(
      backgroundColor: context.colors.background,
      body: SafeArea(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Padding(
              padding: EdgeInsets.only(left: 4.sp),
              child: IconButton(
                tooltip: 'Close',
                iconSize: 24.ic,
                constraints: BoxConstraints.tightFor(
                  width: 48.sp,
                  height: 48.sp,
                ),
                color: context.colors.iconPrimary,
                icon: const Icon(Icons.close_rounded),
                onPressed: () => Navigator.pop(context),
              ),
            ),
            Expanded(
              child: PageView.builder(
                controller: _controller((cardWidth + gap) / width),
                itemCount: _stories.length,
                itemBuilder: (context, index) {
                  final story =
                      fresh[_stories[index].player.fideId] ?? _stories[index];
                  final Object playerKey =
                      story.player.fideId ?? story.player.name;
                  return Padding(
                    padding: EdgeInsets.symmetric(horizontal: gap / 2),
                    child: LayoutBuilder(
                      builder: (context, box) => SingleChildScrollView(
                        padding: EdgeInsets.only(top: 4.sp, bottom: 12.sp),
                        child: _PlayerCard(
                          key: ValueKey(playerKey),
                          story: story,
                          batch: batch,
                          paused: _covered,
                          width: box.maxWidth,
                          room: box.maxHeight - 16.sp,
                          selectedGameId: _selectedGameByPlayer[playerKey],
                          onSelectGame: (gameId) =>
                              _selectedGameByPlayer[playerKey] = gameId,
                          now: loaded?.generatedAt,
                          onOpenGame: widget.onOpenGame,
                          onProfile: () => widget.onProfile(context, story),
                          onRemove: () async {
                            final navigator = Navigator.of(context);
                            if (await widget.onRemove(context, story) &&
                                mounted) {
                              navigator.pop();
                            }
                          },
                        ),
                      ),
                    ),
                  );
                },
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _PlayerCard extends ConsumerStatefulWidget {
  const _PlayerCard({
    super.key,
    required this.story,
    required this.batch,
    required this.paused,
    required this.width,
    required this.room,
    required this.selectedGameId,
    required this.onSelectGame,
    required this.now,
    required this.onOpenGame,
    required this.onProfile,
    required this.onRemove,
  });

  final FavoriteStory story;
  final LiveGamesBatchKey batch;
  final bool paused;
  final double width;
  final double room;
  final String? selectedGameId;
  final ValueChanged<String> onSelectGame;
  final DateTime? now;
  final void Function(BuildContext context, List<StoryGame> games, int index)
  onOpenGame;
  final VoidCallback onProfile;
  final VoidCallback onRemove;

  @override
  ConsumerState<_PlayerCard> createState() => _PlayerCardState();
}

class _PlayerCardState extends ConsumerState<_PlayerCard> {
  /// The game on the board, by id: a new game joins the line meanwhile.
  late String _shown =
      widget.selectedGameId ??
      widget.story.games[widget.story.firstGame].game.gameId;

  @override
  void initState() {
    super.initState();
    // A tap on a score then opens the game, or Premium, without a wait.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      unawaited(
        warmPastGameAccess(ProviderScope.containerOf(context, listen: false), [
          for (final story in widget.story.games.reversed) story.game,
        ]),
      );
    });
  }

  @override
  void didUpdateWidget(_PlayerCard oldWidget) {
    super.didUpdateWidget(oldWidget);
    // Whoever watches the newest game goes on to the next one.
    final before = oldWidget.story;
    final after = widget.story;
    if (after.live != null &&
        after.live!.game.gameId != before.live?.game.gameId &&
        _shown == before.games.last.game.gameId) {
      _shown = after.live!.game.gameId;
      widget.onSelectGame(_shown);
    }
  }

  @override
  Widget build(BuildContext context) {
    final story = widget.story;
    final live = story.live;
    if (live == null) {
      return _card(context, story.games, story.line.text);
    }
    final drawn = [for (final g in story.games) hideStoryResult(ref, g)];
    return LiveStory(
      game: live,
      batch: widget.batch,
      paused: widget.paused,
      builder: (context, live, shown, text) => _card(
        context,
        [
          for (final g in story.games)
            g.game.gameId == live.game.gameId ? live : g,
        ],
        text,
        shown: [
          for (final g in drawn)
            g.game.gameId == live.game.gameId ? shown : g,
        ],
      ),
    );
  }

  /// [games] is what a tap opens, [shown] the same games as they are drawn.
  Widget _card(
    BuildContext context,
    List<StoryGame> games,
    String text, {
    List<StoryGame>? shown,
  }) {
    shown ??= games;
    final colors = context.colors;
    final story = widget.story;
    final player = story.player;
    final rawNow = widget.now ?? DateTime.now();
    final now = DateTime(
      rawNow.year,
      rawNow.month,
      rawNow.day,
      rawNow.hour,
      rawNow.minute,
    );
    final at = games.indexWhere((g) => g.game.gameId == _shown);
    final selected = at < 0 ? games.length - 1 : at;
    final game = shown[selected];
    final playing =
        game.result == null && game.game.gameId == story.live?.game.gameId;
    final grow = context.textGrowth;
    final face = 136.sp;
    final row = 40.sp * grow;
    // The board gives way on a short phone, so the scores stay in view.
    final board = math.min(
      widget.width,
      math.max(
        220.sp,
        widget.room - face * grow - row * 2 - 56.sp - 62.sp * grow,
      ),
    );
    final favorite = _favorite();
    void open(int index) => widget.onOpenGame(context, games, index);

    return Material(
      color: storyTone(context, player.fideId),
      clipBehavior: Clip.antiAlias,
      borderRadius: BorderRadius.circular(20.br),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          SizedBox(
            height: face * grow,
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                SizedBox(
                  width: face,
                  child: GestureDetector(
                    onTap: widget.onProfile,
                    child: StoryFace(
                      name: player.name,
                      fideId: player.fideId,
                      player: player,
                    ),
                  ),
                ),
                Expanded(
                  child: Stack(
                    children: [
                      Padding(
                        padding: EdgeInsets.fromLTRB(
                          14.sp,
                          10.sp,
                          12.sp,
                          12.sp,
                        ),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Semantics(
                              button: true,
                              label: 'Profile of ${player.fullName}',
                              excludeSemantics: true,
                              child: GestureDetector(
                                behavior: HitTestBehavior.opaque,
                                onTap: widget.onProfile,
                                child: ConstrainedBox(
                                  constraints: BoxConstraints(minHeight: 44.sp),
                                  child: Padding(
                                    padding: EdgeInsets.only(right: 44.sp),
                                    child: StoryName(
                                      player: player,
                                      after: Icon(
                                        Icons.chevron_right_rounded,
                                        size: 17.ic,
                                        color: colors.textPrimary.withValues(
                                          alpha: .6,
                                        ),
                                      ),
                                    ),
                                  ),
                                ),
                              ),
                            ),
                            Expanded(
                              child: Align(
                                alignment: Alignment.bottomLeft,
                                child: SnugText(
                                  text,
                                  maxLines: 3,
                                  balance: true,
                                  style: AppTypography.textXlBold.copyWith(
                                    fontSize: 21.f,
                                    height: 24 / 21,
                                    letterSpacing: -.2,
                                    color: colors.textPrimary,
                                  ),
                                ),
                              ),
                            ),
                          ],
                        ),
                      ),
                      if (favorite != null)
                        Positioned(
                          top: -4.sp,
                          right: -2.sp,
                          child: PlayerBell(
                            favorite: favorite,
                            name: player.inSentence,
                          ),
                        ),
                    ],
                  ),
                ),
              ],
            ),
          ),
          SizedBox(
            height: row,
            child: _SideLine(
              card: game.opponent,
              end: playing
                  ? _clock(context, game, isWhite: !game.isWhite)
                  : _QuietText(_when(game, games, now)),
            ),
          ),
          Center(
            child: Semantics(
              button: true,
              label: 'Open the game',
              onTap: () => open(selected),
              excludeSemantics: true,
              child: GestureDetector(
                behavior: HitTestBehavior.opaque,
                onTap: () {
                  HapticFeedbackService.selection();
                  open(selected);
                },
                child: IgnorePointer(
                  child: GameCardChessboard(
                    key: ValueKey(game.game.gameId),
                    fen: game.game.fen,
                    lastMove: storyMove(game.game.lastMove),
                    boardSize: board.floorToDouble(),
                    orientation: game.isWhite ? Side.white : Side.black,
                    gameStatus: game.hidden
                        ? null
                        : game.game.effectiveGameStatus,
                    grounded: false,
                  ),
                ),
              ),
            ),
          ),
          SizedBox(
            height: row,
            child: playing
                ? _SideLine(
                    card: game.me,
                    end: _clock(context, game, isWhite: game.isWhite),
                  )
                : _EventLine(
                    event: game.eventName,
                    next:
                        game.game.tourId == games.last.game.tourId &&
                            story.live == null
                        ? storyNextRound(context, story.nextRound, now)
                        : null,
                  ),
          ),
          Padding(
            padding: EdgeInsets.fromLTRB(14.sp, 0, 14.sp, 4.sp),
            child: ScoreStrip(
              games: shown,
              selected: selected,
              onSelect: (index) {
                final id = games[index].game.gameId;
                widget.onSelectGame(id);
                setState(() => _shown = id);
              },
              onOpen: open,
            ),
          ),
          _Foot(
            since: favorite?.createdAt,
            now: now,
            onRemove: widget.onRemove,
          ),
        ],
      ),
    );
  }

  FavoritePlayer? _favorite() {
    final fideId = widget.story.player.fideId;
    return ref.watch(
      favoritePlayersProviderNew.select(
        (s) => s.valueOrNull
            ?.where((p) => int.tryParse(p.fideId ?? '') == fideId)
            .firstOrNull,
      ),
    );
  }

  Widget _clock(BuildContext context, StoryGame game, {required bool isWhite}) {
    final turn = game.game.activePlayer == (isWhite ? Side.white : Side.black);
    return RepaintBoundary(
      child: StoryClock(
        game: game,
        isWhite: isWhite,
        style: AppTypography.textMdMedium.copyWith(
          fontSize: 17.f,
          height: 22 / 17,
          fontWeight: turn ? FontWeight.w700 : FontWeight.w500,
          fontFeatures: const [FontFeature.tabularFigures()],
          color: context.colors.textPrimary.withValues(alpha: turn ? 1 : .7),
        ),
      ),
    );
  }

  static final RegExp _roundSlugRegex = RegExp(
    r'^(?:round|r)[\s_-]*(\d+)$',
    caseSensitive: false,
  );

  /// The round while the line is one event's day, the date otherwise.
  static String _when(StoryGame game, List<StoryGame> games, DateTime now) {
    final round = _roundSlugRegex
        .firstMatch(game.game.roundSlug ?? '')
        ?.group(1);
    final oneDay = games.every(
      (g) => g.game.tourId == game.game.tourId && g.day == game.day,
    );
    if (round != null && oneDay) return 'Round $round';
    final day = game.day;
    if (day == null) return round == null ? '' : 'Round $round';
    return _formatShortDate(day, now);
  }
}

final Map<String, DateFormat> _cardDateFormats = {};

String _formatShortDate(DateTime day, DateTime now) {
  final pattern = day.year == now.year ? 'MMM d' : 'MMM d, y';
  final locale = Intl.defaultLocale ?? '';
  return _cardDateFormats
      .putIfAbsent('$locale|$pattern', () => DateFormat(pattern))
      .format(day);
}

/// "e2e4" as a move; null for anything else.
Move? storyMove(String? uci) {
  if (uci == null) return null;
  try {
    return Move.parse(uci);
  } catch (_) {
    return null;
  }
}

class _QuietText extends StatelessWidget {
  const _QuietText(this.text);

  final String text;

  @override
  Widget build(BuildContext context) => Text(
    text,
    maxLines: 1,
    style: AppTypography.textXsRegular.copyWith(
      fontSize: 13.f,
      height: 18 / 13,
      letterSpacing: 0,
      color: context.colors.textPrimary.withValues(alpha: .7),
    ),
  );
}

/// Flag, title, name and rating of one side, and its clock or the round.
class _SideLine extends StatelessWidget {
  const _SideLine({required this.card, required this.end});

  final PlayerCard card;
  final Widget end;

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final federation = card.countryCode.isNotEmpty
        ? card.countryCode
        : card.federation;
    final name = StoryPlayer(name: card.name, fideId: card.fideId);
    final base = AppTypography.textSmMedium.copyWith(
      fontSize: 15.f,
      height: 20 / 15,
      letterSpacing: 0,
      color: colors.textPrimary,
    );
    return Padding(
      padding: EdgeInsets.symmetric(horizontal: 16.sp),
      child: Row(
        children: [
          if (FederationFlag.hasVisibleFlag(federation))
            Padding(
              padding: EdgeInsets.only(right: 7.sp),
              child: FederationFlag(
                federation: federation,
                width: 18.sp,
                height: 13.sp,
                borderRadius: BorderRadius.circular(2.br),
              ),
            ),
          if (card.title.isNotEmpty)
            Padding(
              padding: EdgeInsets.only(right: 5.sp),
              child: Text(
                card.title,
                style: base.copyWith(
                  fontWeight: FontWeight.w700,
                  color: colors.titleAccent,
                ),
              ),
            ),
          Expanded(
            child: Row(
              children: [
                Flexible(
                  child: LayoutBuilder(
                    builder: (context, box) => Text(
                      // The last name alone when the whole one has no room.
                      _fits(context, name.fullName, base, box.maxWidth)
                          ? name.fullName
                          : name.last,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: base,
                    ),
                  ),
                ),
                if (card.rating > 0)
                  Padding(
                    padding: EdgeInsets.only(left: 6.sp),
                    child: Text(
                      '${card.rating}',
                      style: base.copyWith(
                        fontSize: 14.f,
                        color: colors.textPrimary.withValues(alpha: .7),
                        fontFeatures: const [FontFeature.tabularFigures()],
                      ),
                    ),
                  ),
              ],
            ),
          ),
          SizedBox(width: 8.sp),
          end,
        ],
      ),
    );
  }
}

const int _kFitsCacheMax = 128;
final LinkedHashMap<_FitsKey, double> _fitsWidthCache = LinkedHashMap();

@immutable
class _FitsKey {
  const _FitsKey({
    required this.text,
    required this.fontSize,
    required this.fontWeight,
    required this.fontFamily,
    required this.letterSpacing,
    required this.scaler,
    required this.direction,
  });

  final String text;
  final double? fontSize;
  final FontWeight? fontWeight;
  final String? fontFamily;
  final double? letterSpacing;
  final TextScaler scaler;
  final TextDirection direction;

  @override
  bool operator ==(Object other) {
    if (identical(this, other)) return true;
    return other is _FitsKey &&
        other.text == text &&
        other.fontSize == fontSize &&
        other.fontWeight == fontWeight &&
        other.fontFamily == fontFamily &&
        other.letterSpacing == letterSpacing &&
        other.scaler == scaler &&
        other.direction == direction;
  }

  @override
  int get hashCode => Object.hash(
    text,
    fontSize,
    fontWeight,
    fontFamily,
    letterSpacing,
    scaler,
    direction,
  );
}

bool _fits(BuildContext context, String text, TextStyle style, double width) {
  final drawn = drawnTextStyle(context, style);
  final direction = Directionality.of(context);
  final scaler = MediaQuery.textScalerOf(context);
  final key = _FitsKey(
    text: text,
    fontSize: drawn.fontSize,
    fontWeight: drawn.fontWeight,
    fontFamily: drawn.fontFamily,
    letterSpacing: drawn.letterSpacing,
    scaler: scaler,
    direction: direction,
  );
  var measured = _fitsWidthCache.remove(key);
  if (measured == null) {
    final painter = TextPainter(
      text: TextSpan(text: text, style: drawn),
      textDirection: direction,
      textScaler: scaler,
      maxLines: 1,
    )..layout();
    measured = painter.width;
    painter.dispose();
  }
  _fitsWidthCache[key] = measured;
  if (_fitsWidthCache.length > _kFitsCacheMax) {
    _fitsWidthCache.remove(_fitsWidthCache.keys.first);
  }
  return measured <= width;
}

/// The event of the game on the board, and when its next round is.
class _EventLine extends StatelessWidget {
  const _EventLine({required this.event, required this.next});

  final String event;
  final String? next;

  @override
  Widget build(BuildContext context) {
    final style = AppTypography.textXsRegular.copyWith(
      fontSize: 13.f,
      height: 18 / 13,
      letterSpacing: 0,
      color: context.colors.textPrimary.withValues(alpha: .7),
    );
    return Padding(
      padding: EdgeInsets.symmetric(horizontal: 16.sp),
      child: LayoutBuilder(
        builder: (context, box) {
          final next = this.next;
          // Both or, when they do not fit side by side, the event.
          final both =
              next != null &&
              _fits(context, '$event    $next', style, box.maxWidth);
          return Row(
            children: [
              Expanded(child: SnugText(event, style: style, minScale: .8)),
              if (both) Text(next, style: style),
            ],
          );
        },
      ),
    );
  }
}

/// How long they have been a favorite, and the way out.
class _Foot extends StatelessWidget {
  const _Foot({required this.since, required this.now, required this.onRemove});

  final DateTime? since;
  final DateTime now;
  final VoidCallback onRemove;

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final style = AppTypography.textSmMedium.copyWith(
      fontSize: 15.f,
      height: 20 / 15,
      letterSpacing: 0,
      color: colors.textPrimary,
    );
    final day = since?.toLocal();
    final today =
        day != null &&
        day.year == now.year &&
        day.month == now.month &&
        day.day == now.day;
    return Container(
      constraints: BoxConstraints(minHeight: 62.sp * context.textGrowth),
      margin: EdgeInsets.symmetric(horizontal: 16.sp),
      decoration: BoxDecoration(
        border: Border(
          top: BorderSide(color: colors.textPrimary.withValues(alpha: .12)),
        ),
      ),
      child: Row(
        children: [
          Icon(
            Icons.favorite_rounded,
            size: 22.ic,
            color: context.collectionAlertInk,
          ),
          SizedBox(width: 12.sp),
          Expanded(
            child: SnugText(
              day == null
                  ? 'Your favorite'
                  : today
                  ? 'With you since today'
                  : 'With you since ${_formatShortDate(day, now)}',
              style: style,
            ),
          ),
          SizedBox(width: 8.sp),
          TextButton(
            onPressed: onRemove,
            style: TextButton.styleFrom(
              minimumSize: Size(0, 44.sp),
              padding: EdgeInsets.symmetric(horizontal: 14.sp),
              backgroundColor: colors.textPrimary.withValues(alpha: .12),
              foregroundColor: colors.textPrimary,
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(10.br),
              ),
            ),
            child: Text(
              'Remove',
              style: style.copyWith(fontWeight: FontWeight.w700),
            ),
          ),
        ],
      ),
    );
  }
}
