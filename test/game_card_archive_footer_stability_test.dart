// Regression cover for the Miniatures Games tab layout shift.
//
// Archive lists (Miniatures, gamebase search) render finished games that have
// no clock and no last move. Two things used to go wrong there:
//   1. the card grew or shrank a frame or two after first paint, because the
//      row height was derived from whatever async data happened to have landed
//      — which reflowed the whole sliver under the user, and
//   2. the fixed-height footer strip rendered completely empty.
//
// GameCard's sections are fixed-height (60.h header + 24.h footer), so the row
// height must be identical on the first pumped frame and after everything has
// settled, and `footerDetail` must fill the otherwise-blank footer.
import 'package:chessever2/providers/engine_settings_provider.dart';
import 'package:chessever2/screens/tour_detail/games_tour/models/games_tour_model.dart';
import 'package:chessever2/screens/tour_detail/games_tour/widgets/game_card.dart';
import 'package:chessever2/screens/tour_detail/games_tour/widgets/games_tour_content_provider.dart';
import 'package:chessever2/theme/app_colors.dart';
import 'package:chessever2/utils/responsive_helper.dart';
import 'package:chessever2/widgets/atomic_countdown_text.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';

GamesTourModel _archiveGame() {
  PlayerCard player(String name) => PlayerCard(
    name: name,
    federation: '',
    title: '',
    rating: 2600,
    countryCode: '',
    team: null,
  );

  return GamesTourModel(
    gameId: 'mini-1',
    source: GameSource.gamebase,
    whitePlayer: player('Morphy'),
    blackPlayer: player('Duke of Brunswick'),
    whiteTimeDisplay: '--:--',
    blackTimeDisplay: '--:--',
    whiteClockCentiseconds: 0,
    blackClockCentiseconds: 0,
    gameStatus: GameStatus.whiteWins,
    roundId: 'gamebase-miniatures',
    // Archive rows carry an event *name* here, never a broadcast tour id.
    tourId: 'Paris Opera',
    eco: 'C41',
    boardNr: 17,
  );
}

Future<void> _pumpCard(
  WidgetTester tester, {
  String? footerDetail,
  FinishedFooterStyle? finishedFooter,
  GamesTourModel? game,
  bool showEngineGauge = true,
}) {
  return tester.pumpWidget(
    ProviderScope(
      overrides: [
        // Keeps the real settings load (and its sqlite init timeout timer) out
        // of the test; the card only reads showEngineGauge from it.
        engineSettingsProviderNew.overrideWith(
          () => _FakeEngineSettings(showEngineGauge: showEngineGauge),
        ),
      ],
      child: MaterialApp(
        theme: ThemeData.dark().copyWith(extensions: const [AppColors.dark]),
        home: Builder(
          builder: (context) {
            ResponsiveHelper.init(context);
            return Scaffold(
              body: Center(
                child: GameCard(
                  matchComparison: MatchWithComparison(
                    game: game ?? _archiveGame(),
                    comparison: MatchComparison.sameOrder,
                  ),
                  pinnedIds: const [],
                  onPinToggle: (_) {},
                  onTap: () {},
                  footerDetail: footerDetail,
                  finishedFooter: finishedFooter,
                ),
              ),
            );
          },
        ),
      ),
    ),
  );
}

class _FakeEngineSettings extends AsyncNotifier<EngineSettings>
    implements EngineSettingsNotifierNew {
  _FakeEngineSettings({required this.showEngineGauge});

  final bool showEngineGauge;

  @override
  Future<EngineSettings> build() async =>
      EngineSettings(showEngineGaugeInGrid: showEngineGauge);

  @override
  dynamic noSuchMethod(Invocation invocation) => null;
}

/// Drains the card's async work without pumpAndSettle, which never returns
/// while background retry timers keep rescheduling.
Future<void> _settle(WidgetTester tester) async {
  for (var i = 0; i < 3; i++) {
    await tester.pump();
  }
  await tester.pump(const Duration(seconds: 10));
}

