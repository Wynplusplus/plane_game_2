"""Tests for the master server (stdlib unittest): python3 -m unittest master/test_master_server.py"""
import json
import socket
import struct
import threading
import unittest
import urllib.request
import urllib.error
import os, sys
sys.path.insert(0, os.path.dirname(__file__))
import master_server as ms


class FakeGameServer:
    """Answers status queries like a Plane Game 2 server."""
    def __init__(self, info):
        self.sock = socket.socket(socket.AF_INET, socket.SOCK_DGRAM)
        self.sock.bind(("127.0.0.1", 0))
        self.port = self.sock.getsockname()[1]
        self.info = info
        self.running = True
        threading.Thread(target=self.loop, daemon=True).start()

    def loop(self):
        self.sock.settimeout(0.2)
        while self.running:
            try:
                data, addr = self.sock.recvfrom(64)
            except OSError:
                continue
            if data[:5] == b"CTRL?":
                self.sock.sendto(b"CTRL!" + data[5:9] + json.dumps(self.info).encode(), addr)

    def close(self):
        self.running = False
        self.sock.close()


class MasterTest(unittest.TestCase):
    def setUp(self):
        self.httpd = ms.serve("127.0.0.1", 0)
        self.base = "http://127.0.0.1:%d" % self.httpd.server_address[1]
        threading.Thread(target=self.httpd.serve_forever, daemon=True).start()

    def tearDown(self):
        self.httpd.shutdown()
        self.httpd.server_close()

    def post(self, body):
        req = urllib.request.Request(self.base + "/announce", data=json.dumps(body).encode(), headers={"Content-Type": "application/json"})
        try:
            with urllib.request.urlopen(req, timeout=5) as r:
                return r.status
        except urllib.error.HTTPError as e:
            return e.code

    def listing(self):
        with urllib.request.urlopen(self.base + "/servers", timeout=5) as r:
            return json.loads(r.read())

    def test_lists_only_answering_servers(self):
        game = FakeGameServer({"name": "Test\x07 server", "map": "Coast", "players": 3, "max": 16, "password": False, "protocol": 2, "evil": "x" * 100})
        try:
            self.assertEqual(self.post({"port": game.port - 1, "status_port": game.port}), 200)
            lst = self.listing()
            self.assertEqual(len(lst), 1)
            self.assertEqual(lst[0]["name"], "Test server")   # control character removed
            self.assertEqual(lst[0]["players"], 3)
            self.assertNotIn("evil", lst[0])
            # Announcing again at once is refused.
            self.assertEqual(self.post({"port": game.port - 1, "status_port": game.port}), 429)
        finally:
            game.close()
        # A server that doesn't answer is not listed.
        dead = socket.socket(socket.AF_INET, socket.SOCK_DGRAM)
        dead.bind(("127.0.0.1", 0))
        p = dead.getsockname()[1]
        dead.close()
        self.assertEqual(self.post({"port": 30000, "status_port": p}), 502)
        self.assertEqual(len(self.listing()), 1)

    def test_bad_requests(self):
        self.assertEqual(self.post({"nope": 1}), 400)
        self.assertEqual(self.post({"port": 99999}), 400)
        req = urllib.request.Request(self.base + "/announce", data=b"x" * 5000)
        with self.assertRaises(urllib.error.HTTPError) as cm:
            urllib.request.urlopen(req, timeout=5)
        self.assertEqual(cm.exception.code, 400)

    def test_expiry(self):
        reg = ms.Registry()
        reg.update(("1.2.3.4", 1), 2, {"name": "a"}, 0.0)
        reg.prune(ms.EXPIRY + 1.0)
        self.assertEqual(reg.listing(), [])

    def test_per_address_limit(self):
        reg = ms.Registry()
        for p in range(ms.MAX_PER_ADDRESS):
            self.assertTrue(reg.may_announce(("9.9.9.9", 1000 + p), 0.0))
            reg.update(("9.9.9.9", 1000 + p), 1, {}, 0.0)
        self.assertFalse(reg.may_announce(("9.9.9.9", 5000), 0.0))


if __name__ == "__main__":
    unittest.main()
