// Explorer inline game cards (original card from Trello #984):
// mini board + players + scrollable continuation chips + focus provider.
// Also covers games-pin expand contract + bottom-nav arrow ownership while pinned.

import 'package:chessever2/screens/gamebase/providers/explorer_game_focus_provider.dart';
import 'package:chessever2/screens/gamebase/utils/continuation_line.dart';
import 'package:chessever2/screens/gamebase/widgets/explorer_game_card.dart';
import 'package:chessever2/screens/gamebase/widgets/position_games_sheet.dart';
import 'package:chessever2/screens/tour_detail/games_tour/models/games_tour_model.dart';
import 'package:dartchess/dartchess.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';

const _anchorFen = kInitialFEN;

/// Sentinel so `_game(playedOn: null)` can mean "no date at all" while the
/// default stays a real date.
const Object _unset = Object();

PlayerCard _player(String name, {int rating = 2800, String title = 'GM'}) =>
    PlayerCard(
      name: name,
      federation: '',
      title: title,
      rating: rating,
      countryCode: '',
      team: null,
    );

GamesTourModel _game({
  String id = 'g1',
  String white = 'Magnus Carlsen',
  String black = 'Hikaru Nakamura',
  String? eventName,
  Object? playedOn = _unset,
}) {
  return GamesTourModel(
    gameId: id,
    source: GameSource.gamebase,
    whitePlayer: _player(white),
    blackPlayer: _player(black),
    whiteTimeDisplay: '--:--',
    blackTimeDisplay: '--:--',
    whiteClockCentiseconds: 0,
    blackClockCentiseconds: 0,
    gameStatus: GameStatus.whiteWins,
    roundId: 'opening_explorer',
    tourId: 'Gamebase',
    tourSlug: eventName,
    eco: 'C45',
    lastMoveTime: playedOn == _unset
        ? DateTime(2024, 5, 12)
        : playedOn as DateTime?,
  );
}

