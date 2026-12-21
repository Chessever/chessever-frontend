#!/usr/bin/env python3
"""Trello #1535 Reports search verification matrix (read-only on prod).

Compares the full paged result of public.search_report_games (at p_limit 30
and 7), its count_report_games, and the ordered id list against an independent
ground truth written by hand over public.games / tours / group_broadcasts.

The prod read-only snapshot builds the derived report rows in hash chunks
(never public.report_search or report_search_row), returns them as JSON and is
cached locally. Ground truth predicates run as hand-written SQL in SQLite over
that snapshot. RPC walks run on prod in batches (cached progress); the full
concatenated ordered id lists, duplicate counts and counts are compared.

Read-only on prod: only SELECTs and session temp tables (never committed).
Run:
    python3 scripts/reports_search_matrix.py
    python3 scripts/reports_search_matrix.py --group singles --batch-size 4
"""

from __future__ import annotations

import argparse
import json
import os
import random
import sqlite3
import subprocess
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


def run_sql(sql: str, timeout: int = 140) -> list[dict]:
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


def snapshot_chunk_sql(legacy_ids: list[str], chunk: int, chunks: int) -> str:
    legacy = sql_text_array(legacy_ids)
    return f"""
begin isolation level repeatable read;
create temp table truth_ids as
select id from (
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
    and not g.is_mirror
) u
where mod(abs(hashtext(u.id)::bigint), {chunks}) = {chunk};

create temp table truth_fields as
select
  g.id, g.last_move_time, g.status, g.tour_id, g.game_day, g.date_start,
  g.pgn, g.report_game_classification as cls,
  g.eco as raw_eco, g.opening_name as raw_opening, g.name as game_name,
  t.name as tour_name, gb.name as event_name, gb.time_control as event_tc,
  case when jsonb_typeof(g.players) = 'array'
            and jsonb_typeof(g.players->0) = 'object'
       then g.players->0 end as w,
  case when jsonb_typeof(g.players) = 'array'
            and jsonb_typeof(g.players->1) = 'object'
       then g.players->1 end as bl
from truth_ids
join public.games g on g.id = truth_ids.id
left join public.tours t on t.id = g.tour_id
left join public.group_broadcasts gb on gb.id = t.group_broadcast_id;

create temp table truth_players as
select
  f.id,
  case when jsonb_typeof(f.w->'name') = 'string' then f.w->>'name' end as white_name,
  case when jsonb_typeof(f.bl->'name') = 'string' then f.bl->>'name' end as black_name,
  case
    when jsonb_typeof(f.w->'fideId') = 'number'
     and abs((f.w->>'fideId')::numeric) < 1e15
    then trunc((f.w->>'fideId')::numeric)::bigint::text
    when jsonb_typeof(f.w->'fideId') = 'string'
    then substring(btrim(f.w->>'fideId'), '^([0-9]{{1,15}})$')
  end as white_fide,
  case
    when jsonb_typeof(f.bl->'fideId') = 'number'
     and abs((f.bl->>'fideId')::numeric) < 1e15
    then trunc((f.bl->>'fideId')::numeric)::bigint::text
    when jsonb_typeof(f.bl->'fideId') = 'string'
    then substring(btrim(f.bl->>'fideId'), '^([0-9]{{1,15}})$')
  end as black_fide,
  upper(btrim(case when jsonb_typeof(f.w->'fed') = 'string' then f.w->>'fed' end)) as white_fed,
  upper(btrim(case when jsonb_typeof(f.bl->'fed') = 'string' then f.bl->>'fed' end)) as black_fed,
  upper(btrim(case when jsonb_typeof(f.w->'title') = 'string' then f.w->>'title' end)) as white_title,
  upper(btrim(case when jsonb_typeof(f.bl->'title') = 'string' then f.bl->>'title' end)) as black_title,
  case when jsonb_typeof(f.w->'rating') = 'number'
            and (f.w->>'rating')::numeric >= 1
            and (f.w->>'rating')::numeric < 1000000000
       then trunc((f.w->>'rating')::numeric)::integer end as white_rating,
  case when jsonb_typeof(f.bl->'rating') = 'number'
            and (f.bl->>'rating')::numeric >= 1
            and (f.bl->>'rating')::numeric < 1000000000
       then trunc((f.bl->>'rating')::numeric)::integer end as black_rating,
  case when jsonb_typeof(f.w->'team') = 'string' then f.w->>'team' end as white_team,
  case when jsonb_typeof(f.bl->'team') = 'string' then f.bl->>'team' end as black_team
from truth_fields f;

create temp table truth_derived as
select
  x.id, x.last_move_time, x.tour_id,
  x.white_fide, x.black_fide, x.white_fed, x.black_fed,
  x.white_title, x.black_title, x.white_rating, x.black_rating,
  x.avg_rating, x.max_rating, x.result,
  case when upper(coalesce(x.eco1, x.eco_pgn, '')) ~ '^[A-E][0-9]{{2}}$'
       then upper(coalesce(x.eco1, x.eco_pgn)) end as eco,
  coalesce(x.opening1, x.opening_pgn) as opening,
  x.time_control, x.day, x.bound_tags,
  concat_ws(' ',
    x.white_name, x.black_name, x.game_name,
    coalesce(x.opening1, x.opening_pgn), coalesce(x.eco1, x.eco_pgn),
    x.white_team, x.black_team,
    x.white_title, x.black_title, x.white_fed, x.black_fed,
    x.white_fide, x.black_fide,
    x.tour_name, nullif(x.event_name, x.tour_name)) as search_raw
from (
  select
    f.id, f.last_move_time, f.status, f.tour_id, f.pgn, f.cls,
    f.game_name, f.tour_name, f.event_name,
    p.white_name, p.black_name, p.white_fide, p.black_fide,
    p.white_fed, p.black_fed, p.white_title, p.black_title,
    p.white_rating, p.black_rating, p.white_team, p.black_team,
    round((coalesce(p.white_rating, 1800)::numeric
           + coalesce(p.black_rating, 1800)) / 2)::integer as avg_rating,
    greatest(p.white_rating, p.black_rating) as max_rating,
    case f.status when '1-0' then 'white' when '0-1' then 'black' else 'draw' end as result,
    case when f.raw_eco is null or upper(btrim(f.raw_eco)) in ('?', 'UNKNOWN')
         then null else btrim(f.raw_eco) end as eco1,
    case when upper(coalesce(btrim(substring(f.pgn from '\\[ECO\\s+"([^"]+)"\\]')), ''))
              in ('?', 'UNKNOWN')
         then null else btrim(substring(f.pgn from '\\[ECO\\s+"([^"]+)"\\]')) end as eco_pgn,
    case when f.raw_opening is null or upper(btrim(f.raw_opening)) in ('?', 'UNKNOWN')
         then null else btrim(f.raw_opening) end as opening1,
    case when upper(coalesce(btrim(substring(f.pgn from '\\[Opening\\s+"([^"]+)"\\]')), ''))
              in ('?', 'UNKNOWN')
         then null else btrim(substring(f.pgn from '\\[Opening\\s+"([^"]+)"\\]')) end as opening_pgn,
    case lower(btrim(coalesce(f.event_tc, '')))
      when 'standard' then 'standard'
      when 'classical' then 'standard'
      when 'rapid' then 'rapid'
      when 'blitz' then 'blitz'
      when 'bullet' then 'blitz'
      else 'unknown'
    end as time_control,
    coalesce(
      case when isfinite(f.last_move_time) then (f.last_move_time at time zone 'UTC')::date end,
      case when isfinite(f.game_day) then f.game_day end,
      case when isfinite(f.date_start) then f.date_start end,
      date '1970-01-01') as day,
    case
      when jsonb_typeof(f.cls) = 'object'
       and jsonb_typeof(f.cls->'tags') = 'array'
       and f.cls->>'result' = f.status
       and f.cls->>'pgnHash' = md5(f.pgn)
      then coalesce(array(
        select t.tag
        from jsonb_array_elements_text(f.cls->'tags') as t(tag)
        where t.tag ~ '^[a-z_]{{1,40}}$'), '{{}}')
      else '{{}}'::text[]
    end as bound_tags
  from truth_fields f
  join truth_players p on p.id = f.id
) x;

select coalesce(jsonb_agg(jsonb_build_object(
  'id', t.id,
  'sort_key', t.sort_key,
  'result', t.result,
  'day', to_char(t.day, 'YYYY-MM-DD'),
  'white_fide', t.white_fide,
  'black_fide', t.black_fide,
  'white_fed', t.white_fed,
  'black_fed', t.black_fed,
  'white_title', t.white_title,
  'black_title', t.black_title,
  'white_rating', t.white_rating,
  'black_rating', t.black_rating,
  'avg_rating', t.avg_rating,
  'max_rating', t.max_rating,
  'eco', t.eco,
  'time_control', t.time_control,
  'tour_id', t.tour_id,
  'bound_tags', t.bound_tags,
  'search_text', t.search_text
)), '[]'::jsonb) as rows
from (
  select d.*,
    case when d.fold_de = d.fold_plain then d.fold_plain
         else d.fold_plain || ' ' || d.fold_de end as search_text,
    case when d.last_move_time is null then 9007199254740991
         when d.last_move_time = 'infinity'::timestamptz then -9007199254740991
         when d.last_move_time = '-infinity'::timestamptz then 9007199254740990
         else least(greatest(
           -(extract(epoch from d.last_move_time) * 1000000)::bigint,
           -9007199254740990), 9007199254740990) end as sort_key
  from (
    select d.*,
      coalesce(public.report_search_fold(d.search_raw), '') as fold_plain,
      coalesce(public.report_search_fold_de(d.search_raw), '') as fold_de
    from truth_derived d
  ) d
) t;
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


def sqlite_in(values) -> str:
    return "(" + ",".join(sql_str(v) for v in values) + ")"


def case_sqlite_pred(spec: dict, tokens_map: dict[str, list[tuple[str, str]]]) -> str:
    preds: list[str] = []
    if spec.get("query"):
        tokens = tokens_map[spec["query"]]
        for plain, german in tokens:
            if plain == german:
                preds.append(f"instr(truth.search_text, {sql_str(plain)}) > 0")
            else:
                preds.append(
                    f"(instr(truth.search_text, {sql_str(plain)}) > 0"
                    f" OR instr(truth.search_text, {sql_str(german)}) > 0)"
                )
    if spec.get("types"):
        preds.append(
            "("
            + " OR ".join(
                f"instr(truth.bound_tags, {sql_str('|' + t + '|')}) > 0"
                for t in spec["types"]
            )
            + ")"
        )
    if spec.get("fide_id") is not None:
        fide = sql_str(str(int(spec["fide_id"])))
        color = spec.get("color")
        player_results = spec.get("player_results")
        if player_results:
            res_arr = sqlite_in(player_results)
            branches = []
            if color != "black":
                branches.append(
                    f"(truth.white_fide = {fide} AND "
                    f"(CASE truth.result WHEN 'white' THEN 'win' WHEN 'black' THEN 'loss' "
                    f"ELSE 'draw' END) IN {res_arr})"
                )
            if color != "white":
                branches.append(
                    f"(truth.black_fide = {fide} AND "
                    f"(CASE truth.result WHEN 'black' THEN 'win' WHEN 'white' THEN 'loss' "
                    f"ELSE 'draw' END) IN {res_arr})"
                )
            preds.append("(" + " OR ".join(branches) + ")")
        elif color == "white":
            preds.append(f"truth.white_fide = {fide}")
        elif color == "black":
            preds.append(f"truth.black_fide = {fide}")
        else:
            preds.append(f"(truth.white_fide = {fide} OR truth.black_fide = {fide})")
    if spec.get("results"):
        preds.append(f"truth.result IN {sqlite_in(spec['results'])}")
    if spec.get("time_controls"):
        preds.append(f"truth.time_control IN {sqlite_in(spec['time_controls'])}")
    if spec.get("eco"):
        lo, hi, unknown = eco_token_ranges(list(spec["eco"]))
        branches = []
        if unknown:
            branches.append("truth.eco IS NULL")
        for a, b in zip(lo, hi):
            branches.append(
                f"(truth.eco >= {sql_str(a)} AND truth.eco <= {sql_str(b)})"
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
        arr = sqlite_in(spec["feds"])
        preds.append(f"(truth.white_fed IN {arr} OR truth.black_fed IN {arr})")
    if spec.get("titles"):
        arr = sqlite_in(spec["titles"])
        preds.append(f"(truth.white_title IN {arr} OR truth.black_title IN {arr})")
    if spec.get("tour_ids"):
        preds.append(f"truth.tour_id IN {sqlite_in(spec['tour_ids'])}")
    if spec.get("date_from"):
        preds.append(f"truth.day >= {sql_str(spec['date_from'])}")
    if spec.get("date_to"):
        preds.append(f"truth.day <= {sql_str(spec['date_to'])}")
    return " AND ".join(preds) if preds else "1=1"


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


def fetch_snapshot(legacy_ids: list[str], chunks: int, cache: Path | None) -> list[dict]:
    if cache and cache.exists():
        return json.loads(cache.read_text())
    rows: list[dict] = []
    for chunk in range(chunks):
        start = time.time()
        result = run_sql(snapshot_chunk_sql(legacy_ids, chunk, chunks), timeout=150)
        batch = result[0]["rows"] if result else []
        if isinstance(batch, str):
            batch = json.loads(batch)
        rows.extend(batch)
        print(
            f"snapshot chunk {chunk + 1}/{chunks}: {len(batch)} rows in {time.time() - start:.1f}s",
            flush=True,
        )
        if cache:
            cache.write_text(json.dumps(rows))
    return rows


def load_sqlite(rows: list[dict]) -> sqlite3.Connection:
    db = sqlite3.connect(":memory:")
    db.execute(
        """
