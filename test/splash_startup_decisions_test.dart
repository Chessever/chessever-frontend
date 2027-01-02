import 'dart:io';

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
