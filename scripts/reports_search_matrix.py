#!/usr/bin/env python3
"""Trello #1535 Reports search verification matrix (read-only on prod).

Compares the full paged result of public.search_report_games (at p_limit 30
and 7), its count_report_games, and the ordered id list against an independent
ground-truth query written by hand over public.games / tours /
group_broadcasts. Ground truth never reads public.report_search or
report_search_row; it builds its own temp table from games and the two PGN
predicates.

Run (read-only; temp tables only, rolled back):
    python3 scripts/reports_search_matrix.py
    python3 scripts/reports_search_matrix.py --legacy-ids-file /tmp/legacy.json
    python3 scripts/reports_search_matrix.py --group singles --batch-size 8

It uses `supabase db query --linked` (Supabase CLI, production project linked
by supabase/.temp/project-ref). Every batch runs in a REPEATABLE READ
transaction with a 100 s statement timeout so a Management API timeout never
leaves a query running; a batch that times out is split in half and retried.
"""

from __future__ import annotations

import argparse
import json
import os
import random
import subprocess
import sys
import tempfile
import time
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]
LEGACY_CHUNKS = [
    ("(0,1)", "(60000,0)"),
    ("(60000,1)", "(120000,0)"),
    ("(120000,1)", "(180000,0)"),
    ("(180000,1)", None),
]

# ------------------------------------------------------------------ SQL helpers


def run_sql(sql: str, timeout: int = 140) -> list[dict]:
    """Run one read-only SQL script through `supabase db query --linked`."""
    fd, path = tempfile.mkstemp(suffix=".sql", prefix="reports_matrix_")
    os.close(fd)
    try:
        Path(path).write_text(sql)
        proc = subprocess.run(
            ["supabase", "db", "query", "--linked", "-f", path],
            cwd=ROOT,
            capture_output=True,
            text=True,
            timeout=timeout,
        )
    finally:
        try:
            os.unlink(path)
        except OSError:
            pass
    if proc.returncode != 0:
        raise RuntimeError((proc.stderr or proc.stdout)[-3000:])
    out = proc.stdout
    start = out.find("{")
    if start < 0:
        raise RuntimeError(f"no JSON in CLI output: {out[-1000:]}")
    return json.loads(out[start:]).get("rows", [])


def sql_str(value: str) -> str:
    return "'" + str(value).replace("'", "''") + "'"


def sql_text_array(values) -> str:
    if not values:
        return "ARRAY[]::text[]"
    return "ARRAY[" + ",".join(sql_str(v) for v in values) + "]::text[]"


# ------------------------------------------------------------- ground truth


