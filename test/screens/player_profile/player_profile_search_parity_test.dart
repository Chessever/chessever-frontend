import 'dart:async';

import 'package:chessever2/e2e/e2e_ids.dart';
import 'package:chessever2/main.dart' show routeObserver;
import 'package:chessever2/providers/favorite_players_provider.dart';
import 'package:chessever2/repository/favorites/models/favorite_player.dart';
import 'package:chessever2/screens/my_prep/models/prep_models.dart';
import 'package:chessever2/screens/my_prep/prep_profile_screen.dart';
import 'package:chessever2/screens/my_prep/providers/prep_providers.dart';
import 'package:chessever2/screens/my_prep/services/prep_analysis.dart';
import 'package:chessever2/screens/my_prep/services/prep_repository.dart';
import 'package:chessever2/screens/my_prep/tabs/prep_games_tab.dart';
import 'package:chessever2/screens/my_prep/widgets/prep_rating_history.dart';
import 'package:chessever2/screens/player_profile/player_online_profile_stats.dart';
import 'package:chessever2/screens/player_profile/player_profile_data_source.dart';
import 'package:chessever2/screens/player_profile/player_profile_screen.dart';
import 'package:chessever2/screens/player_profile/provider/player_profile_provider.dart';
import 'package:chessever2/screens/player_profile/tabs/player_games_tab.dart'
    show playerGamesStaleRowsKey;
import 'package:chessever2/screens/player_profile/widgets/player_profile_sources.dart';
import 'package:chessever2/screens/tour_detail/games_tour/models/games_tour_model.dart';
import 'package:chessever2/screens/tour_detail/games_tour/providers/games_list_view_mode_provider.dart';
import 'package:chessever2/screens/standings/utils/scorecard_name_actions.dart';
import 'package:chessever2/services/discovery_dots/discovery_dots_provider.dart';
import 'package:chessever2/services/rewarded_premium/rewarded_access_provider.dart';
import 'package:chessever2/theme/app_theme.dart';
import 'package:chessever2/utils/responsive_helper.dart';
import 'package:chessever2/widgets/game_filter/game_filter_model.dart';
import 'package:chessever2/widgets/search_mode/search_mode.dart'
    show SearchFieldFill, SearchHeaderMetrics, SearchModeHeader;
import 'package:fake_async/fake_async.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:flutter_svg/flutter_svg.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';

/// The player profile's search, against what it did before the navigation
/// overhaul (38.17.6, the last release before the 38.18.0 shell).
///
/// PM and owner report, 2026-11-22, on GM Boris Alterman's Games tab:
/// "Search disappeared here. I mean when I click search it is not working
/// the same way." The owner expects it to work as before, fully.
///
/// Before (38.17.6): a search row headed the Games list (field, Filters,
/// board view) under the profile's name, tabs and its Build Tree / Save to
/// Library actions, which all stayed on screen. Typing narrowed the list on
/// the server (TWIC `q`, every game of the player, not only the loaded
/// page) after 400ms, and the words stayed with the list across tabs.
///
/// Reported: a floating search button on the Games tab only. Its glass
/// flew into a field that took the place of the whole profile header (name,
/// tabs, Build Tree, Save to Library), and a tab change dropped the words;
/// the query still went to the server.
///
/// Fixed: the glass flies into the name row only. The tabs, Build Tree and
/// Save to Library ("Filtered games") stay drawn and in reach under the
/// field, the tabs swipe, the words stay with the list across tabs (the
/// field comes back with them on Games), and the rows a query will replace
/// step back until its hits land.
///
/// The first group pins what kept working, the second the report itself,
/// the third the fix.

const _key = PlayerProfileKey(
  playerName: 'Carlsen, Magnus',
  source: PlayerProfileDataSource.twic,
);

const _fabKey = ValueKey<String>(E2eIds.playerGamesSearchFab);
const _fieldKey = ValueKey<String>(E2eIds.playerGamesSearchField);
const _closeKey = ValueKey<String>('player_games_search_close');
const _wesleyAccount = PrepAccount(
  source: PrepSource.chesscom,
  username: 'GMWSO',
);
const _wesleyPrep = PrepProfile(
  id: 'wesley-prep',
  kind: PrepKind.opponent,
  name: 'Wesley So',
  createdAtMs: 1,
  fideIdentity: '5202213',
  accounts: [_wesleyAccount],
);
final _savedPlayer = StateProvider<PrepProfile>((_) => _wesleyPrep);

