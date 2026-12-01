import 'dart:math' as math;

import 'package:chessever2/providers/favorite_events_provider.dart';
import 'package:chessever2/repository/favorites/models/favorite_event.dart';
import 'package:chessever2/screens/group_event/model/tour_event_card_model.dart';
import 'package:chessever2/screens/learn/scenes/games/games_targets.dart';
import 'package:chessever2/screens/learn/stage/learn_stage.dart';
import 'package:chessever2/screens/library/widgets/library_context_menu.dart';
import 'package:chessever2/screens/my_space/models/space_shortcut.dart';
import 'package:chessever2/screens/my_space/providers/space_auto_provider.dart';
import 'package:chessever2/screens/my_space/providers/space_shortcuts_provider.dart';
import 'package:chessever2/screens/tour_detail/games_tour/providers/event_no_spoilers_provider.dart';
import 'package:chessever2/utils/responsive_helper.dart';
import 'package:chessever2/widgets/event_card/event_card.dart';
import 'package:chessever2/widgets/event_card/event_context_menu.dart';
import 'package:chessever2/widgets/event_card/event_image_provider.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';

/// Hold any card: the Events list's real [EventCard]s, three tournaments
/// that shaped the game. The hand holds the first; it presses in, lifts over
/// the page's veil and the real focus menu ([FocusMenuPanel], built from the
/// card's own [eventMenuActions]) opens under it. A tap outside puts it
/// back.
class LearnHoldCardScene extends LearnLiveScene {
  LearnHoldCardScene();

  /// Real tournaments, flagged where they were played. No dates or ratings:
  /// the cards show what is certain.
  static const List<(String, String, String)> events = [
    ('learn-event-hastings-1895', 'Hastings 1895', 'GB'),
    ('learn-event-london-1851', 'London 1851', 'GB'),
    ('learn-event-st-petersburg-1914', 'St. Petersburg 1914', 'RU'),
  ];

  static GroupEventCardModel modelOf((String, String, String) event) =>
      GroupEventCardModel(
        id: event.$1,
        title: event.$2,
        dates: '',
        maxAvgElo: 0,
        timeUntilStart: '',
        tourEventCategory: TourEventCategory.completed,
        timeControl: 'Classical',
        endDate: null,
        startDate: null,
      );

  @override
  late final List<Override> overrides = [
    eventImageProvider.overrideWith(
      (ref, id) => EventImageData(
        fallbackCountryCode: events.firstWhere((e) => e.$1 == id).$3,
      ),
    ),
    favoriteEventsProvider.overrideWith(_NoStarredEvents.new),
    eventNoSpoilersProvider.overrideWith(
      (ref, tourId) => _SpoilersShown(ref, tourId),
    ),
    spaceShortcutExistsProvider.overrideWith((ref, key) => false),
    spaceShortcutsProvider.overrideWith(_NoShortcuts.new),
    spaceHiddenAutoKeysProvider.overrideWith(_NoneHidden.new),
  ];

  @override
  double canvasHeight(double width) => width * 1.0;

  @override
  Alignment get focus => Alignment.topCenter;

  @override
  double get stillAt => 0.62;

  /// The finger presses the card in, holds, and the card lifts.
  static double press(double t) =>
      learnSpan(t, 0.12, 0.2, curve: Curves.easeOut) *
      (1 - learnSpan(t, 0.4, 0.44));

  /// The menu's open: the veil, the lift and the menu, 0..1.
  static double open(double t) =>
      learnSpan(t, 0.4, 0.52, curve: Curves.easeOutCubic) *
      (1 - learnSpan(t, 0.78, 0.84));

  final GamesTargetSets _sets = GamesTargetSets();

  @override
  Widget build(BuildContext context, LearnSceneDriver driver) =>
      GamesTargetsHost(
        sets: _sets,
        builder: (context, targets) =>
            _HoldCardStage(driver: driver, heldKey: targets['held']),
      );

  @override
  LearnHand hand(double t, LearnFinder find) {
    final size = find.canvas;
    if (size.isEmpty) return LearnHand.none;
    final card = _sets.rect(find, 'held');
    if (card == null) return LearnHand.none;
    // On the card's right half, by its title: a press there hangs the menu
    // from the card's right edge, as the app does.
    final on = Offset(card.left + card.width * 0.66, card.center.dy);
    final outside = Offset(size.width * 0.5, size.height * 0.94);
    final touch =
        LearnHands.hold(t, on, press: 0.12, answer: 0.42, leave: 0.54) ??
        LearnHands.tap(t, outside, press: 0.76, leave: 0.84);
    return LearnHand([?touch]);
  }
}

class _HoldCardStage extends ConsumerStatefulWidget {
  const _HoldCardStage({required this.driver, required this.heldKey});

  final LearnSceneDriver driver;
  final GlobalKey heldKey;

  @override
  ConsumerState<_HoldCardStage> createState() => _HoldCardStageState();
}

