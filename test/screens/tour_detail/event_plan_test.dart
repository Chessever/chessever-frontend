import 'package:chessever2/repository/supabase/event_hub/event_rules_repository.dart';
import 'package:chessever2/repository/supabase/game/games.dart';
import 'package:chessever2/repository/supabase/round/round.dart';
import 'package:chessever2/repository/supabase/tour/tour.dart';
import 'package:chessever2/screens/tour_detail/about/event_plan.dart';
import 'package:chessever2/screens/tour_detail/about/event_story.dart';
import 'package:chessever2/screens/tour_detail/about/knockout_story.dart';
import 'package:chessever2/screens/tour_detail/bracket/utils/knockout_bracket_builder.dart';
import 'package:flutter_test/flutter_test.dart';

/// A subscriber watched the World Blitz final and could not find how many
/// rounds there were or how the knockout is played.
void main() {
  final swiss = _tour('swiss', 'World Blitz | Open', '19-round Swiss', day: 29);
  final knockout = _tour('ko', 'World Blitz | Open Knockout', 'Knockout');
  final day = DateTime.utc(2026, 12, 30);
  final rounds = [
    for (final (s, stage) in ['Semifinals', 'Finals'].indexed)
      for (var game = 1; game <= 4; game++)
        _round(
          '$stage | Game $game',
          // The feed names the last game before it knows when it is.
          s == 1 && game == 4
              ? null
              : day.add(Duration(hours: 15 + 2 * s, minutes: 15 * game)),
        ),
  ];

  ({EventPlan plan, KnockoutStory story}) at(
    DateTime now,
    Map<String, List<String>> results,
  ) {
    final games = [
      for (final MapEntry(key: match, value: list) in results.entries)
        for (final (i, status) in list.indexed)
          _game(match.split('/').first, i + 1, match.split('/').last, status),
    ];
    final count = StageGames.of(
      {'ko': rounds},
      tourNames: {'ko': knockout.name},
      now: now,
    );
    final story = KnockoutStory.of(
      buildKnockoutBracket(
        selectedTour: knockout,
        siblingTours: [swiss, knockout],
        roundsByTourId: {'ko': rounds},
        gamesByTourId: {'ko': games},
        now: now,
      ),
      gamesIn: (stage) => count.settled(stage, ended: false),
    )!;
    return (
      story: story,
      plan: planOf(
        tour: knockout,
        steps: EventSteps.of(rounds: rounds, games: const []),
        progress: EventProgress(
          done: games.where((game) => game.status != '*').length,
          playing: false,
        ),
        players: 4,
        over: story.over,
        now: now,
        knockout: true,
        story: story,
        before: [swiss],
        games: count,
      ),
    );
  }

  test('a knockout says what led to it and how many games a match has', () {
    final (:plan, story: _) = at(day.add(const Duration(hours: 15)), const {
      'Semifinals/Carlsen-Yu': ['*'],
      'Semifinals/Niemann-Gurel': ['*'],
    });
    expect(plan.stages.map((stage) => stage.name), [
      '19 rounds',
      'Semifinals',
      'Final',
    ]);
    expect(plan.stages.first.text, contains('The best four go on.'));
    expect(plan.stages.map((stage) => stage.state), [
      PlanState.done,
      PlanState.next,
      PlanState.next,
    ]);
    expect(plan.stages[1].text, 'Four players. 4 games a match.');
    expect(plan.line(), '4 games a match · 3 min + 2 sec a move');
  });

  test('the final is over once the other player cannot catch up', () {
    const semifinals = {
      'Semifinals/Carlsen-Yu': ['1-0', '1-0', '1/2-1/2'],
      'Semifinals/Niemann-Gurel': ['0-1', '0-1', '1/2-1/2'],
    };
    final now = day.add(const Duration(hours: 18));
    final two = at(now, {
      ...semifinals,
      'Finals/Carlsen-Gurel': ['1-0', '1/2-1/2'],
    });
    expect(two.story.over, isFalse);
    expect(two.plan.stages.last.state, PlanState.now);

    final three = at(now, {
      ...semifinals,
      'Finals/Carlsen-Gurel': ['1-0', '1/2-1/2', '1-0'],
    });
    expect(three.story.champion?.name, 'Carlsen');
    expect(three.plan.stages.last.state, PlanState.done);
  });

  test('the rounds everyone plays name what they lead to', () {
    final plan = planOf(
      tour: swiss,
      steps: EventSteps.of(
        rounds: const [],
        games: const [],
        format: swiss.info.format,
      ),
      progress: const EventProgress(done: 12, playing: true),
      players: 233,
      over: false,
      now: day.subtract(const Duration(hours: 8)),
      knockout: false,
      later: [_tour('ko', 'World Blitz | Open Knockout', '4-player knockout')],
    );
    expect(plan.summary, '19 rounds, semifinals, final');
    expect(plan.stages.first.status, 'Round 13 now');
    expect(plan.line(), 'Swiss · 3 min + 2 sec a move');
  });

  test('the clock is said in words', () {
    expect(clockInWords('15+10'), '15 min + 10 sec a move');
    expect(
      clockInWords('90 min / 40 moves + 30 min + 30 sec / move'),
      '90 min for 40 moves + 30 min + 30 sec a move',
    );
    expect(clockInWords('Rapid: 15+10 | Blitz: 3+2'), contains('\n'));
    expect(clockInWords(null), isEmpty);
  });

  test('written rules are read in order, whatever else the page holds', () {
    expect(
      eventRulesFrom([
        {'block_type': 'prizes', 'payload': '€70,000'},
        {'block_type': 'formatDetail', 'payload': 'Tiebreaks: 3+2.'},
        {'block_type': 'formatSummary', 'payload': 'Fourteen games.'},
      ]),
      'Fourteen games.\n\nTiebreaks: 3+2.',
    );
    expect(eventRulesFrom(null), isNull);
    expect(eventRulesFrom(const []), isNull);
  });
}

Tour _tour(String id, String name, String format, {int day = 30}) => Tour(
  id: id,
  name: name,
  slug: id,
  info: TourInfo(format: format, tc: '3+2'),
  createdAt: DateTime.utc(2026, 12),
  url: 'https://lichess.org/broadcast/$id',
  tier: 1,
  dates: [DateTime.utc(2026, 12, day)],
  players: const [],
  groupBroadcastId: 'blitz',
);

Round _round(String name, DateTime? startsAt) => Round(
  id: name,
  slug: name.toLowerCase().replaceAll(' | ', '-').replaceAll(' ', '-'),
  tourId: 'ko',
  tourSlug: 'ko',
  name: name,
  createdAt: DateTime.utc(2026, 12),
  startsAt: startsAt,
  url: 'https://lichess.org/broadcast/ko/$name',
);

Games _game(String stage, int number, String pair, String status) {
  final round = '$stage | Game $number';
  final names = pair.split('-');
  return Games(
    id: '$round $pair',
    roundId: round,
    roundSlug: round.toLowerCase().replaceAll(' | ', '-').replaceAll(' ', '-'),
    tourId: 'ko',
    tourSlug: 'ko',
    players: [
      for (final name in names)
        Player(
          name: name,
          title: 'GM',
          rating: 2700,
          fideId: name.hashCode & 0xffffff,
          fed: 'FIDE',
          clock: 0,
          team: '',
        ),
    ],
    status: status == '1/2-1/2' ? '½-½' : status,
    lastMove: status == '*' ? null : 'e2e4',
  );
}
