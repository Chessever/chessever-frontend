import 'package:chessever2/main.dart' show routeObserver;
import 'package:chessever2/repository/supabase/group_broadcast/group_broadcast.dart';
import 'package:chessever2/repository/supabase/tour/tour.dart';
import 'package:chessever2/screens/group_event/model/about_tour_model.dart';
import 'package:chessever2/screens/group_event/model/tour_detail_view_model.dart';
import 'package:chessever2/screens/tour_detail/combined/combined_category.dart';
import 'package:chessever2/screens/tour_detail/games_tour/models/games_app_bar_view_model.dart';
import 'package:chessever2/screens/tour_detail/games_tour/providers/games_app_bar_provider.dart';
import 'package:chessever2/screens/tour_detail/games_tour/widgets/category_dropdown.dart';
import 'package:chessever2/screens/tour_detail/games_tour/widgets/games_app_bar_widget.dart';
import 'package:chessever2/screens/tour_detail/provider/tour_detail_mode_provider.dart';
import 'package:chessever2/screens/tour_detail/provider/tour_detail_repo_provider.dart';
import 'package:chessever2/screens/tour_detail/provider/tour_detail_screen_provider.dart';
import 'package:chessever2/theme/app_theme.dart';
import 'package:chessever2/utils/responsive_helper.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';

class _MemoryStore implements TourSelectionStore {
  final Map<String, String> values = {};
  @override
  Future<String?> getString(String key) async => values[key];
  @override
  Future<void> remove(String key) async => values.remove(key);
  @override
  Future<void> setString(String key, String value) async => values[key] = value;
}

const _groupName = 'Total Chess World Championship Tour';
const _groupId = 'total_chess_world_championship_tour';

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

final _broadcast = GroupBroadcast.fromJson({
  'id': _groupId,
  'created_at': '2026-11-05T19:50:50.000Z',
  'name': _groupName,
  'search': const <String>[],
});

/// The synthetic row reads "Combined   all N"; an organizer's own Combined
/// section is a plain category row without the count.
Finder _combinedRow(int count) =>
    find.textContaining('all $count', findRichText: true);

Future<ProviderContainer> _pumpPicker(
  WidgetTester tester, {
  required List<Tour> tours,
  bool entitled = true,
  TournamentDetailScreenMode mode = TournamentDetailScreenMode.games,
}) async {
  tester.view.physicalSize = const Size(393 * 3, 852 * 3);
  tester.view.devicePixelRatio = 3;
  addTearDown(tester.view.reset);

  final container = ProviderContainer(
    overrides: [
      selectedBroadcastModelProvider.overrideWith((ref) => _broadcast),
      selectedTourModeProvider.overrideWith((ref) => mode),
      tourSelectionStoreProvider.overrideWithValue(_MemoryStore()),
      gamesAppBarTourIdProvider.overrideWith((ref) => null),
      combinedCategoryEntitledProvider.overrideWithValue(entitled),
      tourDetailScreenProviderOverride(
        TourDetailViewModel(
          aboutTourModel: AboutTourModel.fromTour(tours.first),
          liveTourIds: const [],
          tours: [
            for (final tour in tours)
              TourModel(tour: tour, roundStatus: RoundStatus.ongoing),
          ],
        ),
      ),
    ],
  );
  addTearDown(container.dispose);

  await tester.pumpWidget(
    UncontrolledProviderScope(
      container: container,
      child: MaterialApp(
        theme: AppTheme.darkTheme,
        navigatorObservers: [routeObserver],
        home: Builder(
          builder: (context) {
            ResponsiveHelper.init(context);
            return const Scaffold(
              body: SafeArea(
                child: Align(
                  alignment: Alignment.topCenter,
                  child: GamesAppBarWidget(),
                ),
              ),
            );
          },
        ),
      ),
    ),
  );
  await tester.pump();
  return container;
}

Future<void> _openPicker(WidgetTester tester) async {
  await tester.tap(find.byType(CategoryDropdown));
  await tester.pump();
  await tester.pump(const Duration(milliseconds: 400));
}

Future<void> _settlePicker(WidgetTester tester) async {
  await tester.pump();
  await tester.pump(const Duration(milliseconds: 400));
}

/// Marquee and shimmer tickers outlive the assertions; let them drain.
Future<void> _drain(WidgetTester tester) async {
  await tester.pumpWidget(const SizedBox());
  await tester.pump(const Duration(seconds: 30));
}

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

  testWidgets('without Premium the row is locked and Combined stays off', (
    tester,
  ) async {
    final container = await _pumpPicker(
      tester,
      tours: [_groupA, _groupB],
      entitled: false,
    );
    await _openPicker(tester);

    expect(_combinedRow(2), findsOneWidget);
    expect(find.byIcon(Icons.lock_outline_rounded), findsOneWidget);

    await tester.tap(_combinedRow(2));
    await _settlePicker(tester);

    expect(container.read(combinedCategorySelectedProvider), isFalse);
    expect(find.text('Group A'), findsWidgets);
    await _drain(tester);
  });

  testWidgets('the open list goes on Back and under a page a link opens', (
    tester,
  ) async {
    await _pumpPicker(tester, tours: [_groupA, _groupB]);
    await _openPicker(tester);
    expect(_combinedRow(2), findsOneWidget);
    await tester.binding.handlePopRoute();
    await _settlePicker(tester);
    expect(_combinedRow(2), findsNothing);
    expect(find.byType(CategoryDropdown), findsOneWidget);

    await _openPicker(tester);
    expect(_combinedRow(2), findsOneWidget);
    Navigator.of(
      tester.element(find.byType(CategoryDropdown)),
    ).push(MaterialPageRoute<void>(builder: (_) => const Scaffold()));
    await _settlePicker(tester);
    expect(_combinedRow(2), findsNothing);
    expect(tester.takeException(), isNull);
    await _drain(tester);
  });

  test('Combined changes Games, Standings and Players only', () {
    expect(combinedAppliesToMode(TournamentDetailScreenMode.games), isTrue);
    expect(combinedAppliesToMode(TournamentDetailScreenMode.standings), isTrue);
    expect(combinedAppliesToMode(TournamentDetailScreenMode.players), isTrue);
    expect(combinedAppliesToMode(TournamentDetailScreenMode.about), isFalse);
    expect(combinedAppliesToMode(TournamentDetailScreenMode.bracket), isFalse);
  });
}