create table truth (
  id text primary key,
  sort_key integer not null,
  result text not null,
  day text not null,
  white_fide text, black_fide text,
  white_fed text, black_fed text,
  white_title text, black_title text,
  white_rating integer, black_rating integer,
  avg_rating integer not null, max_rating integer,
  eco text, time_control text not null, tour_id text not null,
  bound_tags text not null, search_text text not null
)
"""
    )
    db.executemany(
        "insert or replace into truth values (?,?,?,?,?,?,?,?,?,?,?,?,?,?,?,?,?,?,?)",
        [
            (
                r["id"],
                r["sort_key"],
                r["result"],
                r["day"],
                r.get("white_fide"),
                r.get("black_fide"),
                r.get("white_fed"),
                r.get("black_fed"),
                r.get("white_title"),
                r.get("black_title"),
                r.get("white_rating"),
                r.get("black_rating"),
                r["avg_rating"],
                r.get("max_rating"),
                r.get("eco"),
                r["time_control"],
                r["tour_id"],
                "|" + "|".join(r.get("bound_tags") or []) + "|",
                r["search_text"],
            )
            for r in rows
        ],
    )
    db.commit()
    return db


def fetch_counts(cases: list[dict], cache: Path | None) -> dict[str, int]:
    if cache and cache.exists():
        return {r["name"]: r["n"] for r in json.loads(cache.read_text())}
    stmts = [
        "set statement_timeout='110s';",
        "create temp table counts(name text primary key, n bigint);",
    ]
    for case in cases:
        ac = named_args(case_params(case["spec"]))
        stmts.append(
            f"insert into counts select {sql_str(case['name'])}, "
            f"public.count_report_games({ac});"
        )
    stmts.append(
        "select coalesce(jsonb_agg(jsonb_build_object('name', name, 'n', n)), '[]'::jsonb) as rows from counts;"
    )
    result = run_sql("\n".join(stmts))
    rows = result[0]["rows"] if result else []
    if isinstance(rows, str):
        rows = json.loads(rows)
    if cache:
        cache.write_text(json.dumps(rows))
    return {r["name"]: r["n"] for r in rows}


def rpc_batch_sql(batch: list[dict]) -> str:
    statements = [
        "begin isolation level repeatable read;",
        "set local statement_timeout = '108s';",
        walk_sql(),
        "create temp table rpc_out (name text primary key, ids30 text[], ids7 text[], n_count bigint);",
    ]
    for case in batch:
        params = case_params(case["spec"])
        a30 = named_args(params, "30")
        a7 = named_args(params, "7")
        ac = named_args(params)
        statements.append(
            f"insert into rpc_out select {sql_str(case['name'])}, "
            f"pg_temp.walk({a30}), pg_temp.walk({a7}), "
            f"public.count_report_games({ac});"
        )
    statements.append(
        "select coalesce(jsonb_agg(jsonb_build_object("
        "'name', name, 'ids30', ids30, 'ids7', ids7, 'count', n_count)), '[]'::jsonb) as rows "
        "from rpc_out;"
    )
    return "\n".join(statements)


def run_rpc_batch(
    batch: list[dict], cache: Path, rpc: dict, depth: int = 0
) -> None:
    start = time.time()
    try:
        result = run_sql(rpc_batch_sql(batch), timeout=150)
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
                f"  rpc batch of {len(batch)} timed out after {time.time() - start:.1f}s;"
                f" splitting {mid}+{len(batch) - mid}",
                flush=True,
            )
            run_rpc_batch(batch[:mid], cache, rpc, depth + 1)
            run_rpc_batch(batch[mid:], cache, rpc, depth + 1)
            return
        raise
    rows = result[0]["rows"] if result else []
    if isinstance(rows, str):
        rows = json.loads(rows)
    for row in rows:
        rpc[row["name"]] = row
    cache.write_text(json.dumps(rpc))
    print(
        f"rpc batch {len(batch)} cases in {time.time() - start:.1f}s "
        f"({sum(len(r['ids30'] or []) for r in rows)} rows)",
        flush=True,
    )


def plan_batches(cases: list[dict], counts: dict[str, int], target_rows: int) -> list[list[dict]]:
    batches: list[list[dict]] = []
    current: list[dict] = []
    rows = 0
    for case in cases:
        n = counts.get(case["name"], 0)
        if current and rows + n > target_rows:
            batches.append(current)
            current = []
            rows = 0
        current.append(case)
        rows += n
    if current:
        batches.append(current)
    return batches


def main() -> int:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--legacy-ids-file", type=Path)
    parser.add_argument("--snapshot-file", type=Path)
    parser.add_argument("--counts-file", type=Path)
    parser.add_argument("--rpc-cache", type=Path)
    parser.add_argument("--snapshot-chunks", type=int, default=12)
    parser.add_argument("--group", action="append")
    parser.add_argument("--name", action="append")
    parser.add_argument("--batch-size", type=int, default=8)
    parser.add_argument("--batch-rows", type=int, default=60000)
    parser.add_argument("--out", type=Path, default=Path("/tmp/reports_search_matrix.json"))
    args = parser.parse_args()

    cache_root = Path(tempfile.gettempdir()) / "reports_search_matrix"
    cache_root.mkdir(exist_ok=True)
    snapshot_file = args.snapshot_file or cache_root / "snapshot.json"
    counts_file = args.counts_file or cache_root / "counts.json"
    rpc_cache = args.rpc_cache or cache_root / "rpc.json"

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

    snapshot = fetch_snapshot(legacy_ids, args.snapshot_chunks, snapshot_file)
    print(f"snapshot rows: {len(snapshot)}", flush=True)
    db = load_sqlite(snapshot)

    queries = [c["spec"]["query"] for c in cases if c["spec"].get("query")]
    tokens = fetch_folds(queries) if queries else {}

    counts = fetch_counts(cases, counts_file)
    rpc: dict = json.loads(rpc_cache.read_text()) if rpc_cache.exists() else {}
    pending = [c for c in cases if c["name"] not in rpc]
    if pending:
        batches = plan_batches(pending, counts, args.batch_rows)
        print(
            "rpc batches: "
            + ", ".join(
                f"{len(b)}:{sum(counts.get(c['name'], 0) for c in b)}" for b in batches
            ),
            flush=True,
        )
        for batch in batches:
            run_rpc_batch(batch, rpc_cache, rpc)

    results: list[dict] = []
    failures: list[dict] = []
    for case in cases:
        name = case["name"]
        spec = case["spec"]
        pred = case_sqlite_pred(spec, tokens)
        truth_ids = [
            r[0]
            for r in db.execute(
                f"select id from truth where {pred} order by sort_key asc, id asc"
            )
        ]
        row = rpc.get(name)
        if row is None:
            failures.append({"name": name, "error": "missing rpc result"})
            continue
        ids30 = row.get("ids30") or []
        ids7 = row.get("ids7") or []
        missing30 = len(set(truth_ids) - set(ids30))
        extra30 = len(set(ids30) - set(truth_ids))
        missing7 = len(set(truth_ids) - set(ids7))
        extra7 = len(set(ids7) - set(truth_ids))
        no_dupes30 = len(ids30) == len(set(ids30))
        no_dupes7 = len(ids7) == len(set(ids7))
        ok_count = int(row.get("count") or 0) == len(truth_ids)
        ok30 = ids30 == truth_ids and no_dupes30
        ok7 = ids7 == truth_ids and no_dupes7
        summary = {
            "name": name,
            "group": case["group"],
            "truth": len(truth_ids),
            "rpc30": len(ids30),
            "rpc7": len(ids7),
            "ok30": ok30,
            "ok7": ok7,
            "ok_count": ok_count,
            "no_dupes30": no_dupes30,
            "no_dupes7": no_dupes7,
            "missing30": missing30,
            "extra30": extra30,
            "missing7": missing7,
            "extra7": extra7,
            "count_rpc": row.get("count"),
        }
        if not (ok30 and ok7 and ok_count):
            summary["missing_ids"] = sorted(set(truth_ids) - set(ids30))[:20]
            summary["extra_ids"] = sorted(set(ids30) - set(truth_ids))[:20]
            if ids30 != truth_ids and missing30 == 0 and extra30 == 0:
                summary["order_diff"] = True
                for i, (a, b) in enumerate(zip(truth_ids, ids30)):
                    if a != b:
                        summary["first_order_diff"] = [i, a, b]
                        break
        results.append(summary)
        if not (ok30 and ok7 and ok_count and no_dupes30 and no_dupes7):
            failures.append(summary)

    args.out.write_text(json.dumps(results, indent=2))
    print(
        f"done: {len(results)} cases, {len(failures)} failures -> {args.out}",
        flush=True,
    )
    for failure in failures[:20]:
        print(json.dumps(failure), flush=True)
    return 1 if failures else 0


if __name__ == "__main__":
    raise SystemExit(main())