void main() {
  // The name's share coachmark opens the app database on first paint, and
  // that open only times out under the test binding. Park one claim in a
  // clock that never runs: the coachmark then stays claimed for this file.
  setUpAll(() {
    FakeAsync().run((_) => playerNameShareCoachmarkTracker.claim());
  });

  testWidgets('profile Sources lists known handles before download', (
    tester,
  ) async {
    final harness = await _pumpProfile(
      tester,
      _Pages(rows: _wesleyDatabase),
      playerEntry: const PlayerProfileScreen(
        fideId: 5202213,
        playerName: 'So, Wesley',
      ),
    );
    final before = harness.container.read(_savedPlayer);
    final manage = find.byTooltip('Manage sources').hitTestable().first;
    await tester.ensureVisible(manage);
    await tester.tap(manage);
    await tester.pumpAndSettle();
    expect(find.text('Sources'), findsOneWidget);
    expect(find.text('Wesley So'), findsNWidgets(2));
    final known = find.byKey(const ValueKey('known-source-lichess:gmwso'));
    expect(known, findsOneWidget);
    final download = find.descendant(
      of: known,
      matching: find.text('Download'),
    );
    await tester.ensureVisible(download);
    await tester.tap(download);
    await tester.pumpAndSettle();
    expect(find.text('Time controls'), findsOneWidget);
    final cancel = find.text('Cancel');
    await tester.ensureVisible(cancel);
    await tester.tap(cancel);
    await tester.pumpAndSettle();
    expect(harness.container.read(_savedPlayer), same(before));
  });

  testWidgets('Build Tree keeps ChessEver available from an online source', (
    tester,
  ) async {
    final harness = await _pumpProfile(
      tester,
      _Pages(rows: _wesleyDatabase),
      treePlayerId: 'wesley-gamebase',
      playerEntry: const PlayerProfileScreen(
        fideId: 5202213,
        playerName: 'Wesley So',
      ),
    );
    await tester.tap(find.byTooltip('@GMWSO on Chess.com').first);
    await tester.pumpAndSettle();
    final tree = find.text('Build Tree');
    await tester.ensureVisible(tree);
    await tester.tap(tree);
    await tester.pumpAndSettle();
    expect(find.text('ChessEver database'), findsOneWidget);
    expect(find.text('100 games'), findsOneWidget);
    expect(
      find.byTooltip('Build tree from ChessEver database'),
      findsOneWidget,
    );
    expect(
      find.text('A combined tree needs games from two sources.'),
      findsOneWidget,
    );
    final lichessDownload = find.byKey(
      const ValueKey('combined-download-lichess:gmwso'),
    );
    expect(find.text('Not downloaded'), findsNWidgets(3));
    final dbAction = find.byTooltip('Build tree from ChessEver database');
    expect(
      find.descendant(of: dbAction, matching: find.text('Tree')),
      findsOneWidget,
    );
    final pendingDownload = find.descendant(
      of: lichessDownload,
      matching: find.text('Download'),
    );
    expect(pendingDownload, findsOneWidget);
    expect(
      tester.getCenter(pendingDownload).dx,
      greaterThan(tester.getCenter(find.text('Not downloaded').last).dx),
    );
    expect(lichessDownload, findsOneWidget);
    await tester.ensureVisible(lichessDownload);
    await tester.tap(lichessDownload);
    await tester.pumpAndSettle();
    expect(find.text('Time controls').hitTestable(), findsOneWidget);
    await tester.tap(find.text('Cancel').hitTestable().last);
    await tester.pumpAndSettle();
    final store = harness.container.read(_savedPlayer.notifier);
    store.state = store.state.copyWith(
      accounts: [
        _wesleyAccount.copyWith(gameCount: 2, lastSyncAtMs: 1),
        _wesleyDownloadedDatabase,
      ],
    );
    await tester.pumpAndSettle();
    expect(find.text('Not downloaded'), findsOneWidget);
    expect(lichessDownload, findsOneWidget);
    expect(find.text('Combined tree'), findsOneWidget);
    // The page title and one pill per downloaded tree; the database card's
    // pill reads 'Tree'.
    expect(find.text('Build Tree'), findsNWidgets(4));
    expect(find.text('5 games'), findsOneWidget);
    expect(find.text('2 games'), findsOneWidget);
    expect(find.text('3 games'), findsOneWidget);
    expect(
      tester.getTopLeft(find.text('ChessEver database')).dy,
      lessThan(tester.getTopLeft(find.text('Combined tree')).dy),
    );
  });

  for (final fromPrep in [false, true]) {
    testWidgets(
      'Wesley opens the same profile with explicit download-only details (fromPrep=$fromPrep)',
      (tester) async {
        final harness = await _pumpProfile(
          tester,
          _Pages(rows: _wesleyDatabase),
          initialTab: PlayerProfileTab.about,
          playerEntry: fromPrep
              ? const PrepProfileScreen(profileId: 'wesley-prep')
              : const PlayerProfileScreen(
                  fideId: 5202213,
                  playerName: 'Wesley So',
                ),
        );
        expect(find.byType(PlayerProfileScreen), findsOneWidget);
        expect(find.text('About'), findsOneWidget);
        expect(find.text('Events'), findsOneWidget);
        expect(find.byTooltip('ChessEver database'), findsOneWidget);
        expect(find.text('ChessEver'), findsNothing);
        expect(find.byTooltip('Manage sources'), findsOneWidget);
        // "All" waits until two sources hold games to combine.
        expect(find.text('All'), findsNothing);
        expect(find.text('Download'), findsOneWidget);
        expect(find.text('More statistics'), findsNothing);
        expect(find.text('2757'), findsOneWidget);
        expect(find.text('Win Rate'), findsOneWidget);
        expect(find.text('60.0%'), findsOneWidget);
        // Berkay, 2026-12-10: no line asking for a download; the ChessEver
        // row under the statistics carries its Download on the same row.
        expect(find.textContaining('more complete statistics'), findsNothing);
        expect(
          tester.getTopLeft(find.text('ChessEver database')).dy,
          greaterThan(tester.getTopLeft(find.text('Opening Repertoire')).dy),
        );
        expect(
          tester.getCenter(find.text('Download')).dy,
          closeTo(tester.getCenter(find.text('ChessEver database')).dy, 1),
        );
        final opening = find.text('Opening Repertoire');
        expect(find.text('Sicilian Defense'), findsNothing);
        await tester.ensureVisible(opening);
        await tester.tap(opening);
        await tester.pumpAndSettle();
        expect(find.text('Sicilian Defense'), findsOneWidget);
        await tester.tap(opening);
        await tester.pumpAndSettle();
        expect(find.text('Sicilian Defense'), findsNothing);
        expect(find.text('Avg. Opponent'), findsOneWidget);
        expect(find.text('From 3 loaded database games'), findsNothing);
        final source = find.byTooltip('@GMWSO on Chess.com').first;
        await tester.ensureVisible(source);
        await tester.tap(source);
        await tester.pumpAndSettle();
        expect(find.text('Account stats'), findsNothing);
        expect(find.text('@GMWSO'), findsOneWidget);
        expect(find.textContaining('Public account record'), findsNothing);
        expect(find.text('2800'), findsOneWidget);
        expect(find.text('2700'), findsOneWidget);
        const officialArt = {
          'rapid': 'php5lccpvn3i2019nriIgq.png',
          'blitz': 'phpqv0htr2hnkmra8zZTGt.png',
          'bullet': 'phpn1qmvqpr2fucfKecPRp.png',
        };
        for (final entry in officialArt.entries) {
          final glyph = tester.widget<Image>(
            find.byKey(ValueKey('rating_glyph_chesscom_${entry.key}')),
          );
          final url = Uri.parse((glyph.image as NetworkImage).url);
          expect(url.host, 'images.chesscomfiles.com');
          expect(url.pathSegments.last, entry.value);
        }
        expect(find.text('2757'), findsNothing);
        expect(find.text('2800 current · 2870 peak'), findsNothing);
        expect(find.text('Win Rate'), findsOneWidget);
        expect(find.text('Draw Rate'), findsOneWidget);
        expect(find.text('Loss Rate'), findsOneWidget);
        expect(find.text('80.8%'), findsOneWidget);
        final segments = find.descendant(
          of: find.byType(PlayerPoolResults),
          matching: find.byType(ColoredBox),
        );
        expect(segments, findsNWidgets(3));
        for (var i = 0; i < 3; i++) {
          expect(tester.getSize(segments.at(i)).height, 7);
        }
        expect(find.text('Download'), findsOneWidget);
        // The account's Download sits at the end of its handle's row.
        expect(
          tester.getCenter(find.text('Download')).dy,
          closeTo(tester.getCenter(find.text('@GMWSO')).dy, 1),
        );
        expect(find.textContaining('more complete statistics'), findsNothing);
        expect(find.text('From downloaded games'), findsNothing);
        await tester.tap(find.text('Games').hitTestable().first);
        await tester.pumpAndSettle();
        expect(
          find.byTooltip('@GMWSO on Chess.com').hitTestable(),
          findsWidgets,
        );
        // Not downloaded yet: the centred placeholder, one primary action.
        expect(find.text("Download GMWSO's Chess.com games"), findsOneWidget);
        expect(find.text('Download games').hitTestable(), findsOneWidget);
        expect(find.byKey(_fabKey), findsNothing);
        // The Prep index publishes a completed download. The active pool stays
        // put; About and Games now read that exact index, not the public record.
        harness.container.read(_savedPlayer.notifier).state = _wesleyPrep
            .copyWith(
              accounts: [
                _wesleyAccount.copyWith(
                  gameCount: 2,
                  lastSyncAtMs: 1,
                  syncedScope: 'blitz|all',
                ),
              ],
            );
        await tester.pumpAndSettle();
        expect(find.byType(PrepGamesTab), findsOneWidget);
        expect(find.text('Games from all dates · Blitz'), findsOneWidget);
        expect(find.text('Download games').hitTestable(), findsNothing);
        expect(
          find.byKey(const ValueKey('player_pool_placeholder')),
          findsNothing,
        );
        await tester.tap(find.text('Edit').hitTestable());
        await tester.pumpAndSettle();
        expect(find.text('Download options'), findsOneWidget);
        expect(
          find.text(
            'Changing the scope replaces the saved download once the new games are ready.',
          ),
          findsOneWidget,
        );
        final cancelEdit = find.text('Cancel');
        await tester.ensureVisible(cancelEdit);
        await tester.tap(cancelEdit);
        await tester.pumpAndSettle();
        expect(find.text('Games from all dates · Blitz'), findsOneWidget);
        await tester.tap(find.text('About').hitTestable().first);
        await tester.pumpAndSettle();
        expect(find.text('Account stats'), findsNothing);
        expect(find.text('@GMWSO'), findsOneWidget);
        expect(find.text('Edit').hitTestable(), findsOneWidget);
        expect(find.textContaining('Rating history · Blitz'), findsOneWidget);
        final more = find.text('Opponent Statistics');
        expect(
          tester.getTopLeft(more).dy,
          lessThan(tester.getTopLeft(find.text('Time controls')).dy),
        );
        await tester.ensureVisible(more);
        await tester.tap(more);
        await tester.pumpAndSettle();
        expect(find.text('Peak rating'), findsOneWidget);
        expect(find.text('Most played opponents'), findsOneWidget);
        await tester.ensureVisible(find.byTooltip('@GMWSO on Lichess'));
        await tester.tap(find.byTooltip('@GMWSO on Lichess'));
        await tester.pumpAndSettle();
        expect(find.text('2921'), findsOneWidget);
        for (final speed in ['rapid', 'blitz', 'bullet']) {
          final glyph = tester.widget<SvgPicture>(
            find.byKey(ValueKey('rating_glyph_lichess_$speed')),
          );
          expect(
            (glyph.bytesLoader as SvgAssetLoader).assetName,
            'assets/svgs/rating_lichess_$speed.svg',
          );
        }
        expect(find.text('2800'), findsNothing);
        expect(find.text('2757'), findsNothing);
        await tester.ensureVisible(find.byTooltip('ChessEver database'));
        await tester.tap(find.byTooltip('ChessEver database'));
        await tester.pumpAndSettle();
        expect(find.text('2757'), findsOneWidget);
        expect(find.text('Download'), findsOneWidget);
        expect(find.text('More statistics'), findsNothing);
        expect(find.byType(PrepRatingHistory), findsNothing);
        final downloadArchive = find.text('Download');
        await tester.ensureVisible(downloadArchive);
        await tester.tap(downloadArchive);
        await tester.pumpAndSettle();
        expect(find.text('Time controls').hitTestable(), findsOneWidget);
        await tester.tap(find.text('Cancel').hitTestable().last);
        await tester.pumpAndSettle();
        final savedBefore = harness.container.read(_savedPlayer);
        expect(savedBefore.databaseAccount, isNull);
        harness.container.read(_savedPlayer.notifier).state = savedBefore
            .copyWith(
              accounts: [...savedBefore.accounts, _wesleyDownloadedDatabase],
            );
        await tester.pumpAndSettle();
        expect(find.text('Download'), findsNothing);
        expect(find.text('Edit').hitTestable(), findsOneWidget);
        expect(
          find.text('Games from all dates · All time controls'),
          findsOneWidget,
        );
        expect(find.text('Overall Performance'), findsOneWidget);
        final history = find.text('Rating history · ChessEver · Classical');
        await tester.ensureVisible(history);
        await tester.tap(history);
        await tester.pumpAndSettle();
        final chart = tester.widget<PrepRatingHistory>(
          find.byType(PrepRatingHistory),
        );
        expect(chart.points.map((point) => point.$2), [2670, 2680]);
        expect(tester.takeException(), isNull);
      },
    );
  }

  group('Player profile search: what still works', () {
    testWidgets('About and Events carry no search, as before; Games does', (
      tester,
    ) async {
      final pages = _Pages();
      await _pumpProfile(tester, pages, initialTab: PlayerProfileTab.about);
      expect(find.byKey(_fabKey), findsNothing);
      expect(find.byKey(_fieldKey), findsNothing);

      await tester.tap(find.text('Events'));
      await tester.pumpAndSettle();
      expect(find.byKey(_fabKey), findsNothing);
      expect(find.byKey(_fieldKey), findsNothing);

      await tester.tap(find.text('Games'));
      await tester.pumpAndSettle();
      expect(find.byKey(_fabKey).hitTestable(), findsOneWidget);
    });

    testWidgets('reached from About, the button opens a focused field and '
        'the query narrows every game of the player on the server', (
      tester,
    ) async {
      final pages = _Pages();
      final harness = await _pumpProfile(
        tester,
        pages,
        initialTab: PlayerProfileTab.about,
      );
      await tester.tap(find.text('Games'));
      await tester.pumpAndSettle();

      await tester.tap(find.byKey(_fabKey));
      await tester.pumpAndSettle();
      expect(find.byKey(_fieldKey), findsOneWidget);
      expect(_field(tester).focusNode.hasFocus, isTrue);
      expect(tester.testTextInput.isVisible, isTrue);

      await tester.enterText(find.byKey(_fieldKey), 'carl');
      await tester.pump(const Duration(milliseconds: 399));
      // Not before the pause: one server query per pause, as before.
      expect(harness.read().searchQuery, '');
      await tester.pump(const Duration(milliseconds: 1));
      await tester.pumpAndSettle();

      // Asked of the server (TWIC `q`), not filtered from the loaded page.
      expect(pages.requests.last.searchQuery, 'carl');
      expect(pages.pageNumbers.last, 0);
      expect(find.byKey(const ValueKey('live_gamebase_a2')), findsOneWidget);
      expect(find.byKey(const ValueKey('live_gamebase_b1')), findsNothing);
    });

    for (final mode in [
      GamesListViewMode.chessBoardGrid,
      GamesListViewMode.chessBoard,
    ]) {
      testWidgets('the board view (${mode.name}) searches the same way', (
        tester,
      ) async {
        final pages = _Pages();
        final harness = await _pumpProfile(tester, pages, viewMode: mode);
        await tester.tap(find.byKey(_fabKey));
        await tester.pumpAndSettle();
        await tester.enterText(find.byKey(_fieldKey), 'carl');
        await tester.pump(const Duration(milliseconds: 400));
        await tester.pumpAndSettle();
        expect(harness.read().allGames.map((g) => g.gameId), ['a2']);
      });
    }

    testWidgets('Done keeps the hits while words are typed; with none it '
        'closes the search and the button comes back', (tester) async {
      final pages = _Pages();
      final harness = await _pumpProfile(tester, pages);
      await tester.tap(find.byKey(_fabKey));
      await tester.pumpAndSettle();
      await tester.enterText(find.byKey(_fieldKey), 'carl');
      await tester.pump(const Duration(milliseconds: 400));
      await tester.pumpAndSettle();

      await tester.testTextInput.receiveAction(TextInputAction.done);
      await tester.pumpAndSettle();
      expect(find.byKey(_fieldKey), findsOneWidget);
      expect(harness.read().searchQuery, 'carl');

      await tester.enterText(find.byKey(_fieldKey), '');
      await tester.pumpAndSettle();
      await tester.testTextInput.receiveAction(TextInputAction.done);
      await tester.pumpAndSettle();
      expect(find.byKey(_fieldKey), findsNothing);
      expect(find.byKey(_fabKey).hitTestable(), findsOneWidget);
      expect(harness.read().allGames.map((g) => g.gameId), ['a1', 'a2', 'b1']);
    });

    testWidgets('iOS: close restores the whole list and the button opens '
        'the search again', (tester) async {
      debugDefaultTargetPlatformOverride = TargetPlatform.iOS;
      try {
        final pages = _Pages();
        final harness = await _pumpProfile(tester, pages);
        await tester.tap(find.byKey(_fabKey));
        await tester.pumpAndSettle();
        await tester.enterText(find.byKey(_fieldKey), 'carl');
        await tester.pump(const Duration(milliseconds: 400));
        await tester.pumpAndSettle();
        await tester.tap(find.byKey(_closeKey));
        await tester.pumpAndSettle();
        expect(find.byKey(_fieldKey), findsNothing);
        expect(harness.read().allGames.map((g) => g.gameId), [
          'a1',
          'a2',
          'b1',
        ]);

        await tester.tap(find.byKey(_fabKey));
        await tester.pumpAndSettle();
        expect(find.byKey(_fieldKey), findsOneWidget);
        expect(_field(tester).controller.text, isEmpty);
      } finally {
        debugDefaultTargetPlatformOverride = null;
      }
    });

    testWidgets('a route opened from the hits comes back to the same '
        'search', (tester) async {
      final pages = _Pages();
      final harness = await _pumpProfile(tester, pages);
      await tester.tap(find.byKey(_fabKey));
      await tester.pumpAndSettle();
      await tester.enterText(find.byKey(_fieldKey), 'carl');
      await tester.pump(const Duration(milliseconds: 400));
      await tester.pumpAndSettle();

      final navigator = tester.state<NavigatorState>(
        find.byType(Navigator).first,
      );
      navigator.push(MaterialPageRoute<void>(builder: (_) => const Scaffold()));
      await tester.pumpAndSettle();
      navigator.pop();
      await tester.pumpAndSettle();

      expect(find.byKey(_fieldKey), findsOneWidget);
      expect(harness.read().searchQuery, 'carl');
    });
  });

  group('PM report 2026-11-22: search does not work the same way', () {
    // 38.17.6: the field sat at the head of the Games list; focusing it and
    // typing left the profile's name, its tabs and the Games actions where
    // they were, and Save to Library offered the searched games ("Filtered
    // games", the search counted as a filter). As reported, the search
    // header took the whole header's place: tabs, Build Tree and Save to
    // Library were gone (not drawn, not hit-testable) for as long as the
    // search was open, so a searched list could not be saved or taken to
    // another tab. It now takes the name row only.
    testWidgets('searching keeps the profile header, its tabs and Save to '
        'Library (Filtered games) on screen, as the 38.17 search row did', (
      tester,
    ) async {
      final pages = _Pages();
      final harness = await _pumpProfile(tester, pages);
      expect(find.text('Save to Library').hitTestable(), findsOneWidget);

      await tester.tap(find.byKey(_fabKey));
      await tester.pumpAndSettle();
      await tester.enterText(find.byKey(_fieldKey), 'carl');
      await tester.pump(const Duration(milliseconds: 400));
      await tester.pumpAndSettle();
      expect(harness.read().searchQuery, 'carl');
      expect(find.byKey(const ValueKey('live_gamebase_b1')), findsNothing);

      expect(
        find.text('About').hitTestable(),
        findsOneWidget,
        reason: 'the tabs stayed on screen while searching in 38.17',
      );
      expect(
        find.text('Save to Library').hitTestable(),
        findsOneWidget,
        reason:
            'the searched games could be saved to the Library in 38.17 '
            '(Save to Library stayed under the search)',
      );
      expect(
        find.text('Filtered games').hitTestable(),
        findsOneWidget,
        reason: 'Save to Library offered the searched games as filtered',
      );
    });
  });

  group('Search works as before, in the new header (fixed 2026-11-22)', () {
    testWidgets('the field takes only the name row: the tabs and the Games '
        'actions hold still under it, and the button flies back on close', (
      tester,
    ) async {
      final pages = _Pages();
      await _pumpProfile(tester, pages);
      final tabsTop = tester.getTopLeft(find.text('About'));
      final saveTop = tester.getTopLeft(find.text('Save to Library'));
      final back = tester.getCenter(find.byTooltip('Back'));

      await tester.tap(find.byKey(_fabKey));
      await tester.pumpAndSettle();

      // The name row gives way to the field, its chevron with it: the
      // search's way out is Cancel, the row's last control, its word on the
      // gutter, and the field starts on the gutter.
      expect(find.byKey(_fieldKey).hitTestable(), findsOneWidget);
      expect(find.byTooltip('Back').hitTestable(), findsNothing);
      expect(
        find.descendant(
          of: find.byType(SearchModeHeader),
          matching: find.byIcon(Icons.arrow_back_ios_new_outlined),
        ),
        findsNothing,
      );
      final gutter = SearchHeaderMetrics.gutter;
      final word = tester.getRect(
        find.descendant(
          of: find.byKey(_closeKey),
          matching: find.text('Cancel'),
        ),
      );
      final field = tester.getRect(
        find.descendant(
          of: find.byType(SearchModeHeader),
          matching: find.byType(SearchFieldFill),
        ),
      );
      expect(field.left, closeTo(gutter, 0.01));
      expect(word.right, closeTo(393 - gutter, 0.01));
      expect(word.center.dy, closeTo(field.center.dy, 0.01));
      expect(tester.getTopLeft(find.text('About')), tabsTop);
      expect(tester.getTopLeft(find.text('Save to Library')), saveTop);
      expect(find.text('Build Tree'), findsNothing);
      expect(find.byKey(_fabKey).hitTestable(), findsNothing);

      await tester.tap(find.byKey(_closeKey));
      await tester.pumpAndSettle();
      expect(find.byKey(_fieldKey), findsNothing);
      expect(find.byKey(_fabKey).hitTestable(), findsOneWidget);
      expect(tester.getTopLeft(find.text('About')), tabsTop);
      // The chevron is back on its spot with the name row, in reach.
      expect(tester.getCenter(find.byTooltip('Back').hitTestable()), back);
    });

    testWidgets('the words stay with the list across tabs: About keeps them, '
        'and back on Games the field comes back with them, keyboard down', (
      tester,
    ) async {
      final pages = _Pages();
      final harness = await _pumpProfile(tester, pages);
      await tester.tap(find.byKey(_fabKey));
      await tester.pumpAndSettle();
      await tester.enterText(find.byKey(_fieldKey), 'carl');
      await tester.pump(const Duration(milliseconds: 400));
      await tester.pumpAndSettle();
      final asked = pages.requests.length;

      await tester.tap(find.text('About'));
      await tester.pumpAndSettle();
      // The field follows the tab (Games only); the words stay asked.
      expect(find.byKey(_fieldKey), findsNothing);
      expect(find.byKey(_fabKey), findsNothing);
      expect(harness.read().searchQuery, 'carl');

      await tester.tap(find.text('Games'));
      await tester.pumpAndSettle();
      expect(find.byKey(_fieldKey).hitTestable(), findsOneWidget);
      expect(_field(tester).controller.text, 'carl');
      expect(_field(tester).focusNode.hasFocus, isFalse);
      expect(tester.testTextInput.isVisible, isFalse);
      // Nothing asked again: the list on screen already answers it.
      expect(pages.requests, hasLength(asked));
      expect(find.byKey(const ValueKey('live_gamebase_a2')), findsOneWidget);
      expect(find.byKey(const ValueKey('live_gamebase_b1')), findsNothing);
      expect(find.text('Filtered games').hitTestable(), findsOneWidget);

      // Closing still clears them and brings the whole list back.
      await tester.tap(find.byKey(_closeKey));
      await tester.pumpAndSettle();
      expect(harness.read().searchQuery, '');
      expect(harness.read().allGames.map((g) => g.gameId), ['a1', 'a2', 'b1']);
      expect(find.byKey(_fabKey).hitTestable(), findsOneWidget);
    });

    testWidgets('words typed inside the pause go with the tab change too', (
      tester,
    ) async {
      final pages = _Pages();
      final harness = await _pumpProfile(tester, pages);
      await tester.tap(find.byKey(_fabKey));
      await tester.pumpAndSettle();
      await tester.enterText(find.byKey(_fieldKey), 'caru');
      await tester.pump(const Duration(milliseconds: 100));

      await tester.tap(find.text('Events'));
      await tester.pumpAndSettle();
      expect(harness.read().searchQuery, 'caru');

      await tester.tap(find.text('Games'));
      await tester.pumpAndSettle();
      expect(_field(tester).controller.text, 'caru');
      expect(harness.read().allGames.map((g) => g.gameId), ['b1']);
    });

    testWidgets('the tabs swipe while searching, as they did over the old '
        'search row', (tester) async {
      final pages = _Pages();
      final harness = await _pumpProfile(tester, pages);
      await tester.tap(find.byKey(_fabKey));
      await tester.pumpAndSettle();
      await tester.enterText(find.byKey(_fieldKey), 'carl');
      await tester.pump(const Duration(milliseconds: 400));
      await tester.pumpAndSettle();

      await tester.fling(find.byType(PageView), const Offset(300, 0), 1000);
      await tester.pumpAndSettle();
      expect(find.byKey(_fieldKey), findsNothing);
      expect(harness.read().searchQuery, 'carl');
    });

    testWidgets('typing reads as working at once: the rows a query will '
        'replace step back until its hits land', (tester) async {
      final pages = _Pages();
      await _pumpProfile(tester, pages);
      double rowsOpacity() => tester
          .widget<SliverOpacity>(find.byKey(playerGamesStaleRowsKey))
          .opacity;
      expect(rowsOpacity(), 1);

      await tester.tap(find.byKey(_fabKey));
      await tester.pumpAndSettle();
      pages.hold = true;
      await tester.enterText(find.byKey(_fieldKey), 'carl');
      await tester.pump(const Duration(milliseconds: 400));
      // The quiet line runs while it waits: no settling, the dim's spring
      // lands well inside half a second.
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 500));
      // Still there and in reach, stepped back.
      expect(find.byKey(const ValueKey('live_gamebase_b1')), findsOneWidget);
      expect(rowsOpacity(), lessThan(0.6));

      pages.release();
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('live_gamebase_b1')), findsNothing);
      expect(rowsOpacity(), 1);
    });
  });
}

