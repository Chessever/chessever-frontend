import 'package:chessever2/screens/tour_detail/games_tour/providers/games_app_bar_provider.dart';
import 'package:chessever2/screens/tour_detail/provider/event_page_state.dart';
import 'package:chessever2/screens/tour_detail/provider/tour_detail_mode_provider.dart';
import 'package:chessever2/screens/tour_detail/tournament_detail_screen.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';

import '../../smoke/event_page_test.dart' as page;

/// The real event page under a link's navigation: the page a link replaces
/// must not clear the round and tab the link chose.
void main() {
  late WidgetRef ref;
  final navigator = GlobalKey<NavigatorState>();

  Future<void> pump(WidgetTester tester) async {
    page.mockStorage();
    tester.view.physicalSize = const Size(393, 852);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      page.eventPageHost(
        navigatorKey: navigator,
        onRef: (value) => ref = value,
      ),
    );
    navigator.currentState!.pushNamed('/tournament_detail_screen');
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 600));
    expect(find.byType(TournamentDetailScreen), findsOneWidget);
  }

  /// What DeepLinkService does before it opens an event or a game.
  void choose(String round) {
    EventPageState.handOverToLink(ref);
    ref.read(userSelectedRoundProvider.notifier).state = (
      id: round,
      userSelected: true,
    );
    ref.read(selectedTourModeProvider.notifier).state =
        TournamentDetailScreenMode.standings;
  }

  Future<void> replaceWith(WidgetTester tester, String route) async {
    navigator.currentState!.pushNamedAndRemoveUntil(route, (r) => r.isFirst);
    await tester.pump();
    for (var i = 0; i < 40; i++) {
      await tester.pump(const Duration(milliseconds: 16));
    }
  }

  Future<void> end(WidgetTester tester) async {
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pump(const Duration(seconds: 3));
  }

  // On Android every open page moves to another place in the widget tree
  // while a sheet is dragged (GestureSyncedPredictiveBackBuilder).
  testWidgets('a sheet dragged on Android leaves the round and tab alone', (
    tester,
  ) async {
    await pump(tester);
    ref.read(userSelectedRoundProvider.notifier).state = (
      id: 'R2',
      userSelected: true,
    );
    ref.read(selectedTourModeProvider.notifier).state =
        TournamentDetailScreenMode.standings;
    await tester.pump();
    navigator.currentState!.didStartUserGesture();
    await tester.pump();
    await tester.pump();
    navigator.currentState!.didStopUserGesture();
    await tester.pump();
    await tester.pump();
    expect(ref.read(userSelectedRoundProvider)?.id, 'R2');
    expect(
      ref.read(selectedTourModeProvider),
      TournamentDetailScreenMode.standings,
    );
    await end(tester);
  });

  testWidgets('a closed event page leaves no round or tab behind', (
    tester,
  ) async {
    await pump(tester);
    ref.read(userSelectedRoundProvider.notifier).state = (
      id: 'R2',
      userSelected: true,
    );
    ref.read(selectedTourModeProvider.notifier).state =
        TournamentDetailScreenMode.standings;
    await tester.pump();
    navigator.currentState!.pop();
    await tester.pump();
    for (var i = 0; i < 60; i++) {
      await tester.pump(const Duration(milliseconds: 16));
    }
    expect(find.byType(TournamentDetailScreen), findsNothing);
    expect(ref.read(userSelectedRoundProvider), isNull);
    expect(ref.read(selectedTourModeProvider), TournamentDetailScreenMode.games);
    await end(tester);
  });

  for (final route in ['/tournament_detail_screen', '/board']) {
    testWidgets('the round and tab survive the page they replace ($route)', (
      tester,
    ) async {
      await pump(tester);
      choose('R2');
      await replaceWith(tester, route);
      expect(ref.read(userSelectedRoundProvider)?.id, 'R2');
      expect(
        ref.read(selectedTourModeProvider),
        TournamentDetailScreenMode.standings,
      );
      await end(tester);
    });
  }
}