def truth_sql(legacy_ids: list[str], mode: str = "full") -> str:
    legacy = sql_text_array(legacy_ids)
    ids_sql = f"""
create temp table truth_ids as
select g.id
from public.games g
where g.status in ('1-0','0-1','1/2-1/2')
  and g.tour_id is not null
  and g.pgn like '%[\\%eval %'
  and (g.pgn like '%$24%' or g.pgn ilike '%chessever_annotation%')
  and not g.is_mirror
union
select g.id
from public.games g
where g.id = any({legacy})
  and g.status in ('½-½','1/2')
  and g.tour_id is not null
  and g.pgn like '%[\\%eval %'
  and (g.pgn like '%$24%' or g.pgn ilike '%chessever_annotation%')
  and not g.is_mirror;
"""
    result_expr = "case g.status when '1-0' then 'white' when '0-1' then 'black' else 'draw' end"
    day_expr = (
        "coalesce("
        "case when isfinite(g.last_move_time) then (g.last_move_time at time zone 'UTC')::date end, "
        "case when isfinite(g.game_day) then g.game_day end, "
        "case when isfinite(g.date_start) then g.date_start end, "
        "date '1970-01-01')"
    )
    player_nulls = (
        "null::text as white_fide, null::text as black_fide, "
        "null::text as white_fed, null::text as black_fed, "
        "null::text as white_title, null::text as black_title, "
        "null::integer as white_rating, null::integer as black_rating, "
        "1800::integer as avg_rating, null::integer as max_rating"
    )
    player_fields = """
  case when jsonb_typeof(j.w->'name') = 'string' then j.w->>'name' end as white_name,
  case when jsonb_typeof(j.bl->'name') = 'string' then j.bl->>'name' end as black_name,
  case
    when jsonb_typeof(j.w->'fideId') = 'number'
     and abs((j.w->>'fideId')::numeric) < 1e15
    then trunc((j.w->>'fideId')::numeric)::bigint::text
    when jsonb_typeof(j.w->'fideId') = 'string'
    then substring(btrim(j.w->>'fideId'), '^([0-9]{1,15})$')
  end as white_fide,
  case
    when jsonb_typeof(j.bl->'fideId') = 'number'
     and abs((j.bl->>'fideId')::numeric) < 1e15
    then trunc((j.bl->>'fideId')::numeric)::bigint::text
    when jsonb_typeof(j.bl->'fideId') = 'string'
    then substring(btrim(j.bl->>'fideId'), '^([0-9]{1,15})$')
  end as black_fide,
  upper(btrim(case when jsonb_typeof(j.w->'fed') = 'string' then j.w->>'fed' end)) as white_fed,
  upper(btrim(case when jsonb_typeof(j.bl->'fed') = 'string' then j.bl->>'fed' end)) as black_fed,
  upper(btrim(case when jsonb_typeof(j.w->'title') = 'string' then j.w->>'title' end)) as white_title,
  upper(btrim(case when jsonb_typeof(j.bl->'title') = 'string' then j.bl->>'title' end)) as black_title,
  case when jsonb_typeof(j.w->'rating') = 'number'
            and (j.w->>'rating')::numeric >= 1
            and (j.w->>'rating')::numeric < 1000000000
       then trunc((j.w->>'rating')::numeric)::integer end as white_rating,
  case when jsonb_typeof(j.bl->'rating') = 'number'
            and (j.bl->>'rating')::numeric >= 1
            and (j.bl->>'rating')::numeric < 1000000000
       then trunc((j.bl->>'rating')::numeric)::integer end as black_rating,
  case when jsonb_typeof(j.w->'team') = 'string' then j.w->>'team' end as white_team,
  case when jsonb_typeof(j.bl->'team') = 'string' then j.bl->>'team' end as black_team
"""
    pgn_fields = """
  f.pgn, f.cls, f.raw_eco, f.raw_opening, f.game_name,
  case when f.raw_eco is null or upper(btrim(f.raw_eco)) in ('?', 'UNKNOWN')
       then null else btrim(f.raw_eco) end as eco1,
  case when upper(coalesce(btrim(substring(f.pgn from '\\[ECO\\s+"([^"]+)"\\]')), ''))
            in ('?', 'UNKNOWN')
       then null else btrim(substring(f.pgn from '\\[ECO\\s+"([^"]+)"\\]')) end as eco_pgn,
  case when f.raw_opening is null or upper(btrim(f.raw_opening)) in ('?', 'UNKNOWN')
       then null else btrim(f.raw_opening) end as opening1,
  case when upper(coalesce(btrim(substring(f.pgn from '\\[Opening\\s+"([^"]+)"\\]')), ''))
            in ('?', 'UNKNOWN')
       then null else btrim(substring(f.pgn from '\\[Opening\\s+"([^"]+)"\\]')) end as opening_pgn
"""
    if mode == "minimal":
        return ids_sql + f"""
create temp table truth as
select
  g.id collate "C" as id, g.last_move_time, {result_expr} as result,
  {day_expr} as day, g.tour_id,
  {player_nulls},
  'unknown'::text as time_control, null::text as eco,
  '{{}}'::text[] as bound_tags, ''::text as search_text
from truth_ids join public.games g on g.id = truth_ids.id;
analyze truth;
"""
    if mode == "players":
        return ids_sql + f"""
create temp table truth as
select
  g.id collate "C" as id, g.last_move_time, {result_expr} as result,
  {day_expr} as day, g.tour_id,
  p.white_fide, p.black_fide, p.white_fed, p.black_fed,
  p.white_title, p.black_title, p.white_rating, p.black_rating,
  round((coalesce(p.white_rating, 1800)::numeric
         + coalesce(p.black_rating, 1800)) / 2)::integer as avg_rating,
  greatest(p.white_rating, p.black_rating) as max_rating,
  'unknown'::text as time_control, null::text as eco,
  '{{}}'::text[] as bound_tags, ''::text as search_text
from truth_ids
join public.games g on g.id = truth_ids.id
cross join lateral (
  select
    case when jsonb_typeof(g.players) = 'array'
              and jsonb_typeof(g.players->0) = 'object'
         then g.players->0 end as w,
    case when jsonb_typeof(g.players) = 'array'
              and jsonb_typeof(g.players->1) = 'object'
         then g.players->1 end as bl
) j
cross join lateral (select {player_fields}) p;
analyze truth;
"""
    if mode == "time":
        return ids_sql + f"""
create temp table truth as
select
  g.id collate "C" as id, g.last_move_time, {result_expr} as result,
  {day_expr} as day, g.tour_id,
  {player_nulls},
  case lower(btrim(coalesce(gb.time_control, '')))
    when 'standard' then 'standard'
    when 'classical' then 'standard'
    when 'rapid' then 'rapid'
    when 'blitz' then 'blitz'
    when 'bullet' then 'blitz'
    else 'unknown'
  end as time_control,
  null::text as eco, '{{}}'::text[] as bound_tags, ''::text as search_text
from truth_ids
join public.games g on g.id = truth_ids.id
left join public.tours t on t.id = g.tour_id
left join public.group_broadcasts gb on gb.id = t.group_broadcast_id;
analyze truth;
"""
    if mode == "eco":
        return ids_sql + f"""
create temp table truth as
select
  g.id collate "C" as id, g.last_move_time, {result_expr} as result,
  {day_expr} as day, g.tour_id,
  {player_nulls},
  'unknown'::text as time_control,
  case when upper(coalesce(e.eco1, e.eco_pgn, '')) ~ '^[A-E][0-9]{{2}}$'
       then upper(coalesce(e.eco1, e.eco_pgn)) end as eco,
  case
    when jsonb_typeof(g.report_game_classification) = 'object'
     and jsonb_typeof(g.report_game_classification->'tags') = 'array'
     and g.report_game_classification->>'result' = g.status
     and g.report_game_classification->>'pgnHash' = md5(g.pgn)
    then coalesce(array(
      select t.tag
      from jsonb_array_elements_text(g.report_game_classification->'tags') as t(tag)
      where t.tag ~ '^[a-z_]{{1,40}}$'), '{{}}')
    else '{{}}'::text[]
  end as bound_tags,
  ''::text as search_text
from truth_ids
join public.games g on g.id = truth_ids.id
cross join lateral (
  select
    case when g.eco is null or upper(btrim(g.eco)) in ('?', 'UNKNOWN')
         then null else btrim(g.eco) end as eco1,
    case when upper(coalesce(btrim(substring(g.pgn from '\\[ECO\\s+"([^"]+)"\\]')), ''))
              in ('?', 'UNKNOWN')
         then null else btrim(substring(g.pgn from '\\[ECO\\s+"([^"]+)"\\]')) end as eco_pgn
) e;
analyze truth;
"""
    # Full mode: every column, folded search text and bound tags.
    return ids_sql + f"""
create temp table truth_fields as
select
  g.id, g.last_move_time, g.status, g.pgn,
  g.report_game_classification as cls, g.eco as raw_eco,
  g.opening_name as raw_opening, g.name as game_name,
  g.tour_id, g.game_day, g.date_start,
  t.name as tour_name, gb.name as event_name, gb.time_control as event_tc,
  p.white_name, p.black_name, p.white_fide, p.black_fide,
  p.white_fed, p.black_fed, p.white_title, p.black_title,
  p.white_rating, p.black_rating, p.white_team, p.black_team
from truth_ids
join public.games g on g.id = truth_ids.id
left join public.tours t on t.id = g.tour_id
left join public.group_broadcasts gb on gb.id = t.group_broadcast_id
cross join lateral (
  select
    case when jsonb_typeof(g.players) = 'array'
              and jsonb_typeof(g.players->0) = 'object'
         then g.players->0 end as w,
    case when jsonb_typeof(g.players) = 'array'
              and jsonb_typeof(g.players->1) = 'object'
         then g.players->1 end as bl
) j
cross join lateral (select {player_fields}) p;

create temp table truth_derived as
select
  e.id, e.last_move_time, e.status, e.white_fide, e.black_fide,
  e.white_fed, e.black_fed, e.white_title, e.black_title,
  e.white_rating, e.black_rating,
  round((coalesce(e.white_rating, 1800)::numeric
         + coalesce(e.black_rating, 1800)) / 2)::integer as avg_rating,
  greatest(e.white_rating, e.black_rating) as max_rating,
  case e.status when '1-0' then 'white' when '0-1' then 'black' else 'draw' end as result,
  case
    when upper(coalesce(e.eco1, e.eco_pgn, '')) ~ '^[A-E][0-9]{{2}}$'
    then upper(coalesce(e.eco1, e.eco_pgn))
  end as eco,
  coalesce(e.opening1, e.opening_pgn) as opening,
  case lower(btrim(coalesce(e.event_tc, '')))
    when 'standard' then 'standard'
    when 'classical' then 'standard'
    when 'rapid' then 'rapid'
    when 'blitz' then 'blitz'
    when 'bullet' then 'blitz'
    else 'unknown'
  end as time_control,
  coalesce(
    case when isfinite(e.last_move_time) then (e.last_move_time at time zone 'UTC')::date end,
    case when isfinite(e.game_day) then e.game_day end,
    case when isfinite(e.date_start) then e.date_start end,
    date '1970-01-01') as day,
  case
    when jsonb_typeof(e.cls) = 'object'
     and jsonb_typeof(e.cls->'tags') = 'array'
     and e.cls->>'result' = e.status
     and e.cls->>'pgnHash' = md5(e.pgn)
    then coalesce(array(
      select t.tag
      from jsonb_array_elements_text(e.cls->'tags') as t(tag)
      where t.tag ~ '^[a-z_]{{1,40}}$'), '{{}}')
    else '{{}}'::text[]
  end as bound_tags,
  e.tour_id,
  concat_ws(' ',
    e.white_name, e.black_name, e.game_name,
    coalesce(e.opening1, e.opening_pgn), coalesce(e.eco1, e.eco_pgn),
    e.white_team, e.black_team,
    e.white_title, e.black_title, e.white_fed, e.black_fed,
    e.white_fide, e.black_fide,
    e.tour_name, nullif(e.event_name, e.tour_name)) as search_raw
from (
  select
    f.*,
    case when f.raw_eco is null or upper(btrim(f.raw_eco)) in ('?', 'UNKNOWN')
         then null else btrim(f.raw_eco) end as eco1,
    case when upper(coalesce(btrim(substring(f.pgn from '\\[ECO\\s+"([^"]+)"\\]')), ''))
              in ('?', 'UNKNOWN')
         then null else btrim(substring(f.pgn from '\\[ECO\\s+"([^"]+)"\\]')) end as eco_pgn,
    case when f.raw_opening is null or upper(btrim(f.raw_opening)) in ('?', 'UNKNOWN')
         then null else btrim(f.raw_opening) end as opening1,
    case when upper(coalesce(btrim(substring(f.pgn from '\\[Opening\\s+"([^"]+)"\\]')), ''))
              in ('?', 'UNKNOWN')
         then null else btrim(substring(f.pgn from '\\[Opening\\s+"([^"]+)"\\]')) end as opening_pgn
  from truth_fields f
) e;

create temp table truth as
select
  t.id collate "C" as id,
  t.last_move_time, t.result, t.day, t.white_fide, t.black_fide,
  t.white_fed, t.black_fed, t.white_title, t.black_title,
  t.white_rating, t.black_rating, t.avg_rating, t.max_rating,
  t.eco collate "C" as eco, t.time_control, t.tour_id, t.bound_tags,
  case when t.fold_de = t.fold_plain then t.fold_plain
       else t.fold_plain || ' ' || t.fold_de end as search_text
from (
  select d.*,
    coalesce(public.report_search_fold(d.search_raw), '') as fold_plain,
    coalesce(public.report_search_fold_de(d.search_raw), '') as fold_de
  from truth_derived d
) t;
analyze truth;
"""

