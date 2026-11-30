"""Matchmaker tests (stdlib unittest): cd matchmaker && python3 -m unittest -v"""
import json
import os
import sys
import tempfile
import threading
import time
import unittest
import urllib.error
import urllib.request

sys.path.insert(0, os.path.dirname(__file__))
import matchmaker as mmod

SEEDS = {"hurricane_2c": 35, "spitfire_mk5": 40, "bf109_f4": 40, "fw190_a4": 45, "p51d": 50, "jet": 90}
VERSION = (3, "abc")


class Clock:
    def __init__(self):
        self.t = 1000.0

    def __call__(self):
        return self.t


def make(clock=None, team_size=2, max_wait=60.0):
    db = tempfile.NamedTemporaryFile(suffix=".db", delete=False).name
    mm = mmod.Matchmaker(db, SEEDS, ["coast", "valley"], team_size, max_wait, clock or time.time)
    mm.version = VERSION
    return mm


def idle_server(mm, port):
    with mm.lock:
        mm.servers[port] = {"assignment": None, "match_id": None, "seen": mm.clock(), "waiting": True}


class MatchingTest(unittest.TestCase):
    def test_window_is_ten_points(self):
        self.assertEqual(mmod.ELO_SPREAD, 10)

    def test_full_window_starts_at_once_and_balances(self):
        clock = Clock()
        mm = make(clock)
        idle_server(mm, 24700)
        tickets = [mm.enqueue("1.1.1.%d" % i, a, "P%d" % i, *VERSION)[1]["ticket"]
                   for i, a in enumerate(["p51d", "fw190_a4", "spitfire_mk5", "bf109_f4"])]
        self.assertEqual(mm.form_matches(), 1)
        a = mm.servers[24700]["assignment"]
        self.assertEqual(a["elo"], 50)
        self.assertEqual(sorted(a["allowed"]), ["bf109_f4", "fw190_a4", "p51d", "spitfire_mk5"])   # 50 - 10 = 40: the Hurricane (35) is out
        sums = [sum(SEEDS[p["aircraft"]] for p in a["players"] if p["team"] == t) for t in (0, 1)]
        self.assertLessEqual(abs(sums[0] - sums[1]), 10)
        # Players learn about the match only once the server is ready.
        self.assertEqual(mm.ticket_status(tickets[0])[1]["state"], "waiting")
        mm.server_ready(24700, a["match_id"], "play.example.org")
        st = mm.ticket_status(tickets[0])[1]
        self.assertEqual(st["state"], "matched")
        self.assertEqual(st["address"], "play.example.org")
        self.assertEqual(len(st["join_token"]), 32)

    def test_window_excludes_far_brs_and_waits(self):
        clock = Clock()
        mm = make(clock)
        idle_server(mm, 24700)
        mm.enqueue("1.1.1.1", "jet", "J", *VERSION)
        mm.enqueue("1.1.1.2", "hurricane_2c", "H", *VERSION)
        self.assertEqual(mm.form_matches(), 0)            # not full, nobody waited long
        clock.t += 61
        for t in mm.tickets.values():
            t["seen"] = clock.t
        mm.servers[24700]["seen"] = clock.t
        self.assertEqual(mm.form_matches(), 1)            # the oldest window starts with bots
        a = mm.servers[24700]["assignment"]
        self.assertEqual(len(a["players"]), 1)            # the jet and the Hurricane never mix
        self.assertEqual(sum(1 for t in mm.tickets.values() if t["state"] == "waiting"), 1)

    def test_no_server_no_match_and_version_check(self):
        mm = make()
        for i in range(4):
            mm.enqueue("1.1.1.%d" % i, "p51d", "P", *VERSION)
        self.assertEqual(mm.form_matches(), 0)
        self.assertEqual(mm.enqueue("2.2.2.2", "p51d", "P", 2, "old")[0], 409)
        self.assertEqual(mm.enqueue("2.2.2.2", "nope", "P", *VERSION)[0], 400)

    def test_limits_and_expiry(self):
        clock = Clock()
        mm = make(clock)
        for i in range(mmod.TICKETS_PER_IP):
            self.assertEqual(mm.enqueue("3.3.3.3", "p51d", "P", *VERSION)[0], 200)
        self.assertEqual(mm.enqueue("3.3.3.3", "p51d", "P", *VERSION)[0], 429)
        clock.t += mmod.TICKET_IDLE_EXPIRY + 1
        self.assertEqual(mm.status()["queued"], 0)

    def test_unconfirmed_match_returns_players_to_the_queue(self):
        clock = Clock()
        mm = make(clock)
        idle_server(mm, 24700)
        tickets = [mm.enqueue("1.1.1.%d" % i, "p51d", "P", *VERSION)[1]["ticket"] for i in range(4)]
        mm.form_matches()
        clock.t += mmod.READY_TIMEOUT + 1
        for k in tickets:
            mm.tickets[k]["seen"] = clock.t
        mm.status()
        mm._expire()
        self.assertTrue(all(mm.tickets[k]["state"] == "waiting" for k in tickets))
        self.assertEqual(mm.matches, {})


