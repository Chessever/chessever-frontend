import 'dart:io';

import 'package:chessever2/repository/local_storage/group_broadcast/group_broadcast_local_storage.dart';
import 'package:chessever2/screens/for_you/providers/for_you_tab_provider.dart';
import 'package:chessever2/screens/home/widget/bottom_nav_bar.dart';
import 'package:chessever2/screens/splash/splash_screen_provider.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('startupDestination', () {
    test('onboarding first, whatever the session', () {
      expect(
        startupDestination(isLoggedIn: true, hasSeenOnboarding: false),
        StartupDestination.onboarding,
      );
      expect(
        startupDestination(isLoggedIn: false, hasSeenOnboarding: false),
        StartupDestination.onboarding,
      );
    });

    test('then Home for a session, sign-in without one', () {
      expect(
        startupDestination(isLoggedIn: true, hasSeenOnboarding: true),
        StartupDestination.home,
      );
      expect(
        startupDestination(isLoggedIn: false, hasSeenOnboarding: true),
        StartupDestination.auth,
      );
    });
  });

  test('only an Events start waits for the Events list', () {
    for (final section in BottomNavBarItem.values) {
      expect(
        startSectionIsEvents(section),
        section == BottomNavBarItem.tournaments,
        reason: section.name,
      );
    }
  });

  group('hasSavedGroupBroadcastList', () {
    test('nothing or an empty list is no list', () {
      expect(hasSavedGroupBroadcastList(null), isFalse);
      expect(hasSavedGroupBroadcastList(''), isFalse);
      expect(hasSavedGroupBroadcastList('[]'), isFalse);
      expect(hasSavedGroupBroadcastList(' [] '), isFalse);
    });

    test('a non-empty array counts, decodable or not', () {
      expect(hasSavedGroupBroadcastList('["{\\"id\\":\\"a\\"}"]'), isTrue);
      // Corrupt: the Events tab's read finds it empty and fetches.
      expect(hasSavedGroupBroadcastList('["{not json'), isTrue);
      expect(hasSavedGroupBroadcastList('{"a":1}'), isFalse);
    });
  });

  group('shouldPrefetchTodayFromSplash', () {
    bool decide({
      bool isLoggedIn = true,
      bool isGuest = false,
      bool hasSeenOnboarding = true,
      BottomNavBarItem startSection = BottomNavBarItem.forYou,
      ForYouTab forYouTab = ForYouTab.today,
    }) => shouldPrefetchTodayFromSplash(
      isLoggedIn: isLoggedIn,
      isGuest: isGuest,
      hasSeenOnboarding: hasSeenOnboarding,
      startSection: startSection,
      forYouTab: forYouTab,
    );

    test('a signed-in reader opening on Today', () {
      expect(decide(), isTrue);
    });

    test('never for a guest, a signed-out reader or onboarding', () {
      expect(decide(isGuest: true), isFalse);
      expect(decide(isLoggedIn: false), isFalse);
      expect(decide(hasSeenOnboarding: false), isFalse);
    });

    test('never for another start section or Home page', () {
      for (final section in BottomNavBarItem.values) {
        if (section == BottomNavBarItem.forYou) continue;
        expect(decide(startSection: section), isFalse, reason: section.name);
      }
      expect(decide(forYouTab: ForYouTab.mySpace), isFalse);
      expect(decide(forYouTab: ForYouTab.discovery), isFalse);
    });
  });

  test('offline errors read as no network', () {
    expect(
      isNetworkUnavailableError(const SocketException('Failed host lookup')),
      isTrue,
    );
    expect(
      isNetworkUnavailableError(
        Exception('ClientException with SocketException: Connection refused'),
      ),
      isTrue,
    );
    expect(isNetworkUnavailableError(StateError('bad row')), isFalse);
  });
}