def walk_sql() -> str:
    return """
create function pg_temp.walk(
  p_limit_in integer,
  p_query text default null,
  p_types text[] default null,
  p_fide_id bigint default null,
  p_color text default null,
  p_results text[] default null,
  p_player_results text[] default null,
  p_time_controls text[] default null,
  p_eco text[] default null,
  p_rating_min integer default null,
  p_rating_max integer default null,
  p_rating_basis text default null,
  p_feds text[] default null,
  p_titles text[] default null,
  p_tour_ids text[] default null,
  p_date_from date default null,
  p_date_to date default null
) returns text[] language plpgsql as $$
declare
  acc text[] := '{}';
  v_time timestamptz;
  v_id text;
  r record;
  n integer;
begin
  loop
    n := 0;
    for r in
      select g.id, g.last_move_time
      from public.search_report_games(
        $2, $3, $4, $5, $6, $7, $8, $9, $10, $11, $12, $13, $14, $15, $16, $17,
        v_time, v_id, p_limit_in) g
    loop
      acc := acc || r.id;
      v_time := r.last_move_time;
      v_id := r.id;
      n := n + 1;
    end loop;
    exit when n < p_limit_in;
  end loop;
  return acc;
end;
$$;
"""


# ------------------------------------------------------------- case builders


def eco_token_ranges(tokens: list[str]):
    lo: list[str] = []
    hi: list[str] = []
    unknown = False
    for raw in tokens:
        token = "".join(raw.split()).upper()
        if token == "?":
            unknown = True
            continue
        parts = token.split("-")
        a = parts[0]
        b = parts[1] if len(parts) > 1 else a
        lo.append(a.ljust(3, "0"))
        hi.append(b.ljust(3, "9"))
    return lo, hi, unknown


