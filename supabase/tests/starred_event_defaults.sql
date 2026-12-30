-- Disposable PostgreSQL 15+ database only. The live functions this migration changes stand here as they were on
-- 2026-12-29 (chessever-admin-portal 20261227120000 and 20261111200000 here); it applies the migration, the rollback
-- and the migration again.
--   createdb starred_defaults_test
--   psql -d starred_defaults_test -X -v ON_ERROR_STOP=1 -f supabase/tests/starred_event_defaults.sql
\set ON_ERROR_STOP on
set client_min_messages=warning;
do $$ begin if not exists(select 1 from pg_roles where rolname='service_role') then create role service_role nologin; end if; end $$;
create schema admin_portal;
create table admin_portal.day_alert_events(group_broadcast_id text primary key,enabled boolean not null default false);
create table public.user_notification_preferences(user_id uuid primary key,push_enabled boolean not null default true,
  favorite_event_alerts boolean not null default true,se_classical boolean not null default true,se_rapid boolean not null default true,se_blitz boolean not null default true,
  heads_up_alerts boolean not null default false,heads_up_lead_minutes integer not null default 30 check(heads_up_lead_minutes in (10,30)));
create table public.user_favorite_events(user_id uuid,event_id text,event_name text,metadata jsonb not null default '{}');
create table public.tours(id text primary key,group_broadcast_id text,is_mirror boolean not null default false);
create table public.rounds(id text primary key,tour_id text,name text,starts_at timestamptz);
create table public.notification_outbox(event_type text,round_id text,tour_id text,group_broadcast_id text,payload jsonb,dedupe_key text unique);
create function admin_portal.day_alert_event_plan(p_group text,p_day date,p_kind text) returns table(user_id uuid) language sql stable set search_path='' as $$
  select f.user_id from public.user_favorite_events f where f.event_id=p_group and f.metadata->'starAlertsOptIn' is distinct from 'false'::jsonb $$;

create or replace function public.starred_event_alert_wanted(p_meta jsonb,p_prefs public.user_notification_preferences,p_kind text,p_speed text default null,p_lead integer default null)
returns boolean language sql immutable set search_path='' as $$
  select case
    when p_meta->'starAlertsOptIn'='false' or (p_prefs).favorite_event_alerts is false then false
    when own.c is null and case p_speed when 'blitz' then (p_prefs).se_blitz when 'rapid' then (p_prefs).se_rapid
      when 'classical' then (p_prefs).se_classical end is false then false
    when p_kind in ('start','result') then coalesce(own.c->p_kind,'true')='true'
    when p_kind='reminder' then p_lead>0 and coalesce(own.c->'reminder',to_jsonb(coalesce(
      case when (p_prefs).heads_up_alerts then (p_prefs).heads_up_lead_minutes end,0)))=to_jsonb(p_lead)
    else false end
  from (select case when jsonb_typeof(p_meta->'alerts')='object' then p_meta->'alerts' end c) own
$$;
create or replace function public.match_alert_stars(p_event_ids text[],p_name text,p_offset integer,p_limit integer,p_kind text,p_speed text,p_lead integer)
returns table(user_id uuid) language sql stable security definer set search_path='' as $$
  select f.user_id from public.user_favorite_events f left join public.user_notification_preferences n on n.user_id=f.user_id
  where (f.event_id=any(p_event_ids) or lower(f.event_name)=lower(p_name) and f.event_id not like 'collection:%' and f.event_id not like 'smart_event:%')
    and public.starred_event_alert_wanted(f.metadata,n,p_kind,p_speed,p_lead)
  group by f.user_id order by f.user_id offset greatest(0,coalesce(p_offset,0)) limit greatest(1,coalesce(p_limit,1000))
$$;
CREATE OR REPLACE FUNCTION public.queue_round_heads_up_notifications()
 RETURNS void
 LANGUAGE plpgsql
 SET search_path TO 'public', 'pg_temp'
AS $function$
DECLARE
  now_ts TIMESTAMPTZ := now();
BEGIN
  INSERT INTO public.notification_outbox (
    event_type,
    round_id,
    tour_id,
    group_broadcast_id,
    payload,
    dedupe_key
  )
  SELECT
    'round_heads_up',
    r.id,
    r.tour_id,
    t.group_broadcast_id,
    jsonb_build_object(
      'round_name', r.name,
      'starts_at', r.starts_at,
      'lead_minutes', lt.lead_minutes
    ),
    'round_heads_up:' || r.id || ':' || lt.lead_minutes
  FROM public.rounds r
  JOIN public.tours t ON t.id = r.tour_id
  JOIN (
    VALUES
      (5, interval '5 minutes'),
      (10, interval '10 minutes'),
      (30, interval '30 minutes')
  ) AS lt(lead_minutes, lead_interval) ON TRUE
  WHERE r.starts_at IS NOT NULL
    AND NOT t.is_mirror
    AND r.starts_at >= now_ts + (lt.lead_interval - interval '1 minute')
    AND r.starts_at < now_ts + (lt.lead_interval + interval '1 minute')
  ON CONFLICT (dedupe_key) DO NOTHING;
END;
$function$;

-- a: nothing chosen. b: the old 30 minute reminder. c: blitz off. d: this event has its own choice (result, 10 minutes).
-- e: just the star. All five star an ordinary event and the bell-only World Rapid & Blitz.
create table people(name text primary key,id uuid not null);
insert into people select n,('90000000-0000-4000-8000-00000000000'||o)::uuid from unnest(array['a','b','c','d','e']) with ordinality t(n,o);
insert into public.user_notification_preferences(user_id,heads_up_alerts,se_blitz) select id,name='b',name<>'c' from people;
insert into admin_portal.day_alert_events values('world',true);
insert into public.user_favorite_events select p.id,e,e,case p.name when 'd' then '{"alerts":{"start":false,"result":true,"reminder":10}}' when 'e' then '{"starAlertsOptIn":false}' else '{}' end::jsonb
  from people p,unnest(array['ev','world']) e;

