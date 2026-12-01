import 'dart:math' as math;

import 'package:chessever2/providers/auth_state_provider.dart';
import 'package:chessever2/providers/engine_settings_provider.dart';
import 'package:chessever2/screens/chessboard/analysis/chess_game.dart';
import 'package:chessever2/screens/for_you/for_you_screen.dart';
import 'package:chessever2/screens/for_you/providers/for_you_tab_provider.dart';
import 'package:chessever2/screens/home/widget/bottom_nav_bar.dart';
import 'package:chessever2/screens/home/widget/bottom_nav_bar_widget.dart';
import 'package:chessever2/screens/home/widget/home_nav_dock.dart';
import 'package:chessever2/screens/inbox/inbox_provider.dart';
import 'package:chessever2/screens/learn/learn_classic_games.dart';
import 'package:chessever2/screens/learn/stage/learn_stage.dart';
import 'package:chessever2/screens/tour_detail/games_tour/models/games_tour_model.dart';
import 'package:chessever2/screens/tour_detail/games_tour/widgets/game_card.dart';
import 'package:chessever2/screens/tour_detail/games_tour/widgets/games_tour_content_provider.dart';
import 'package:chessever2/services/discovery_dots/discovery_dots_provider.dart';
import 'package:chessever2/services/pgn_file_intake_service.dart';
import 'package:chessever2/theme/app_colors.dart';
import 'package:chessever2/utils/responsive_helper.dart';
import 'package:chessever2/widgets/home_top_bar.dart';
import 'package:chessever2/widgets/ink_fab.dart';
import 'package:chessever2/widgets/press_spring.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';

/// The keys one stage's copy of a scene hangs on its real widgets, so the
/// scene's hand can aim at them. Made by the scene's State (every GlobalKey
/// lives in a State) and lent to the scene while it is mounted.
class EverywhereKeys {
  /// Fills the scene's whole canvas: tells which stage the keys belong to.
  final GlobalKey root = GlobalKey(debugLabel: 'learn everywhere root');
  final Map<String, GlobalKey> _keys = {};

  /// The key named [id], made on first use.
  GlobalKey operator [](String id) =>
      _keys.putIfAbsent(id, () => GlobalKey(debugLabel: 'learn $id'));
}

/// The keys of every stage showing one scene. A scene object is shared by
/// every stage that shows it (a list cover and its lesson at once), so the
/// hand asks for the keys laid out on its own canvas.
class EverywhereKeyRings {
  final List<EverywhereKeys> _rings = [];

  void add(EverywhereKeys keys) => _rings.add(keys);
  void remove(EverywhereKeys keys) => _rings.remove(keys);

  /// The keys whose root covers exactly [find]'s canvas.
  EverywhereKeys? of(LearnFinder find) {
    final canvas = find.canvas;
    if (canvas.isEmpty) return null;
    for (final keys in _rings) {
      final rect = find.rect(keys.root);
      if (rect == null) continue;
      if (rect.topLeft.distance < 0.5 &&
          (rect.bottomRight - Offset(canvas.width, canvas.height)).distance <
              0.5) {
        return keys;
      }
    }
    return null;
  }
}

/// The dock the demos show: Home, Events, Feed and Profile, as the lessons
/// name them. Fixed, so a demo never reads the reader's Botvinnik switch
/// (SQLite) and its slots sit where the hand expects them.
const List<BottomNavBarItem> learnDockItems = [
  BottomNavBarItem.forYou,
  BottomNavBarItem.tournaments,
  BottomNavBarItem.feed,
  BottomNavBarItem.profile,
];

/// Lights no Nudge: a lit dot on a selected slot would retire the reader's
/// real campaign the moment a stage showed it.
class _NoDiscoveryDots extends DiscoveryDotsNotifier {
  @override
  DiscoveryDotsState build() => const DiscoveryDotsState();
}

