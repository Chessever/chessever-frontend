import 'package:chessever2/repository/gamebase/collections/collection_search_query.dart';
import 'package:chessever2/repository/gamebase/miniatures/miniatures_models.dart';
import 'package:chessever2/repository/supabase/group_broadcast/group_tour_repository.dart';
import 'package:chessever2/repository/supabase/players/player_name_lookup.dart';
import 'package:chessever2/screens/my_likes/provider/my_likes_provider.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

// A trailing space is not a new search: each surface below used to treat it as
// one and reload (Collections jumped to the top, Miniatures re-skeletoned, My
// Likes re-ran its queries).
void main() {
  test('collection query text is trimmed, so a trailing space is equal', () {
    const base = CollectionSearchQuery(eco: 'B90');
    final typed = base.withText('sicilian');
    final spaced = base.withText('sicilian ');

    expect(spaced.text, 'sicilian');
    expect(spaced, typed);
    expect(spaced.hashCode, typed.hashCode);
  });

  test('miniatures filter rebuilt with the same search compares equal', () {
    // The search screens trim before copyWith and skip the write when equal.
    final current = MiniatureGamesFilter.defaultFilter.copyWith(
      search: 'carlsen',
    );

    expect(current.copyWith(search: 'carlsen'), current);
    expect(current.copyWith(search: 'carlsen'), isNot(same(current)));
  });

  test('my likes ignores a search that only adds whitespace', () {
    final notifier = MyLikesFilterNotifier();
    addTearDown(notifier.dispose);

    notifier.searchGames('carlsen');
    final afterFirst = notifier.state;
    expect(afterFirst.searchQuery, 'carlsen');

    notifier.searchGames('carlsen ');
    expect(identical(notifier.state, afterFirst), isTrue);

    notifier.clearSearch();
    expect(notifier.state.searchQuery, '');
  });

  test('a pasted page is one search, not one for every word', () async {
    TestWidgetsFlutterBinding.ensureInitialized();
    SharedPreferences.setMockInitialValues({});
    final asked = <Uri>[];
    await Supabase.initialize(
      url: 'https://fixture.invalid',
      publishableKey: 'fixture-publishable-key',
      authOptions: const FlutterAuthClientOptions(autoRefreshToken: false),
      httpClient: MockClient((request) async {
        asked.add(request.url);
        return http.Response(
          '[]',
          200,
          headers: {'content-type': 'application/json'},
          request: request,
        );
      }),
    );
    addTearDown(Supabase.instance.dispose);
    final page = [
      for (var i = 0; i < 5000; i++) 'tournament${String.fromCharCodes([
        for (var n = i; n > 0; n ~/= 26) 97 + n % 26,
      ])}',
    ].join(' ');

    await GroupBroadcastRepository().searchGroupBroadcastsFromSupabase(page);
    await lookupPlayersByName(Supabase.instance.client, page);

    expect(asked.length, lessThan(12));
    // Longer addresses are refused on the way to the server.
    expect(
      asked.map((url) => url.toString().length),
      everyElement(lessThan(4000)),
    );
  });
}