ContinuationLine _lineFromUcis(List<String> ucis) =>
    buildContinuationLine(_anchorFen, ucis);

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('focused-card sound follows forward, jump, and backward SAN', () {
    ExplorerGameFocus focus(int ply) => ExplorerGameFocus(
      gameId: 'g1',
      anchorFen: _anchorFen,
      sans: const ['e4', 'e5', 'Nf3'],
      fens: const ['a', 'b', 'c', 'd'],
      ply: ply,
    );

    expect(resolveExplorerFocusSoundSan(null, focus(0)), 'e4');
    expect(resolveExplorerFocusSoundSan(focus(0), focus(2)), 'Nf3');
    expect(resolveExplorerFocusSoundSan(focus(2), focus(1)), 'Nf3');
    expect(resolveExplorerFocusSoundSan(focus(1), focus(1)), isNull);
    expect(resolveExplorerFocusSoundSan(focus(0), null), isNull);
  });

  // The inline strip pages one card at a time; a card that grew with the
  // continuation it happens to carry would knock the grid out of step.

  group('ExplorerGameCard (original card)', () {
    test('never exposes UUID-like or URL event identifiers', () {
      expect(
        explorerGameEventLabel(
          _game(eventName: '123e4567-e89b-12d3-a456-426614174000'),
        ),
        isEmpty,
      );
      expect(
        explorerGameEventLabel(
          _game(eventName: 'https://internal.example/events/private'),
        ),
        isEmpty,
      );
      expect(
        explorerGameEventLabel(
          _game(eventName: 'internal.example/events/private'),
        ),
        isEmpty,
      );
      expect(
        explorerGameEventLabel(
          _game(eventName: 'internal.example?token=private'),
        ),
        isEmpty,
      );
      expect(
        explorerGameEventLabel(_game(eventName: 'U.S. Open')),
        'U.S. Open',
      );
    });

    // Reported 2026-07-26: broadcast rows showed "Round 5: Prishita Gupta -
    // Priyanka, K" where the tournament belongs. Their PGN Event header IS the
    // pairing label; the parent event lives only in the Site broadcast slug.
    test('round/pairing Event falls back to the broadcast Site event', () {
      final broadcast = mapGamebasePreviewToTourModel({
        'id': 'g1',
        'white': 'Khripachenko, Alexander',
        'black': 'Radovanovic, Mihajlo',
        'event': 'Round 9: Khripachenko, Alexander - Radovanovic, Mihajlo',
        'site':
            'https://lichess.org/broadcast/serbia-open-2026-masters/round-9/DAAVHAd2/RUGgc76P',
      });
      expect(broadcast.tourSlug, 'Serbia Open 2026 Masters');

      // A real event name still wins over the Site slug: the slug is
      // per-section, the Event header carries the canonical event.
      final named = mapGamebasePreviewToTourModel({
        'id': 'g2',
        'white': 'A',
        'black': 'B',
        'event': 'Scottish Int Open 2026',
        'site': 'https://lichess.org/broadcast/scottish-open-a/round-3/x/y',
      });
      expect(named.tourSlug, 'Scottish Int Open 2026');

      // Venue Sites (TWIC archive rows) leave a real event name alone.
      final twic = mapGamebasePreviewToTourModel({
        'id': 'g3',
        'white': 'A',
        'black': 'B',
        'event': '22nd Baltic Pearl Open A',
        'site': 'Lazy POL',
      });
      expect(twic.tourSlug, '22nd Baltic Pearl Open A');
    });

    test('a round label never reaches the card, with or without a Site', () {
      // Nothing to fall back on ⇒ the slot stays empty rather than print the
      // two names a third time.
      expect(
        explorerGameEventLabel(
          _game(eventName: 'Round 5: Prishita Gupta - Priyanka, K'),
        ),
        isEmpty,
      );
      expect(
        explorerGameEventLabel(_game(eventName: 'Board 2: Carlsen - Nakamura')),
        isEmpty,
      );
    });

    test('year label comes from the game date; empty without one', () {
      expect(explorerGameYearLabel(_game()), '2024');
      expect(explorerGameYearLabel(_game(playedOn: null)), isEmpty);
    });

    test(
      'event name drops the year it already carries, never its identity',
      () {
        String label(String event, DateTime? on) =>
            explorerGameEventLabel(_game(eventName: event, playedOn: on));

        final on2026 = DateTime(2026, 3, 4);
        // Trailing, embedded, and leading — the year line carries it instead.
        expect(label('Scottish Int Open 2026', on2026), 'Scottish Int Open');
        expect(
          label('Serbia Open 2026 Masters', on2026),
          'Serbia Open Masters',
        );
        expect(
          label('2026 Turkish Championship', on2026),
          'Turkish Championship',
        );
        expect(
          label('Tata Steel 2026 - Masters', on2026),
          'Tata Steel - Masters',
        );
        // A different year is part of the name, not a repeat of this game's.
        expect(label('Tata Steel 2025', on2026), 'Tata Steel 2025');
        // Digits inside a longer number are not the year.
        expect(label('Event 20261 Open', on2026), 'Event 20261 Open');
        // Real gamebase names where the year is welded into a date or a range —
        // cutting it out would leave a wreck.
        expect(
          label('Friday Night Quads 05.29.2026', on2026),
          'Friday Night Quads 05.29.2026',
        );
        expect(
          label('Vojvodina Open 2026/27', on2026),
          'Vojvodina Open 2026/27',
        );
        // Brackets must not be left empty.
        expect(label('Vojvodina Open (2026)', on2026), 'Vojvodina Open');
        // An event named only for its year keeps that name.
        expect(label('2026', on2026), '2026');
        expect(
          label('Biel International Chess Festival', on2026),
          'Biel International Chess Festival',
        );
      },
    );

    // The strip pages one card at a time, so a card may not grow because of the
    // metadata it happens to carry.

    // A huge OS text size must never crop the event or burst the fixed card:
    // the year gives up its line instead.

    test('preview mapping prefers a human event name and rejects raw IDs', () {
      final human = mapGamebasePreviewToTourModel({
        'id': 'g1',
        'white': 'A',
        'black': 'B',
        'event_name': 'Brazilian Championship 2026',
        'event': '123e4567-e89b-12d3-a456-426614174000',
      });
      expect(human.tourSlug, 'Brazilian Championship 2026');

      final opaqueOnly = mapGamebasePreviewToTourModel({
        'id': 'g2',
        'white': 'A',
        'black': 'B',
        'event': '123e4567-e89b-12d3-a456-426614174000',
      });
      expect(opaqueOnly.tourSlug, isNull);
    });
  });

  group('resolveExplorerCardBodyAction (first body tap opens board)', () {
    test('unfocused body always opens the chess board game', () {
      expect(
        resolveExplorerCardBodyAction(isThisCardFocused: false),
        ExplorerCardBodyAction.openGame,
      );
    });

    test('focused body still opens — never clear-focus-only fen snap', () {
      // Regression: focused body used to clear focus only, which jumped the
      // mini-board to the terminal fen without navigating to the board screen.
      expect(
        resolveExplorerCardBodyAction(isThisCardFocused: true),
        ExplorerCardBodyAction.openGame,
      );
    });
  });

  group('resolveExplorerCardOpenInitialFen (continue from focused ply)', () {
    test('unfocused open uses explorer anchor fen', () {
      final fen = resolveExplorerCardOpenInitialFen(
        gameId: 'g1',
        anchorFen: _anchorFen,
        focus: null,
      );
      expect(fen, _anchorFen);
    });

    test('focused open uses focus.boardFen at mid continuation ply', () {
      final line = _lineFromUcis(const ['e2e4', 'e7e5', 'g1f3']);
      final focus = ExplorerGameFocus(
        gameId: 'g1',
        anchorFen: _anchorFen,
        sans: line.sans,
        fens: line.fens,
        ply: 1, // after e5
      );
      expect(focus.boardFen, line.fens[2]);
      final fen = resolveExplorerCardOpenInitialFen(
        gameId: 'g1',
        anchorFen: _anchorFen,
        focus: focus,
      );
      expect(fen, focus.boardFen);
      expect(fen, isNot(_anchorFen));
    });

    test('focus for a different game id falls back to anchor', () {
      final line = _lineFromUcis(const ['e2e4', 'e7e5']);
      final focus = ExplorerGameFocus(
        gameId: 'other',
        anchorFen: _anchorFen,
        sans: line.sans,
        fens: line.fens,
        ply: 0,
      );
      final fen = resolveExplorerCardOpenInitialFen(
        gameId: 'g1',
        anchorFen: _anchorFen,
        focus: focus,
      );
      expect(fen, _anchorFen);
    });
  });

  // The card's eval bar takes its width from the metadata column on the right,
  // never from the board, and only the cards on screen are rated.

  group('shouldExpandExplorerGamesOverPv', () {
    test('true only when visible page + explorer open + games pinned', () {
      expect(
        shouldExpandExplorerGamesOverPv(
          pageVisible: true,
          explorerPanelVisible: true,
          gamesPinned: true,
        ),
        isTrue,
      );
      expect(
        shouldExpandExplorerGamesOverPv(
          pageVisible: false,
          explorerPanelVisible: true,
          gamesPinned: true,
        ),
        isFalse,
      );
      expect(
        shouldExpandExplorerGamesOverPv(
          pageVisible: true,
          explorerPanelVisible: false,
          gamesPinned: true,
        ),
        isFalse,
      );
      expect(
        shouldExpandExplorerGamesOverPv(
          pageVisible: true,
          explorerPanelVisible: true,
          gamesPinned: false,
        ),
        isFalse,
      );
    });
  });

  group('board nav arrow ownership while games pinned', () {
    test(
      'resolveBoardNavArrowRouting hands arrows to focus notifier when pinned',
      () {
        final container = ProviderContainer();
        addTearDown(container.dispose);

        // Games expand mode active — must not change arrow ownership.
        container.read(explorerInlineGamesPinnedProvider.notifier).state = true;

        final line = _lineFromUcis(const ['e2e4', 'e7e5', 'g1f3']);
        final focusNotifier = container.read(
          explorerFocusedGameProvider.notifier,
        );
        focusNotifier.focus(
          gameId: 'g1',
          anchorFen: _anchorFen,
          sans: line.sans,
          fens: line.fens,
          ply: 0,
        );

        var boardForwardHits = 0;
        var boardBackwardHits = 0;
        final routing = resolveBoardNavArrowRouting(
          focus: container.read(explorerFocusedGameProvider),
          focusNotifier: focusNotifier,
          boardCanMoveForward: true,
          boardCanMoveBackward: true,
          onBoardForward: () => boardForwardHits++,
          onBoardBackward: () => boardBackwardHits++,
          onBoardLongPressBackwardStart: () {},
          onBoardLongPressBackwardEnd: () {},
          onBoardLongPressForwardStart: () {},
          onBoardLongPressForwardEnd: () {},
        );

        expect(routing.canMoveForward, isTrue);
        expect(routing.canMoveBackward, isTrue);
        expect(routing.onRightMove, isNotNull);
        expect(routing.onLeftMove, isNotNull);

        routing.onRightMove!();
        expect(container.read(explorerFocusedGameProvider)!.ply, 1);
        expect(boardForwardHits, 0);

        routing.onRightMove!();
        expect(container.read(explorerFocusedGameProvider)!.ply, 2);

        routing.onLeftMove!();
        expect(container.read(explorerFocusedGameProvider)!.ply, 1);
        expect(boardBackwardHits, 0);

        // Pin still true after arrow steps.
        expect(container.read(explorerInlineGamesPinnedProvider), isTrue);
      },
    );
  });

  group('focused card long-press endpoint navigation', () {
    test(
      'when focus is null, long-press callbacks route to board handlers',
      () {
        final container = ProviderContainer();
        addTearDown(container.dispose);

        final focusNotifier = container.read(
          explorerFocusedGameProvider.notifier,
        );

        var boardForwardStart = 0;
        var boardForwardEnd = 0;
        var boardBackwardStart = 0;
        var boardBackwardEnd = 0;

        final routing = resolveBoardNavArrowRouting(
          focus: null,
          focusNotifier: focusNotifier,
          boardCanMoveForward: true,
          boardCanMoveBackward: true,
          onBoardForward: () {},
          onBoardBackward: () {},
          onBoardLongPressBackwardStart: () => boardBackwardStart++,
          onBoardLongPressBackwardEnd: () => boardBackwardEnd++,
          onBoardLongPressForwardStart: () => boardForwardStart++,
          onBoardLongPressForwardEnd: () => boardForwardEnd++,
        );

        expect(routing.onLongPressForwardStart, isNotNull);
        expect(routing.onLongPressForwardEnd, isNotNull);
        expect(routing.onLongPressBackwardStart, isNotNull);
        expect(routing.onLongPressBackwardEnd, isNotNull);

        routing.onLongPressForwardStart!();
        routing.onLongPressForwardEnd!();
        routing.onLongPressBackwardStart!();
        routing.onLongPressBackwardEnd!();

        expect(boardForwardStart, 1);
        expect(boardForwardEnd, 1);
        expect(boardBackwardStart, 1);
        expect(boardBackwardEnd, 1);
        expect(focusNotifier.isLongPressing, isFalse);
      },
    );

    test('clear cancels in-flight long-press timer', () {
      final container = ProviderContainer();
      addTearDown(container.dispose);

      final focusSub = container.listen(
        explorerFocusedGameProvider,
        (_, __) {},
      );
      addTearDown(focusSub.close);

      final line = _lineFromUcis(const ['e2e4', 'e7e5', 'g1f3']);
      final focusNotifier = container.read(
        explorerFocusedGameProvider.notifier,
      );
      focusNotifier.focus(
        gameId: 'g1',
        anchorFen: _anchorFen,
        sans: line.sans,
        fens: line.fens,
        ply: 0,
      );

      focusNotifier.startLongPressForward();
      expect(focusNotifier.isLongPressing, isTrue);

      focusNotifier.clear();
      expect(focusNotifier.isLongPressing, isFalse);
      expect(container.read(explorerFocusedGameProvider), isNull);
    });
  });
}
