import assert from 'node:assert/strict';
import { readFile } from 'node:fs/promises';
import { test } from 'node:test';
import { PGlite } from '@electric-sql/pglite';

const reader = '00000000-0000-4000-8000-000000000001';
const quiet = '00000000-0000-4000-8000-000000000002';
const migration = new URL('../migrations/20261204170000_repertoire_alerts.sql', import.meta.url);
const sharedRating = new URL('../migrations/20261111193000_mirror_games_old_app_compat.sql', import.meta.url);

test('private opt-in queues only newly qualifying saved openings, once per game', async () => {
  const db = new PGlite();
  try {
    await db.exec(`
      create role authenticated; create role anon; create role service_role;
      create schema auth;
      create table auth.users (id uuid primary key);
      create function auth.uid() returns uuid language sql stable as $$
        select nullif(current_setting('request.jwt.claim.sub', true), '')::uuid $$;
      create function auth.jwt() returns jsonb language sql stable as $$
        select coalesce(nullif(current_setting('request.jwt.claims', true), ''), '{}')::jsonb $$;
      create table public.rounds (id text primary key, starts_at timestamptz);
      create table public.group_broadcasts (id text primary key, time_control text);
      create table public.tours (id text primary key, group_broadcast_id text);
      create table public.games (id text primary key, eco text, game_day date, is_mirror boolean not null default false,
        tour_id text, round_id text, players jsonb, player_max_rating integer, last_move_time timestamptz);
      create table public.notification_outbox (event_type text not null, payload jsonb, dedupe_key text unique);
      insert into auth.users values ('${reader}'), ('${quiet}');
      insert into rounds values ('round', now() - interval '1 hour'), ('future', now() + interval '1 day');
      insert into group_broadcasts values ('rapid', 'Rapid'), ('slow', 'Classical');
      insert into tours values ('rapid', 'rapid'), ('slow', 'slow');
    `);
    const source = await readFile(sharedRating, 'utf8');
    const rating = source.match(/create or replace function public\.smart_event_average_rating\([^]*?\$function\$;/i)?.[0];
    assert.ok(rating, 'load the actual Smart Event rating function');
    await db.exec(rating);
    await db.exec(await readFile(migration, 'utf8'));
    const insert = (id, eco, {tour='rapid', round='round', elo=2600, mirror=false}={}) => db.query(
      `insert into games values ($1, $2, current_date, $3, $4, $5, $6, $7, now())`,
      [id, eco, mirror, tour, round, JSON.stringify([{rating:elo},{rating:elo}]), elo],
    );
    const actor = (id) => db.query(`select set_config('request.jwt.claim.sub', $1, false)`, [id]);
    const save = (on, codes) => db.query(`select public.set_repertoire_alerts($1, $2, 'rapid', 2500, 3500)`, [on, codes]);
    const eligible = (id) => db.query(`select public.can_send_repertoire_game($1, $2) as ok`, [reader, id]).then((r) => r.rows[0].ok);
    const queued = () => db.query(`select payload->>'game_id' as game, payload->>'user_id' as reader from notification_outbox where event_type='repertoire_game_added' order by game`).then((r) => r.rows);
    await insert('already-in-feed', 'B97');
    await actor(reader);
    await db.exec(`set role authenticated`);
    await assert.rejects(() => db.query('select * from public.repertoire_alerts'), /permission denied/);
    await assert.rejects(() => eligible('already-in-feed'), /permission denied/);
    await save(true, ['B97', 'C42', 'B97']);
    await assert.rejects(() => save(true, []), /invalid repertoire/);
    await db.exec(`select set_config('request.jwt.claims', '{"is_anonymous":true}', false)`);
    await assert.rejects(() => save(true, ['B97']), /sign.in/i);
    await db.exec(`select set_config('request.jwt.claims', '{}', false); reset role`);
    await actor(quiet);
    await save(false, ['B97']);
    await db.exec(`update games set last_move_time = now() where id = 'already-in-feed'`);
    await insert('sicilian', 'B97');
    await insert('petrov', 'C42');
    await insert('outside', 'D00');
    await insert('wrong-pace', 'B97', {tour:'slow'});
    await insert('low-rated', 'B97', {elo:2450});
    await insert('unrated-opponent', null);
    await db.exec(`update games set eco = 'B97', players = '[{"rating":2600}, {"rating":0}]' where id = 'unrated-opponent'`);
    await insert('scheduled', 'B97', {round:'future'});
    await insert('mirror', 'B97', {mirror:true});
    await insert('classified-later', null);
    await db.exec(`update games set eco = 'B97' where id in ('petrov', 'classified-later')`);
    assert.deepEqual(await queued(), ['classified-later','petrov','sicilian'].map(game => ({game, reader})));
    await actor(reader);
    await save(true, ['C42']);
    assert.equal(await eligible('sicilian'), false);
    await db.exec(`update games set eco = 'C42' where id = 'petrov'`);
    assert.equal(await eligible('petrov'), true);
    await insert('after-edit', 'C42');
    await save(false, []);
    assert.equal(await eligible('after-edit'), false);
    await insert('after-unstar', 'C42');
    assert.deepEqual((await queued()).map(x=>x.game), ['after-edit','classified-later','petrov','sicilian']);
  } finally {
    await db.close();
  }
});