def case_params(spec: dict) -> dict:
    params: dict = {}
    if spec.get("query"):
        params["p_query"] = spec["query"]
    if spec.get("types"):
        params["p_types"] = list(spec["types"])
    if spec.get("fide_id") is not None:
        params["p_fide_id"] = spec["fide_id"]
        if spec.get("color"):
            params["p_color"] = spec["color"]
        if spec.get("player_results"):
            params["p_player_results"] = list(spec["player_results"])
    if spec.get("results"):
        params["p_results"] = list(spec["results"])
    if spec.get("time_controls"):
        params["p_time_controls"] = list(spec["time_controls"])
    if spec.get("eco"):
        params["p_eco"] = list(spec["eco"])
    if spec.get("rating_min") is not None:
        params["p_rating_min"] = spec["rating_min"]
    if spec.get("rating_max") is not None:
        params["p_rating_max"] = spec["rating_max"]
    if spec.get("rating_basis"):
        params["p_rating_basis"] = spec["rating_basis"]
    if spec.get("feds"):
        params["p_feds"] = list(spec["feds"])
    if spec.get("titles"):
        params["p_titles"] = list(spec["titles"])
    if spec.get("tour_ids"):
        params["p_tour_ids"] = list(spec["tour_ids"])
    if spec.get("date_from"):
        params["p_date_from"] = spec["date_from"]
    if spec.get("date_to"):
        params["p_date_to"] = spec["date_to"]
    return params


def case_pred(spec: dict, tokens_map: dict[str, list[tuple[str, str]]]) -> str:
    preds: list[str] = []
    if spec.get("query"):
        tokens = tokens_map[spec["query"]]
        if tokens:
            parts = []
            for plain, german in tokens:
                if plain == german:
                    parts.append(f"truth.search_text LIKE {sql_str('%' + plain + '%')}")
                else:
                    parts.append(
                        f"(truth.search_text LIKE {sql_str('%' + plain + '%')}"
                        f" OR truth.search_text LIKE {sql_str('%' + german + '%')})"
                    )
            preds.append("(" + " AND ".join(parts) + ")")
    if spec.get("types"):
        preds.append(
            f"truth.bound_tags && {sql_text_array(list(spec['types']))}"
        )
    if spec.get("fide_id") is not None:
        fide = sql_str(str(int(spec["fide_id"])))
        color = spec.get("color")
        player_results = spec.get("player_results")
        if player_results:
            res_arr = sql_text_array(list(player_results))
            branches = []
            if color != "black":
                branches.append(
                    f"(truth.white_fide = {fide} AND "
                    f"(CASE truth.result WHEN 'white' THEN 'win' WHEN 'black' THEN 'loss' "
                    f"ELSE 'draw' END) = ANY({res_arr}))"
                )
            if color != "white":
                branches.append(
                    f"(truth.black_fide = {fide} AND "
                    f"(CASE truth.result WHEN 'black' THEN 'win' WHEN 'white' THEN 'loss' "
                    f"ELSE 'draw' END) = ANY({res_arr}))"
                )
            preds.append("(" + " OR ".join(branches) + ")")
        elif color == "white":
            preds.append(f"truth.white_fide = {fide}")
        elif color == "black":
            preds.append(f"truth.black_fide = {fide}")
        else:
            preds.append(
                f"(truth.white_fide = {fide} OR truth.black_fide = {fide})"
            )
    if spec.get("results"):
        preds.append(
            f"truth.result = ANY({sql_text_array(list(spec['results']))})"
        )
    if spec.get("time_controls"):
        preds.append(
            f"truth.time_control = ANY({sql_text_array(list(spec['time_controls']))})"
        )
    if spec.get("eco"):
        lo, hi, unknown = eco_token_ranges(list(spec["eco"]))
        branches = []
        if unknown:
            branches.append("truth.eco IS NULL")
        if lo:
            branches.append(
                "EXISTS (SELECT 1 FROM unnest("
                + sql_text_array(lo)
                + ", "
                + sql_text_array(hi)
                + ") e(lo, hi) WHERE truth.eco >= e.lo COLLATE \"C\""
                " AND truth.eco <= e.hi COLLATE \"C\")"
            )
        preds.append("(" + " OR ".join(branches) + ")")
    basis = spec.get("rating_basis") or "average"
    if spec.get("rating_min") is not None:
        col = "avg_rating" if basis == "average" else "max_rating"
        preds.append(f"truth.{col} >= {int(spec['rating_min'])}")
    if spec.get("rating_max") is not None:
        col = "avg_rating" if basis == "average" else "max_rating"
        preds.append(f"truth.{col} <= {int(spec['rating_max'])}")
    if spec.get("feds"):
        arr = sql_text_array(list(spec["feds"]))
        preds.append(f"(truth.white_fed = ANY({arr}) OR truth.black_fed = ANY({arr}))")
    if spec.get("titles"):
        arr = sql_text_array(list(spec["titles"]))
        preds.append(
            f"(truth.white_title = ANY({arr}) OR truth.black_title = ANY({arr}))"
        )
    if spec.get("tour_ids"):
        preds.append(
            f"truth.tour_id = ANY({sql_text_array(list(spec['tour_ids']))})"
        )
    if spec.get("date_from"):
        preds.append(f"truth.day >= {sql_str(spec['date_from'])}::date")
    if spec.get("date_to"):
        preds.append(f"truth.day <= {sql_str(spec['date_to'])}::date")
    return " AND ".join(preds) if preds else "true"


