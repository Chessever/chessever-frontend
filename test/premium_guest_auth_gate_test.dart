import 'package:chessever2/theme/app_colors.dart';
import 'package:chessever2/utils/responsive_helper.dart';
import 'package:chessever2/widgets/auth/auth_upgrade_sheet.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

void main() {
  setUpAll(() async {
    TestWidgetsFlutterBinding.ensureInitialized();
    SharedPreferences.setMockInitialValues({});
    await Supabase.initialize(
      url: 'https://placeholder.supabase.co',
      publishableKey: 'placeholder-publishable-key',
    );
  });

  testWidgets('premium guest prompt signs in inside the sheet', (tester) async {
    bool? result;

    await tester.pumpWidget(
      ProviderScope(
        child: MaterialApp(
          theme: ThemeData.dark().copyWith(extensions: const [AppColors.dark]),
          home: Builder(
            builder: (context) {
              ResponsiveHelper.init(context);
              return Scaffold(
                body: Center(
                  child: TextButton(
                    onPressed: () async {
                      result = await showAuthUpgradeSheet(
                        context: context,
                        title: 'Sign in to get Premium',
                        completeSignInInSheet: true,
                      );
                    },
                    child: const Text('Open'),
                  ),
                ),
              );
            },
          ),
        ),
      ),
    );

    await tester.tap(find.text('Open'));
    await tester.pump(const Duration(milliseconds: 500));

    expect(find.text('Sign in to get Premium'), findsOneWidget);
    expect(find.text('Continue with Google'), findsOneWidget);
    expect(find.text('Create free account'), findsNothing);

    Navigator.of(tester.element(find.text('Open'))).pop();
    await tester.pump(const Duration(milliseconds: 500));
    expect(result, isFalse);
  });

  testWidgets('the sign-in sheet works when what opened it is gone', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(393, 852);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final opener = ValueNotifier(true);
    addTearDown(opener.dispose);
    await tester.pumpWidget(
      ProviderScope(
        child: MaterialApp(
          theme: ThemeData.dark().copyWith(extensions: const [AppColors.dark]),
          routes: {'/auth_screen': (_) => const Text('Sign up page')},
          home: Builder(
            builder: (context) {
              ResponsiveHelper.init(context);
              return Scaffold(
                body: ValueListenableBuilder(
                  valueListenable: opener,
                  builder: (_, there, _) => !there
                      ? const SizedBox()
                      : Builder(
                          builder: (context) => TextButton(
                            onPressed: () => showAuthUpgradeSheet(
                              context: context,
                              dismissLabel: 'Not now',
                            ),
                            child: const Text('Open'),
                          ),
                        ),
                ),
              );
            },
          ),
        ),
      ),
    );
    // The sheet's own motes drift without end, so nothing ever settles.
    Future<void> move() async {
      for (var frame = 0; frame < 40; frame++) {
        await tester.pump(const Duration(milliseconds: 25));
      }
    }

    for (final button in const ['Not now', 'Create free account']) {
      opener.value = true;
      await tester.pump();
      await tester.tap(find.text('Open'));
      await move();
      // A card in a list that moved on, for one.
      opener.value = false;
      await tester.pump();
      await tester.tap(find.text(button));
      await move();
      expect(tester.takeException(), isNull, reason: button);
      expect(find.text(button), findsNothing);
    }
    expect(find.text('Sign up page'), findsOneWidget);
  });
}
