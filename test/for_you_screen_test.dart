import 'package:chessever2/main.dart' show pageRouteObserver;
import 'package:chessever2/providers/for_you_games_provider.dart';
import 'package:chessever2/repository/local_storage/local_storage_repository.dart';
import 'package:chessever2/screens/for_you/for_you_screen.dart';
import 'package:chessever2/screens/for_you/providers/for_you_tab_provider.dart';
import 'package:chessever2/screens/group_event/widget/for_you_games_widget.dart';
import 'package:chessever2/screens/home/widget/bottom_nav_bar.dart';
import 'package:chessever2/theme/app_theme.dart';
import 'package:chessever2/widgets/generic_error_widget.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';

void main() {
  late SharedPreferences prefs;

  setUpAll(() async {
    SharedPreferences.setMockInitialValues(const <String, Object>{});
    prefs = (await SharedPreferencesService.instance.initialize())!;
  });

  setUp(() async {
    await prefs.remove(forYouLastTabPrefsKey);
  });

  test('buildForYouPage maps Today to the For You feed', () {
    final controller = ScrollController();
    addTearDown(controller.dispose);
    final page = buildForYouPage(
      _NeverBuiltContext(),
      ForYouTab.today,
      controller,
    );
    expect(page, isA<ForYouGamesWidget>());
    expect((page as ForYouGamesWidget).scrollController, same(controller));
  });

  testWidgets('Today stays until the page over it has covered it, and is '
      'back as soon as a swipe uncovers it', (tester) async {
    final list = ScrollController();
    addTearDown(list.dispose);
    final navigator = GlobalKey<NavigatorState>();
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          forYouTodayTabActiveProvider.overrideWithValue(true),
          forYouLiveBoardCheckProvider.overrideWith((ref) {}),
          forYouEventsProvider.overrideWith((ref) => _Today()),
        ],
        child: MaterialApp(
          theme: AppTheme.darkTheme,
          navigatorKey: navigator,
          navigatorObservers: [pageRouteObserver],
          home: Scaffold(body: ForYouGamesWidget(scrollController: list)),
        ),
      ),
    );
    await tester.pump();
    final today = find.byType(GenericErrorWidget, skipOffstage: false);
    expect(today, findsOneWidget);

    navigator.currentState!.push<void>(
      MaterialPageRoute(builder: (_) => const Scaffold()),
    );
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 100));
    expect(today, findsOneWidget);
    await tester.pumpAndSettle();
    expect(today, findsNothing);

    final swipe = await tester.startGesture(const Offset(5, 300));
    await swipe.moveBy(const Offset(200, 0));
    await tester.pump();
    await swipe.moveBy(const Offset(100, 0));
    await tester.pump();
    expect(today, findsOneWidget);
    await swipe.moveBy(const Offset(-295, 0));
    await swipe.up();
    await tester.pumpAndSettle();
    expect(today, findsNothing);
  }, variant: TargetPlatformVariant.only(TargetPlatform.iOS));

  group('forYouTodayTabActiveProvider', () {
    ProviderContainer container({
      required BottomNavBarItem nav,
      String query = '',
    }) {
      final c = ProviderContainer(
        overrides: [
          selectedBottomNavBarItemProvider.overrideWith((ref) => nav),
        ],
      );
      addTearDown(c.dispose);
      c.read(forYouSearchQueryProvider.notifier).state = query;
      return c;
    }

    test('is true only on For You > Today with no search running', () {
      final c = container(nav: BottomNavBarItem.forYou);
      final sub = c.listen(forYouTodayTabActiveProvider, (_, __) {});
      addTearDown(sub.close);
      c.read(selectedForYouTabProvider.notifier).select(ForYouTab.today);
      expect(c.read(forYouTodayTabActiveProvider), isTrue);

      c.read(selectedForYouTabProvider.notifier).select(ForYouTab.discovery);
      expect(c.read(forYouTodayTabActiveProvider), isFalse);

      c.read(selectedForYouTabProvider.notifier).select(ForYouTab.today);
      c.read(forYouSearchQueryProvider.notifier).state = 'carlsen';
      expect(c.read(forYouTodayTabActiveProvider), isFalse);
    });

    test('stays true while a swipe still shows Today', () {
      final c = container(nav: BottomNavBarItem.forYou);
      final sub = c.listen(forYouTodayTabActiveProvider, (_, __) {});
      addTearDown(sub.close);
      c.read(selectedForYouTabProvider.notifier).select(ForYouTab.discovery);
      expect(c.read(forYouTodayTabActiveProvider), isFalse);

      c.read(forYouTodayInViewProvider.notifier).state = true;
      expect(c.read(forYouTodayTabActiveProvider), isTrue);

      c.read(forYouTodayInViewProvider.notifier).state = false;
      expect(c.read(forYouTodayTabActiveProvider), isFalse);
    });

    test('is false while another main section is selected', () {
      final c = container(nav: BottomNavBarItem.feed);
      c.read(selectedForYouTabProvider.notifier).select(ForYouTab.today);
      expect(c.read(forYouTodayTabActiveProvider), isFalse);
    });
  });

  test('search segment title is title-cased and trimmed at a word', () {
    expect(forYouSearchTabTitle('HIKARU'), 'Hikaru');
    expect(forYouSearchTabTitle('magnus carlsen'), 'Magnus…');
    expect(forYouSearchTabTitle('najdorfvariation'), 'Najdorfvari…');
  });
}

/// `buildForYouPage` only constructs widgets; it never touches the context.
class _NeverBuiltContext extends Fake implements BuildContext {}

/// Today with one line in place of its games.
class _Today extends StateNotifier<ForYouState> implements ForYouNotifier {
  _Today() : super(const ForYouState(error: 'No games'));

  @override
  dynamic noSuchMethod(Invocation invocation) =>
      invocation.isGetter ? false : Future<void>.value();
}
