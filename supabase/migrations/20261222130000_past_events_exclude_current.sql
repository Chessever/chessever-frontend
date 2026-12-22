-- DO NOT APPLY: superseded. Production already has the same rule, applied on
-- 2026-12-22 as 20261222024501_exclude_current_broadcasts_from_past: same
-- columns, conditions, owner and grants, and 0 events in both views (checked
-- read-only the same day). Kept for its notes and test only.
--
-- An event in group_broadcasts_current is never in group_broadcasts_past.
--
-- 20261222100000 (Trello #1561) keeps a multi-day match event current for a
-- day after its last match, but group_broadcasts_past still looked only at
-- rounds.starts_at, so such an event was in both views. The phone and desktop
-- gates ask Past first, so a free user who opened it from Home or Current got
-- the past-event paywall, against docs/rewarded-premium.md. Shipped builds
-- read these views, so excluding Current here fixes them without an update.
--
-- The rest of the view is the live definition, last defined by
-- chessever-admin-portal 20261121060640_broadcast_event_pins.sql (that repo's
-- later 20261206195000 only redefined Current). Same columns; CREATE OR
-- REPLACE keeps the owner and grants; security_invoker is restated.
-- No event can fall out of both lists: only events in Current are removed.
--
-- This view now depends on group_broadcasts_current: that one can still be
-- replaced, but not dropped without CASCADE. Apply after 20261222100000.
--
-- Malformed schedules: tours.info.matchSchedule is source data. The parser
-- (for_you_schedule_time) answers null for any text that is not a time, and
-- every reader checks for an array and an object first. The test feeds bad
-- values of every JSON type through Current, Past and the Home functions.
--
-- Production simulation (read-only, 2026-12-22, as anon): Past 5,997 -> 5,994,
-- in both 3 -> 0. Server time: list of 50 about 145 ms before and after,
-- filtered count about 105 -> 113 ms, one event by id 0.1 -> 1.7 ms.
--
-- Rollback: supabase/rollbacks/20261222130000_past_events_exclude_current_rollback.sql
-- Test:     supabase/tests/past_events_exclude_current.sql

begin;

set local lock_timeout = '3s';

create or replace view public.group_broadcasts_past
with (security_invoker = true) as
with round_bounds as (
  select t.group_broadcast_id as gb_id,
    max(r.starts_at) filter (where r.starts_at <= now()) as last_round_start,
    min(r.starts_at) filter (where r.starts_at > now()) as next_round_start
  from public.tours t join public.rounds r on r.tour_id = t.id
  group by t.group_broadcast_id
)
select gb.id, gb.created_at, gb.name, gb.search, gb.max_avg_elo,
  gb.date_start, gb.date_end, gb.time_control,
  (select pin.pinned_at from admin_portal.broadcast_event_pins pin where pin.event_id = gb.id) as pinned_at
from public.group_broadcasts gb
left join round_bounds rb on rb.gb_id = gb.id
where exists (select 1 from public.tours tr where tr.group_broadcast_id = gb.id)
  and (
    (rb.last_round_start < now() - interval '1 day'
      and (rb.next_round_start is null or rb.next_round_start > now() + interval '3 days'))
    or (rb.last_round_start is null and rb.next_round_start is null and gb.date_end < now())
  )
  -- Current wins: an event is never in both lists.
  and not exists (select 1 from public.group_broadcasts_current cur where cur.id = gb.id);

commit;