EditableText _field(WidgetTester tester) => tester.widget<EditableText>(
  find.descendant(
    of: find.byKey(_fieldKey),
    matching: find.byType(EditableText),
  ),
);

/// TWIC pages: the whole list, or what a query matches. [hold] keeps the
/// next answer back until [release].
class _Pages {
  _Pages({this.rows});
  final List<GamesTourModel>? rows;
  final List<PlayerProfileGamesState> requests = [];
  bool failNext = false;
  bool hold = false;
  Completer<void>? _held;

  /// The first page says more can come; the next one is empty and last.
  bool more = false;

  /// The page numbers asked for, in order.
  final List<int> pageNumbers = [];

  static final List<GamesTourModel> all = [
    _game('a1', event: 'Event A', white: 'Nakamura', day: 3),
    _game('a2', event: 'Event A', white: 'Carlsen', day: 2),
    _game('b1', event: 'Event B', white: 'Caruana', day: 1),
  ];

  Future<PlayerGamesTwicPage> load(
    PlayerProfileGamesState state,
    int pageNumber,
  ) async {
    requests.add(state);
    pageNumbers.add(pageNumber);
    if (hold) {
      hold = false;
      await (_held = Completer<void>()).future;
    }
    await Future<void>.delayed(Duration.zero);
    if (failNext) {
      failNext = false;
      throw StateError('offline');
    }
    final query = state.searchQuery.toLowerCase();
    final pool = rows ?? all;
    final games = pool
        .where(
          (game) =>
              query.isEmpty ||
              game.whitePlayer.name.toLowerCase().contains(query) ||
              game.blackPlayer.name.toLowerCase().contains(query),
        )
        .where(
          (game) =>
              state.playerResultFilter == PlayerResultFilter.all ||
              game.gameStatus == GameStatus.whiteWins,
        )
        // No blitz games on record.
        .where((_) => state.filter.timeControl != GameTimeControlFilter.blitz)
        .where((_) => !more || pageNumber == 0)
        .toList();
    return (
      games: games,
      hasMore: more && pageNumber == 0,
      nextPageNumber: pageNumber + 1,
      totalCount: more ? pool.length : games.length,
    );
  }

