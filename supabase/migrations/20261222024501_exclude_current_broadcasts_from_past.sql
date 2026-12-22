-- An event in group_broadcasts_current is never in group_broadcasts_past.
--
-- Recovered on 2026-12-22 from production's own history: the SQL below is the
-- statement recorded in supabase_migrations.schema_migrations for this version.
-- It was applied to production on 2026-12-22 outside this repo, and no
-- Chessever repo held its source. Already live: do not run it again.
--
-- Before it, the view was last defined by chessever-admin-portal
-- 20261121060640_broadcast_event_pins.sql; that definition is the rollback.

set local lock_timeout='2s';
-- Keep the existing archive criteria, but respect current match schedules and recent games.
create or replace view public.group_broadcasts_past with (security_invoker=true) as
with round_bounds as (
 select t.group_broadcast_id as gb_id,
 max(r.starts_at) filter (where r.starts_at <= now()) as last_round_start,
 min(r.starts_at) filter (where r.starts_at > now()) as next_round_start
 from public.tours t join public.rounds r on r.tour_id=t.id group by t.group_broadcast_id
)
select gb.id,gb.created_at,gb.name,gb.search,gb.max_avg_elo,gb.date_start,gb.date_end,gb.time_control,
 (select pin.pinned_at from admin_portal.broadcast_event_pins pin where pin.event_id=gb.id) as pinned_at
from public.group_broadcasts gb left join round_bounds rb on rb.gb_id=gb.id
where exists (select 1 from public.tours tr where tr.group_broadcast_id=gb.id)
and ((rb.last_round_start < now()-interval '1 day' and (rb.next_round_start is null or rb.next_round_start > now()+interval '3 days'))
or (rb.last_round_start is null and rb.next_round_start is null and gb.date_end < now()))
and not exists (select 1 from public.group_broadcasts_current c where c.id=gb.id);
