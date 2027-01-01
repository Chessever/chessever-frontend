import 'package:chessever2/screens/tour_detail/provider/tour_detail_mode_provider.dart';
import 'package:chessever2/screens/tour_detail/provider/tour_detail_tabs.dart';
import 'package:chessever2/screens/tour_detail/games_tour/providers/knockout_tournament_state_provider.dart';
import 'package:chessever2/repository/supabase/round/round.dart';
import 'package:chessever2/widgets/page_spring.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('a page turned by its tab', () {
    Future<PageController> turning(
      WidgetTester tester, {
      ValueNotifier<ScrollPhysics?>? physics,
    }) async {
      final pages = PageController();
      addTearDown(pages.dispose);
      late BuildContext context;
      Widget view(ScrollPhysics? physics) => PageView(
        controller: pages,
        physics: physics,
        children: [
          for (var page = 0; page < 3; page++)
            Builder(
              builder: (here) {
                context = here;
                return ListView(children: const [SizedBox(height: 3000)]);
              },
            ),
        ],
      );
      await tester.pumpWidget(
        MaterialApp(
          home: physics == null
              ? view(null)
              : ValueListenableBuilder(
                  valueListenable: physics,
                  builder: (_, physics, _) => view(physics),
                ),
        ),
      );
      pages.springTo(2, context: context);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 90));
      expect(pages.page, inExclusiveRange(0, 1.5));
      return pages;
    }

    testWidgets('gets there when it is touched on its way', (tester) async {
      final pages = await turning(tester);
      await tester.dragFrom(const Offset(400, 300), const Offset(-5, 2));
      await tester.pumpAndSettle();
      expect(pages.page, 2);
    });

    testWidgets('gets there when its list is scrolled on its way', (
      tester,
    ) async {
      final pages = await turning(tester);
      await tester.dragFrom(const Offset(400, 300), const Offset(0, -200));
      await tester.pumpAndSettle();
      expect(pages.page, 2);
    });

    testWidgets('gets there when the pages may no longer be swiped', (
      tester,
    ) async {
      // The event page does this as its Bracket comes into view: the page view
      // starts over with another position, and the flight goes on in it.
      final physics = ValueNotifier<ScrollPhysics?>(null);
      addTearDown(physics.dispose);
      final pages = await turning(tester, physics: physics);
      final before = pages.position;
      physics.value = const NeverScrollableScrollPhysics();
      await tester.pump();
      expect(pages.position, isNot(before));
      expect(pages.headsElsewhere(1), isTrue);
      physics.value = null;
      await tester.pump();
      await tester.dragFrom(const Offset(400, 300), const Offset(-5, 2));
      await tester.pumpAndSettle();
      expect(pages.page, 2);
    });

    testWidgets('follows a finger that drags it', (tester) async {
      final pages = await turning(tester);
      await tester.dragFrom(const Offset(100, 300), const Offset(700, 0));
      await tester.pumpAndSettle();
      expect(pages.page, 0);

      // A later fling is its own.
      await tester.fling(find.byType(PageView), const Offset(-300, 0), 1000);
      await tester.pumpAndSettle();
      expect(pages.page, 1);
    });
  });

  group('tournament detail tab layouts', () {
    test('regular individual events expose three explicit modes', () {
      expect(regularTournamentDetailModes, const [
        TournamentDetailScreenMode.about,
        TournamentDetailScreenMode.games,
        TournamentDetailScreenMode.standings,
      ]);
    });

    test('individual knockouts retain Standings alongside Bracket', () {
      expect(knockoutTournamentDetailModes, const [
        TournamentDetailScreenMode.about,
        TournamentDetailScreenMode.games,
        TournamentDetailScreenMode.standings,
        TournamentDetailScreenMode.bracket,
      ]);
    });

    test('team events preserve Standings then Players', () {
      expect(teamTournamentDetailModes, const [
        TournamentDetailScreenMode.about,
        TournamentDetailScreenMode.games,
        TournamentDetailScreenMode.standings,
        TournamentDetailScreenMode.players,
      ]);
    });

    test('page mappings use the visible list rather than enum order', () {
      expect(
        tournamentDetailPageForMode(
          regularTournamentDetailModes,
          TournamentDetailScreenMode.standings,
        ),
        2,
      );
      expect(
        tournamentDetailPageForMode(
          knockoutTournamentDetailModes,
          TournamentDetailScreenMode.standings,
        ),
        2,
      );
      expect(
        tournamentDetailModeForPage(knockoutTournamentDetailModes, 2),
        TournamentDetailScreenMode.standings,
      );
      expect(
        tournamentDetailModeForPage(knockoutTournamentDetailModes, 3),
        TournamentDetailScreenMode.bracket,
      );
      expect(
        tournamentDetailModeForPage(teamTournamentDetailModes, 2),
        TournamentDetailScreenMode.standings,
      );
    });

    test('an unavailable mode safely normalizes to Games', () {
      expect(
        normalizeTournamentDetailMode(
          regularTournamentDetailModes,
          TournamentDetailScreenMode.bracket,
        ),
        TournamentDetailScreenMode.games,
      );
      expect(
        tournamentDetailPageForMode(
          regularTournamentDetailModes,
          TournamentDetailScreenMode.bracket,
        ),
        1,
      );
      expect(
        tournamentDetailModeForPage(regularTournamentDetailModes, 99),
        TournamentDetailScreenMode.games,
      );
    });

    test('provisional layouts retain unresolved deep-link modes', () {
      expect(
        provisionalTournamentDetailLayoutForMode(
          TournamentDetailScreenMode.bracket,
        ),
        TournamentDetailLayout.individualKnockout,
      );
      expect(
        provisionalTournamentDetailLayoutForMode(
          TournamentDetailScreenMode.players,
        ),
        TournamentDetailLayout.team,
      );
      expect(
        provisionalTournamentDetailLayoutForMode(
          TournamentDetailScreenMode.standings,
        ),
        TournamentDetailLayout.regular,
      );
    });

    test('a Standings deep link survives resolved knockout detection', () {
      final tracker = TournamentDetailLayoutTracker();
      final selectedMode = tournamentDetailModeFromTabQuery('standings')!;
      tracker.resolve(
        tourId: 'ranked-knockout',
        isDetectionPending: true,
        unresolvedLayout: provisionalTournamentDetailLayoutForMode(
          selectedMode,
        ),
      );
      final layout = tracker.resolve(
        tourId: 'ranked-knockout',
        isKnockout: true,
      );
      final modes = tournamentDetailModesFor(layout);

      expect(normalizeTournamentDetailMode(modes, selectedMode), selectedMode);
      expect(
        tournamentDetailModeForPage(
          modes,
          tournamentDetailPageForMode(modes, selectedMode),
        ),
        selectedMode,
      );
    });
  });

  group('tour-keyed layout tracking', () {
    test('retains knockout layout across transient unresolved state', () {
      final tracker = TournamentDetailLayoutTracker();

      expect(
        tracker.resolve(tourId: 'world-cup-round-3', isKnockout: true),
        TournamentDetailLayout.individualKnockout,
      );
      expect(
        tracker.resolve(tourId: null),
        TournamentDetailLayout.individualKnockout,
      );
      expect(
        tracker.resolve(tourId: 'world-cup-round-3'),
        TournamentDetailLayout.individualKnockout,
      );
    });

    test('retains team layout without leaking it to a different tour', () {
      final tracker = TournamentDetailLayoutTracker();

      expect(
        tracker.resolve(tourId: 'team-event', isTeam: true),
        TournamentDetailLayout.team,
      );
      expect(
        tracker.resolve(tourId: 'regular-event'),
        TournamentDetailLayout.regular,
      );
      expect(
        tracker.resolve(tourId: 'team-event'),
        TournamentDetailLayout.team,
      );
    });

    test('upgrades a tour when inferred knockout detection arrives', () {
      final tracker = TournamentDetailLayoutTracker();

      expect(
        tracker.resolve(tourId: 'inferred-event'),
        TournamentDetailLayout.regular,
      );
      expect(
        tracker.resolve(tourId: 'inferred-event', isKnockout: true),
        TournamentDetailLayout.individualKnockout,
      );
      expect(
        tracker.resolve(tourId: 'inferred-event'),
        TournamentDetailLayout.individualKnockout,
      );
    });

    test('team detection wins when both signals are supplied', () {
      expect(
        tournamentDetailLayoutForDetection(isTeam: true, isKnockout: true),
        TournamentDetailLayout.team,
      );
    });

    test('keeps a requested Bracket layout while detection is pending', () {
      final tracker = TournamentDetailLayoutTracker();

      expect(
        tracker.resolve(
          tourId: 'loading-knockout',
          isDetectionPending: true,
          unresolvedLayout: TournamentDetailLayout.individualKnockout,
        ),
        TournamentDetailLayout.individualKnockout,
      );
      expect(
        tracker.resolve(tourId: 'loading-knockout', isKnockout: true),
        TournamentDetailLayout.individualKnockout,
      );
    });

    test('team overrides remembered knockout and can never be downgraded', () {
      final tracker = TournamentDetailLayoutTracker();

      expect(
        tracker.resolve(tourId: 'team-cup', isKnockout: true),
        TournamentDetailLayout.individualKnockout,
      );
      expect(
        tracker.resolve(tourId: 'team-cup', isTeam: true, isKnockout: true),
        TournamentDetailLayout.team,
      );
      expect(
        tracker.resolve(tourId: 'team-cup', isKnockout: true),
        TournamentDetailLayout.team,
      );
    });
  });

  group('knockout stage metadata evidence', () {
    test('team format keeps precedence over knockout round metadata', () {
      expect(
        isIndividualKnockoutFromEvidence(
          isTeamEvent: true,
          explicitFormat: false,
          roundMetadata: true,
          inferredFromGames: false,
        ),
        isFalse,
      );
    });

    test('explicit regular format vetoes a Finals name', () {
      expect(
        hasTrustworthyKnockoutStageMetadata(
          rounds: const [],
          tourName: 'National League Finals',
        ),
        isTrue,
      );
      expect(
        isIndividualKnockoutFromEvidence(
          isTeamEvent: false,
          explicitFormat: false,
          explicitNonKnockoutFormat: true,
          roundMetadata: true,
          inferredFromGames: false,
        ),
        isFalse,
      );
    });

    test('accepts a decimal first leg before a second game is published', () {
      expect(
        hasTrustworthyKnockoutStageMetadata(
          rounds: [_metadataRound('r3-1', 'Round 3.1', 'round-31')],
          tourName: 'Turkish Cup',
        ),
        isTrue,
      );
    });

    test('accepts an empty stage-scoped tour', () {
      expect(
        hasTrustworthyKnockoutStageMetadata(
          rounds: const [],
          tourName: 'FIDE World Cup 2025 | Round 3',
        ),
        isTrue,
      );
    });

    test('accepts a generic leg when the tour names its stage', () {
      expect(
        hasTrustworthyKnockoutStageMetadata(
          rounds: [_metadataRound('g1', 'Game 1', 'game-1')],
          tourName: 'Invitational | Semifinals',
        ),
        isTrue,
      );
    });

    test('does not classify ordinary numbered rounds or generic games', () {
      expect(
        hasTrustworthyKnockoutStageMetadata(
          rounds: [_metadataRound('r3', 'Round 3', 'round-3')],
          tourName: 'Swiss Championship',
        ),
        isFalse,
      );
      expect(
        hasTrustworthyKnockoutStageMetadata(
          rounds: [_metadataRound('g1', 'Game 1', 'game-1')],
          tourName: 'Invitational',
        ),
        isFalse,
      );
    });
  });

  group('mode affordances', () {
    test('search is hidden on About and Bracket only', () {
      expect(
        tournamentDetailModeHasSearch(TournamentDetailScreenMode.about),
        isFalse,
      );
      expect(
        tournamentDetailModeHasSearch(TournamentDetailScreenMode.bracket),
        isFalse,
      );
      expect(
        tournamentDetailModeHasSearch(TournamentDetailScreenMode.games),
        isTrue,
      );
      expect(
        tournamentDetailModeHasSearch(TournamentDetailScreenMode.standings),
        isTrue,
      );
      expect(
        tournamentDetailModeHasSearch(TournamentDetailScreenMode.players),
        isTrue,
      );
    });

    test('search stays from Games to Standings and fades into Bracket', () {
      double at(double page) =>
          tournamentDetailSearchVisibility(knockoutTournamentDetailModes, page);
      expect([at(1), at(1.5), at(2)], [1, 1, 1]);
      expect(at(2.5), 0.5);
      expect(at(3), 0);
    });

    test('tab query helpers map every explicit mode', () {
      for (final mode in TournamentDetailScreenMode.values) {
        expect(
          tournamentDetailModeFromTabQuery(
            tournamentDetailTabQueryForMode(mode),
          ),
          mode,
        );
      }
      expect(
        tournamentDetailModeFromTabQuery(' BRACKET '),
        TournamentDetailScreenMode.bracket,
      );
      expect(tournamentDetailModeFromTabQuery('unknown'), isNull);
      expect(tournamentDetailModeFromTabQuery(null), isNull);
    });
  });
}

Round _metadataRound(String id, String name, String slug) => Round(
  id: id,
  slug: slug,
  tourId: 'tour',
  tourSlug: 'tour',
  name: name,
  createdAt: DateTime.utc(2026, 1, 1),
  startsAt: DateTime.utc(2026, 1, 1),
  url: 'https://lichess.org/broadcast/tour/$slug/$id',
);
