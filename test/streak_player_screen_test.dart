import 'package:chessever2/screens/streaks/models/streak_models.dart';
import 'package:chessever2/screens/streaks/widgets/player_run_strip.dart';
import 'package:chessever2/screens/streaks/widgets/player_streak_format.dart';
import 'package:chessever2/theme/app_colors.dart';
import 'package:flutter_test/flutter_test.dart';

Map<String, dynamic> _game(
  String id,
  String result, {
  required String day,
  String? round,
  String? opponent,
  String? title,
  int? rating,
  int streakAfter = 0,
}) => {
  'game_id': id,
  'result': result,
  'game_day': day,
  'round_name': ?round,
  'tour_name': 'Olympiad 2026',
  'opponent_name': opponent ?? 'Rival, Some',
  'opponent_title': ?title,
  'opponent_rating': ?rating,
  'streak_after': streakAfter,
};

/// Ding Liren: 6 classical wins in a row after a loss, 2 in rapid, cold in
/// blitz with a best of 12.
PlayerStreaks _ding({int classicalWins = 6}) {
  final classical = <Map<String, dynamic>>[
    _game('c-old1', 'win', day: '2026-08-01', round: 'Round 3'),
    _game('c-old2', 'loss', day: '2026-08-02', round: 'Round 4'),
    _game('c-loss', 'loss', day: '2026-09-12', round: 'Round 9'),
    for (var i = 1; i <= classicalWins; i++)
      _game(
        'c-w$i',
        'win',
        day: '2026-09-${(12 + i).toString().padLeft(2, '0')}',
        round: 'Round $i',
        opponent: i == 3 ? 'Wei, Yi' : 'Rival, Some',
        title: 'GM',
        rating: 2600 + i * 10,
        streakAfter: i,
      ),
  ];
  return PlayerStreaks.fromJson(
    {
      'fide_id': 8603677,
      'name': 'Ding, Liren',
      'title': 'GM',
      'fed': 'CHN',
      'birth_year': 1992,
      'rating': 2733,
      'rapid_rating': 2740,
      'blitz_rating': 2720,
    },
    [
      {
        'time_class': 'standard',
        'current_streak': classicalWins,
        'best_streak': 9,
        'best_streak_at': '2025-03-10T12:00:00Z',
        'streak_start_game_day': '2026-09-13',
        'run_opp_avg': 2654,
        'run_opp_best': 2754,
        'run_opp_best_name': 'Wei, Yi',
        'run_opp_best_title': 'GM',
        'games': classical,
      },
      {
        'time_class': 'rapid',
        'current_streak': 2,
        'best_streak': 7,
        'streak_start_game_day': '2026-09-20',
        'games': [
          _game('r-loss', 'loss', day: '2026-09-19', round: 'Round 2'),
          _game('r-w1', 'win', day: '2026-09-20', round: 'Round 3'),
          _game('r-w2', 'win', day: '2026-09-20', round: 'Round 4'),
        ],
      },
      {
        'time_class': 'blitz',
        'current_streak': 0,
        'best_streak': 12,
        'games': [
          _game('b-w1', 'win', day: '2026-09-01', round: 'Round 1'),
          _game('b-loss', 'loss', day: '2026-09-01', round: 'Round 2'),
        ],
      },
    ],
  )!;
}

void main() {
  test('a run square is labelled with the day its game was played', () {
    StreakGame game({String? day, String? sortAt}) => StreakGame(
      gameId: 'g',
      result: 'win',
      gameDay: day,
      roundName: 'Round 13',
      sortAt: sortAt,
    );
    expect(streakSquareLabel(game(day: '2026-02-17')), 'Feb 17');
    // No year in a square, even for last season: the run head carries it.
    expect(streakSquareLabel(game(day: '2025-12-18')), 'Dec 18');
    // A game without a ledger day falls back to its sort timestamp.
    expect(
      streakSquareLabel(game(sortAt: '2026-03-04T15:30:00+00:00')),
      'Mar 4',
    );
    expect(
      streakSquareLabel(game(day: 'n/a', sortAt: '2026-03-04T15:30:00Z')),
      'Mar 4',
    );
    expect(streakSquareLabel(game()), '');
  });

  test('list days carry the year only outside the current one', () {
    final now = DateTime.utc(2026, 9, 24);
    expect(streakListDay('2026-09-14', now: now), 'Sep 14');
    expect(streakListDay('2025-12-18', now: now), 'Dec 18, 2025');
    expect(streakListDay(null, now: now), isNull);
    expect(streakMonthYear(DateTime.utc(2025, 3, 9)), 'Mar 2025');
  });

  test('result tones clear AA in both themes and never burn', () {
    for (final (colors, light) in [
      (AppColors.dark, false),
      (AppColors.light, true),
    ]) {
      final win = streakResultToneFor(colors, light: light, win: true);
      final latest = streakResultToneFor(
        colors,
        light: light,
        win: true,
        latest: true,
      );
      final loss = streakResultToneFor(colors, light: light, win: false);
      for (final t in [win, latest, loss]) {
        expect(
          wcagContrast(t.ink, t.fill),
          greaterThanOrEqualTo(4.5),
          reason: '${light ? 'light' : 'dark'} ${t.ink} on ${t.fill}',
        );
        expect(t.fill.a, 1.0, reason: 'fills are pre-blended, opaque');
        expect([
          StreakFire.outer,
          StreakFire.light,
          StreakFire.loss,
        ], isNot(contains(t.fill)));
      }
      // The latest win reads as a step, and the loss is not a tinted wash.
      expect(latest.fill, isNot(win.fill));
      expect(loss.fill, colors.surface);
      expect(loss.ink, colors.danger);
      expect(win.ink, light ? colors.successStrong : colors.success);
    }
  });

  test('run cells fold past fourteen wins', () {
    final run = _ding(classicalWins: 16).run(StreakTimeClass.standard)!;
    final cells = streakRunCells(run);
    expect(cells.first.game?.gameId, 'c-loss');
    expect(cells[1].isFold, isTrue);
    expect(cells[1].hidden, 2);
    expect(cells.length, 1 + 1 + kStreakRunFold);
    expect(streakRunCells(run, expanded: true).length, 17);
  });
}