def named_args(params: dict, limit_expr: str | None = None) -> str:
    args = []
    if limit_expr is not None:
        args.append(f"p_limit_in := {limit_expr}")
    for key in [
        "p_query",
        "p_types",
        "p_fide_id",
        "p_color",
        "p_results",
        "p_player_results",
        "p_time_controls",
        "p_eco",
        "p_rating_min",
        "p_rating_max",
        "p_rating_basis",
        "p_feds",
        "p_titles",
        "p_tour_ids",
        "p_date_from",
        "p_date_to",
    ]:
        if key not in params:
            continue
        val = params[key]
        if isinstance(val, list):
            args.append(f"{key} := {sql_text_array(val)}")
        elif key in ("p_date_from", "p_date_to"):
            args.append(f"{key} := {sql_str(val)}::date")
        elif isinstance(val, int):
            args.append(f"{key} := {val}")
        else:
            args.append(f"{key} := {sql_str(val)}::text")
    return ", ".join(args)


# -------------------------------------------------------------------- matrix

DIMENSIONS = [
    "T",
    "P",
    "C",
    "PR",
    "R",
    "TC",
    "E",
    "RA",
    "F",
    "TI",
    "EV",
    "D",
]

REP = {
    "T": {"types": ["missed_chance"]},
    "P": {"fide_id": 1503014},
    "C": {"fide_id": 1503014, "color": "white"},
    "PR": {"fide_id": 1503014, "player_results": ["win"]},
    "R": {"results": ["draw"]},
    "TC": {"time_controls": ["rapid"]},
    "E": {"eco": ["B9"]},
    "RA": {"rating_min": 2400, "rating_max": 2600},
    "F": {"feds": ["NOR"]},
    "TI": {"titles": ["IM"]},
    "EV": {"tour_ids": ["nKADDSF2"]},
    "D": {"date_from": "2026-10-28", "date_to": "2026-10-28"},
}

COMMON_Q = "carlsen"
RARE_Q = "kessler"


