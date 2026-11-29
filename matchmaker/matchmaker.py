#!/usr/bin/env python3
"""Plane Game 2 matchmaker: battle-rating matchmaking for the official server.

Players queue with one aircraft. A match takes the highest battle rating (BR) among the
waiting players and everyone within 1.0 below it, up to two full teams; it starts when the
teams are full or the oldest player in the window has waited `max_wait` seconds (bots fill
the empty places). Matches go to idle battle servers (the game's dedicated server in
matchmade mode), which poll this service, build the match, confirm, play it and report the
result. Results update a per-aircraft strength (Elo against the opposing aircraft); once a
day each aircraft's BR moves at most one step toward the BR its strength suggests, within
1.0 of its seed. There are no player accounts.

Standard library only. Usage:
    python3 matchmaker.py --content ../content/core/aircraft --secret-file secret.txt \\
        --public-address play.example.org [--port 8090] [--db matchmaker.db]

Endpoints:
  clients       POST /queue  GET /queue/<ticket>  DELETE /queue/<ticket>  GET /br  GET /status
  battle server POST /server/poll  POST /server/ready  POST /server/result   (HMAC-signed)
"""
import argparse
import hashlib
import hmac
import json
import math
import os
import secrets
import sqlite3
import threading
import time
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer

TEAM_SIZE = 8                # aircraft per team
BR_SPREAD = 1.0              # a match holds BRs in [top - 1.0, top]
MAX_WAIT = 60.0              # s before a match starts with bots filling in
TICKETS_PER_IP = 4
TICKET_IDLE_EXPIRY = 30.0    # s without a poll while waiting
MATCHED_EXPIRY = 300.0       # s a matched ticket stays readable
SERVER_IDLE_EXPIRY = 60.0    # s without a poll before a battle server counts as gone
READY_TIMEOUT = 30.0         # s for a battle server to confirm a match
MATCH_TIMEOUT = 45 * 60.0    # s before a match without a result is abandoned
POLL_HOLD = 20.0             # s a battle server's poll is held open
SIGNATURE_MAX_AGE = 300.0    # s
MAX_BODY = 64 * 1024
# Ratings (C: chosen for slow, stable movement with few players).
START_STRENGTH = 1500.0
K_FACTOR = 8.0
STRENGTH_PER_BR = 150.0      # strength difference worth one whole BR
MIN_MATCHES = 50             # rated matches before an aircraft's BR moves
RECOMPUTE_EVERY = 24 * 3600.0


def round_br(br):
    """Battle ratings go in thirds, written x.0, x.3, x.7."""
    thirds = round(br * 3.0)
    return math.floor(thirds / 3.0) + (0.0, 0.3, 0.7)[int(thirds) % 3]


def br_steps(br):
    return round(br * 3.0)


def sign(secret, body):
    return hmac.new(secret, body, hashlib.sha256).hexdigest()


def clean_name(name):
    s = "".join(ch for ch in str(name)[:24] if ch.isprintable()).strip()
    return s or "Pilot"


