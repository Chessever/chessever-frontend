#!/usr/bin/env python3
"""Stands in for the live feed so the watch app runs without any key.

Replays the first three games of watch/fixtures/rules.json, a move in each
every few seconds, through the same reads and held requests as production:

  python3 -I watch/tools/stub_server.py [seconds per move] [first move] [quiet|empty] [games=N] [port=N]

`quiet` has no live game, only the next round and finished ones; it listens
on port 8098, so both can run side by side.
  simctl launch <watch> com.chessever.app.watchkitapp -follow 44599790 -feed http://127.0.0.1:8099
"""
import json
import os
import re
import sys
import threading
import time
from datetime import datetime, timedelta, timezone
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer
from pathlib import Path
from urllib.parse import parse_qs, urlparse

PACE = float(sys.argv[1]) if len(sys.argv) > 1 else 4
FIRST = int(sys.argv[2]) if len(sys.argv) > 2 else 39
QUIET = "quiet" in sys.argv
EMPTY = "empty" in sys.argv  # no tournament at all
PORT = next((int(a[5:]) for a in sys.argv if a.startswith("port=")), 8098 if QUIET else 8099)
COUNT = next((int(a[6:]) for a in sys.argv if a.startswith("games=")), 3)
# Another set of games in the same form, with rounds and a table, never part of the repo.
WORLD = json.loads(Path(os.environ["WATCH_WORLD"]).read_text()) if "WATCH_WORLD" in os.environ else None
FIXTURE = WORLD or json.loads((Path(__file__).parents[1] / "fixtures/rules.json").read_text())
LIVE = 12  # boards still being played in such a set
FEDERATIONS = {"44599790": "TUR", "2093596": "USA", "13413937": "AZE", "13409301": "AZE", "12521213": "IRI", "35093487": "IND"}
moved = threading.Condition()
log = []  # which game moved, in order


def iso(t):
    return t.isoformat()


class Game:
    def __init__(self, number, pgn, moves, round_id="round", section="tour"):
        self.round, self.section, self.board = round_id, section, number + 1
        self.id, self.pgn, self.moves = f"stub{number}", pgn, moves
        self.at, self.since = (len(moves) - 1 if WORLD and (number >= LIVE or round_id != WORLD["rounds"][0]["id"]) else min(FIRST + number * (1 if WORLD else 2), len(moves) - 1)), datetime.now(timezone.utc)
        self.tags = dict(re.findall(r'\[(\w+) "([^"]*)"', pgn))

    def player(self, side):
        fide = self.tags[side + "FideId"]
        return {"name": self.tags[side], "title": self.tags.get(side + "Title", ""), "rating": int(self.tags[side + "Elo"]),
                "fideId": int(fide), "fed": self.tags.get(side + "Fed") or FEDERATIONS.get(fide, "")}

    def so_far(self):
        """The PGN as the relay has it now, with clocks and evaluations."""
        text = [re.split(r"\n\n", self.pgn)[0].replace(f'[Result "{self.tags["Result"]}"]', '[Result "*"]'), ""]
        for m in self.moves[1:self.at + 1]:
            eval_ = f"[%eval {m['cp'] / 100}]" if "cp" in m else f"[%eval #{m['mate']}]" if "mate" in m else ""
            clock = f"[%clk {timedelta(seconds=int(m['clock']))}]" if "clock" in m else ""
            text.append(m["label"].replace("\u2026", "...") + f" {{ {eval_} {clock} }}")
        return "\n".join(text) + " *"

    def row(self):
        m, before = self.moves[self.at], self.moves[max(self.at - 1, 0)]
        white = self.at % 2 == 1
        clocks = (m.get("clock"), before.get("clock")) if white else (before.get("clock"), m.get("clock"))
        return {
            "id": self.id, "round_id": self.round, "tour_id": self.section, "board_nr": self.board, "fen": m["fen"], "last_move": m["uci"],
            "status": self.tags["Result"] if self.at == len(self.moves) - 1 else "*", "last_move_time": iso(self.since),
            "last_clock_white": clocks[0], "last_clock_black": clocks[1],
            "players": [self.player("White"), self.player("Black")],
        }


# The event's thirty results: white, black, 1 / 0 / = (draw), three a round.
PEOPLE = {"E": ("Erdogmus, Yagiz Kaan", 44599790, "TUR", 2579), "M": ("Muradli, Mahammad", 13409301, "AZE", 2559),
          "R": ("Sadhwani, Raunak", 35093487, "IND", 2678), "N": ("Niemann, Hans Moke", 2093596, "USA", 2712),
          "T": ("Tabatabaei, M. Amin", 12521213, "IRI", 2611), "S": ("Suleymanli, Aydin", 13413937, "AZE", 2566)}