create function stars(p_event text,p_kind text,p_speed text default null,p_lead integer default null) returns text language sql as $$
  select coalesce(string_agg(p.name,'' order by p.name),'') from public.match_alert_stars(array[p_event],p_event,0,100,p_kind,p_speed,p_lead) m join people p on p.id=m.user_id $$;
create function everything() returns text language sql as $$
  select string_agg(e||' '||k||' '||coalesce(s,'-')||' '||coalesce(l,0)||'='||stars(e,k,s,l),E'\n' order by e,k,s,l)
  from unnest(array['ev','world']) e,unnest(array['classical','rapid','blitz',null]) s,(values('start',null::integer),('result',null),('reminder',5),('reminder',10),('reminder',30)) v(k,l) $$;
create function check_equal(p_what text,p_got text,p_want text) returns void language plpgsql as $$ begin
  if p_got is distinct from p_want then raise exception E'%:\ngot  %\nwant %',p_what,p_got,p_want; end if; end $$;
create table before as select everything() v;
create table definitions as select p.oid::regprocedure::text fn,pg_get_functiondef(p.oid) def from pg_proc p
  where p.oid in ('public.starred_event_alert_wanted(jsonb,public.user_notification_preferences,text,text,integer)'::regprocedure,'public.match_alert_stars(text[],text,integer,integer,text,text,integer)'::regprocedure);
create table storage as select pg_relation_filenode('public.user_notification_preferences') node;

\ir ../migrations/20261229170000_starred_event_defaults.sql
select check_equal('applying it changes nobody',everything(),(select v from before));
select check_equal('the table is not rewritten',pg_relation_filenode('public.user_notification_preferences')::text,(select node::text from storage));

-- An older app writes the row after it: the new columns stay as they are.
update public.user_notification_preferences set se_start=false,se_result=true,se_reminder_minutes=5 where user_id=(select id from people where name='a');
insert into public.user_notification_preferences(user_id,favorite_event_alerts,heads_up_alerts) select id,true,false from people where name='a'
  on conflict(user_id) do update set favorite_event_alerts=excluded.favorite_event_alerts,heads_up_alerts=excluded.heads_up_alerts;
select check_equal('account: no start, result, 5 minutes',concat_ws(' ',stars('ev','start'),stars('ev','result'),stars('ev','reminder','rapid',5),stars('ev','reminder','rapid',30)),'bc abcd a b');
-- Everything off, and no reminder over the old one.
update public.user_notification_preferences set se_start=false,se_result=false,se_reminder_minutes=0;
select check_equal('all off: only the own choice is left',concat_ws(' ',stars('ev','start'),stars('ev','result'),stars('ev','reminder',null,10),stars('ev','reminder',null,30)),' d d ');
-- On for everybody: the own choice, the bell and the blitz switch still stand.
update public.user_notification_preferences set se_start=true,se_result=true,se_reminder_minutes=5;
select check_equal('all on',concat_ws(' ',stars('ev','start','blitz'),stars('ev','result','classical'),stars('ev','reminder','blitz',5),stars('ev','reminder','rapid',10)),'ab abcd ab d');
do $$ begin
  begin update public.user_notification_preferences set se_reminder_minutes=7; raise exception 'accepted 7 minutes';
  exception when check_violation then null; end;
end $$;

-- The bell-only event: whatever the account chose, exactly as before.
do $$ declare c record; w text:=(select string_agg(l,E'\n') from unnest(string_to_array((select v from before),E'\n')) l where l like 'world%'); begin
  for c in select s,r,m from (values(true),(false),(null)) a(s),(values(true),(false),(null)) b(r),(values(0),(5),(10),(30),(null)) d(m) loop
    update public.user_notification_preferences set se_start=c.s,se_result=c.r,se_reminder_minutes=c.m;
    perform check_equal('bell only, account '||coalesce(c.s::text,'-')||' '||coalesce(c.r::text,'-')||' '||coalesce(c.m::text,'-'),
      (select string_agg(l,E'\n') from unnest(string_to_array(everything(),E'\n')) l where l like 'world%'),w);
  end loop;
end $$;

-- The job that looks ahead finds a round five minutes before it starts, and the account's 5 minutes get it.
update public.user_notification_preferences set se_start=null,se_result=null,se_reminder_minutes=5 where user_id=(select id from people where name='a');
insert into public.tours values('t','ev');insert into public.rounds values('r5','t','Round 1',now()+interval '5 minutes');
select public.queue_round_heads_up_notifications();
select check_equal('queued and wanted',(select string_agg(o.dedupe_key||'>'||stars(o.group_broadcast_id,'reminder',null,(o.payload->>'lead_minutes')::integer),' ') from public.notification_outbox o),'round_heads_up:r5:5>a');

\ir ../rollbacks/20261229170000_starred_event_defaults_rollback.sql
select check_equal('the rollback leaves both functions as they were',(select string_agg(pg_get_functiondef(fn::regprocedure),'' order by fn) from definitions),(select string_agg(def,'' order by fn) from definitions));
select check_equal('and everybody',everything(),(select v from before));
\ir ../migrations/20261229170000_starred_event_defaults.sql
select check_equal('applied again',everything(),(select v from before));
\echo starred_event_defaults: ok
