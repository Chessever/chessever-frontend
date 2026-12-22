import 'package:chessever2/chat/botvinnik_provider.dart';
import 'package:chessever2/providers/engine_settings_provider.dart';
import 'package:chessever2/repository/supabase/group_broadcast/group_broadcast.dart';
import 'package:chessever2/repository/supabase/tour/tour.dart';
import 'package:chessever2/screens/group_event/model/about_tour_model.dart';
import 'package:chessever2/screens/group_event/model/tour_detail_view_model.dart';
import 'package:chessever2/screens/tour_detail/games_tour/models/games_app_bar_view_model.dart';
import 'package:chessever2/screens/tour_detail/games_tour/providers/event_no_spoilers_provider.dart';
import 'package:chessever2/screens/tour_detail/games_tour/providers/games_app_bar_provider.dart';
import 'package:chessever2/screens/tour_detail/games_tour/providers/games_list_view_mode_provider.dart';
import 'package:chessever2/screens/tour_detail/games_tour/providers/games_tour_provider.dart';
import 'package:chessever2/screens/tour_detail/games_tour/providers/games_tour_screen_provider.dart';
import 'package:chessever2/screens/tour_detail/games_tour/providers/knockout_tournament_state_provider.dart';
import 'package:chessever2/screens/tour_detail/games_tour/providers/live_tour_id_provider.dart';
import 'package:chessever2/screens/tour_detail/provider/tour_detail_mode_provider.dart';
import 'package:chessever2/screens/tour_detail/provider/tour_detail_screen_provider.dart';
import 'package:chessever2/screens/tour_detail/tournament_detail_screen.dart';
import 'package:chessever2/theme/app_theme.dart';
import 'package:chessever2/utils/responsive_helper.dart';
import 'package:chessever2/widgets/search_mode/search_mode.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';

/// The event screen's search (Trello #1420, 2026-11-18 navigation overhaul):
/// no search row on top any more. Games and Standings float a search button
/// in the thumb's reach; it opens the tab under a full-page search, the field
/// in the header's place, on the shared search mode (`SearchModeHost`): the
/// tab under it is the tab itself, kept on screen through the search.

const _about = AboutTourModel(
  id: 'tour-1',
  slug: 'test-open',
  name: 'Test Open',
  description: '',
  imageUrl: '',
  players: [],
  timeControl: '90+30',
  date: '1 Jan 2026',
  location: '',
  websiteUrl: '',
  standingsUrl: '',
  tourUrl: '',
  groupBroadcastId: 'gb-1',
);

TourDetailViewModel _viewModel() => TourDetailViewModel(
  aboutTourModel: _about,
  liveTourIds: const [],
  tours: [
    TourModel(
      tour: Tour.virtual(
        id: 'tour-1',
        name: 'Test Open',
        slug: 'test-open',
        dates: [DateTime.utc(2026, 1, 1), DateTime.utc(2026, 1, 9)],
        players: const [],
      ),
      roundStatus: RoundStatus.ongoing,
    ),
  ],
);

List<Override> _overrides(
  TournamentDetailScreenMode mode, {
  Override? gamesScreen,
  Override? anyLive,
}) => [
  selectedBroadcastModelProvider.overrideWith(
    (ref) => GroupBroadcast(
      id: 'gb-1',
      createdAt: DateTime(2026),
      name: 'Test Open',
      search: const [],
    ),
  ),
  tourDetailScreenProviderOverride(_viewModel()),
  selectedTourModeProvider.overrideWith((ref) => mode),
  liveTourIdProvider.overrideWith(
    (ref) => Stream<List<String>>.value(const <String>[]),
  ),
  shouldStreamProvider.overrideWith((ref) => false),
  gamesAppBarTourIdProvider.overrideWith((ref) => null),
  botvinnikEnabledProvider.overrideWith(_DisabledChat.new),
  gamesListViewModeProvider.overrideWithValue(GamesListViewMode.gamesCard),
  engineSettingsProviderNew.overrideWith(_TestEngineSettings.new),
  eventNoSpoilersProvider.overrideWith(
    (ref, tourId) => _TestSpoilers(ref: ref, tourId: tourId),
  ),
  knockoutTournamentStateProvider.overrideWith(
    (ref, tourId) => const KnockoutTournamentState.empty(),
  ),
  gamesScreen ??
      gamesTourScreenProvider.overrideWith(
        (ref) => GamesTourScreenProvider.loading(ref: ref),
      ),
  ?anyLive,
];