void main() {
  testWidgets('unstarted match shells hide clocks despite a fallback date', (
    tester,
  ) async {
    await _pumpCard(
      tester,
      showEngineGauge: false,
      game: _archiveGame().copyWith(
        source: GameSource.supabase,
        // No persisted spoiler preference is needed for the clock policy.
        tourId: '',
        gameStatus: GameStatus.ongoing,
        fen: 'rnbqkbnr/pppppppp/8/8/8/8/PPPPPPPP/RNBQKBNR w KQkq - 0 1',
        whiteClockSeconds: 301,
        blackClockSeconds: 301,
        whiteTimeDisplay: '5:01',
        blackTimeDisplay: '5:01',
        lastMoveTime: DateTime.utc(2026, 11, 16),
      ),
    );
    await _settle(tester);
    expect(find.byType(AtomicCountdownText), findsNothing);
    expect(find.text('VS'), findsOneWidget);
    expect(find.text('0:00'), findsNothing);
  });
  final savedGame = _archiveGame().copyWith(
    source: GameSource.savedAnalysis,
    fen: 'rnbqkbnr/pppp1ppp/8/4p3/4P3/8/PPPP1PPP/RNBQKBNR w KQkq e6 0 2',
    lastMove: 'e7e5',
  );

  testWidgets('a stored unfinished PGN stays unfinished and never says LIVE', (
    tester,
  ) async {
    await _pumpCard(
      tester,
      game: savedGame.copyWith(
        source: GameSource.boardEditor,
        gameStatus: GameStatus.ongoing,
      ),
      showEngineGauge: false,
    );
    await _settle(tester);
    expect(find.text('LIVE'), findsNothing);
    expect(find.text('*'), findsOneWidget);
    expect(find.text('--:--'), findsNothing);
    expect(tester.takeException(), isNull);
  });

  testWidgets('recorded PGN clocks remain static on an unfinished position', (
    tester,
  ) async {
    await _pumpCard(
      tester,
      game: savedGame.copyWith(
        source: GameSource.boardEditor,
        gameStatus: GameStatus.ongoing,
        whiteTimeDisplay: '05:00',
        whiteClockSeconds: 300,
        whiteClockCentiseconds: 30000,
        lastMoveTime: DateTime.now(),
      ),
      showEngineGauge: false,
    );
    await _settle(tester);
    expect(find.text('05:00'), findsOneWidget);
    expect(find.text('04:50'), findsNothing);
    expect(tester.takeException(), isNull);
  });

  testWidgets(
    'a started saved game shows moves without missing-clock placeholders',
    (tester) async {
      await _pumpCard(tester, game: savedGame);
      await _settle(tester);
      expect(find.text('--:--'), findsNothing);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets('a saved game displays recorded zero and hides an unknown side', (
    tester,
  ) async {
    await _pumpCard(
      tester,
      game: savedGame.copyWith(whiteClockSeconds: 0, whiteTimeDisplay: '00:00'),
    );
    await _settle(tester);
    expect(find.text('00:00'), findsOneWidget);
    expect(find.text('--:--'), findsNothing);
    expect(tester.takeException(), isNull);
  });

  testWidgets('archive card height does not change once async data settles', (
    tester,
  ) async {
    await _pumpCard(tester, footerDetail: 'Paris Opera  ·  C41  ·  17 moves');

    final firstFrame = tester.getSize(find.byType(GameCard));

    // Let every provider the card touches resolve. pumpAndSettle is not usable
    // here: the settings/sqlite providers schedule their own retry timers, so
    // the tree never reaches a quiescent state.
    await _settle(tester);
    final settled = tester.getSize(find.byType(GameCard));

    expect(settled.height, firstFrame.height);
  });

  testWidgets('footerDetail fills the footer strip archive games leave blank', (
    tester,
  ) async {
    await _pumpCard(tester);
    await _settle(tester);
    expect(find.text('Paris Opera  ·  C41  ·  17 moves'), findsNothing);
    // A card whose list asks for no finished line keeps the strip it always
    // had (tournament archive, saved analysis, Today shells).
    expect(find.text('Paris Opera'), findsNothing);
    expect(find.text('C41'), findsNothing);

    await _pumpCard(tester, footerDetail: 'Paris Opera  ·  C41  ·  17 moves');
    await _settle(tester);
    expect(find.text('Paris Opera  ·  C41  ·  17 moves'), findsOneWidget);
  });

  testWidgets('a finished broadcast names the game instead of its clocks', (
    tester,
  ) async {
    // A broadcast keeps final clocks on its strip; a list that asks for the
    // finished line gets the event and its code there instead of a clock pair
    // whose numbers no longer mean anything.
    await _pumpCard(
      tester,
      finishedFooter: FinishedFooterStyle.event,
      game: _archiveGame().copyWith(
        source: GameSource.gamebase,
        whiteClockSeconds: 300,
        blackClockSeconds: 300,
        whiteTimeDisplay: '05:00',
        blackTimeDisplay: '05:00',
        lastMove: 'Qh5#',
        lastMoveTime: DateTime(2026, 12, 1),
      ),
    );
    await _settle(tester);

    expect(find.text('Paris Opera'), findsOneWidget);
    expect(find.text('C41'), findsOneWidget);
    expect(find.text('01/12/2026'), findsOneWidget);
    expect(find.text('05:00'), findsNothing);
    expect(find.text('Qh5#'), findsNothing);
    expect(tester.takeException(), isNull);
  });

  testWidgets('with the event over the row the strip leads with the opening', (
    tester,
  ) async {
    await _pumpCard(
      tester,
      finishedFooter: FinishedFooterStyle.opening,
      game: _archiveGame().copyWith(
        source: GameSource.gamebase,
        openingName: 'Sicilian Defense',
        whiteClockSeconds: 300,
        blackClockSeconds: 300,
        whiteTimeDisplay: '05:00',
        blackTimeDisplay: '05:00',
        lastMoveTime: DateTime(2026, 12, 1),
      ),
    );
    await _settle(tester);

    expect(find.text('Sicilian Defense'), findsOneWidget);
    expect(find.text('01/12/2026'), findsOneWidget);
    expect(find.text('C41'), findsNothing);
    expect(find.text('Paris Opera'), findsNothing);
    expect(tester.takeException(), isNull);
  });

  testWidgets('the day heading the group leaves the date off the strip', (
    tester,
  ) async {
    await _pumpCard(
      tester,
      finishedFooter: FinishedFooterStyle.eventOnly,
      game: _archiveGame().copyWith(
        source: GameSource.gamebase,
        whiteClockSeconds: 300,
        blackClockSeconds: 300,
        whiteTimeDisplay: '05:00',
        blackTimeDisplay: '05:00',
        lastMoveTime: DateTime(2026, 12, 1),
      ),
    );
    await _settle(tester);

    expect(find.text('Paris Opera'), findsOneWidget);
    expect(find.text('C41'), findsOneWidget);
    expect(find.text('01/12/2026'), findsNothing);
    expect(tester.takeException(), isNull);
  });

  testWidgets('a broadcast slug is spelled out in the strip', (tester) async {
    await _pumpCard(
      tester,
      finishedFooter: FinishedFooterStyle.eventOnly,
      game: _archiveGame().copyWith(
        source: GameSource.gamebase,
        tourId: '3-0-thursday-december-03-2026-second',
        eco: 'B40',
        whiteClockSeconds: 300,
        blackClockSeconds: 300,
        whiteTimeDisplay: '05:00',
        blackTimeDisplay: '05:00',
      ),
    );
    await _settle(tester);

    expect(find.text('3+0 Thursday December 03 2026 Second'), findsOneWidget);
    expect(find.text('B40'), findsOneWidget);
    expect(find.text('3-0-thursday-december-03-2026-second'), findsNothing);
    expect(tester.takeException(), isNull);
  });

  testWidgets('a card that passes no style keeps its last move', (
    tester,
  ) async {
    await _pumpCard(
      tester,
      game: _archiveGame().copyWith(
        lastMove: 'Qh5#',
        lastMoveTime: DateTime(2026, 12, 1),
      ),
    );
    await _settle(tester);

    expect(find.text('Paris Opera'), findsNothing);
    expect(find.text('01/12/2026'), findsNothing);
    expect(tester.takeException(), isNull);
  });

  testWidgets('an unfinished game keeps its strip even when a style is set', (
    tester,
  ) async {
    await _pumpCard(
      tester,
      finishedFooter: FinishedFooterStyle.event,
      game: _archiveGame().copyWith(
        gameStatus: GameStatus.ongoing,
        lastMoveTime: DateTime(2026, 12, 1),
      ),
    );
    await _settle(tester);

    expect(find.text('Paris Opera'), findsNothing);
    expect(find.text('01/12/2026'), findsNothing);
    expect(tester.takeException(), isNull);
  });

  for (final placeholder in ['?', 'import_preview', 'opening_explorer']) {
    testWidgets('placeholder event "$placeholder" is never printed', (
      tester,
    ) async {
      await _pumpCard(
        tester,
        finishedFooter: FinishedFooterStyle.eventOnly,
        game: _archiveGame().copyWith(tourId: placeholder),
      );
      await _settle(tester);

      expect(find.text(placeholder), findsNothing);
      expect(find.text('Import Preview'), findsNothing);
      expect(find.text('Opening Explorer'), findsNothing);
      expect(find.text('C41'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });
  }
}