class Matchmaker:
    """All state and logic; the HTTP layer only translates requests."""

    def __init__(self, db_path, seeds, maps=("coast", "valley"), team_size=TEAM_SIZE, max_wait=MAX_WAIT, clock=time.time, duration_min=25.0):
        self.lock = threading.Condition()
        self.clock = clock
        self.team_size = team_size
        self.max_wait = max_wait
        self.duration_min = duration_min
        self.maps = list(maps)
        self.tickets = {}          # ticket -> dict
        self.servers = {}          # port -> {seen, version, assignment, match_id}
        self.matches = {}          # match_id -> {server, tickets, created, ready, br}
        self.version = None        # (protocol, content_hash) the battle servers run
        self.match_counter = 0
        self.db = sqlite3.connect(db_path, check_same_thread=False)
        self._init_db(seeds)

    # ---- storage ---------------------------------------------------------------------
    def _init_db(self, seeds):
        c = self.db
        c.execute("CREATE TABLE IF NOT EXISTS aircraft (id TEXT PRIMARY KEY, seed REAL, br REAL, strength REAL, matches INTEGER)")
        c.execute("CREATE TABLE IF NOT EXISTS results (match_id TEXT, time REAL, aircraft TEXT, team INTEGER, human INTEGER, kills INTEGER, ground_kills INTEGER, alive INTEGER, won INTEGER, score REAL)")
        c.execute("CREATE TABLE IF NOT EXISTS br_history (time REAL, aircraft TEXT, br REAL, strength REAL, matches INTEGER)")
        c.execute("CREATE TABLE IF NOT EXISTS meta (key TEXT PRIMARY KEY, value TEXT)")
        for aid, seed in seeds.items():
            row = c.execute("SELECT seed FROM aircraft WHERE id=?", (aid,)).fetchone()
            if row is None:
                c.execute("INSERT INTO aircraft VALUES (?,?,?,?,0)", (aid, seed, seed, START_STRENGTH))
            elif abs(row[0] - seed) > 1e-6:
                # The designers changed the seed: start again from it.
                c.execute("UPDATE aircraft SET seed=?, br=? WHERE id=?", (seed, seed, aid))
        c.commit()

    def br_table(self):
        return {aid: br for aid, br in self.db.execute("SELECT id, br FROM aircraft")}

    def aircraft_rows(self):
        return {r[0]: {"seed": r[1], "br": r[2], "strength": r[3], "matches": r[4]}
                for r in self.db.execute("SELECT id, seed, br, strength, matches FROM aircraft")}

    # ---- clients ---------------------------------------------------------------------
    def enqueue(self, ip, aircraft, name, protocol, content_hash):
        with self.lock:
            self._expire()
            table = self.br_table()
            if aircraft not in table:
                return 400, {"error": "unknown aircraft"}
            if self.version is None:
                return 503, {"error": "no battle servers are online"}
            if (protocol, content_hash) != self.version:
                return 409, {"error": "your game version differs from the official servers; please update"}
            if sum(1 for t in self.tickets.values() if t["ip"] == ip and t["state"] == "waiting") >= TICKETS_PER_IP:
                return 429, {"error": "too many players queued from your address"}
            ticket = secrets.token_hex(12)
            now = self.clock()
            self.tickets[ticket] = {"ip": ip, "aircraft": aircraft, "br": table[aircraft], "name": clean_name(name),
                                    "created": now, "seen": now, "state": "waiting", "result": None}
            self.lock.notify_all()
            return 200, {"ticket": ticket, "br": table[aircraft]}

    def ticket_status(self, ticket):
        with self.lock:
            self._expire()
            t = self.tickets.get(ticket)
            if t is None:
                return 404, {"error": "unknown or expired ticket"}
            t["seen"] = self.clock()
            if t["state"] == "matched":
                return 200, dict(t["result"], state="matched")
            window = [o for o in self.tickets.values() if o["state"] == "waiting" and abs(o["br"] - t["br"]) <= BR_SPREAD + 1e-6]
            return 200, {"state": "waiting", "br": t["br"], "players": len(window),
                         "wait_s": int(self.clock() - t["created"]), "max_wait_s": int(self.max_wait),
                         "servers_idle": sum(1 for s in self.servers.values() if s["assignment"] is None)}

    def cancel(self, ticket):
        with self.lock:
            t = self.tickets.get(ticket)
            if t is None or t["state"] != "waiting":
                return 404, {"error": "not waiting"}
            del self.tickets[ticket]
            return 200, {"cancelled": True}

    # ---- matching --------------------------------------------------------------------
    def _expire(self):
        now = self.clock()
        for k in [k for k, t in self.tickets.items()
                  if (t["state"] == "waiting" and now - t["seen"] > TICKET_IDLE_EXPIRY)
                  or (t["state"] in ("assigned", "matched") and now - t["created"] > MATCH_TIMEOUT)]:
            del self.tickets[k]
        for port in [p for p, s in self.servers.items() if now - s["seen"] > SERVER_IDLE_EXPIRY and s["assignment"] is None]:
            del self.servers[port]
        for mid, m in list(self.matches.items()):
            if not m["ready"] and now - m["created"] > READY_TIMEOUT:
                # The server never confirmed: put the players back in the queue.
                for tk in m["tickets"]:
                    if tk in self.tickets:
                        self.tickets[tk]["state"] = "waiting"
                srv = self.servers.get(m["server"])
                if srv and srv.get("match_id") == mid:
                    srv["assignment"] = None
                    srv["match_id"] = None
                del self.matches[mid]
            elif now - m["created"] > MATCH_TIMEOUT:
                srv = self.servers.get(m["server"])
                if srv and srv.get("match_id") == mid:
                    srv["assignment"] = None
                    srv["match_id"] = None
                del self.matches[mid]

    def form_matches(self):
        """Creates matches for idle battle servers. Returns the number formed."""
        formed = 0
        with self.lock:
            self._expire()
            while True:
                idle = [p for p, s in self.servers.items() if s["assignment"] is None and s.get("waiting")]
                if not idle:
                    break
                group = self._pick_group()
                if not group:
                    break
                self._assign(idle[0], group)
                formed += 1
            if formed:
                self.lock.notify_all()
        return formed

    def _pick_group(self):
        now = self.clock()
        waiting = sorted((t for t in self.tickets.items() if t[1]["state"] == "waiting"),
                         key=lambda kv: (-kv[1]["br"], kv[1]["created"]))
        full = 2 * self.team_size
        for i, (top_key, top) in enumerate(waiting):
            window = [kv for kv in waiting if top["br"] - BR_SPREAD - 1e-6 <= kv[1]["br"] <= top["br"] + 1e-6]
            oldest = min(kv[1]["created"] for kv in window)
            if len(window) >= full or now - oldest >= self.max_wait:
                window.sort(key=lambda kv: kv[1]["created"])   # first come, first served
                return window[:full]
        return None

    def _assign(self, port, group):
        self.match_counter += 1
        match_id = "%d-%s" % (int(self.clock()), secrets.token_hex(4))
        top = max(t["br"] for _, t in group)
        table = self.br_table()
        allowed = sorted(a for a, br in table.items() if top - BR_SPREAD - 1e-6 <= br <= top + 1e-6)
        # Teams: highest BR first, each to the team with the lower BR sum (and room).
        teams = [[], []]
        sums = [0.0, 0.0]
        for key, t in sorted(group, key=lambda kv: -kv[1]["br"]):
            k = 0 if (sums[0], len(teams[0])) <= (sums[1], len(teams[1])) else 1
            if len(teams[k]) >= self.team_size:
                k = 1 - k
            teams[k].append(key)
            sums[k] += t["br"]
        players = []
        for team in (0, 1):
            for key in teams[team]:
                t = self.tickets[key]
                t["state"] = "assigned"
                t["join_token"] = secrets.token_hex(16)
                t["team"] = team
                t["match_id"] = match_id
                players.append({"join_token": t["join_token"], "team": team, "aircraft": t["aircraft"], "name": t["name"]})
        assignment = {"match_id": match_id, "map": self.maps[self.match_counter % len(self.maps)],
                      "br": top, "allowed": allowed, "team_size": self.team_size, "bot_skill": 0.55, "duration_min": self.duration_min,
                      "players": players}
        self.servers[port]["assignment"] = assignment
        self.servers[port]["match_id"] = match_id
        self.matches[match_id] = {"server": port, "tickets": [k for k, _ in group], "created": self.clock(),
                                  "ready": False, "br": top}

    # ---- battle servers --------------------------------------------------------------
    def server_poll(self, port, protocol, content_hash, hold=POLL_HOLD):
        """A battle server asks for work. Returns its assignment, or None after `hold` s."""
        deadline = time.time() + hold
        with self.lock:
            srv = self.servers.setdefault(port, {"assignment": None, "match_id": None})
            srv["seen"] = self.clock()
            srv["version"] = (protocol, content_hash)
            self.version = (protocol, content_hash)
            if srv["assignment"] is not None and self.matches.get(srv["match_id"], {}).get("ready"):
                # It was playing that match and is asking again: the match is over for it.
                srv["assignment"] = None
                srv["match_id"] = None
            srv["waiting"] = True
        self.form_matches()
        with self.lock:
            while srv["assignment"] is None and time.time() < deadline:
                self.lock.wait(min(1.0, max(0.0, deadline - time.time())))
                srv["seen"] = self.clock()
                if srv["assignment"] is None:
                    self.lock.release()
                    try:
                        self.form_matches()
                    finally:
                        self.lock.acquire()
            srv["waiting"] = False
            return srv["assignment"]

    def server_ready(self, port, match_id, address):
        with self.lock:
            m = self.matches.get(match_id)
            if m is None or m["server"] != port:
                return 404, {"error": "unknown match"}
            m["ready"] = True
            for key in m["tickets"]:
                t = self.tickets.get(key)
                if t is not None:
                    t["state"] = "matched"
                    t["result"] = {"address": address, "port": port, "join_token": t["join_token"], "team": t["team"],
                                   "match_id": match_id, "aircraft": t["aircraft"], "br": m["br"]}
                    t["created"] = self.clock()
            self.lock.notify_all()
            return 200, {"ok": True}

    def server_result(self, port, result):
        with self.lock:
            mid = result.get("match_id")
            m = self.matches.pop(mid, None)
            if m is None or m["server"] != port:
                return 404, {"error": "unknown match"}
            srv = self.servers.get(port)
            if srv and srv.get("match_id") == mid:
                srv["assignment"] = None
                srv["match_id"] = None
                srv["waiting"] = False   # idle again once it polls
            for key in m["tickets"]:
                self.tickets.pop(key, None)
            self.record_result(mid, result)
            return 200, {"recorded": True}

    # ---- ratings ---------------------------------------------------------------------
    @staticmethod
    def pilot_score(pilot, winner):
        """0..1: half the team result, half the pilot's own performance."""
        team_part = 0.5 if winner < 0 else (1.0 if pilot["team"] == winner else 0.0)
        lost = 0 if pilot.get("alive", True) else 1
        own = 0.5 + 0.25 * (int(pilot.get("kills", 0)) - lost) + 0.1 * int(pilot.get("ground_kills", 0))
        return 0.5 * team_part + 0.5 * max(0.0, min(1.0, own))

    def record_result(self, match_id, result):
        rows = self.aircraft_rows()
        pilots = [p for p in result.get("pilots", []) if p.get("aircraft") in rows and p.get("team") in (0, 1)]
        winner = int(result.get("winner", -1))
        now = self.clock()
        strength_before = {a: r["strength"] for a, r in rows.items()}
        updates = {}
        for p in pilots:
            score = self.pilot_score(p, winner)
            self.db.execute("INSERT INTO results VALUES (?,?,?,?,?,?,?,?,?,?)",
                            (match_id, now, p["aircraft"], p["team"], 1 if p.get("human") else 0, int(p.get("kills", 0)),
                             int(p.get("ground_kills", 0)), 1 if p.get("alive", True) else 0,
                             1 if p["team"] == winner else 0, score))
            if not p.get("human"):
                continue   # only aircraft flown by people are rated
            opponents = [strength_before[o["aircraft"]] for o in pilots if o["team"] != p["team"]]
            if not opponents:
                continue
            opp = sum(opponents) / len(opponents)
            own = strength_before[p["aircraft"]]
            expected = 1.0 / (1.0 + 10.0 ** ((opp - own) / 400.0))
            u = updates.setdefault(p["aircraft"], [0.0, 0])
            u[0] += K_FACTOR * (score - expected)
            u[1] += 1
        for aid, (delta, n) in updates.items():
            self.db.execute("UPDATE aircraft SET strength=strength+?, matches=matches+? WHERE id=?", (delta, n, aid))
        self.db.commit()

    def recompute_br(self, force=False):
        """Moves each aircraft's BR at most one step toward its strength's BR. Daily."""
        now = self.clock()
        last = self.db.execute("SELECT value FROM meta WHERE key='last_recompute'").fetchone()
        if not force and last and now - float(last[0]) < RECOMPUTE_EVERY:
            return {}
        rows = self.aircraft_rows()
        rated = [r["strength"] for r in rows.values() if r["matches"] >= MIN_MATCHES]
        changes = {}
        if rated:
            mean = sum(rated) / len(rated)
            for aid, r in rows.items():
                if r["matches"] < MIN_MATCHES:
                    continue
                offset = max(-BR_SPREAD, min(BR_SPREAD, (r["strength"] - mean) / STRENGTH_PER_BR))
                target = round_br(r["seed"] + offset)
                step = br_steps(target) - br_steps(r["br"])
                if step != 0:
                    new = round_br((br_steps(r["br"]) + (1 if step > 0 else -1)) / 3.0)
                    self.db.execute("UPDATE aircraft SET br=? WHERE id=?", (new, aid))
                    changes[aid] = (r["br"], new)
        for aid, r in self.aircraft_rows().items():
            self.db.execute("INSERT INTO br_history VALUES (?,?,?,?,?)", (now, aid, r["br"], r["strength"], r["matches"]))
        self.db.execute("INSERT OR REPLACE INTO meta VALUES ('last_recompute', ?)", (str(now),))
        self.db.commit()
        return changes

    def status(self):
        with self.lock:
            self._expire()
            return {"queued": sum(1 for t in self.tickets.values() if t["state"] == "waiting"),
                    "servers": len(self.servers),
                    "servers_idle": sum(1 for s in self.servers.values() if s["assignment"] is None),
                    "matches": len(self.matches)}


