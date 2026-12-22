import 'package:chessever2/repository/local_storage/local_storage_repository.dart';
import 'package:chessever2/screens/for_you/for_you_screen.dart';
import 'package:chessever2/screens/for_you/providers/for_you_tab_provider.dart';
import 'package:chessever2/screens/group_event/widget/for_you_games_widget.dart';
import 'package:chessever2/screens/home/widget/bottom_nav_bar.dart';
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