def build_cases() -> list[dict]:
    cases: list[dict] = []

    def add(name, group, **spec):
        cases.append({"name": name, "group": group, "spec": spec})

    # 1. Singles.
    q_values = [
        ("one_word", "carlsen"),
        ("two_words", "magnus carlsen"),
        ("reversed", "carlsen magnus"),
        ("kessler", "kessler"),
        ("kessler_eszett", "Keßler"),
        ("muller", "muller"),
        ("mueller", "Mueller"),
        ("Muller_umlaut", "Müller"),
        ("hellebo", "hellebo"),
        ("bard", "bard"),
        ("turkiye", "turkiye"),
        ("cyrillic_final", "финал"),
        ("cyrillic_shahmat", "шахмат"),
        ("event_word", "olympiad"),
        ("opening", "najdorf"),
        ("eco", "B90"),
        ("title_player", "gm carlsen"),
        ("fide_id", "1503014"),
        ("one_letter", "q"),
        ("no_match", "zzqqxx"),
        ("player_opening", "carlsen sicilian"),
        ("multi_spelling_player", "harikrishnan"),
    ]
    for suffix, q in q_values:
        add(f"Q:{suffix}", "singles", query=q)

    for t in [
        "missed_chance",
        "brilliant",
        "upside_down",
        "comeback",
        "one_blunder",
        "great_escape",
        "domination",
        "squeeze",
        "miniature",
        "marathon",
    ]:
        add(f"T:{t}", "singles", types=[t])
    add("T:two", "singles", types=["missed_chance", "comeback"])

    add("P:multi_spelling", "singles", fide_id=5081483)
    add("P:carlsen", "singles", fide_id=1503014)
    add("C:white", "singles", fide_id=1503014, color="white")
    add("C:black", "singles", fide_id=1503014, color="black")
    for name, vals in [
        ("win", ["win"]),
        ("draw", ["draw"]),
        ("loss", ["loss"]),
        ("win_draw", ["win", "draw"]),
        ("all", ["win", "draw", "loss"]),
    ]:
        add(f"PR:{name}", "singles", fide_id=1503014, player_results=vals)
    add(
        "PR:black_win_draw",
        "singles",
        fide_id=1503014,
        color="black",
        player_results=["win", "draw"],
    )
    for name, vals in [
        ("white", ["white"]),
        ("black", ["black"]),
        ("draw", ["draw"]),
        ("white_black", ["white", "black"]),
    ]:
        add(f"R:{name}", "singles", results=vals)
    for name, vals in [
        ("standard", ["standard"]),
        ("rapid", ["rapid"]),
        ("blitz", ["blitz"]),
        ("unknown", ["unknown"]),
        ("rapid_unknown", ["rapid", "unknown"]),
    ]:
        add(f"TC:{name}", "singles", time_controls=vals)
    for name, vals in [
        ("code", ["B90"]),
        ("family", ["B9"]),
        ("letter", ["B"]),
        ("range", ["B20-B99"]),
        ("unknown", ["?"]),
        ("range_unknown", ["E6", "?"]),
        ("range2", ["A1-A3"]),
    ]:
        add(f"E:{name}", "singles", eco=vals)
    for name, kw in [
        ("min", dict(rating_min=2700)),
        ("max", dict(rating_max=2200)),
        ("both", dict(rating_min=2600, rating_max=2700)),
        ("max_basis_min", dict(rating_min=2700, rating_basis="max")),
        ("max_basis_max", dict(rating_max=2200, rating_basis="max")),
        (
            "max_basis_both",
            dict(rating_min=2600, rating_max=2700, rating_basis="max"),
        ),
        ("avg_unrated_max", dict(rating_max=1800)),
        ("max_unrated_max", dict(rating_max=1800, rating_basis="max")),
    ]:
        add(f"RA:{name}", "singles", **kw)
    add("F:IND", "singles", feds=["IND"])
    add("F:USA_GER", "singles", feds=["USA", "GER"])
    add("TI:WGM", "singles", titles=["WGM"])
    add("TI:WGM_WFM", "singles", titles=["WGM", "WFM"])
    add("EV:top", "singles", tour_ids=["nKADDSF2"])
    add("EV:small_pair", "singles", tour_ids=["0BFby7p5", "0bjBC9YN"])
    add("EV:mirror_tour", "singles", tour_ids=["wLrwkC0C"])
    add("D:one_day", "singles", date_from="2026-10-28", date_to="2026-10-28")
    add("D:week", "singles", date_from="2026-10-01", date_to="2026-10-07")
    add("D:undated_day", "singles", date_from="2026-12-11", date_to="2026-12-11")
    add("D:tie_day", "singles", date_from="2026-09-01", date_to="2026-09-01")

    # 2. Pairs: every pair of dimensions, without Q, with a common word and
    # with a rare word.
    for i, a in enumerate(DIMENSIONS):
        for b in DIMENSIONS[i + 1 :]:
            base = {}
            base.update(REP[a])
            base.update(REP[b])
            add(f"pair:{a}+{b}", "pairs", **base)
            add(f"pair:{a}+{b}+Qcommon", "pairs", **base, query=COMMON_Q)
            add(f"pair:{a}+{b}+Qrare", "pairs", **base, query=RARE_Q)

    # 3. Higher orders: mandatory cases and a seeded sample of 3-6 dims.
    add(
        "order:name_type_date",
        "orders",
        query="carlsen",
        types=["missed_chance"],
        date_from="2026-10-01",
        date_to="2026-10-31",
    )
    add(
        "order:player_color_result_eco",
        "orders",
        fide_id=1503014,
        color="black",
        results=["draw"],
        eco=["B9"],
    )
    add(
        "order:rating_fed_title_tc",
        "orders",
        rating_min=2400,
        rating_max=2600,
        feds=["IND"],
        titles=["GM"],
        time_controls=["rapid"],
    )
    rng = random.Random(1535)
    for index in range(20):
        size = rng.randint(3, 6)
        dims = rng.sample(DIMENSIONS, size)
        if ("C" in dims or "PR" in dims) and "P" not in dims:
            dims.append("P")
        spec = {}
        for dim in dims:
            spec.update(REP[dim])
        add(f"order:sample_{index}", "orders", **spec)
        add(f"order:sample_{index}_Qcommon", "orders", **spec, query=COMMON_Q)
        if index % 2 == 0:
            add(f"order:sample_{index}_Qrare", "orders", **spec, query=RARE_Q)

    # 4. Edge cases.
    add(
        "edge:tie_day_limit7",
        "edges",
        date_from="2026-09-01",
        date_to="2026-09-01",
    )
    add(
        "edge:undated_day",
        "edges",
        date_from="2026-12-11",
        date_to="2026-12-11",
    )
    add(
        "edge:mirror_tour_day",
        "edges",
        tour_ids=["wLrwkC0C"],
        date_from="2026-11-12",
        date_to="2026-11-12",
    )
    add(
        "edge:stale_classification_all",
        "edges",
        query="sargsyan",
    )
    add(
        "edge:stale_classification_type",
        "edges",
        query="sargsyan",
        types=["comeback"],
    )
    add(
        "edge:null_eco_rating",
        "edges",
        eco=["?"],
        rating_max=1800,
    )
    add(
        "edge:accents_kessler_type",
        "edges",
        query="Keßler",
        types=["comeback"],
    )
    add(
        "edge:cyrillic_event",
        "edges",
        query="финал",
        date_from="2026-10-01",
        date_to="2026-12-31",
    )
    add(
        "edge:fide_multi_spelling_search",
        "edges",
        query="harikrishnan",
        fide_id=5081483,
    )
    add(
        "edge:lastname_firstname",
        "edges",
        query="carlsen magnus",
        results=["draw"],
    )
    add(
        "edge:firstname_lastname",
        "edges",
        query="magnus carlsen",
        results=["draw"],
    )
    return cases


