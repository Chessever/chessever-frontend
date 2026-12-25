#!/usr/bin/env python3
"""Stands in for the live feed so the watch app runs without any key.

Replays Erdogmus - Niemann from watch/fixtures/rules.json, one move every
few seconds, through the same reads and held requests as production:

  python3 -I watch/tools/stub_server.py [seconds per move] [first move]
  simctl launch <watch> com.chessever.app.watchkitapp -part live -feed http://127.0.0.1:8099
"""
import json
import sys
import threading
import time
from datetime import datetime, timedelta, timezone
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer
from pathlib import Path
from urllib.parse import parse_qs, urlparse

PACE = float(sys.argv[1]) if len(sys.argv) > 1 else 4
FIRST = int(sys.argv[2]) if len(sys.argv) > 2 else 38
GAME = json.loads((Path(__file__).parents[1] / "fixtures/rules.json").read_text())["games"][0]
MOVES = GAME["positions"]
moved = threading.Condition()
at, since = FIRST, datetime.now(timezone.utc)


def iso(t):
    return t.isoformat()


def row():
    m, before = MOVES[at], MOVES[max(at - 1, 0)]
    white = at % 2 == 1
    over = at == len(MOVES) - 1
    clocks = (m.get("clock"), before.get("clock")) if white else (before.get("clock"), m.get("clock"))
    return {
        "id": "stub", "round_id": "round", "fen": m["fen"], "last_move": m["uci"],
        "status": "1-0" if over else "*", "last_move_time": iso(since),
        "last_clock_white": clocks[0], "last_clock_black": clocks[1],
        "players": [{"name": "Erdogmus, Yagiz Kaan", "title": "GM", "rating": 2579, "fideId": 44599790, "fed": "TUR"},
                    {"name": "Niemann, Hans Moke", "title": "GM", "rating": 2712, "fideId": 2093596, "fed": "USA"}],
    }


def play():
    global at, since
    while at < len(MOVES) - 1:
        time.sleep(PACE)
        with moved:
            at, since = at + 1, datetime.now(timezone.utc)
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

    def log_message(self, fmt, *args):
        print(f"{time.strftime('%H:%M:%S')} {self.command} {urlparse(self.path).path} {args[1]}", flush=True)

    def do_POST(self):
        self.rfile.read(int(self.headers.get("Content-Length", 0)))
        self.sessions[self.headers["X-Phoenix-Longpoll-Token"]] = None
        self.reply({"status": 200})

    def do_GET(self):
        url = urlparse(self.path)
        query = {k: v[0] for k, v in parse_qs(url.query).items()}
        table = url.path.rsplit("/", 1)[-1]
        if table == "longpoll":
            return self.hold(query.get("token"))
        if table == "settings":
            return self.reply([{"live_round_ids": ["round"]}])
        if table == "games":
            if query.get("select") == "pgn":
                return self.reply([{"pgn": GAME["pgn"]}])
            return self.reply([row()])
        if table == "rounds":
            start = datetime.now(timezone.utc) + timedelta(hours=20, minutes=23)
            return self.reply([{"name": "Round 1", "starts_at": iso(start), "tours": {"name": "World Rapid", "avg_elo": 2650}}])
        if table == "eval":
            for m in MOVES:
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
            self.sessions[token] = at
            messages = [{"event": "phx_reply", "payload": {"status": "ok"}}, {"event": "system", "payload": {"status": "ok"}}]
        else:
            with moved:
                moved.wait_for(lambda: at != seen, timeout=10)
            if at == seen:
                return self.reply({"status": 204, "token": token, "messages": []})
            self.sessions[token] = at
            messages = [{"event": "postgres_changes", "payload": {"data": {"table": "games", "record": row()}}}]
        self.reply({"status": 200, "token": token, "messages": [json.dumps(m) for m in messages]})


if __name__ == "__main__":
    threading.Thread(target=play, daemon=True).start()
    ThreadingHTTPServer(("127.0.0.1", 8099), Handler).serve_forever()