Future<void> _pumpScreen(
  WidgetTester tester, {
  required TournamentDetailScreenMode mode,
  Size size = const Size(393, 852),
  double textScale = 1,
  List<Override>? overrides,
}) async {
  tester.view.physicalSize = size;
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  await tester.pumpWidget(
    ProviderScope(
      overrides: overrides ?? _overrides(mode),
      child: MaterialApp(
        theme: AppTheme.darkTheme,
        builder: (context, child) => MediaQuery(
          data: MediaQuery.of(
            context,
          ).copyWith(textScaler: TextScaler.linear(textScale)),
          child: child!,
        ),
        home: Builder(
          builder: (context) {
            ResponsiveHelper.init(context);
            return const TournamentDetailScreen();
          },
        ),
      ),
    ),
  );
  await tester.pump();
  await tester.pump(const Duration(milliseconds: 500));
}

/// Runs the search's morph (one spring, about a third of a second) to rest,
/// a frame at a time.
Future<void> _frames(WidgetTester tester, [int count = 40]) async {
  for (var i = 0; i < count; i++) {
    await tester.pump(const Duration(milliseconds: 16));
  }
}

Future<void> _unmount(WidgetTester tester) async {
  await tester.pumpWidget(const SizedBox.shrink());
  // A long category name scrolls as a marquee whose pause timer outlives the
  // tree; let it run out.
  await tester.pump(const Duration(seconds: 3));
}

const _storageChannels = [
  MethodChannel('com.tekartik.sqflite'),
  MethodChannel('plugins.flutter.io/path_provider'),
];

/// The event page as named routes over a root page, for tests of what happens
/// to it when the app navigates.
Widget eventPageHost({
  required GlobalKey<NavigatorState> navigatorKey,
  required void Function(WidgetRef ref) onRef,
}) => ProviderScope(
  overrides: [
    for (final (index, o) in _overrides(
      TournamentDetailScreenMode.games,
    ).indexed)
      // The tab stays the real provider.
      if (index != 2) o,
  ],
  child: Consumer(
    builder: (context, ref, _) {
      onRef(ref);
      return MaterialApp(
        navigatorKey: navigatorKey,
        theme: AppTheme.darkTheme,
        onGenerateRoute: (settings) => MaterialPageRoute<void>(
          settings: settings,
          builder: (context) {
            ResponsiveHelper.init(context);
            return settings.name == '/tournament_detail_screen'
                ? const TournamentDetailScreen()
                : Scaffold(body: Text('${settings.name}'));
          },
        ),
      );
    },
  ),
);

/// Answers the local database's platform calls with a failure at once.
void mockStorage() {
  final messenger =
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
  for (final channel in _storageChannels) {
    messenger.setMockMethodCallHandler(
      channel,
      (call) async => throw PlatformException(code: 'unavailable'),
    );
  }
}

void main() {
  // The tabs open the local database on their way in. Answer its platform
  // calls with a failure at once, so stores fall back to empty inside the
  // test clock instead of waiting on a plugin that is not there.
  setUp(() {
    final messenger =
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    for (final channel in _storageChannels) {
      messenger.setMockMethodCallHandler(
        channel,
        (call) async => throw PlatformException(code: 'unavailable'),
      );
    }
  });
  tearDown(() {
    final messenger =
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    for (final channel in _storageChannels) {
      messenger.setMockMethodCallHandler(channel, null);
    }
  });

  final searchFab = find.byKey(const ValueKey('event_search_fab'));

  final searchHeader = find.byType(SearchModeHeader);

  for (final size in const [Size(393, 852), Size(820, 1180)]) {
    testWidgets('the event page and its search open at ${size.width} wide', (
      tester,
    ) async {
      await _pumpScreen(
        tester,
        mode: TournamentDetailScreenMode.games,
        size: size,
      );
      expect(tester.takeException(), isNull);
      await tester.tap(searchFab);
      await tester.pump();
      await _frames(tester);
      expect(tester.takeException(), isNull);
      expect(tester.getRect(searchHeader).right, lessThanOrEqualTo(size.width));
      await _unmount(tester);
    });
  }
}

class _DisabledChat extends BotvinnikEnabledNotifier {
  @override
  Future<bool> build() async => false;
}

class _TestEngineSettings extends EngineSettingsNotifierNew {
  @override
  Future<EngineSettings> build() async =>
      const EngineSettings(showEngineAnalysis: false, showEngineGauge: false);
}

class _TestSpoilers extends EventNoSpoilersController {
  _TestSpoilers({required super.ref, required super.tourId});

  @override
  Future<void> load() async {
    state = const EventNoSpoilersState(isLoading: false);
  }
}
