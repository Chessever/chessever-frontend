import 'package:chessever2/revenue_cat_service/subscribe_state.dart';
import 'package:chessever2/repository/local_storage/local_storage_repository.dart';
import 'package:chessever2/screens/for_you/providers/for_you_tab_provider.dart';
import 'package:chessever2/screens/group_event/group_event_screen.dart';
import 'package:chessever2/screens/home/start_screen.dart';
import 'package:chessever2/screens/home/widget/bottom_nav_bar.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';

/// Holding a bottom tab or a tab title saves the section and the page, and
/// the confirmation names both ("Home → Discovery").
void main() {
  late SharedPreferences prefs;

  setUpAll(() async {
    SharedPreferences.setMockInitialValues(const <String, Object>{});
    prefs = (await SharedPreferencesService.instance.initialize())!;
  });

  setUp(() async => prefs.clear());

  group('saved pages', () {
    test('each section opens on its default until one is saved', () {
      expect(readDefaultForYouTab(), ForYouTab.today);
      expect(readDefaultEventsCategory(), GroupEventCategory.current);
    });

    test('Events reads back what was saved', () async {
      await writeDefaultEventsCategory(GroupEventCategory.upcoming);

      expect(readDefaultEventsCategory(), GroupEventCategory.upcoming);

      final container = ProviderContainer(
        overrides: [
          subscriptionProvider.overrideWith((ref) => _PaidSubscription()),
        ],
      );
      addTearDown(container.dispose);
      expect(
        container.read(selectedGroupCategoryProvider),
        GroupEventCategory.upcoming,
      );
    });

    test(
      'an unreadable or transient value falls back to the default',
      () async {
        // Search is a transient Events segment, never a start page.
        await prefs.setString(defaultEventsCategoryPrefsKey, 'search');

        expect(readDefaultEventsCategory(), GroupEventCategory.current);
      },
    );

    test('the confirmation names the section, then the tab', () {
      expect(
        startScreenName(
          BottomNavBarItem.forYou,
          forYouStartPage(ForYouTab.discovery),
        ),
        'Home → Discovery',
      );
      expect(
        startScreenName(
          BottomNavBarItem.tournaments,
          eventsStartPage(GroupEventCategory.upcoming),
        ),
        'Events → Upcoming',
      );
      // Sections without pages are named alone.
      expect(startScreenName(BottomNavBarItem.feed, null), 'Feed');
      expect(startScreenName(BottomNavBarItem.profile, null), 'Profile');
    });

    test('a saved section that left the dock opens Home', () async {
      // Collections left the dock for Discovery (2026-11-23), Search for
      // Today's button: a reader who launched on one opens on Home, one tap
      // from it.
      for (final name in ['collections', 'search']) {
        await prefs.setString(defaultBottomTabPrefsKey, name);
        expect(readDefaultBottomTab(), BottomNavBarItem.forYou, reason: name);
      }
    });

    test('Events, on the dock again, reads back as itself', () async {
      // The name Events was saved under before 38.18.
      await prefs.setString(defaultBottomTabPrefsKey, 'tournaments');
      expect(readDefaultBottomTab(), BottomNavBarItem.tournaments);
    });
  });
}

class _PaidSubscription extends SubscriptionNotifier {
  _PaidSubscription() : super() {
    state = SubscriptionState(isSubscribed: true, isLoading: false);
  }

  // Keep a resolved subscriber while RevenueCat is unavailable under test.
  @override
  set state(SubscriptionState value) =>
      super.state = value.copyWith(isSubscribed: true, isLoading: false);
}