class _HoldCardStageState extends ConsumerState<_HoldCardStage> {
  late final LearnFollow _press = LearnFollow(
    widget.driver.t,
    LearnHoldCardScene.press,
  );
  late final LearnFollow _open = LearnFollow(
    widget.driver.t,
    LearnHoldCardScene.open,
  );
  List<LibraryMenuAction>? _actions;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    // The card's own menu, read once: the same rows a long-press opens on
    // the Events list. Nothing in it is ever chosen here.
    _actions ??= eventMenuActions(
      context: context,
      ref: ref,
      model: LearnHoldCardScene.modelOf(LearnHoldCardScene.events.first),
      tourIds: const ['learn-event-hastings-1895-tour'],
      onOpen: () {},
    );
  }

  @override
  void dispose() {
    _press.dispose();
    _open.dispose();
    super.dispose();
  }

  Widget _card(GroupEventCardModel model, String suffix) => EventCard(
    tourEventCardModel: model,
    forceCompactLayout: true,
    heroTagSuffix: 'learn-$suffix',
    favoritePlayersSource: EventFavoritePlayersSource.cacheOnly,
  );

  @override
  Widget build(BuildContext context) {
    final canvas = widget.driver.canvas;
    // The Events tab's phone list: 20 at the sides, 12 between cards.
    final pad = 20.sp;
    final top = 12.sp;
    final gap = 12.sp;
    final cardWidth = canvas.width - 2 * pad;
    final menuWidth = FocusMenuPanel.widthFor(
      screenWidth: canvas.width,
      cardWidth: cardWidth,
    );
    final models = [
      for (final e in LearnHoldCardScene.events) LearnHoldCardScene.modelOf(e),
    ];
    final held = models.first;
    final veil = FocusMenuPanel.veilOf(context);

    // The list as it sits on the Events tab.
    final list = Padding(
      padding: EdgeInsets.fromLTRB(pad, top, pad, 0),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          ValueListenableBuilder<double>(
            valueListenable: _open,
            builder: (context, open, child) =>
                Visibility.maintain(visible: open <= 0, child: child!),
            child: AnimatedBuilder(
              animation: _press,
              builder: (context, child) =>
                  Transform.scale(scale: 1 - 0.04 * _press.value, child: child),
              child: KeyedSubtree(
                key: widget.heldKey,
                child: _card(held, 'list'),
              ),
            ),
          ),
          for (final model in models.skip(1)) ...[
            SizedBox(height: gap),
            _card(model, 'list'),
          ],
        ],
      ),
    );

    // Over the veil: the lifted copy, and the menu hanging from its right
    // edge (the side the finger pressed), a gap below, growing from that
    // corner as the real one does.
    final menu = FocusMenuPanel(actions: _actions!, width: menuWidth);
    final lifted = Padding(
      padding: EdgeInsets.fromLTRB(pad, top, pad, 0),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.end,
        children: [
          SizedBox(
            width: cardWidth,
            child: AnimatedBuilder(
              animation: _open,
              builder: (context, child) {
                final lift = FocusMenuPanel.liftFor(
                  Size(cardWidth, cardWidth * 0.24),
                );
                final open = _open.value;
                return Transform.scale(
                  scale: 0.96 + (lift - 0.96) * open,
                  child: child,
                );
              },
              child: _card(held, 'lifted'),
            ),
          ),
          SizedBox(height: FocusMenuPanel.gap),
          RepaintBoundary(
            child: AnimatedBuilder(
              animation: _open,
              builder: (context, child) {
                final open = _open.value;
                return Opacity(
                  opacity: open.clamp(0.0, 1.0),
                  child: Transform.scale(
                    scale: 0.9 + 0.1 * open,
                    alignment: Alignment.topRight,
                    child: child,
                  ),
                );
              },
              child: menu,
            ),
          ),
        ],
      ),
    );

    return Stack(
      fit: StackFit.expand,
      children: [
        RepaintBoundary(child: list),
        ValueListenableBuilder<double>(
          valueListenable: _open,
          builder: (context, open, _) => open <= 0
              ? const SizedBox.shrink()
              : Stack(
                  fit: StackFit.expand,
                  children: [
                    ColoredBox(
                      color: veil.withValues(
                        alpha: veil.a * math.min(1, open * 1.2),
                      ),
                    ),
                    OverflowBox(
                      alignment: Alignment.topLeft,
                      maxHeight: double.infinity,
                      child: lifted,
                    ),
                  ],
                ),
        ),
      ],
    );
  }
}

class _NoStarredEvents extends FavoriteEventsNotifier {
  @override
  Future<List<FavoriteEvent>> build() => SynchronousFuture(const []);
}

class _SpoilersShown extends EventNoSpoilersController {
  _SpoilersShown(Ref ref, String tourId) : super(ref: ref, tourId: tourId);

  @override
  Future<void> load() async {
    state = const EventNoSpoilersState(enabled: false, isLoading: false);
  }
}

class _NoShortcuts extends SpaceShortcutsNotifier {
  @override
  Future<List<SpaceShortcut>> build() => SynchronousFuture(const []);
}

class _NoneHidden extends SpaceHiddenAutoKeys {
  @override
  Set<String> build() => const {};
}