# ---------------------------------------------------------------------- run


def fetch_legacy_ids() -> list[str]:
    ids: list[str] = []
    for lo, hi in LEGACY_CHUNKS:
        cond = f"g.ctid >= '{lo}'::tid"
        if hi:
            cond += f" and g.ctid < '{hi}'::tid"
        rows = run_sql(
            f"""
select g.id from public.games g
where g.status in ('½-½','1/2')
  and {cond}
  and not g.is_mirror
  and g.tour_id is not null
  and g.pgn like '%[\\%eval %'
  and (g.pgn like '%$24%' or g.pgn ilike '%chessever_annotation%')
order by g.id;
"""
        )
        ids.extend(r["id"] for r in rows)
    return sorted(set(ids))


def fetch_folds(queries: list[str]) -> dict[str, list[tuple[str, str]]]:
    rows = run_sql(
        f"""
select q.query as q, coalesce(public.report_search_fold(q.query), '') as p,
       coalesce(public.report_search_fold_de(q.query), '') as d
from unnest({sql_text_array(sorted(set(queries)))}) as q(query);
"""
    )
    out: dict[str, list[tuple[str, str]]] = {}
    for row in rows:
        q = row["q"]
        plain = row["p"].split(" ") if row["p"] else []
        german = row["d"].split(" ") if row["d"] else []
        if len(plain) != len(german):
            german = plain
        pairs = {(a, b) for a, b in zip(plain, german) if a != ""}
        out[q] = sorted(pairs)
    return out


def case_sql(name: str, spec: dict, pred: str) -> str:
    params = case_params(spec)
    args30 = named_args(params, "30")
    args7 = named_args(params, "7")
    args_count = named_args(params)
    return f"""
insert into pg_temp.case_truth(name, ids)
select {sql_str(name)},
       coalesce(array_agg(id order by last_move_time desc nulls last, id collate "C"), '{{}}')
from pg_temp.truth
where {pred};

insert into pg_temp.case_results
with w30 as materialized (
  select pg_temp.walk({args30}) as ids
),
w7 as materialized (
  select pg_temp.walk({args7}) as ids
)
select
  {sql_str(name)},
  {sql_str(spec.get("group", ""))},
  cardinality(t.ids),
  cardinality(w30.ids),
  cardinality(w7.ids),
  w30.ids = t.ids,
  w7.ids = t.ids,
  public.count_report_games({args_count}) = cardinality(t.ids),
  cardinality(w30.ids) = (select count(distinct x) from unnest(w30.ids) x),
  cardinality(w7.ids) = (select count(distinct x) from unnest(w7.ids) x),
  (select count(*) from unnest(t.ids) x where not (x = any(w30.ids)))::int,
  (select count(*) from unnest(w30.ids) x where not (x = any(t.ids)))::int,
  (select count(*) from unnest(t.ids) x where not (x = any(w7.ids)))::int,
  (select count(*) from unnest(w7.ids) x where not (x = any(t.ids)))::int,
  (select array_agg(x) from (
     select x from unnest(t.ids) x where not (x = any(w30.ids)) limit 20
   ) m),
  (select array_agg(x) from (
     select x from unnest(w30.ids) x where not (x = any(t.ids)) limit 20
   ) e),
  public.count_report_games({args_count})
from pg_temp.case_truth t
cross join w30
cross join w7
where t.name = {sql_str(name)};
"""


def batch_mode(batch: list[dict]) -> str:
    needs: set[str] = set()
    for case in batch:
        spec = case['spec']
        if spec.get('query'):
            needs.add('query')
        if spec.get('types'):
            needs.add('types')
        if spec.get('eco'):
            needs.add('eco')
        if (
            spec.get('fide_id') is not None
            or spec.get('rating_min') is not None
            or spec.get('rating_max') is not None
            or spec.get('feds')
            or spec.get('titles')
        ):
            needs.add('players')
        if spec.get('time_controls'):
            needs.add('time')
    if 'query' in needs:
        return 'full'
    has_players = 'players' in needs
    has_time = 'time' in needs
    has_pgn = bool({'types', 'eco'} & needs)
    if sum([has_players, has_time, has_pgn]) >= 2:
        return 'full'
    if has_players:
        return 'players'
    if has_time:
        return 'time'
    if has_pgn:
        return 'eco'
    return 'minimal'


def batch_sql(batch: list[dict], legacy_ids: list[str], tokens: dict) -> str:
    mode = batch_mode(batch)
    statements = [
        "begin isolation level repeatable read;",
        "set local statement_timeout = '105s';",
        truth_sql(legacy_ids, mode),
        walk_sql(),
        """
create temp table case_truth (name text primary key, ids text[] not null);
create temp table case_results (
  name text primary key,
  grp text,
  n_truth int,
  n_rpc30 int,
  n_rpc7 int,
  ok30 bool,
  ok7 bool,
  ok_count bool,
  no_dupes30 bool,
  no_dupes7 bool,
  missing30 int,
  extra30 int,
  missing7 int,
  extra7 int,
  missing_ids text[],
  extra_ids text[],
  count_rpc bigint
);
""",
    ]
    for case in batch:
        pred = case_pred(case["spec"], tokens)
        statements.append(case_sql(case["name"], case["spec"], pred))
    statements.append(
        """
select coalesce(jsonb_agg(jsonb_build_object(
  'name', name, 'group', grp, 'truth', n_truth, 'rpc30', n_rpc30,
  'rpc7', n_rpc7, 'ok30', ok30, 'ok7', ok7, 'ok_count', ok_count,
  'no_dupes30', no_dupes30, 'no_dupes7', no_dupes7,
  'missing30', missing30, 'extra30', extra30,
  'missing7', missing7, 'extra7', extra7,
  'missing_ids', missing_ids, 'extra_ids', extra_ids,
  'count_rpc', count_rpc)), '[]'::jsonb) as rows
from pg_temp.case_results;
"""
    )
    return "\n".join(statements)