def load_seeds(content_dir):
    seeds = {}
    for f in sorted(os.listdir(content_dir)):
        if f.endswith(".json"):
            with open(os.path.join(content_dir, f)) as fh:
                d = json.load(fh)
            seeds[d["id"]] = float(d.get("battle_rating", 3.0))
    return seeds


def make_handler(mm, secret, public_address):
    class Handler(BaseHTTPRequestHandler):
        server_version = "PlaneGame2Matchmaker/1"

        def log_message(self, fmt, *args):
            pass

        def _json(self, code, obj):
            body = json.dumps(obj).encode()
            self.send_response(code)
            self.send_header("Content-Type", "application/json")
            self.send_header("Content-Length", str(len(body)))
            self.end_headers()
            self.wfile.write(body)

        def _body(self):
            try:
                n = int(self.headers.get("Content-Length", "0"))
            except ValueError:
                return None, b""
            if n < 0 or n > MAX_BODY:
                return None, b""
            raw = self.rfile.read(n)
            try:
                return json.loads(raw or b"{}"), raw
            except ValueError:
                return None, raw

        def _signed(self, raw, data):
            """Battle-server requests carry X-Signature = HMAC-SHA256(secret, body) and a fresh time."""
            sig = self.headers.get("X-Signature", "")
            if not hmac.compare_digest(sig, sign(secret, raw)):
                return False
            try:
                return abs(time.time() - float(data.get("time", 0))) < SIGNATURE_MAX_AGE
            except (TypeError, ValueError):
                return False

        def do_GET(self):
            path = self.path.split("?")[0]
            if path == "/br":
                return self._json(200, {"aircraft": mm.br_table()})
            if path == "/status":
                return self._json(200, mm.status())
            if path.startswith("/queue/"):
                return self._json(*mm.ticket_status(path[len("/queue/"):]))
            self._json(404, {"error": "not found"})

        def do_DELETE(self):
            path = self.path.split("?")[0]
            if path.startswith("/queue/"):
                return self._json(*mm.cancel(path[len("/queue/"):]))
            self._json(404, {"error": "not found"})

        def do_POST(self):
            data, raw = self._body()
            if not isinstance(data, dict):
                return self._json(400, {"error": "bad body"})
            if self.path == "/queue":
                return self._json(*mm.enqueue(self.client_address[0], str(data.get("aircraft", "")), data.get("name", ""),
                                              data.get("protocol"), data.get("content_hash")))
            if self.path.startswith("/server/"):
                if not self._signed(raw, data):
                    return self._json(403, {"error": "bad signature"})
                try:
                    port = int(data["port"])
                except (KeyError, TypeError, ValueError):
                    return self._json(400, {"error": "need port"})
                if self.path == "/server/poll":
                    a = mm.server_poll(port, data.get("protocol"), data.get("content_hash"))
                    return self._json(200, {"assignment": a})
                if self.path == "/server/ready":
                    return self._json(*mm.server_ready(port, str(data.get("match_id")), public_address))
                if self.path == "/server/result":
                    return self._json(*mm.server_result(port, data.get("result", {})))
            self._json(404, {"error": "not found"})

    return Handler


