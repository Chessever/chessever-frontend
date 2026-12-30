import 'package:chessever2/screens/favorites/tabs/favorites_players_tab.dart'
    show playerPhotoProvider;
import 'package:chessever2/revenue_cat_service/subscribe_state.dart';
import 'package:chessever2/screens/for_you/discovery/versus/versus_models.dart';
import 'package:chessever2/screens/for_you/discovery/versus/versus_pickers.dart';
import 'package:chessever2/screens/for_you/discovery/versus/versus_provider.dart';
import 'package:chessever2/services/rewarded_premium/rewarded_access_provider.dart';
import 'package:chessever2/screens/for_you/discovery/versus/versus_screen.dart';
import 'package:chessever2/theme/app_theme.dart';
import 'package:chessever2/utils/responsive_helper.dart';
import 'package:chessever2/widgets/game_filter/game_filter_model.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';

void main() {
  const carlsenCaruana = VersusPair(
    VersusSide.player(fideId: 1503014, name: 'Carlsen, Magnus'),
    VersusSide.player(fideId: 2020009, name: 'Caruana, Fabiano'),
  );
  Widget pairScreen({required bool premium, VersusPair? featured}) => ProviderScope(
    overrides: [
      versusPickerPlayersProvider.overrideWith((ref) async => const []),
      playerPhotoProvider.overrideWith((ref, fideId) async => null),
      versusSideProvider(0).overrideWith(
        (ref) =>
            const VersusSide.player(fideId: 1503014, name: 'Carlsen, Magnus'),
      ),
      versusSideProvider(1).overrideWith(
        (ref) =>
            const VersusSide.player(fideId: 2020009, name: 'Caruana, Fabiano'),
      ),
      featureAccessStateProvider.overrideWithValue(
        SubscriptionState(isSubscribed: premium),
      ),
    ],
    child: MaterialApp(
      theme: AppTheme.darkTheme,
      home: Builder(
        builder: (context) {
          ResponsiveHelper.init(context);
          return VersusScreen(featured: featured);
        },
      ),
    ),
  );

  testWidgets('a full pair without Premium is blurred behind its unlock', (
    tester,
  ) async {
    await tester.pumpWidget(pairScreen(premium: false));
    await tester.pump();
    expect(find.byKey(const ValueKey('versus_locked')), findsOneWidget);
    expect(
      find.textContaining('Unlock Head to Head', findRichText: true),
      findsOneWidget,
    );
    // The sides stay tappable to change the pair.
    expect(
      find.byKey(const ValueKey('versus_slot_a')).hitTestable(),
      findsOneWidget,
    );

    // A debug build with no ads lets the guard through: the page unlocks.
    await tester.tap(
      find.textContaining('Unlock Head to Head', findRichText: true),
    );
    await tester.pump();
    await tester.pump();
    expect(find.byKey(const ValueKey('versus_locked')), findsNothing);
    await tester.pumpWidget(const SizedBox());
    await tester.pump(const Duration(seconds: 30));
  });

  testWidgets("Discovery's matchup is free, any other pair is not", (
    tester,
  ) async {
    await tester.pumpWidget(
      pairScreen(premium: false, featured: carlsenCaruana),
    );
    await tester.pump();
    expect(find.byKey(const ValueKey('versus_locked')), findsNothing);
    await tester.pumpWidget(const SizedBox());

    await tester.pumpWidget(
      pairScreen(
        premium: false,
        featured: const VersusPair(
          VersusSide.player(fideId: 1503014, name: 'Carlsen, Magnus'),
          VersusSide.player(fideId: 2016192, name: 'Nakamura, Hikaru'),
        ),
      ),
    );
    await tester.pump();
    expect(find.byKey(const ValueKey('versus_locked')), findsOneWidget);
    await tester.pumpWidget(const SizedBox());
    await tester.pump(const Duration(seconds: 30));
  });

  testWidgets('Premium sees the pair unlocked', (tester) async {
    await tester.pumpWidget(pairScreen(premium: true));
    await tester.pump();
    expect(find.byKey(const ValueKey('versus_locked')), findsNothing);
    await tester.pumpWidget(const SizedBox());
    await tester.pump(const Duration(seconds: 30));
  });

  testWidgets('Reset asks, then empties the page, and each visit starts clean', (
    tester,
  ) async {
    late BuildContext home;
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          versusPickerPlayersProvider.overrideWith((ref) async => const []),
          playerPhotoProvider.overrideWith((ref, fideId) async => null),
          versusResultProvider.overrideWith(
            (ref, pair) async => VersusResult.broadcast(pair, const []),
          ),
          featureAccessStateProvider.overrideWithValue(
            SubscriptionState(isSubscribed: true),
          ),
        ],
        child: MaterialApp(
          theme: AppTheme.darkTheme,
          home: Builder(
            builder: (context) {
              ResponsiveHelper.init(context);
              home = context;
              return const SizedBox();
            },
          ),
        ),
      ),
    );
    Future<void> settle() async {
      await tester.pump();
      await tester.pump(const Duration(seconds: 1));
      await tester.pump(const Duration(seconds: 1));
    }

    final reset = find.byKey(const ValueKey('versus_reset'));
    ProviderContainer visit() => ProviderScope.containerOf(
      tester.element(find.byKey(const ValueKey('versus_slot_a'))),
    );
    void narrow() {
      visit().read(versusFilterProvider.notifier).state = GameFilter(
        color: GameColorFilter.white,
      );
      visit().read(versusQueryProvider.notifier).state = 'london';
    }

    void expectClean() {
      expect(visit().read(versusSideProvider(0)), isNull);
      expect(visit().read(versusSideProvider(1)), isNull);
      expect(visit().read(versusFilterProvider).activeFilterCount, 0);
      expect(visit().read(versusQueryProvider), '');
      expect(reset, findsNothing);
    }

    // Discovery's matchup does not come back after Reset.
    VersusScreen.open(home, featured: carlsenCaruana);
    await settle();
    expect(visit().read(versusSideProvider(0)), carlsenCaruana.a);
    narrow();
    await settle();
    // Two quick taps ask once. Cancel, or a tap outside, keeps everything.
    final confirm = find.text('Reset');
    for (final dismiss in [
      () => tester.tap(find.text('Cancel')),
      () => tester.tapAt(const Offset(5, 5)),
    ]) {
      await tester.tap(reset);
      await tester.tap(reset);
      await settle();
      expect(confirm, findsOneWidget);
      await dismiss();
      await settle();
      expect(confirm, findsNothing);
      expect(visit().read(versusSideProvider(0)), carlsenCaruana.a);
      expect(visit().read(versusSideProvider(1)), carlsenCaruana.b);
      expect(visit().read(versusFilterProvider).activeFilterCount, 1);
      expect(visit().read(versusQueryProvider), 'london');
    }
    await tester.tap(reset);
    await settle();
    await tester.tap(confirm);
    await settle();
    expectClean();

    // One side is enough to offer it. A page opened over Head to Head (a
    // game) leaves the matchup as it was; leaving Head to Head does not.
    visit().read(versusSideProvider(1).notifier).state = carlsenCaruana.b;
    narrow();
    await settle();
    expect(reset.hitTestable(), findsOneWidget);
    Navigator.of(home).push(
      MaterialPageRoute<void>(builder: (_) => const Scaffold()),
    );
    await settle();
    Navigator.of(home).pop();
    await settle();
    expect(visit().read(versusSideProvider(1)), carlsenCaruana.b);
    expect(visit().read(versusQueryProvider), 'london');
    Navigator.of(home).pop();
    // Opened again while the last visit is still sliding away.
    await tester.pump();
    VersusScreen.open(home);
    await settle();
    expectClean();

    await tester.pumpWidget(const SizedBox());
    await tester.pump(const Duration(seconds: 30));
  });
}