  void release() => _held?.complete();

  /// Lets every page asked for so far land.
  Future<void> settle() async {
    for (var i = 0; i < 5; i++) {
      await Future<void>.delayed(Duration.zero);
    }
  }
}

class _Harness {
  _Harness(this.container);

  final ProviderContainer container;

  PlayerProfileGamesNotifier get notifier =>
      container.read(playerProfileGamesKeyProvider(_key).notifier);
  PlayerProfileGamesState get state =>
      container.read(playerProfileGamesKeyProvider(_key));
  PlayerProfileGamesState read() => state;
}

Future<_Harness> _pumpProfile(
  WidgetTester tester,
  _Pages pages, {
  PlayerProfileTab initialTab = PlayerProfileTab.games,
  GamesListViewMode viewMode = GamesListViewMode.gamesCard,
  Widget? playerEntry,
  String? treePlayerId,
}) async {
  tester.view.physicalSize = const Size(393, 852);
  tester.view.devicePixelRatio = 1;
  addTearDown(() {
    tester.view.resetPhysicalSize();
    tester.view.resetDevicePixelRatio();
  });

  final container = ProviderContainer(
    overrides: [
      playerProfileGamesKeyProvider.overrideWith(
        (ref, key) => PlayerProfileGamesNotifier(
          ref,
          key,
          debugTwicPageLoader: pages.load,
        ),
      ),
      playerProfileDataKeyProvider.overrideWith(
        (ref, key) async => playerEntry == null
            ? null
            : const PlayerProfileData(
                fideId: 5202213,
                name: 'Wesley So',
                classicalRating: 2757,
              ),
      ),
      twicProfileSummaryProvider.overrideWith(
        (ref, key) async => treePlayerId == null
            ? null
            : TwicProfileSummary(
                gamebasePlayerId: treePlayerId,
                totalGames: 100,
                totalEvents: 0,
              ),
      ),
      // The About tab's stats ask the gamebase for the player's id.
      twicPlayerIdProvider.overrideWith((ref, key) async => treePlayerId),
      twicPlayerStatsProvider.overrideWith(
        (ref, request) async => playerEntry == null
            ? null
            : const PlayerAnalytics(
                openingStats: [
                  OpeningStatistic(
                    eco: 'B20',
                    openingName: 'Sicilian Defense',
                    count: 8,
                    wins: 4,
                    draws: 2,
                    losses: 2,
                  ),
                ],
                recentForm: [],
                avgOpponentRating: 2666,
                resultStats: ResultStatistics(
                  totalGames: 100,
                  wins: 60,
                  draws: 30,
                  losses: 10,
                ),
                colorStats: ColorStatistics(
                  whiteGames: 50,
                  whiteWins: 30,
                  whiteDraws: 15,
                  whiteLosses: 5,
                  blackGames: 50,
                  blackWins: 30,
                  blackDraws: 15,
                  blackLosses: 5,
                ),
              ),
      ),
      playerEventsKeyProvider.overrideWith(
        (ref, key) async => const <PlayerEventData>[],
      ),
      favoritePlayersProviderNew.overrideWith(_NoFavorites.new),
      discoveryDotsSourceProvider.overrideWithValue(_NoDiscoveryDots()),
      gamesListViewModeProvider.overrideWithValue(viewMode),
      if (playerEntry != null) ...[
        if (treePlayerId != null)
          prepRepositoryProvider.overrideWithValue(_UnusedPrepRepository()),
        prepProfileProvider.overrideWith((ref, _) => ref.watch(_savedPlayer)),
        playerUnifiedSourcesProvider.overrideWith(
          (ref, _) => resolvePlayerOnlineSources(
            5202213,
            [ref.watch(_savedPlayer)],
            const [(PrepSource.lichess, 'GMWSO')],
          ),
        ),
        premiumAccessProvider.overrideWithValue(true),
        prepSourceAnalysisProvider.overrideWith((ref, selection) async {
          // A one-source profile reads its index as the whole profile
          // (`accountKey: null`), exactly as the source itself.
          final accountKey =
              selection.accountKey ??
              ref.watch(_savedPlayer).accounts.singleOrNull?.key;
          if (accountKey == _wesleyDownloadedDatabase.key) {
            expect(selection.profileId, _wesleyPrep.id);
            return PrepAnalysis(
              profileId: _wesleyPrep.id,
              games: [
                for (final (i, day) in const [3, 2, 1].indexed)
                  PrepGame(
                    index: i,
                    source: PrepSource.chessever,
                    white: 'Wesley So',
                    black: 'Opponent',
                    result: '1-0',
                    plies: 20,
                    playerIsWhite: true,
                    speed: day == 1
                        ? PrepTimeControl.rapid
                        : PrepTimeControl.classical,
                    whiteElo: day == 1 ? 2800 : 2650 + day * 10,
                    blackElo: 2600,
                    date: DateTime.utc(2018, 2, day),
                  ),
              ],
            );
          }
          expect(
            (profileId: selection.profileId, accountKey: accountKey),
            (profileId: 'wesley-prep', accountKey: 'chesscom:gmwso'),
          );
          return PrepAnalysis(
            profileId: 'wesley-prep',
            games: [
              PrepGame(
                index: 0,
                source: PrepSource.chesscom,
                white: 'GMWSO',
                black: 'Opponent',
                result: '1-0',
                plies: 20,
                playerIsWhite: true,
                speed: PrepTimeControl.blitz,
                whiteElo: 2799,
                blackElo: 2820,
                date: DateTime.utc(2026, 1, 2),
              ),
              PrepGame(
                index: 1,
                source: PrepSource.chesscom,
                white: 'GMWSO',
                black: 'Opponent',
                result: '1/2-1/2',
                plies: 24,
                playerIsWhite: true,
                speed: PrepTimeControl.blitz,
                whiteElo: 2735,
                blackElo: 2810,
                date: DateTime.utc(2025, 12, 31),
              ),
            ],
          );
        }),
        playerChessComStatsProvider.overrideWith(
          (ref, _) async => {
            'blitz': (
              rating: 2800,
              peak: 2870,
              record: (wins: 4, draws: 3, losses: 1),
            ),
            'rapid': (
              rating: 2700,
              peak: 2750,
              record: (wins: 5, draws: 0, losses: 0),
            ),
          },
        ),
        playerLichessSummaryProvider.overrideWith(
          (ref, _) async => {'blitz': (rating: 2921, games: 14)},
        ),
        playerLichessStatsProvider.overrideWith(
          (ref, _) async => (
            rating: 2921,
            peak: 2950,
            record: (wins: 8, draws: 4, losses: 2),
          ),
        ),
      ],
    ],
  );
  addTearDown(container.dispose);

  await tester.pumpWidget(
    UncontrolledProviderScope(
      container: container,
      child: MaterialApp(
        theme: AppTheme.darkTheme,
        navigatorObservers: [routeObserver],
        home: Builder(
          builder: (context) {
            ResponsiveHelper.init(context);
            return playerEntry ??
                PlayerProfileScreen(
                  playerName: 'Carlsen, Magnus',
                  initialTab: initialTab,
                );
          },
        ),
      ),
    ),
  );
  await tester.pumpAndSettle();
  return _Harness(container);
}