RESULTS = """ET= NS1 MR0
TR0 SM0 EN1
NT= ME1 RS1
MT1 RN= SE1
TS0 ER1 NM1
TE1 SN0 RM0
RT1 MS1 NE0
TN= EM1 SR1
TM0 NR0 ES1
ST0 RE= MN0""".split()
ART = os.environ.get("WATCH_ART")  # a folder with <tournament>.webp
PHOTOS = os.environ.get("WATCH_PHOTOS")  # a folder with <FIDE id>.jpg, never part of the repo


def person(key):
    name, fide, fed, rating = PEOPLE[key]
    return {"name": name, "title": "GM", "fideId": fide, "fed": fed, "rating": rating}


def standings():
    score = {k: sum({"1": 1, "0": 0, "=": 0.5}[r[2]] if r[0] == k else {"1": 0, "0": 1, "=": 0.5}[r[2]] for r in RESULTS if k in r[:2]) for k in PEOPLE}
    return [{**person(k), "score": score[k], "played": 10} for k in sorted(PEOPLE, key=lambda k: -score[k])]


GAMES = [Game(i, g["pgn"], g["positions"], g.get("round", "round"), g.get("section", "tour")) for i, g in enumerate(FIXTURE["games"][:None if WORLD else COUNT])]
ROUNDS = WORLD["rounds"] if WORLD else [{"id": "round", "name": "Round 2"}]


def play():
    turn = 0
    while any(g.at < len(g.moves) - 1 for g in GAMES):
        time.sleep(PACE / len(GAMES))
        turn += 1
        game = GAMES[turn % len(GAMES)]
        with moved:
            if game.at < len(game.moves) - 1:
                game.at, game.since = game.at + 1, datetime.now(timezone.utc)
                log.append(game)
                print(f"{time.time():.2f} moved {game.id} to {game.moves[game.at]['label']}", flush=True)
                moved.notify_all()