class RatingTest(unittest.TestCase):
    def _play(self, mm, port, human_aircraft, win):
        idle_server(mm, port)
        mm.enqueue("9.9.9.9", human_aircraft, "H", *VERSION)
        mm.max_wait = 0
        mm.form_matches()
        a = mm.servers[port]["assignment"]
        mm.server_ready(port, a["match_id"], "x")
        team = a["players"][0]["team"]
        pilots = [{"aircraft": human_aircraft, "team": team, "human": True, "kills": 2 if win else 0, "alive": win}]
        pilots += [{"aircraft": "bf109_f4", "team": 1 - team, "human": False, "kills": 0, "alive": not win}] * 2
        code, _ = mm.server_result(port, {"match_id": a["match_id"], "winner": team if win else 1 - team, "pilots": pilots})
        self.assertEqual(code, 200)

    def test_strength_moves_and_elo_steps_slowly(self):
        clock = Clock()
        mm = make(clock)
        for i in range(mmod.MIN_MATCHES):
            self._play(mm, 24700 + i, "p51d", win=True)
        rows = mm.aircraft_rows()
        self.assertGreater(rows["p51d"]["strength"], mmod.START_STRENGTH)
        self.assertEqual(rows["p51d"]["matches"], mmod.MIN_MATCHES)
        self.assertEqual(rows["bf109_f4"]["matches"], 0)        # bots are not rated
        changes = mm.recompute_elo(force=True)
        # Only one aircraft is rated, so it is the mean: no change yet.
        self.assertEqual(changes, {})
        for i in range(mmod.MIN_MATCHES):
            self._play(mm, 25000 + i, "hurricane_2c", win=False)
        changes = mm.recompute_elo(force=True)
        self.assertEqual(changes.get("p51d"), (50, 51))          # one point up
        self.assertEqual(changes.get("hurricane_2c"), (35, 34))  # one point down
        # Daily: no second change until a day has passed; never more than 10 from the seed.
        self.assertEqual(mm.recompute_elo(), {})
        for _ in range(30):
            clock.t += mmod.RECOMPUTE_EVERY + 1
            mm.recompute_elo()
        self.assertLessEqual(mm.elo_table()["p51d"], 60)
        self.assertGreaterEqual(mm.elo_table()["hurricane_2c"], 25)

    def test_pilot_score(self):
        s = mmod.Matchmaker.pilot_score
        self.assertEqual(s({"team": 0, "kills": 0, "alive": True}, 0), 0.75)
        self.assertEqual(s({"team": 0, "kills": 0, "alive": False}, 1), 0.125)
        self.assertEqual(s({"team": 0, "kills": 5, "alive": True}, -1), 0.75)


class HttpTest(unittest.TestCase):
    def setUp(self):
        self.secret = b"0123456789abcdef-secret"
        self.mm = make(team_size=1, max_wait=0)
        self.mm.version = None
        self.httpd = mmod.serve(self.mm, self.secret, "play.test", "127.0.0.1", 0)
        self.base = "http://127.0.0.1:%d" % self.httpd.server_address[1]
        threading.Thread(target=self.httpd.serve_forever, daemon=True).start()

    def tearDown(self):
        self.httpd.shutdown()
        self.httpd.server_close()

    def req(self, method, path, body=None, signed=False, bad_sig=False):
        data = json.dumps(body).encode() if body is not None else None
        headers = {"Content-Type": "application/json"}
        if signed:
            headers["X-Signature"] = "00" * 32 if bad_sig else mmod.sign(self.secret, data)
        r = urllib.request.Request(self.base + path, data=data, method=method, headers=headers)
        try:
            with urllib.request.urlopen(r, timeout=30) as resp:
                return resp.status, json.loads(resp.read())
        except urllib.error.HTTPError as e:
            return e.code, json.loads(e.read())

    def test_full_flow_over_http(self):
        poll = {"port": 24711, "protocol": 3, "content_hash": "h", "time": time.time()}
        self.assertEqual(self.req("POST", "/server/poll", poll, signed=True, bad_sig=True)[0], 403)
        # No server has polled yet: queueing is refused.
        self.assertEqual(self.req("POST", "/queue", {"aircraft": "p51d", "protocol": 3, "content_hash": "h"})[0], 503)
        result = {}
        self.mm.server_poll(24711, 3, "h", hold=0.01)    # registers the version
        t = threading.Thread(target=lambda: result.update(poll=self.req("POST", "/server/poll", dict(poll, time=time.time()), signed=True)))
        t.start()
        time.sleep(0.3)
        code, q = self.req("POST", "/queue", {"aircraft": "p51d", "name": "Ace\x07", "protocol": 3, "content_hash": "h"})
        self.assertEqual(code, 200)
        t.join(25)
        a = result["poll"][1]["assignment"]
        self.assertIsNotNone(a)
        self.assertEqual(a["players"][0]["name"], "Ace")
        self.assertEqual(self.req("GET", "/queue/" + q["ticket"])[1]["state"], "waiting")
        self.assertEqual(self.req("POST", "/server/ready", {"port": 24711, "match_id": a["match_id"], "time": time.time()}, signed=True)[0], 200)
        st = self.req("GET", "/queue/" + q["ticket"])[1]
        self.assertEqual((st["state"], st["address"], st["port"]), ("matched", "play.test", 24711))
        res = {"match_id": a["match_id"], "winner": 0, "pilots": [{"aircraft": "p51d", "team": 0, "human": True, "kills": 1, "alive": True}]}
        self.assertEqual(self.req("POST", "/server/result", {"port": 24711, "result": res, "time": time.time()}, signed=True)[0], 200)
        self.assertEqual(self.req("GET", "/elo")[1]["aircraft"]["p51d"], 50)
        self.assertEqual(self.req("GET", "/br")[1]["aircraft"]["p51d"], 50)    # old name still works
        # Stale signatures are refused.
        self.assertEqual(self.req("POST", "/server/ready", {"port": 24711, "match_id": "x", "time": time.time() - 3600}, signed=True)[0], 403)


if __name__ == "__main__":
    unittest.main()
