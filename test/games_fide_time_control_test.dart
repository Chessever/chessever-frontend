import 'package:chessever2/repository/supabase/game/games.dart';
import 'package:chessever2/screens/standings/utils/fide_rating_change.dart';
import 'package:chessever2/screens/tour_detail/games_tour/models/games_tour_model.dart';
import 'package:flutter_test/flutter_test.dart';

Map<String, dynamic> _row(Map<String, dynamic> tours) => {
  'id': '9B4dQJvp',
  'round_id': 'w5MIG2OT',
  'round_slug': 'round-9',
  'tour_id': 'EkpniHMl',
  'tour_slug': 'croatian-team-championship-1-a-hsl',
  'status': '1-0',
  'fen': '2rk4/pp2P3/5qp1/8/4P1Q1/6BP/P4PPK/3r4 b - - 0 33',
  'last_move': 'd7e7',
  'players': [
    {'name': 'Kuru, Atilla', 'rating': 2523, 'fideId': 51607948},
    {'name': 'Horvath, Dominik', 'rating': 2566, 'fideId': 1642561},
  ],
  'tours': tours,
};

void main() {
  // The embed as PostgREST returns it for the Croatian Team Championship.
  const croatia = {
    'avg_elo': 2577,
    'tc': '90/40 + 30 min + 30 sec/move',
    'fide_tc': 'standard',
    'fide_tc_legacy': 'standard',
    'section_name': 'Croatian Team Championship 2026 - 1. A HŠL',
    'group_broadcasts': {'time_control': 'rapid'},
  };

  test('a section\'s default label is read beside the event label', () {
    final game = Games.fromJson(_row(croatia));
    // `standard` is what Lichess fills in: filters, cards and saved games
    // still see the event's label.
    expect(game.timeControl, 'rapid');
    expect(game.timeControlText, '90/40 + 30 min + 30 sec/move');
    expect(game.fideTimeControl, 'standard');
    expect(game.sectionName, 'Croatian Team Championship 2026 - 1. A HŠL');
    // The section name is not the list-only tour name other screens show.
    expect(game.tourName, isNull);
  });

  test('the blitz of a rapid and blitz event is blitz', () {
    // World Rapid & Blitz Championships 2026: Favorites under Blitz had none
    // of its games, and Rapid had them all.
    const worldBlitz = {
      'fide_tc': 'blitz',
      'group_broadcasts': {'time_control': 'rapid'},
    };
    final game = Games.fromJson(_row(worldBlitz));
    expect(game.timeControl, 'blitz');
    expect(Games.fromJson(game.toJson()).timeControl, 'blitz');
  });

  test('either spelling of the section label is read', () {
    Games withTours(Map<String, dynamic> tours) =>
        Games.fromJson(_row({...croatia, ...tours}));
    // Speed Chess Championship carries only Lichess's `fideTC`.
    expect(
      withTours({'fide_tc': 'blitz', 'fide_tc_legacy': null}).fideTimeControl,
      'blitz',
    );
    expect(
      withTours({'fide_tc': null, 'fide_tc_legacy': 'rapid'}).fideTimeControl,
      'rapid',
    );
    expect(
      withTours({'fide_tc': ' ', 'fide_tc_legacy': null}).fideTimeControl,
      isNull,
    );
    expect(
      withTours({'fide_tc': 3, 'fide_tc_legacy': null}).fideTimeControl,
      isNull,
    );
  });

  test('the disk cache keeps it', () {
    final cached = Games.fromJson(Games.fromJson(_row(croatia)).toJson());
    expect(cached.fideTimeControl, 'standard');
    expect(cached.timeControl, 'rapid');
    expect(cached.timeControlText, '90/40 + 30 min + 30 sec/move');
    expect(cached.sectionName, 'Croatian Team Championship 2026 - 1. A HŠL');
    expect(cached.copyWith(status: '0-1').fideTimeControl, 'standard');
    expect(cached.copyWith(status: '0-1').sectionName, cached.sectionName);
  });

  test('a row cached by an older build still resolves from its clock', () {
    final old = Games.fromJson({
      ..._row(const {}),
      'tours': null,
      'time_control': 'rapid',
      'time_control_text': '90/40 + 30 min + 30 sec/move',
    });
    expect(old.fideTimeControl, isNull);
    expect(ratingPoolForGame(GamesTourModel.fromGameIndex(old)), 'standard');
  });

  test('the game model carries it into the rating list', () {
    final model = GamesTourModel.fromGameIndex(Games.fromJson(_row(croatia)));
    expect(model.fideTimeControl, 'standard');
    expect(model.timeControl, 'rapid');
    expect(ratingPoolForGame(model), 'standard');
    expect(model.copyWith(boardNr: 3).fideTimeControl, 'standard');
    expect(
      model.copyWith(boardNr: 3).sectionName,
      'Croatian Team Championship 2026 - 1. A HŠL',
    );
  });

  test('a cloned clock is overruled by the section name on the model', () {
    final biel = GamesTourModel.fromGameIndex(
      Games.fromJson(
        _row({
          'tc': '10 minutes + 5 seconds increment per move',
          'fide_tc': 'standard',
          'section_name': 'Biel 2026 | Biel Hospital Center(TRI)|Standard',
          'group_broadcasts': {'time_control': 'standard'},
        }),
      ),
    );
    expect(ratingPoolForGame(biel), 'standard');
  });

  test('what a row is equal to has not changed', () {
    // A Today preview row has no section fields; the board keeps whichever
    // of two equal rows it already holds (selectFreshestNavigationGame).
    final model = GamesTourModel.fromGameIndex(Games.fromJson(_row(croatia)));
    final bare = GamesTourModel.fromGameIndex(
      Games.fromJson({
        ..._row(const {}),
        'tours': null,
        'time_control': 'rapid',
        'avg_elo': 2577,
      }),
    );
    expect(bare.timeControlText, isNull);
    expect(bare, model);
    expect(bare.hashCode, model.hashCode);
  });
}
