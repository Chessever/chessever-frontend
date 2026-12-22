import 'package:chessever2/e2e/e2e_ids.dart';
import 'package:chessever2/repository/local_storage/local_storage_repository.dart';
import 'package:chessever2/screens/for_you/providers/for_you_tab_provider.dart';
import 'package:chessever2/screens/home/home_screen.dart';
import 'package:chessever2/screens/home/widget/bottom_nav_bar.dart';
import 'package:chessever2/screens/home/widget/home_nav_dock.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';

void main() {
  late SharedPreferences prefs;

  setUpAll(() async {
    SharedPreferences.setMockInitialValues(const <String, Object>{});
    prefs = (await SharedPreferencesService.instance.initialize())!;
  });

  group('launch route', () {
    test('Home opens on For You', () {
      final container = ProviderContainer();
      addTearDown(container.dispose);
      final sub = container.listen(selectedBottomNavBarItemProvider, (_, _) {});
      addTearDown(sub.close);

      expect(sub.read(), BottomNavBarItem.forYou);
    });

    test('the dock names Home, Events, Botvinnik, Feed, Profile: Events '
        'beside Home, Feed beside Profile, no Collections', () {
      expect(bottomNavBarOrder.map((item) => item.name), [
        'forYou',
        'tournaments',
        'botvinnik',
        'feed',
        'profile',
      ]);
      expect(bottomNavBarOrder.map((item) => namesBottomNavBarIcons[item]), [
        'Home',
        'Events',
        'Botvinnik',
        'Feed',
        'Profile',
      ]);
      expect(
        BottomNavBarItem.values.map((item) => item.name),
        isNot(contains('collections')),
      );
      // Analytics, the start screen and the discovery dots name Events as
      // its tab did before 38.18.
      expect(BottomNavBarItem.tournaments.name, 'tournaments');
      expect(
        bottomNavBarDotIds[BottomNavBarItem.tournaments],
        'home.nav.events',
      );
      expect(
        bottomNavBarItemKey(BottomNavBarItem.tournaments),
        e2eKey(E2eIds.navEvents),
      );
      expect(
        bottomNavBarDotIds.values,
        isNot(contains('home.nav.collections')),
      );
    });

    test('Botvinnik switched off leaves four tabs: Home, Events, Feed, '
        'Profile', () {
      final container = ProviderContainer(
        overrides: [botvinnikTabAvailableProvider.overrideWithValue(false)],
      );
      addTearDown(container.dispose);
      expect(container.read(visibleBottomNavItemsProvider), [
        BottomNavBarItem.forYou,
        BottomNavBarItem.tournaments,
        BottomNavBarItem.feed,
        BottomNavBarItem.profile,
      ]);
    });

    test('Botvinnik on: the dock holds all five, in the dock\'s order', () {
      final container = ProviderContainer(
        overrides: [botvinnikTabAvailableProvider.overrideWithValue(true)],
      );
      addTearDown(container.dispose);
      expect(container.read(visibleBottomNavItemsProvider), [
        BottomNavBarItem.forYou,
        BottomNavBarItem.tournaments,
        BottomNavBarItem.botvinnik,
        BottomNavBarItem.feed,
        BottomNavBarItem.profile,
      ]);
    });

    test('a stored My Space or Discovery never survives into a launch', () {
      for (final stored in [ForYouTab.discovery, ForYouTab.mySpace]) {
        prefs.setString(forYouLastTabPrefsKey, stored.name);

        forgetForYouPageForLaunch();

        expect(prefs.getString(forYouLastTabPrefsKey), isNull);
        expect(ForYouTabController().state, ForYouTab.today);
      }
    });
  });

  group('dock', () {
    /// How much of the capsule's glass is there: the fade its own material
    /// takes ([GlassFade]), never an opacity over the frost.

    /// The opacity the marks are drawn at.

    /// Whether a tap at [point] would reach the dock.

    test('metrics: one slot; the dock leaves whole', () {
      const m = HomeNavMetrics(gap: 22, count: 4, screenWidth: 393, inset: 34);
      expect(m.extent, 78);
      // Gone, only the home indicator's strip covers the page's foot.
      expect(m.awayExtent, 34);
      // Feed's capsule never leaves: drawn in, it covers 44 over its gap.
      expect(m.compactExtent, 22 + 44);
      expect(m.heightAt(0), 44);
      expect(m.heightAt(1), 56);
      // Four 44pt targets, 6 apart, inside 10 at either end.
      expect(m.compactWidth, 4 * 44 + 3 * 6 + 2 * 10);
      expect(m.widthAt(1), m.normalWidth);
      expect(m.markScaleAt(0), 22 / 28);
      // The buttons come down from over the capsule to over the strip.
      expect(m.ride, 78 - 34);
      // Past the screen's edge, its contact shadow included.
      expect(m.slide, 22 + 56 + HomeNavMetrics.shadowReach);
      expect(m.normalWidth, 361);
      // An SE (no strip): the buttons come down the whole slot.
      expect(
        const HomeNavMetrics(gap: 12, count: 5, screenWidth: 375).ride,
        12 + 56,
      );
      // A landscape phone: never wider than 440.
      expect(
        const HomeNavMetrics(gap: 12, count: 5, screenWidth: 852).normalWidth,
        HomeNavMetrics.maxWidth,
      );
    });
  });
}
