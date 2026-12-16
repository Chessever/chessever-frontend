import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

// The rules of the Today / For You feed RPCs, read from the newest migration
// that defines each function. Since 20261216180000_for_you_live_round_selection
// (Speed Chess Championship, tour fqCjSUpE, 2026-12-16): a tour's preview round
// is the one being played, a round's start is the later of its starts_at and
// the latest kickoff reached in tours.info.matchSchedule (never the last
// move), a match-play round shows its live match first, and an event with a
// board in play is listed.
void main() {
  group('For You feed RPC SQL', () {
    late String topGames;
    late String broadcasts;

    setUpAll(() {
      topGames = _latestMigrationDefining(
        'create or replace function public.get_for_you_top_games',
      ).readAsStringSync();
      broadcasts = _latestMigrationDefining(
        'create or replace function public.get_for_you_group_broadcasts',
      ).readAsStringSync();
    });

    String topGamesBody() => _section(
      topGames,
      'create or replace function public.get_for_you_top_games',
      'create or replace function public.get_for_you_group_broadcasts',
    );

    String broadcastsBody() => _section(
      broadcasts,
      'create or replace function public.get_for_you_group_broadcasts',
      null,
    );

    test('home previews rank active played boards before board number', () {
      final sql = topGamesBody();
      final liveBoard = _section(sql, 'round_games as (', 'pair_games as (');
      expect(liveBoard, contains("in ('*', 'ongoing')"));
      expect(liveBoard, contains("nullif(btrim(g.last_move), '') is not null"));
      expect(liveBoard, contains("now() - interval '120 minutes'"));
      expect(liveBoard, contains("now() + interval '2 minutes'"));
      expect(liveBoard, contains(') as is_live'));

      final ranking = _section(sql, 'candidate_games as (', ') as board_rank');
      expect(ranking, contains('partition by mg.event_id'));
      _expectInOrder(ranking, [
        'mg.is_live desc',
        'mg.board_nr asc nulls last',
      ]);
      expect(sql, contains('where not g.is_mirror'));
    });

    test('latest get_for_you_top_games locks one tour and round', () {
      final sql = topGamesBody();
      expect(
        sql,
        contains('selected_round_sources as ('),
        reason: 'Each event must resolve one tour and round before boards.',
      );
      final boards = _section(sql, 'round_games as (', 'pair_games as (');
      expect(
        boards,
        contains('from selected_round_sources srs'),
        reason:
            'All ranked boards for an event must belong to its selected round.',
      );
      expect(
        boards,
        contains('join public.tours t on t.id = srs.selected_tour_id'),
      );
      expect(
        boards,
        contains('join public.rounds r on r.id = srs.source_round_id'),
      );
      expect(boards, contains('join public.games g on g.round_id = r.id'));
      expect(
        sql,
        isNot(contains('t.avg_elo is not distinct from srs.category_avg_elo')),
        reason: 'Average Elo is priority metadata, not category identity.',
      );
    });

    for (final (name, start, end) in [
      ('today', 'today_round_sources as (', 'fallback_round_sources as ('),
      (
        'fallback',
        'fallback_round_sources as (',
        'selected_round_sources as (',
      ),
    ]) {
      test('latest get_for_you_top_games $name pick: Elo, then the live round, '
          'then the latest start', () {
        final sql = topGamesBody();
        final sources = _section(sql, start, end);
        _expectInOrder(sources, [
          'er.category_avg_elo desc nulls last',
          'er.has_live desc',
          'er.round_start desc nulls last',
          'er.source_round_time desc nulls last',
        ]);
        expect(
          sources,
          isNot(contains('last_move')),
          reason:
              'Relays touch the move time of old rounds; never order by it.',
        );
      });
    }

    test('the today pick only takes a round with a game played today', () {
      final sources = _section(
        topGamesBody(),
        'today_round_sources as (',
        'fallback_round_sources as (',
      );
      expect(sources, contains('where er.has_today'));
    });

    test('a round starts at the later of starts_at and the latest passed '
        'matchSchedule kickoff, never at its last move', () {
      final eligible = _section(
        topGamesBody(),
        'eligible_rounds as (',
        'today_round_sources as (',
      );
      final roundStart = _section(eligible, 'greatest(', ' as round_start');
      expect(roundStart, contains('coalesce(r.starts_at, r.created_at)'));
      expect(roundStart, contains('ks.kickoff'));
      expect(roundStart, isNot(contains('last_move')));

      final kickoff = _section(eligible, 'left join lateral', ') ks on');
      expect(kickoff, contains('max(k.kickoff)'));
      expect(kickoff, contains("t.info->'matchSchedule'"));
      expect(kickoff, contains("e->>'roundId' = r.id"));
      expect(kickoff, contains("public.for_you_schedule_time(e->>'startsAt')"));
      expect(
        kickoff,
        contains('k.kickoff <= now()'),
        reason: 'A match not started yet must not lift its round.',
      );

      final live = _section(eligible, 'as has_today,', ') rg on true');
      expect(live, contains("in ('*', 'ongoing')"));
      expect(live, contains("now() - interval '120 minutes'"));
      expect(live, contains(') as has_live'));
    });

    test(
      'a bad matchSchedule startsAt reads as no kickoff, never an error',
      () {
        final helper = _section(
          topGames,
          'create or replace function public.for_you_schedule_time',
          r'$function$;',
        );
        expect(helper, contains('returns timestamptz'));
        expect(helper, contains('exception when others then'));
        expect(helper, contains('return null'));
      },
    );

    test('a match-play round shows its live match first, then the latest '
        'active match, newest game first; other rounds keep live then board '
        'order', () {
      final sql = topGamesBody();
      final matchPlay = _section(
        sql,
        'match_games as (',
        'candidate_games as (',
      );
      expect(
        matchPlay,
        contains('>= 2 * count(*) filter (where pg.pair_row = 1)'),
        reason: 'Match play is 2+ games per unordered pair on average.',
      );
      final pairs = _section(sql, 'round_games as (', 'pair_games as (');
      expect(pairs, contains('least((g.players->0->>'));
      expect(pairs, contains('greatest((g.players->0->>'));
      expect(pairs, contains('end as pair_key'));

      final ranking = _section(sql, 'candidate_games as (', ') as board_rank');
      _expectInOrder(ranking, [
        'mg.is_live desc',
        '(mg.match_play_round and mg.pair_live) desc',
        'case when mg.match_play_round then mg.pair_activity end desc nulls last',
        'case when mg.match_play_round then mg.pair_key end',
        'case when mg.match_play_round then mg.last_move_time end desc nulls last',
        'mg.board_nr asc nulls last',
      ]);
    });

    test(
      'latest get_for_you_top_games never backfills after locking a round',
      () {
        final sql = topGamesBody();
        expect(sql, isNot(contains('selected_tour_rounds as (')));
        expect(sql, isNot(contains('round_rank')));
        expect(sql, contains('g.board_nr asc nulls last'));
        expect(sql, contains('top_games.board_rank <= p.board_count'));
      },
    );

    test('latest get_for_you_group_broadcasts lists an event with a board in '
        'play, whatever its rounds started', () {
      final sql = broadcastsBody();
      final live = _section(
        sql,
        'live_activity_current as (',
        'fallback_current as (',
      );
      expect(live, contains("g.status = '*'"));
      expect(
        live,
        contains("g.last_move_time >= now() - interval '120 minutes'"),
      );
      expect(
        live,
        contains("g.last_move_time <= now() + interval '2 minutes'"),
      );
      expect(live, contains("nullif(btrim(g.last_move), '') is not null"));
      expect(live, contains('not g.is_mirror'));

      final current = _section(sql, 'current_ids as (', ')\n  select');
      expect(current, contains('select id from window_current'));
      expect(current, contains('select id from live_activity_current'));
      expect(current, contains('select id from fallback_current'));

      // Rounds that started more than a day ago do not list an event by
      // themselves. The window's upper bound is not asserted: production
      // served `now() + interval '3 days'` before 20261216180000 (see its
      // rollback), not the `<= now()` of 20260630235907, and the migration
      // kept production's.
      final window = _section(
        sql,
        'window_current as (',
        'live_activity_current as (',
      );
      expect(window, contains("and r.starts_at >= now() - interval '1 day'"));
    });
  });
}

/// [sql] from the first [start] up to the next [end] after it (to the end of
/// [sql] when [end] is null). Fails when either is missing.
String _section(String sql, String start, String? end) {
  final from = sql.indexOf(start);
  if (from < 0) fail('Missing "$start"');
  if (end == null) return sql.substring(from);
  final to = sql.indexOf(end, from + start.length);
  if (to < 0) fail('Missing "$end" after "$start"');
  return sql.substring(from, to);
}

void _expectInOrder(String sql, List<String> parts) {
  var at = -1;
  for (final part in parts) {
    final next = sql.indexOf(part, at + 1);
    expect(
      next,
      greaterThan(at),
      reason: '"$part" must follow the previous key',
    );
    at = next;
  }
}

File _latestMigrationDefining(String needle) {
  final migrations =
      Directory('supabase/migrations')
          .listSync()
          .whereType<File>()
          .where((file) => file.path.endsWith('.sql'))
          .where((file) => file.readAsStringSync().contains(needle))
          .toList()
        ..sort((a, b) => a.path.compareTo(b.path));

  if (migrations.isEmpty) {
    fail('No migration defines $needle');
  }

  return migrations.last;
}