/// Engine settings at their defaults, settled from the first frame: Today's
/// game cards read them, and a demo never loads (or writes) the reader's
/// own from the server.
class _EngineDefaults extends EngineSettingsNotifierNew {
  @override
  Future<EngineSettings> build() =>
      SynchronousFuture<EngineSettings>(const EngineSettings());
}

/// What the real dock and Today's cards read, for a stage: its own
/// selection (Home), never the app's; a guest's Profile mark, so no photo
/// is fetched; no Inbox dot; no Nudges; default engine settings.
List<Override> learnDockOverrides({
  BottomNavBarItem selected = BottomNavBarItem.forYou,
}) => [
  engineSettingsProviderNew.overrideWith(_EngineDefaults.new),
  visibleBottomNavItemsProvider.overrideWithValue(learnDockItems),
  selectedBottomNavBarItemProvider.overrideWith((ref) => selected),
  inboxHasUnreadProvider.overrideWithValue(false),
  inboxUnreadCountProvider.overrideWithValue(0),
  currentUserProvider.overrideWithValue(null),
  profileAvatarUrlProvider.overrideWithValue(null),
  discoveryDotsProvider.overrideWith(_NoDiscoveryDots.new),
];

/// Where slot [index] of the real dock puts its mark on a canvas [canvas]
/// big, the dock standing at the canvas's foot with no system strip under
/// it ([HomeNavMetrics]: the capsule [HomeNavMetrics.minGap] above the edge,
/// its marks centred in it).
Offset learnDockMark(Size canvas, int index) {
  final width = math.max(
    0.0,
    math.min(
      canvas.width - 2 * HomeNavMetrics.sideMargin,
      HomeNavMetrics.maxWidth,
    ),
  );
  final left = (canvas.width - width) / 2 + HomeNavMetrics.padding;
  final slot = (width - 2 * HomeNavMetrics.padding) / learnDockItems.length;
  return Offset(
    left + slot * (index + 0.5),
    canvas.height - HomeNavMetrics.minGap - HomeNavMetrics.normalHeight / 2,
  );
}

/// Presses one slot of the real dock the way a finger does: a pointer down
/// and up handed to that slot's own [PressSpring], so its mark dips about
/// its own centre on the app's press spring. Only the press listens: the
/// slot's tap and hold recognizers never see the pointer, so nothing is
/// selected, no haptic plays and no start screen is asked for.
///
/// The dock builds its slots itself, so the slot is found by its name in
/// the subtree under [dock].
class LearnDockPress {
  LearnDockPress({required this.dock, required this.title});

  final GlobalKey dock;
  final String title;

  /// A pointer id no real finger uses.
  static int _nextPointer = 0x4c45000;

  int? _pointer;
  RenderPointerListener? _listener;

  bool get isDown => _pointer != null;

  RenderPointerListener? _find() {
    final cached = _listener;
    if (cached != null && cached.attached) return cached;
    Element? slot;
    void findSlot(Element e) {
      if (slot != null) return;
      final w = e.widget;
      if (w is BottomNavBarWidget && w.title == title) {
        slot = e;
        return;
      }
      e.visitChildElements(findSlot);
    }

    final root = dock.currentContext as Element?;
    if (root == null) return null;
    root.visitChildElements(findSlot);
    final found = slot;
    if (found == null) return null;
    Element? spring;
    void findSpring(Element e) {
      if (spring != null) return;
      if (e.widget is PressSpring) {
        spring = e;
        return;
      }
      e.visitChildElements(findSpring);
    }

    found.visitChildElements(findSpring);
    RenderPointerListener? listener;
    void findListener(Element e) {
      if (listener != null) return;
      final r = e.renderObject;
      if (r is RenderPointerListener) {
        listener = r;
        return;
      }
      e.visitChildElements(findListener);
    }

    spring?.visitChildElements(findListener);
    return _listener = listener;
  }