class Handler(BaseHTTPRequestHandler):
    protocol_version = "HTTP/1.1"
    sessions = {}

    def handle(self):
        try:
            super().handle()
        except ConnectionError:
            pass  # The wrist dropped while the request was held.

    def reply(self, value, status=200):
        body = json.dumps(value).encode()
        self.send_response(status)
        self.send_header("Content-Type", "application/json")
        self.send_header("Content-Length", str(len(body)))
        self.end_headers()
        self.wfile.write(body)

    def file(self, path):
        body = path.read_bytes()
        self.send_response(200)
        self.send_header("Content-Length", str(len(body)))
        self.end_headers()
        self.wfile.write(body)

    def log_message(self, fmt, *args):
        print(f"{time.strftime('%H:%M:%S')} {self.command} {urlparse(self.path).path} {args[1]}", flush=True)

    def do_POST(self):
        body = self.rfile.read(int(self.headers.get("Content-Length", 0)))
        # As strict as the real service, which reads such a line as base64 and crashes.
        if self.headers.get("Content-Type") == "application/x-ndjson" and not body.startswith(b"["):
            return self.reply({}, 500)
        self.sessions[self.headers["X-Phoenix-Longpoll-Token"]] = None
        self.reply({"status": 200})

    def do_GET(self):
        url = urlparse(self.path)
        query = {k: v[0] for k, v in parse_qs(url.query).items()}
        table = url.path.rsplit("/", 1)[-1]
        if table == "longpoll":
            return self.hold(query.get("token"))
        if table == "settings":
            return self.reply([{"live_round_ids": [ROUNDS[0]["id"]]}])
        if table == "group_broadcasts_current":
            def soon(hours):
                return iso(datetime.now(timezone.utc) + timedelta(hours=hours))
            world = {"id": "world", "name": "FIDE World Rapid Championship 2026", "time_control": "rapid", "date_closest_round": soon(-1)}
            gashimov = {"id": "gashimov", "name": "Vugar Gashimov Memorial 2026", "time_control": "blitz", "date_closest_round": soon(-1)}
            london = {"id": "london", "name": "London Chess Classic 2026", "time_control": "standard", "date_closest_round": soon(17)}
            return self.reply([] if EMPTY else [london] if QUIET else ([world] if WORLD else []) + [gashimov, london])
        if table == "tours" and "image" in query["select"]:
            art = Path(ART or "/nowhere", query["group_broadcast_id"].removeprefix("eq.") + ".webp")
            return self.reply([{"image": f"http://{self.headers['Host']}/art/{art.name}"}] if art.exists() else [])
        if table == "tours" and WORLD:
            return self.reply([{**s, "players": WORLD["table"]} for s in WORLD["sections"] if query.get("id", "eq." + s["id"]) == "eq." + s["id"]])
        if table == "tours":
            return self.reply([{"id": "tour", "name": "Gashimov Memorial | Blitz", "avg_elo": 2700, "is_mirror": False, "players": standings()}])
        if url.path.startswith("/art/") and ART:
            return self.file(Path(ART, table))
        if table == "fetch-fide-photo-webp":
            there = PHOTOS and Path(PHOTOS, f"{query['fide_id']}.jpg").exists()
            return self.reply({"url": f"http://{self.headers['Host']}/photo/{query['fide_id']}.jpg" if there else None})
        if url.path.startswith("/photo/") and PHOTOS:
            return self.file(Path(PHOTOS, table))
        if table == "games" and "tour_id" in query and "player_fide_ids" not in query:
            return self.reply([g.row() for g in GAMES if g.section in query["tour_id"]])
        if table == "games" and "tour_id" in query and WORLD:
            who = query["player_fide_ids"].strip("ov.{}")
            return self.reply([g.row() for g in GAMES if who in (g.tags["WhiteFideId"], g.tags["BlackFideId"])])
        if table == "games" and "tour_id" in query:
            who = int(re.sub(r"\D", "", query["player_fide_ids"]))
            words = {"1": "1-0", "0": "0-1", "=": "1/2-1/2"}
            return self.reply([{"id": f"r{i}", "tour_id": "tour", "round_slug": f"round-{i // 3 + 1}", "status": words[r[2]], "players": [person(r[0]), person(r[1])]}
                               for i, r in enumerate(RESULTS) if who in (PEOPLE[r[0]][1], PEOPLE[r[1]][1])])
        if table == "games":
            if QUIET and "id" not in query and not query.get("status"):
                return self.reply([])
            asked = [g for g in GAMES if "id" not in query or g.id in re.findall(r"\w+", query["id"])]
            if query.get("select") == "pgn":
                return self.reply([{"pgn": asked[0].pgn if QUIET else asked[0].so_far()}] if asked else [])
            return self.reply([g.row() for g in asked])
        if table == "rounds" and "tour_id" in query:
            ago = {"tour_id": "tour", "starts_at": iso(datetime.now(timezone.utc) - timedelta(hours=1))}
            return self.reply([{**ago, **r} for r in ROUNDS if r.get("tour_id", "tour") in query["tour_id"]])
        if table == "rounds":
            start = datetime.now(timezone.utc) + timedelta(hours=20, minutes=23)
            return self.reply([{"name": "Round 1", "starts_at": iso(start), "tours": {"name": "World Rapid", "avg_elo": 2650}}])
        if table == "eval":
            for m in (m for g in GAMES for m in g.moves):
                if m["fen"].split()[:4] == query["fen"].split() and ("cp" in m or "mate" in m):
                    cp = m.get("cp")
                    second = None if cp is None else cp - 250
                    return self.reply({"status": "success", "data": {"pvs": [
                        {"cp": cp, "mate": m.get("mate"), "whitePerspective": True}, {"cp": second, "whitePerspective": True}]}})
        self.reply({}, 404)

    def hold(self, token):
        if token not in self.sessions:
            token = str(time.time())
            return self.reply({"status": 410, "token": token, "messages": []})
        seen = self.sessions[token]
        if seen is None:
            self.sessions[token] = len(log)
            messages = [{"event": "phx_reply", "payload": {"status": "ok"}}, {"event": "system", "payload": {"status": "ok"}}]
        else:
            with moved:
                moved.wait_for(lambda: len(log) > seen, timeout=10)
                news = log[seen:]
            if not news:
                return self.reply({"status": 204, "token": token, "messages": []})
            self.sessions[token] = seen + len(news)
            messages = [{"event": "postgres_changes", "payload": {"data": {"table": "games", "record": g.row()}}} for g in news]
        self.reply({"status": 200, "token": token, "messages": [json.dumps(m) for m in messages]})


if __name__ == "__main__":
    threading.Thread(target=play, daemon=True).start()
    ThreadingHTTPServer(("127.0.0.1", PORT), Handler).serve_forever()
