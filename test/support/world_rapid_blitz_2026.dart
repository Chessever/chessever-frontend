import 'package:chessever2/repository/supabase/round/round.dart';
import 'package:chessever2/repository/supabase/tour/tour.dart';
import 'package:chessever2/screens/tour_detail/games_tour/models/games_app_bar_view_model.dart';
import 'package:chessever2/screens/tour_detail/provider/tour_category_ordering.dart';

/// The FIDE World Rapid & Blitz Championships 2026 as its rows read five days
/// before the start: eight categories under one event, two of them only board
/// sections, two of them finals, and three all called "Women".
const kWorldRapidBlitzName = 'FIDE World Rapid & Blitz Championships 2026';

const _rapid = '15 min + 10 sec / move';
const _blitz = '3 min + 2 sec / move';

DateTime _utc(int day, int hour, int minute) =>
    DateTime.utc(2026, 12, day, hour, minute);

List<DateTime> _every(int minutes, DateTime first, int count) => [
  for (var i = 0; i < count; i++) first.add(Duration(minutes: minutes * i)),
];

final _starts = <String, (String, String, List<DateTime>)>{
  'rapid-women': (
    '$kWorldRapidBlitzName | Rapid | Women',
    _rapid,
    [
      ..._every(80, _utc(26, 11, 5), 4),
      ..._every(80, _utc(27, 11, 5), 4),
      ..._every(80, _utc(28, 11, 5), 3),
    ],
  ),
  for (final boards in ['1-30', '31+'])
    'rapid-open-$boards': (
      '$kWorldRapidBlitzName | Rapid | Open | Boards $boards',
      _rapid,
      [
        ..._every(80, _utc(26, 11, 5), 5),
        ..._every(80, _utc(27, 11, 5), 4),
        ..._every(80, _utc(28, 11, 5), 4),
      ],
    ),
  'blitz-women': (
    '$kWorldRapidBlitzName | Blitz | Stage 1 | Women',
    _blitz,
    [..._every(30, _utc(29, 11, 2), 10), ..._every(30, _utc(30, 11, 2), 5)],
  ),
  for (final boards in ['1-30', '31+'])
    'blitz-open-$boards': (
      // Published without a separator after the event's name.
      '$kWorldRapidBlitzName Blitz | Stage 1 | Open | Boards $boards',
      _blitz,
      [..._every(30, _utc(29, 11, 2), 13), ..._every(30, _utc(30, 11, 2), 6)],
    ),
};

final _finals = <String, (String, DateTime, DateTime)>{
  'finals-women': (
    '$kWorldRapidBlitzName Blitz | Stage 2 | Women',
    _utc(30, 14, 17),
    _utc(30, 16, 2),
  ),
  'finals-open': (
    '$kWorldRapidBlitzName Blitz | Stage 2 | Open',
    _utc(30, 14, 32),
    _utc(30, 16, 17),
  ),
};

/// The categories, [shift] later than they were planned.
List<TourModel> worldRapidBlitzCategories({Duration shift = Duration.zero}) {
  TourModel model(
    String id,
    String name,
    String tc,
    DateTime a,
    DateTime b,
  ) => TourModel(
    tour: Tour.fromJson({
      'id': id,
      'name': name,
      'slug': id,
      'info': {'tc': tc, 'fideTC': 'standard', 'location': 'Istanbul, Türkiye'},
      'created_at': '2026-12-01T00:00:00Z',
      'url': '',
      'tier': 5,
      'dates': [a.add(shift).toIso8601String(), b.add(shift).toIso8601String()],
      'players': const [],
      'group_broadcast_id': 'fide_world_rapid_blitz_championships_2026',
    }),
    roundStatus: RoundStatus.upcoming,
  );
  return sortTourCategoriesForDisplay([
    for (final MapEntry(:key, value: (name, tc, starts)) in _starts.entries)
      model(key, name, tc, starts.first, starts.last),
    for (final MapEntry(:key, value: (name, semis, last)) in _finals.entries)
      model(key, name, _blitz, semis, last),
  ], now: _utc(1, 0, 0).add(shift));
}

Map<String, List<Round>> worldRapidBlitzRounds({
  Duration shift = Duration.zero,
}) {
  Round round(String tourId, String name, DateTime? startsAt) => Round(
    id: '$tourId $name',
    slug: name.toLowerCase().replaceAll(' ', '-'),
    tourId: tourId,
    tourSlug: tourId,
    name: name,
    createdAt: DateTime.utc(1970),
    startsAt: startsAt?.add(shift),
    url: '',
  );
  return {
    for (final MapEntry(:key, value: (_, _, starts)) in _starts.entries)
      key: [
        for (final (index, start) in starts.indexed)
          round(key, 'Round ${index + 1}', start),
      ],
    for (final MapEntry(:key, value: (_, semis, last)) in _finals.entries)
      key: [
        for (var game = 4; game > 1; game--) ...[
          round(key, 'Finals | Game $game', null),
          round(key, 'Semifinals | Game $game', null),
        ],
        round(key, 'Semifinals | Game 1', semis),
        round(key, 'Finals | Game 1', last),
      ],
  };
}