def serve(mm, secret, public_address, bind="0.0.0.0", port=8090):
    httpd = ThreadingHTTPServer((bind, port), make_handler(mm, secret, public_address))
    httpd.daemon_threads = True
    return httpd


def main():
    ap = argparse.ArgumentParser(description=__doc__.splitlines()[0])
    ap.add_argument("--bind", default="0.0.0.0")
    ap.add_argument("--port", type=int, default=8090)
    ap.add_argument("--db", default="matchmaker.db")
    ap.add_argument("--content", required=True, help="folder of aircraft JSON files (content/core/aircraft)")
    ap.add_argument("--secret-file", required=True, help="shared secret with the battle servers")
    ap.add_argument("--public-address", required=True, help="address players use to reach the battle servers")
    ap.add_argument("--maps", default="coast,valley")
    ap.add_argument("--team-size", type=int, default=TEAM_SIZE)
    ap.add_argument("--max-wait", type=float, default=MAX_WAIT)
    ap.add_argument("--duration-min", type=float, default=25.0, help="match length (shorter for tests)")
    args = ap.parse_args()
    with open(args.secret_file, "rb") as f:
        secret = f.read().strip()
    if len(secret) < 16:
        raise SystemExit("the secret must be at least 16 characters")
    mm = Matchmaker(args.db, load_seeds(args.content), args.maps.split(","), args.team_size, args.max_wait,
                    duration_min=args.duration_min)

    def housekeeping():
        while True:
            time.sleep(5.0)
            mm.form_matches()
            changes = mm.recompute_br()
            if changes:
                print("BR changes:", changes, flush=True)

    threading.Thread(target=housekeeping, daemon=True).start()
    httpd = serve(mm, secret, args.public_address, args.bind, args.port)
    print("Plane Game 2 matchmaker on %s:%d" % (args.bind, args.port), flush=True)
    httpd.serve_forever()


if __name__ == "__main__":
    main()
