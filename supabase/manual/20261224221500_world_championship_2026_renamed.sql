-- NOT applied. It runs only with the owner's own yes, after the website
-- redirects the old event page (chessever_frontend_desktop PR #659), and it
-- cannot be undone from the app. Before that:
-- 1. Count rows that still carry the old id in news, auxnews,
--    user_muted_events and admin_portal.broadcast_event_pins: a news row stops
--    the block, a pin goes with the event, a mute would stay behind.
-- 2. Rehearse it again inside begin; ... rollback;
-- Write the date here once it has run.
--
-- Lichess renamed "FIDE World Championship 2026" to "FIDE World Chess
-- Championship 2026" before round 1. The data hub makes event ids from names,
-- so the match got a second row and the first stayed without sections. Search
-- listed the empty one first, and 13 readers made it a favorite.
--
-- Moves those favorites to the real event and removes the empty row. One
-- block, so it all happens or none of it does. A second run changes nothing.

do $$
declare
  empty_id constant text := 'fide_world_championship_2026';
  real_id constant text := 'fide_world_chess_championship_2026';
begin
  if exists (select 1 from public.tours where group_broadcast_id = empty_id) then
    raise exception '% has sections; it is not the empty copy', empty_id;
  end if;
  if not exists (select 1 from public.tours where group_broadcast_id = real_id) then
    raise exception '% has no sections; nothing to move the favorites to', real_id;
  end if;

  -- Readers who have both keep the one on the real event, with its choices.
  delete from public.user_favorite_events old
  using public.user_favorite_events kept
  where old.event_id = empty_id
    and kept.event_id = real_id
    and kept.user_id = old.user_id;

  update public.user_favorite_events
  set event_id = real_id,
      event_name = 'FIDE World Chess Championship 2026',
      metadata = coalesce(metadata, '{}'::jsonb)
        || jsonb_build_object('cal_event_alias', 'cal_event_' || real_id)
  where event_id = empty_id;

  delete from public.group_broadcasts where id = empty_id;
end $$;
