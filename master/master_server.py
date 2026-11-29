#!/usr/bin/env python3
"""Plane Game 2 master server: the list behind the in-game server browser.

Game servers POST /announce {"port": <game port>, "status_port": <udp>} every 30 s. The
master does not trust what they say: it sends a UDP status query to the announcing address
and lists the server only if it answers, with the info from that answer. Entries expire
90 s after the last successful check. Clients GET /servers for the JSON list.

Standard library only. Usage:
    python3 master_server.py [--bind 0.0.0.0] [--port 8080]
Put it behind a reverse proxy for HTTPS if you like; it only needs one HTTP port, and
outbound UDP to the game servers' status ports.
"""
import argparse
import json
import os
import socket
import struct
import threading
import time
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer

EXPIRY = 90.0              # s without a successful check before a server drops off
ANNOUNCE_INTERVAL = 10.0   # s: at most one announce per address+port in this time
MAX_PER_ADDRESS = 8        # servers listed per IP address
MAX_SERVERS = 2000
QUERY_TIMEOUT = 2.0
MAX_BODY = 1024
LIST_FIELDS = ("name", "map", "map_id", "players", "bots", "max", "password", "protocol", "version", "time_left")


class Registry:
    def __init__(self):
        self.lock = threading.Lock()
        self.servers = {}        # (ip, port) -> {"seen": t, "status_port": n, "info": {...}}
        self.last_announce = {}  # (ip, port) -> t

    def prune(self, now):
        with self.lock:
            for key in [k for k, v in self.servers.items() if now - v["seen"] > EXPIRY]:
                del self.servers[key]
            if len(self.last_announce) > MAX_SERVERS * 4:
                self.last_announce.clear()

    def may_announce(self, key, now):
        with self.lock:
            last = self.last_announce.get(key, float("-inf"))
            if now - last < ANNOUNCE_INTERVAL:
                return False
            if key not in self.servers:
                same_ip = sum(1 for (ip, _) in self.servers if ip == key[0])
                if same_ip >= MAX_PER_ADDRESS or len(self.servers) >= MAX_SERVERS:
                    return False
            self.last_announce[key] = now
            return True

    def update(self, key, status_port, info, now):
        with self.lock:
            self.servers[key] = {"seen": now, "status_port": status_port, "info": info}

    def listing(self):
        with self.lock:
            out = []
            for (ip, port), v in self.servers.items():
                entry = {"address": ip, "port": port, "status_port": v["status_port"]}
                for f in LIST_FIELDS:
                    if f in v["info"]:
                        entry[f] = v["info"][f]
                out.append(entry)
            return out


def query_status(ip, status_port, timeout=QUERY_TIMEOUT):
    """Sends a status query; returns the info dict or None."""
    nonce = int.from_bytes(os.urandom(4), "little")
    sock = socket.socket(socket.AF_INET6 if ":" in ip else socket.AF_INET, socket.SOCK_DGRAM)
    sock.settimeout(timeout)
    try:
        sock.sendto(b"CTRL?" + struct.pack("<I", nonce), (ip, status_port))
        deadline = time.monotonic() + timeout
        while time.monotonic() < deadline:
            data, addr = sock.recvfrom(4096)
            if addr[0] != ip or len(data) < 10 or data[:5] != b"CTRL!":
                continue
            if struct.unpack("<I", data[5:9])[0] != nonce:
                continue
            info = json.loads(data[9:].decode("utf-8"))
            return info if isinstance(info, dict) else None
    except (OSError, ValueError, UnicodeDecodeError):
        return None
    finally:
        sock.close()
    return None


def clean_info(info):
    out = {}
    for f in LIST_FIELDS:
        v = info.get(f)
        if isinstance(v, str):
            out[f] = "".join(ch for ch in v[:64] if ch.isprintable())
        elif isinstance(v, bool) or (isinstance(v, (int, float)) and abs(v) < 1e9):
            out[f] = v
    return out


def make_handler(registry):
    class Handler(BaseHTTPRequestHandler):
        server_version = "PlaneGame2Master/1"

        def log_message(self, fmt, *args):  # quiet; errors still go to stderr
            pass

        def _json(self, code, obj):
            body = json.dumps(obj).encode()
            self.send_response(code)
            self.send_header("Content-Type", "application/json")
            self.send_header("Content-Length", str(len(body)))
            self.end_headers()
            self.wfile.write(body)

        def do_GET(self):
            if self.path.split("?")[0] in ("/servers", "/servers/"):
                registry.prune(time.time())
                self._json(200, registry.listing())
            else:
                self._json(404, {"error": "not found"})

        def do_POST(self):
            if self.path != "/announce":
                return self._json(404, {"error": "not found"})
            try:
                length = int(self.headers.get("Content-Length", "0"))
            except ValueError:
                length = -1
            if length <= 0 or length > MAX_BODY:
                return self._json(400, {"error": "bad body"})
            try:
                data = json.loads(self.rfile.read(length))
                port = int(data["port"])
                status_port = int(data.get("status_port", port + 1))
            except (ValueError, KeyError, TypeError):
                return self._json(400, {"error": "need port"})
            if not (1 <= port <= 65535 and 1 <= status_port <= 65535):
                return self._json(400, {"error": "bad port"})
            ip = self.client_address[0]
            key = (ip, port)
            now = time.time()
            if not registry.may_announce(key, now):
                return self._json(429, {"error": "too often"})
            info = query_status(ip, status_port)
            if info is None:
                return self._json(502, {"error": "no answer on the status port %d" % status_port})
            registry.update(key, status_port, clean_info(info), now)
            self._json(200, {"listed": True})

    return Handler


def serve(bind="0.0.0.0", port=8080):
    registry = Registry()
    httpd = ThreadingHTTPServer((bind, port), make_handler(registry))
    httpd.registry = registry
    return httpd


def main():
    ap = argparse.ArgumentParser(description=__doc__.splitlines()[0])
    ap.add_argument("--bind", default="0.0.0.0")
    ap.add_argument("--port", type=int, default=8080)
    args = ap.parse_args()
    httpd = serve(args.bind, args.port)
    print("Plane Game 2 master server on %s:%d" % (args.bind, args.port), flush=True)
    httpd.serve_forever()


if __name__ == "__main__":
    main()