class _UnusedPrepRepository extends Fake implements PrepRepository {}

class _NoFavorites extends FavoritePlayersNotifierNew {
  @override
  Future<List<FavoritePlayer>> build() async => const [];
}

class _NoDiscoveryDots implements DiscoveryDotsSource {
  @override
  Future<String> initialize() async => '';

  @override
  Future<String> fetch() async => '';

  @override
  Stream<String> get updates => const Stream<String>.empty();
}

const _wesleyDownloadedDatabase = PrepAccount(
  source: PrepSource.chessever,
  username: 'Wesley So',
  externalId: '5202213',
  fideId: '5202213',
  gameCount: 3,
  lastSyncAtMs: 15,
  syncedScope: 'chessever:all',
);

final _wesleyDatabase = [
  _game(
    'w1',
    event: 'Classical event',
    white: 'Wesley So',
    day: 3,
    fideId: 5202213,
    rating: 2750,
    timeControl: 'classical',
  ),
  _game(
    'w2',
    event: 'Classical event',
    white: 'Wesley So',
    day: 2,
    fideId: 5202213,
    rating: 2730,
    timeControl: 'classical',
  ),
  _game(
    'w3',
    event: 'Rapid event',
    white: 'Wesley So',
    day: 1,
    fideId: 5202213,
    rating: 2850,
    timeControl: 'rapid',
  ),
];

GamesTourModel _game(
  String id, {
  required String event,
  required String white,
  required int day,
  int? fideId,
  int rating = 2700,
  String? timeControl,
}) {
  return GamesTourModel(
    gameId: id,
    source: GameSource.twic,
    whitePlayer: _player(white, fideId: fideId, rating: rating),
    blackPlayer: _player('Black'),
    whiteTimeDisplay: '--:--',
    blackTimeDisplay: '--:--',
    whiteClockCentiseconds: 0,
    blackClockCentiseconds: 0,
    gameStatus: GameStatus.whiteWins,
    roundId: '1',
    roundSlug: '1',
    tourId: event,
    // The canonical event name the profile groups by.
    pgn: '[Event "$event"]\n[Site "?"]\n\n1. e4 e5 1-0',
    lastMoveTime: DateTime.utc(2026, 11, day),
    gameDay: DateTime.utc(2026, 11, day),
    timeControl: timeControl,
  );
}

PlayerCard _player(String name, {int? fideId, int rating = 2700}) => PlayerCard(
  name: name,
  federation: '',
  title: '',
  rating: rating,
  fideId: fideId,
  countryCode: '',
  team: null,
);