  /// Holds the slot down while [down], lets it go when not.
  void set(bool down) {
    if (down == isDown) return;
    final listener = _find();
    if (listener == null || !listener.attached || !listener.hasSize) {
      _pointer = null;
      return;
    }
    final centre = listener.localToGlobal(listener.size.center(Offset.zero));
    if (down) {
      final pointer = _pointer = _nextPointer++;
      listener.onPointerDown?.call(
        PointerDownEvent(pointer: pointer, position: centre),
      );
    } else {
      final pointer = _pointer!;
      _pointer = null;
      listener.onPointerUp?.call(
        PointerUpEvent(pointer: pointer, position: centre),
      );
    }
  }
}

/// Today's games in the demos: real games with their real results, the
/// three classics the Learn page keeps and three more every player meets.
List<GamesTourModel> learnTodayGames() => [
  ...learnClassicGames(),
  for (final (i, pgn) in _moreClassicPgns.indexed)
    chessGameToImportedGamesTourModel(
      ChessGame.fromPgn('learn-everywhere-$i', pgn),
    ),
];

const _moreClassicPgns = <String>[
  '''[Event "Vienna"]
[Site "Vienna AUT"]
[Date "1910.??.??"]
[Round "?"]
[White "Richard Reti"]
[Black "Savielly Tartakower"]
[Result "1-0"]

1. e4 c6 2. d4 d5 3. Nc3 dxe4 4. Nxe4 Nf6 5. Qd3 e5 6. dxe5 Qa5+ 7. Bd2 Qxe5
8. O-O-O Nxe4 9. Qd8+ Kxd8 10. Bg5+ Kc7 11. Bd8# 1-0''',
  '''[Event "London"]
[Site "London ENG"]
[Date "1912.??.??"]
[Round "?"]
[White "Edward Lasker"]
[Black "George Alan Thomas"]
[Result "1-0"]

1. d4 e6 2. Nf3 f5 3. Nc3 Nf6 4. Bg5 Be7 5. Bxf6 Bxf6 6. e4 fxe4 7. Nxe4 b6
8. Ne5 O-O 9. Bd3 Bb7 10. Qh5 Qe7 11. Qxh7+ Kxh7 12. Nxf6+ Kh6 13. Neg4+ Kg5
14. h4+ Kf4 15. g3+ Kf3 16. Be2+ Kg2 17. Rh2+ Kg1 18. Kd2# 1-0''',
  '''[Event "Rosenwald Memorial"]
[Site "New York USA"]
[Date "1956.10.17"]
[Round "8"]
[White "Donald Byrne"]
[Black "Robert James Fischer"]
[Result "0-1"]

1. Nf3 Nf6 2. c4 g6 3. Nc3 Bg7 4. d4 O-O 5. Bf4 d5 6. Qb3 dxc4 7. Qxc4 c6
8. e4 Nbd7 9. Rd1 Nb6 10. Qc5 Bg4 11. Bg5 Na4 12. Qa3 Nxc3 13. bxc3 Nxe4
14. Bxe7 Qb6 15. Bc4 Nxc3 16. Bc5 Rfe8+ 17. Kf1 Be6 18. Bxb6 Bxc4+ 19. Kg1
Ne2+ 20. Kf1 Nxd4+ 21. Kg1 Ne2+ 22. Kf1 Nc3+ 23. Kg1 axb6 24. Qb4 Ra4
25. Qxb6 Nxd1 26. h3 Rxa2 27. Kh2 Nxf2 28. Re1 Rxe1 29. Qd8+ Bf8 30. Nxe1 Bd5
31. Nf3 Ne4 32. Qb8 b5 33. h4 h5 34. Ne5 Kg7 35. Kg1 Bc5+ 36. Kf1 Ng3+
37. Ke1 Bb4+ 38. Kd1 Bb3+ 39. Kc1 Ne2+ 40. Kb1 Nc3+ 41. Kc1 Rc2# 0-1''',
];

