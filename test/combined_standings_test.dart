import 'package:chessever2/repository/supabase/tour/tour.dart';
import 'package:chessever2/screens/tour_detail/games_tour/models/games_app_bar_view_model.dart';
import 'package:chessever2/screens/tour_detail/combined/combined_category.dart';
import 'package:chessever2/screens/tour_detail/combined/combined_standings.dart';
import 'package:chessever2/screens/tour_detail/player_tour/player_tour_screen_provider.dart';
import 'package:flutter_test/flutter_test.dart';

CombinedCategory _category(String tourId, String label, int order) =>
    CombinedCategory(tourId: tourId, label: label, avgElo: 2700, order: order);

void main() {
  group('buildCombinedStandingsGroups', () {
    test('one section per category, in picker order', () {
      final groups = buildCombinedStandingsGroups(
        categories: [
          _category('a', 'Group Stage | A', 0),
          _category('b', 'Group Stage | B', 1),
          _category('blitz', 'Blitz Tiebreak', 2),
        ],
        tourNamesById: const {
          'a': 'Total Chess | Group Stage | A',
          'b': 'Total Chess | Group Stage | B',
          'blitz': 'Total Chess | Blitz Tiebreak',
        },
      );

      expect(
        [for (final group in groups) group.label],
        ['Group Stage | A', 'Group Stage | B', 'Blitz Tiebreak'],
      );
      expect(groups.every((group) => group.tourIds.length == 1), isTrue);
    });

    test('pages of one board-paginated tournament are one table', () {
      final groups = buildCombinedStandingsGroups(
        categories: [
          _category('open-1', 'Open | Boards 1-50', 0),
          _category('open-2', 'Open | Boards 51-100', 1),
          _category('women', 'Women', 2),
        ],
        tourNamesById: const {
          'open-1': 'European Championship | Open | Boards 1-50',
          'open-2': 'European Championship | Open | Boards 51-100',
          'women': 'European Championship | Women',
        },
      );

      expect(groups, hasLength(2));
      expect(groups.first.tourIds, ['open-1', 'open-2']);
      expect(groups.first.label, 'Open');
      expect(groups.last.label, 'Women');
    });

    test('a tournament that is only pages keeps a name to show', () {
      final groups = buildCombinedStandingsGroups(
        categories: [
          _category('p1', 'Boards 1-100', 0),
          _category('p2', 'Boards 101-200', 1),
        ],
        tourNamesById: const {
          'p1': 'Titled Tuesday - Boards 1-100',
          'p2': 'Titled Tuesday - Boards 101-200',
        },
      );

      expect(groups, hasLength(1));
      expect(groups.single.tourIds, ['p1', 'p2']);
      expect(groups.single.label, 'All boards');
    });

    test('pages of different tournaments stay apart', () {
      final groups = buildCombinedStandingsGroups(
        categories: [
          _category('open', 'Open | Boards 1-50', 0),
          _category('women', 'Women | Boards 1-50', 1),
        ],
        tourNamesById: const {
          'open': 'Championship | Open | Boards 1-50',
          'women': 'Championship | Women | Boards 1-50',
        },
      );

      expect([for (final group in groups) group.label], ['Open', 'Women']);
    });

    test('an organizer copy of the other categories is left out', () {
      final groups = buildCombinedStandingsGroups(
        categories: [
          _category('a', 'Group A', 0),
          _category('all', 'Everyone', 1),
          _category('b', 'Group B', 2),
        ],
        tourNamesById: const {
          'a': 'E | Group A',
          'all': 'E',
          'b': 'E | Group B',
        },
        mirrorTourIds: const {'all'},
      );

      expect([for (final group in groups) group.id], ['a', 'b']);
    });

    test('a team category is marked, the others are not', () {
      final groups = buildCombinedStandingsGroups(
        categories: [_category('open', 'Open', 0), _category('u8', 'U8', 1)],
        tourNamesById: const {'open': 'Olympiad | Open', 'u8': 'Olympiad | U8'},
        teamTourIds: const {'open'},
      );

      expect(groups.first.isTeam, isTrue);
      expect(groups.last.isTeam, isFalse);
    });

    test('the selected page leads its table', () {
      const group = CombinedStandingsGroup(
        tourIds: ['p1', 'p2'],
        label: 'Open',
        isTeam: false,
      );

      expect(group.tourIdFor('p2'), 'p2');
      expect(group.tourIdFor('other'), 'p1');
      expect(group.tourIdFor(null), 'p1');
    });
  });

  group('standingsToursFor', () {
    TourModel tour(String id, String name) => TourModel(
      tour: Tour.virtual(
        id: id,
        name: name,
        slug: id,
        dates: const [],
        players: const [],
      ),
      roundStatus: RoundStatus.ongoing,
    );
    final tours = [
      tour('open-1', 'Championship | Open | Boards 1-50'),
      tour('open-2', 'Championship | Open | Boards 51-100'),
      tour('women-1', 'Championship | Women | Boards 1-50'),
      tour('blitz', 'Championship | Blitz'),
    ];

    test('a page resolves to every page of its own tournament', () {
      final related = standingsToursFor(
        tours,
        tourId: 'open-2',
        tourName: 'Championship | Open | Boards 51-100',
      );
      expect([for (final t in related) t.tour.id], ['open-1', 'open-2']);
    });

    test('a category of its own resolves to itself', () {
      final related = standingsToursFor(
        tours,
        tourId: 'blitz',
        tourName: 'Championship | Blitz',
      );
      expect([for (final t in related) t.tour.id], ['blitz']);
    });

    test('what counts as a page', () {
      expect(isBoardPaginationCategory('Open | Boards 1-50'), isTrue);
      expect(isBoardPaginationCategory('Open | Boards 252+'), isTrue);
      expect(isBoardPaginationCategory('Group Stage | A'), isFalse);
      expect(boardPaginationBaseName('Open | Boards 1-50'), 'Open |');
    });
  });
}
