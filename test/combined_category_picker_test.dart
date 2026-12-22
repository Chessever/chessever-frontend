import 'package:chessever2/repository/supabase/tour/tour.dart';
import 'package:chessever2/screens/group_event/model/about_tour_model.dart';
import 'package:chessever2/screens/group_event/model/tour_detail_view_model.dart';
import 'package:chessever2/screens/tour_detail/combined/combined_category.dart';
import 'package:chessever2/screens/tour_detail/games_tour/models/games_app_bar_view_model.dart';
import 'package:chessever2/screens/tour_detail/provider/tour_detail_mode_provider.dart';
import 'package:chessever2/screens/tour_detail/provider/tour_detail_screen_provider.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';

const _groupName = 'Total Chess World Championship Tour';

Tour _tour(String id, String section) => Tour.virtual(
  id: id,
  name: '$_groupName | $section',
  slug: id,
  dates: [DateTime.utc(2026, 11, 7), DateTime.utc(2026, 11, 14)],
  players: const [],
);

final _groupA = _tour('tour-a', 'Group A');
final _groupB = _tour('tour-b', 'Group B');
final _mirror = _tour('tour-combined', 'Combined');

void main() {
  test('only a merged category other than the selected one is "other"', () {
    ProviderContainer container({required bool combined}) {
      final container = ProviderContainer(
        overrides: [
          combinedCategorySelectedProvider.overrideWithValue(combined),
          combinedCategoriesProvider.overrideWithValue(
            CombinedCategories.fromTours([
              for (final tour in [_groupA, _groupB])
                TourModel(tour: tour, roundStatus: RoundStatus.ongoing),
            ]),
          ),
          tourDetailScreenProviderOverride(
            TourDetailViewModel(
              aboutTourModel: AboutTourModel.fromTour(_groupA),
              liveTourIds: const [],
              tours: [
                for (final tour in [_groupA, _groupB, _mirror])
                  TourModel(tour: tour, roundStatus: RoundStatus.ongoing),
              ],
            ),
          ),
        ],
      );
      addTearDown(container.dispose);
      return container;
    }

    final combined = container(combined: true);
    // Group B is merged in but is not the category selected underneath.
    expect(combined.read(combinedOtherCategoryProvider('tour-b')), isTrue);
    // The selected category, the organizer mirror and a stranger are not.
    expect(combined.read(combinedOtherCategoryProvider('tour-a')), isFalse);
    expect(
      combined.read(combinedOtherCategoryProvider('tour-combined')),
      isFalse,
    );
    expect(combined.read(combinedOtherCategoryProvider('elsewhere')), isFalse);
    expect(combined.read(combinedOtherCategoryProvider('')), isFalse);

    // Outside Combined nothing changes for anyone.
    expect(
      container(combined: false).read(combinedOtherCategoryProvider('tour-b')),
      isFalse,
    );
  });

  test('Combined changes Games, Standings and Players only', () {
    expect(combinedAppliesToMode(TournamentDetailScreenMode.games), isTrue);
    expect(combinedAppliesToMode(TournamentDetailScreenMode.standings), isTrue);
    expect(combinedAppliesToMode(TournamentDetailScreenMode.players), isTrue);
    expect(combinedAppliesToMode(TournamentDetailScreenMode.about), isFalse);
    expect(combinedAppliesToMode(TournamentDetailScreenMode.bracket), isFalse);
  });
}