/// Home's Today, as the demos show it: the root's band with My Space,
/// Today and Discovery ([ForYouPageTabs] in [HomeTopBarFrame]), then the
/// day's game cards ([GameCard]) in Today's gutter, ending clear of the
/// dock and Today's floating buttons as Today's list does.
///
/// The band folds away with [chrome] as the root's does
/// ([CollapsingChrome]: clipped from the top, the list taking its room);
/// null stands it. [scroll] is the list's own controller, moved by the
/// demo, never by a finger.
class LearnTodayPage extends StatefulWidget {
  const LearnTodayPage({
    super.key,
    required this.games,
    this.scroll,
    this.chrome,
    this.firstCardKey,
  });

  final List<GamesTourModel> games;
  final ScrollController? scroll;
  final ValueListenable<double>? chrome;

  /// Put on the first game card, so a demo can find the top of the list.
  final Key? firstCardKey;

  /// The band's height: what folds away.
  static double bandExtent(BuildContext context) =>
      HomeTopBarMetrics.bandExtent(context);

  @override
  State<LearnTodayPage> createState() => _LearnTodayPageState();
}

class _LearnTodayPageState extends State<LearnTodayPage> {
  // Never attached: the tabs stand on Today.
  final PageController _pages = PageController(initialPage: 1);

  @override
  void dispose() {
    _pages.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final gutter = 16.sp;
    Widget band = HomeTopBarFrame(
      child: ForYouPageTabs(
        pageController: _pages,
        selectedIndex: ForYouTab.today.index,
        labels: [for (final tab in ForYouTab.values) tab.label],
        onSelected: (_) {},
        onHold: (_) {},
      ),
    );
    final chrome = widget.chrome;
    if (chrome != null) {
      band = ValueListenableBuilder<double>(
        valueListenable: chrome,
        child: RepaintBoundary(child: band),
        builder: (context, f, band) => ClipRect(
          child: Align(
            alignment: Alignment.bottomCenter,
            heightFactor: f.clamp(0.0, 1.0),
            child: band,
          ),
        ),
      );
    }
    // Today's list end: its own gap, its floating buttons' reach and the
    // dock's slot the page runs under.
    final viewInset = MediaQuery.viewPaddingOf(context).bottom;
    final end =
        16.sp +
        InkFabStack.reach(context, regularAbove: 1) +
        math.max(0.0, MediaQuery.paddingOf(context).bottom - viewInset);
    return Material(
      color: context.colors.background,
      child: Column(
        children: [
          band,
          Expanded(
            child: ListView(
              controller: widget.scroll,
              physics: const NeverScrollableScrollPhysics(),
              padding: EdgeInsets.fromLTRB(gutter, 16.sp, gutter, end),
              children: [
                for (final (i, game) in widget.games.indexed)
                  Padding(
                    key: i == 0 ? widget.firstCardKey : null,
                    padding: EdgeInsets.only(bottom: 12.sp),
                    child: RepaintBoundary(
                      child: GameCard(
                        matchComparison: MatchWithComparison(
                          game: game,
                          comparison: MatchComparison.sameOrder,
                        ),
                        pinnedIds: const [],
                        onPinToggle: (_) {},
                        onTap: () {},
                        showPin: false,
                        allowStockfishFallback: false,
                      ),
                    ),
                  ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

/// The Home shell around [body], as a phone shows it: the page runs under
/// the real dock ([HomeNavDock] as the Scaffold's bottom bar, the body
/// extended under it), the dock following [chrome] (null stands it).
class LearnHomeShell extends StatelessWidget {
  const LearnHomeShell({
    super.key,
    required this.body,
    required this.dockKey,
    this.chrome,
  });

  final Widget body;
  final GlobalKey dockKey;
  final ValueListenable<double>? chrome;

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      extendBody: true,
      backgroundColor: context.colors.background,
      bottomNavigationBar: KeyedSubtree(
        key: dockKey,
        child: HomeNavDock(chrome: chrome),
      ),
      body: HomeNavScope(
        metrics: HomeNavMetrics.of(context, count: learnDockItems.length),
        child: body,
      ),
    );
  }
}
