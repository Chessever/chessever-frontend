-- NOT APPLIED. What every starred event without a choice of its own sends, chosen on the app's Notifications page.
--
-- Order: this file, then the app release. The app asks for these columns and shows the choices only once they exist;
-- onesignal-dispatch needs no deploy, because it already asks match_alert_stars with the kind and the minutes.
--
-- Three nullable columns without a default: null is today's rule (start and result on, the reminder from
-- heads_up_alerts), so applying this changes nothing for anybody. No table rewrite. Older apps and the website name the
-- columns they write, so they leave these alone.
--
-- Order of rules: the event's own choice (metadata->'alerts'), then these columns, then today's rule. Bell-only events
-- (admin_portal.day_alert_events, the World Rapid & Blitz) never read these columns: their start and result come from
-- admin_portal.day_alert_event_plan, which does not ask starred_event_alert_wanted, and match_alert_stars, which sends
-- the reminder before their first round, hides them.
--
-- Both functions are changed in the exact text that is live, and nothing is applied when that text is not as expected.
--
-- Rollback: supabase/rollbacks/20261229170000_starred_event_defaults_rollback.sql
-- Test, scratch Postgres only: supabase/tests/starred_event_defaults.sql
begin;
set local lock_timeout='3s';

do $check$ begin
  if to_regprocedure('admin_portal.day_alert_event_plan(text,date,text)') is null
    or pg_get_functiondef('admin_portal.day_alert_event_plan(text,date,text)'::regprocedure) like '%starred_event_alert_wanted%' then
    raise exception 'The bell-only events are no longer planned on their own: exempt them first';
  end if;
  if pg_get_functiondef('public.queue_round_heads_up_notifications()'::regprocedure) not like '%interval ''5 minutes''%' then
    raise exception 'Nothing queues the 5 minute reminder';
  end if;
end $check$;

alter table public.user_notification_preferences
  add column se_start boolean,
  add column se_result boolean,
  add column se_reminder_minutes integer check(se_reminder_minutes in (0,5,10,30));

do $patch$
declare e record;f text;
begin
  for e in select * from (values
    (1,'public.starred_event_alert_wanted(jsonb,public.user_notification_preferences,text,text,integer)',
      'coalesce(own.c->p_kind,''true'')',
      'coalesce(own.c->p_kind,to_jsonb(case p_kind when ''start'' then (p_prefs).se_start else (p_prefs).se_result end),''true'')'),
    (2,'public.starred_event_alert_wanted(jsonb,public.user_notification_preferences,text,text,integer)',
      'to_jsonb(coalesce(',
      'to_jsonb(coalesce((p_prefs).se_reminder_minutes,'),
    (3,'public.match_alert_stars(text[],text,integer,integer,text,text,integer)',
      'public.starred_event_alert_wanted(f.metadata,n,',
      'public.starred_event_alert_wanted(f.metadata,case when (select exists(select 1 from admin_portal.day_alert_events b where b.enabled and b.group_broadcast_id=any(p_event_ids)))
      then jsonb_populate_record(n,''{"se_start":null,"se_result":null,"se_reminder_minutes":null}'') else n end,')
  ) v(step,fn,old,new) order by step loop
    f:=pg_get_functiondef(e.fn::regprocedure);
    if (length(f)-length(replace(f,e.old,'')))/length(e.old)<>1 then raise exception 'Expected once in %: %',e.fn,e.old;end if;
    execute replace(f,e.old,e.new);
  end loop;
end $patch$;

notify pgrst,'reload schema';
commit;
