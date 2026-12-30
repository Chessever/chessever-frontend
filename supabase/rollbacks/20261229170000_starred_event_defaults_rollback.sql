-- Rollback for 20261229170000_starred_event_defaults: today's rule again, in both functions, then the columns go.
-- The defaults readers chose since are lost with the columns. To keep them, leave out the "alter table". The app copes
-- with either: without the columns it only offers the switch for all starred events.
begin;
set local lock_timeout='3s';
do $patch$
declare e record;f text;
begin
  for e in select * from (values
    (1,'public.starred_event_alert_wanted(jsonb,public.user_notification_preferences,text,text,integer)',
      'coalesce(own.c->p_kind,to_jsonb(case p_kind when ''start'' then (p_prefs).se_start else (p_prefs).se_result end),''true'')',
      'coalesce(own.c->p_kind,''true'')'),
    (2,'public.starred_event_alert_wanted(jsonb,public.user_notification_preferences,text,text,integer)',
      'to_jsonb(coalesce((p_prefs).se_reminder_minutes,',
      'to_jsonb(coalesce('),
    (3,'public.match_alert_stars(text[],text,integer,integer,text,text,integer)',
      'public.starred_event_alert_wanted(f.metadata,case when (select exists(select 1 from admin_portal.day_alert_events b where b.enabled and b.group_broadcast_id=any(p_event_ids)))
      then jsonb_populate_record(n,''{"se_start":null,"se_result":null,"se_reminder_minutes":null}'') else n end,',
      'public.starred_event_alert_wanted(f.metadata,n,')
  ) v(step,fn,old,new) order by step loop
    f:=pg_get_functiondef(e.fn::regprocedure);
    if (length(f)-length(replace(f,e.old,'')))/length(e.old)<>1 then raise exception 'Expected once in %: %',e.fn,e.old;end if;
    execute replace(f,e.old,e.new);
  end loop;
end $patch$;
alter table public.user_notification_preferences drop column se_start,drop column se_result,drop column se_reminder_minutes;
notify pgrst,'reload schema';
commit;