def run_batch(batch: list[dict], legacy_ids, tokens, results, depth=0):
    sql = batch_sql(batch, legacy_ids, tokens)
    start = time.time()
    try:
        rows = run_sql(sql, timeout=140)
    except Exception as error:  # noqa: BLE001
        message = str(error)
        timed_out = (
            "57014" in message
            or "statement timeout" in message
            or "524" in message
            or "timed out" in message.lower()
        )
        if timed_out and len(batch) > 1:
            mid = len(batch) // 2
            print(
                f"  batch of {len(batch)} timed out after {time.time() - start:.1f}s;"
                f" splitting {mid}+{len(batch) - mid}",
                flush=True,
            )
            run_batch(batch[:mid], legacy_ids, tokens, results, depth + 1)
            run_batch(batch[mid:], legacy_ids, tokens, results, depth + 1)
            return
        if timed_out:
            results.append(
                {
                    "name": batch[0]["name"],
                    "group": batch[0]["group"],
                    "timeout": True,
                    "error": message[-500:],
                }
            )
            return
        raise
    # run_sql returns the single jsonb_agg row as {"rows": [...]}? The CLI
    # returns rows of the final SELECT: one row whose "rows" is a JSON array.
    batch_results = rows[0]["rows"] if rows else []
    if isinstance(batch_results, str):
        batch_results = json.loads(batch_results)
    results.extend(batch_results)
    elapsed = time.time() - start
    failures = [
        r
        for r in batch_results
        if not (
            r.get("ok30")
            and r.get("ok7")
            and r.get("ok_count")
            and r.get("no_dupes30")
            and r.get("no_dupes7")
        )
    ]
    print(
        f"batch {len(batch)} cases in {elapsed:.1f}s; failures: {len(failures)}"
        + (f" ({', '.join(f['name'] for f in failures[:5])})" if failures else ""),
        flush=True,
    )


def main() -> int:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--legacy-ids-file", type=Path)
    parser.add_argument("--group", action="append")
    parser.add_argument("--name", action="append")
    parser.add_argument("--batch-size", type=int, default=12)
    parser.add_argument("--counts-file", type=Path)
    parser.add_argument("--target-seconds", type=float, default=92.0)
    parser.add_argument("--out", type=Path, default=Path("/tmp/reports_search_matrix.json"))
    args = parser.parse_args()

    cases = build_cases()
    if args.group:
        cases = [c for c in cases if c["group"] in args.group]
    if args.name:
        cases = [c for c in cases if any(n in c["name"] for n in args.name)]

    if args.legacy_ids_file and args.legacy_ids_file.exists():
        legacy_ids = json.loads(args.legacy_ids_file.read_text())
    else:
        print("fetching legacy-draw report ids (read-only)...", flush=True)
        legacy_ids = fetch_legacy_ids()
        if args.legacy_ids_file:
            args.legacy_ids_file.write_text(json.dumps(legacy_ids))
    print(f"legacy report ids: {len(legacy_ids)}; cases: {len(cases)}", flush=True)

    queries = [c["spec"]["query"] for c in cases if c["spec"].get("query")]
    tokens = fetch_folds(queries) if queries else {}

    results = []
    batches: list[list[dict]] = []
    if args.counts_file and args.counts_file.exists():
        counts = {r["name"]: r["n"] for r in json.loads(args.counts_file.read_text())}
        mode_truth = {
            "full": 66.0,
            "players": 32.0,
            "time": 22.0,
            "eco": 20.0,
            "minimal": 5.0,
        }
        by_mode: dict[str, list[dict]] = {}
        for case in cases:
            mode = batch_mode([case])
            by_mode.setdefault(mode, []).append(case)
        for mode, group in by_mode.items():
            budget_rows = max(
                1.0, (args.target_seconds - mode_truth[mode]) / 0.0006
            )
            current: list[dict] = []
            current_rows = 0
            for case in group:
                n = counts.get(case["name"], 0)
                if current and current_rows + n > budget_rows:
                    batches.append(current)
                    current = []
                    current_rows = 0
                current.append(case)
                current_rows += n
            if current:
                batches.append(current)
        print(
            "planned batches: "
            + ", ".join(
                f"{batch_mode(b)}:{len(b)}:{sum(counts.get(c['name'], 0) for c in b)}"
                for b in batches
            ),
            flush=True,
        )
    else:
        batch_size = max(1, args.batch_size)
        for start in range(0, len(cases), batch_size):
            batches.append(cases[start : start + batch_size])
    for batch in batches:
        run_batch(batch, legacy_ids, tokens, results)
    args.out.write_text(json.dumps(results, indent=2))
    failures = [
        r
        for r in results
        if r.get("timeout")
        or not (
            r.get("ok30")
            and r.get("ok7")
            and r.get("ok_count")
            and r.get("no_dupes30")
            and r.get("no_dupes7")
        )
    ]
    print(
        f"done: {len(results)} cases, {len(failures)} failures -> {args.out}",
        flush=True,
    )
    for failure in failures[:20]:
        print(json.dumps(failure), flush=True)
    return 1 if failures else 0


if __name__ == "__main__":
    raise SystemExit(main())
