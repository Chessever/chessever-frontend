import 'package:chessever2/repository/supabase/event_hub/event_rules_repository.dart';
import 'package:chessever2/repository/supabase/game/games.dart';
import 'package:chessever2/repository/supabase/round/round.dart';
import 'package:chessever2/repository/supabase/tour/tour.dart';
import 'package:chessever2/screens/tour_detail/about/event_pieces.dart';
import 'package:chessever2/screens/tour_detail/about/event_plan.dart';
import 'package:chessever2/screens/tour_detail/about/event_rules.dart';
import 'package:chessever2/screens/tour_detail/about/event_story.dart';
import 'package:chessever2/screens/tour_detail/about/knockout_story.dart';
import 'package:chessever2/screens/tour_detail/bracket/utils/knockout_bracket_builder.dart';
import 'package:chessever2/utils/responsive_helper.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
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
    expect(plan.stages[1].text, 'Four players. Four games a match.');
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

  for (final (size, scale) in const [
    (Size(375, 667), 1.0),
    (Size(360, 740), 1.15),
    (Size(430, 932), 2.0),
  ]) {
    testWidgets('the words above are whole at ${size.width} and ${scale}x', (
      tester,
    ) async {
      tester.view.physicalSize = size;
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      tester.platformDispatcher.textScaleFactorTestValue = scale;
      addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
      const line = 'They have 4½ after five rounds. Round 6 starts tomorrow.';
      await tester.pumpWidget(
        MaterialApp(
          home: Builder(
            builder: (context) {
              ResponsiveHelper.init(context);
              return const Scaffold(
                body: EventPageFrame(
                  title: 'Rilton Cup',
                  words: ('Lu wins', line),
                  ground: SizedBox.expand(),
                ),
              );
            },
          ),
        ),
      );
      final words = tester.renderObject<RenderParagraph>(find.text(line));
      expect(words.size.height, greaterThanOrEqualTo(words.textSize.height));
    });
  }

  test('the clock is said in words', () {
    expect(clockInWords('15+10'), '15 min + 10 sec a move');
    expect(
      clockInWords('90 min / 40 moves + 30 min + 30 sec / move'),
      '90 min for 40 moves + 30 min + 30 sec a move',
    );
    expect(clockInWords('Rapid: 15+10 | Blitz: 3+2'), contains('\n'));
    expect(clockInWords(null), isEmpty);
  });

  group('the written rules', () {
    String at(List<EventRule> rules, RuleTopic topic) => rules
        .where((rule) => rule.topic == topic)
        .map((rule) => '${rule.title}: ${rule.text}')
        .join();

    test('are told as titled points', () {
      final rules = rulesInPoints(
        'Two twelve-player round robins: eleven rounds in each.\n\n'
        'Rounds start at 12:00 p.m. Saint Louis time, with rest days on '
        'October 13 and 18. The classical time control is 90 minutes for 40 '
        'moves, then 30 minutes for the rest of the game, with a 30-second '
        'increment from move one. Wins score 1 point, draws 0.5 and losses 0. '
        'Draw offers are not allowed before Black completes move 60. Players '
        'more than ten minutes late forfeit the round. A tie for first is '
        'settled by rapid playoffs; when two remain tied, they play a '
        'mini-match.',
        tour: '2026 U.S. Chess Championship',
        clock: 'Rounds 1-11: 90+30 classical',
      );
      expect(rules.map((rule) => rule.topic), [
        RuleTopic.level,
        RuleTopic.clock,
        RuleTopic.points,
        RuleTopic.draws,
        RuleTopic.late,
        RuleTopic.days,
      ]);
      expect(
        at(rules, RuleTopic.level),
        'If first place is shared: A tie for first is settled by rapid '
        'playoffs. When two remain tied, they play a mini-match.',
      );
      expect(
        at(rules, RuleTopic.clock),
        'Time for each player: 90 min for 40 moves, then 30 min for the rest '
        'of the game, plus 30 sec a move from the start.',
      );
      expect(at(rules, RuleTopic.days), contains('12:00 p.m. Saint Louis'));
    });

    test('leave out what is about another section', () {
      const text =
          'Four championships: Open Rapid, Women’s Rapid, Open Blitz and '
          'Women’s Blitz.\n\n'
          'Rapid gives each player 15 minutes plus 10 seconds per move. The '
          'Open has 13 rounds and the Women’s has 11. A tie for first leads '
          'to a playoff. In blitz, each player has 3 minutes plus 2 seconds '
          'per move. The top four play four-game semifinal and final matches.';
      final blitz = rulesInPoints(
        text,
        tour: 'World Rapid & Blitz | Blitz | Open',
        clock: '3 min + 2 sec a move',
      );
      expect(blitz.single.text, '3 min + 2 sec a move');
      final rapid = rulesInPoints(
        text,
        tour: 'World Rapid & Blitz | Rapid | Open',
        clock: '15 min + 10 sec a move',
      );
      expect(
        at(rapid, RuleTopic.level),
        'If first place is shared: A tie for first leads to a playoff.',
      );
    });

    test('say how a match is won at the match itself', () {
      final plan = planOf(
        tour: _tour('match', 'World Championship', 'Match'),
        steps: EventSteps.of(rounds: const [], games: const []),
        progress: const EventProgress(done: 0, playing: false),
        players: 2,
        over: false,
        now: day,
        knockout: false,
      );
      final (:stages, :rules) = plan.explained(
        'Fourteen classical games. The first player to reach 7.5 points wins '
        'the title; a 7–7 score leads to tiebreaks.',
      );
      expect(
        stages.single.text,
        'Fourteen classical games. The first player to reach 7.5 points wins '
        'the title.',
      );
      expect(rules.first.title, 'If the match is level');
      expect(rules.first.text, 'A 7–7 score leads to tiebreaks.');
    });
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
