import 'dart:math' as math;

import 'package:chessever2/screens/standings/standings_search_text.dart';
import 'package:chessever2/utils/player_name_search.dart';
import 'package:chessever2/utils/text_limits.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

/// How well [playerName] answers [query], 0 for not at all: as typed, or as
/// FIDE spells it, without accents ("Erdoğmuş" is "Erdogmus", "Blübaum" is
/// "Bluebaum").
int playerLookupScore(String playerName, String query) => {
  query,
  ...standingsSearchForms(query),
}.map((form) => playerNameSearchMatchScore(playerName, form)).reduce(math.max);

/// Looks players up by name: the one search behind the main search,
/// onboarding, the Players screen and Favorites.
///
/// `search_chess_players` reads the names through their index and takes the
/// words in any order. A plain `ilike` on the whole text found nobody for
/// "Hikaru Nakamura" (FIDE writes "Nakamura, Hikaru") and, sorted by rating,
/// ran into the server's time limit on names like "dubov".
///
/// Beside it the players rated 2200 or more are asked for on their own. The
/// function puts names that start with the search first, so a first name
/// ("visw", "levy") filled its answer with others and left Viswanathan Anand
/// and Levy Rozman out.
///
/// Rows are `chess_players` rows (`fideid, name, title, rating, country`),
/// best first. When nothing matches as typed, they are the names the server
/// found similar, in its order.
/// Throws when nothing was found and a request failed: "no players" is only
/// said when it is true.
Future<List<Map<String, dynamic>>> lookupPlayersByName(
  SupabaseClient client,
  String query, {
  int limit = 25,
}) async {
  query = clipSearchText(query);
  Object? error;
  StackTrace? trace;
  final found = <Object, Map<String, dynamic>>{};
  Future<bool> collect(Future<dynamic> Function() request) async {
    try {
      final rows = await request().timeout(const Duration(seconds: 5));
      for (final row in rows as List) {
        final player = Map<String, dynamic>.from(row as Map);
        final name = player['name'] as String?;
        if (name == null || name.isEmpty) continue;
        final id = (player['fideid'] as num?)?.toInt() ?? 0;
        found.putIfAbsent(id > 0 ? id : name.toLowerCase(), () => player);
      }
      return true;
    } catch (e, st) {
      error ??= e;
      trace ??= st;
      return false;
    }
  }

  PostgrestFilterBuilder<PostgrestList> named(Iterable<String> words) {
    var rows = client
        .from('chess_players')
        .select('fideid, name, title, rating, country');
    for (final word in words) {
      rows = rows.ilike('name', '%$word%');
    }
    return rows;
  }

  Future<void> look(String text) async {
    final words = text.split(' ');
    final long = words.where((word) => word.length >= 2).toList();
    final answers = await Future.wait([
      // One letter is no search for the function.
      if (long.isNotEmpty)
        collect(
          () => client.rpc(
            'search_chess_players',
            params: {'search_query': text, 'max_results': math.min(limit, 100)},
          ),
        ),
      collect(
        () => named(words)
            .gte('rating', 2200)
            .lt('rating', 3300)
            .order('rating', ascending: false)
            .limit(limit),
      ),
    ]);

    // Slow for a rare name, so only when needed: the function failed, or found
    // nobody for words of up to three letters, which it looks for only at the
    // start of a name.
    final allShort = long.every((word) => word.length <= 3);
    if (long.length >= 2 && (!answers.first || (allShort && found.isEmpty))) {
      await collect(
        () => named(long)
            .or('rating.lt.3300,rating.is.null')
            .order('rating', ascending: false, nullsFirst: false)
            .limit(limit),
      );
    }
  }

  // Almost always one spelling; two when an umlaut can be written "ue".
  await Future.wait(standingsSearchForms(query).map(look));

  if (found.isEmpty && error != null) {
    Error.throwWithStackTrace(error!, trace!);
  }

  // The exact name, then names with a word that starts like the search, then
  // the rest; the strongest first in each. "rapp" is Richard Rapport before
  // the players called Rapp.
  int group(String name) => switch (playerLookupScore(name, query)) {
    >= 100 => 3,
    >= 80 => 2,
    > 0 => 1,
    _ => 0,
  };
  final players = [
    for (final (index, row) in found.values.indexed)
      (
        row: row,
        index: index,
        group: group(row['name'] as String),
        rating: (row['rating'] as num?)?.toInt() ?? 0,
      ),
  ];
  players.sort((a, b) {
    if (a.group != b.group) return b.group.compareTo(a.group);
    // Similar names only: the server's order says how similar.
    if (a.group == 0 || a.rating == b.rating) {
      return a.index.compareTo(b.index);
    }
    return b.rating.compareTo(a.rating);
  });
  final matched = players.any((player) => player.group > 0);
  return [
    for (final player in players)
      if (!matched || player.group > 0) player.row,
  ].take(limit).toList();
}
