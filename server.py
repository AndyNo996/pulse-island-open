"""Loopback-only HTTP bridge. Requires Python 3.9+ and no pip packages."""
from __future__ import annotations

import argparse
import http.client
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer
import json
from pathlib import Path
import secrets
import threading
import time
from urllib.parse import parse_qs, urlsplit
import webbrowser

import board

HOST = "127.0.0.1"
PORT = 49481
PRODUCT = b"pulse-island-open-v1"
WEB = Path(__file__).resolve().parent / "web"
ASSETS = {
    "/": ("index.html", "text/html; charset=utf-8"),
    "/board.css": ("board.css", "text/css; charset=utf-8"),
    "/app.js": ("app.js", "text/javascript; charset=utf-8"),
}


class Service(ThreadingHTTPServer):
    daemon_threads = True

    def __init__(self, port=PORT, home=None, redact=False):
        self.home = home
        self.redact = redact
        self.key = secrets.token_urlsafe(24)
        self.lock = threading.Lock()
        self.cache = {}
        super().__init__((HOST, port), Handler)

    def tasks(self, privacy=False):
        with self.lock:
            redact = self.redact or privacy
            entry = self.cache.get(redact)
            if entry is None or time.monotonic() - entry[0] >= 0.75:
                data = board.snapshot(self.home, redact=redact)
                result = json.dumps(data, ensure_ascii=False, separators=(",", ":")).encode()
                self.cache[redact] = time.monotonic(), result
            return self.cache[redact][1]

    def handle_error(self, request, client_address):
        # Do not log URLs, filesystem paths, thread names or request headers.
        pass


class Handler(BaseHTTPRequestHandler):
    server_version = "PulseIsland"
    sys_version = ""
    timeout = 8

    def log_message(self, *args):
        pass

    def send_bytes(self, status=200, body=b"", mime="text/plain"):
        self.send_response(status)
        for key, value in {
            "Content-Type": mime, "Content-Length": str(len(body)), "Cache-Control": "no-store",
            "Referrer-Policy": "no-referrer", "Cross-Origin-Resource-Policy": "same-origin",
            "X-Frame-Options": "DENY", "X-Content-Type-Options": "nosniff",
            "X-Robots-Tag": "noindex",
            "Content-Security-Policy": (
                "default-src 'none'; script-src 'self'; style-src 'self' 'unsafe-inline'; "
                "img-src 'self' data:; font-src 'self'; connect-src 'self'; "
                "frame-ancestors 'none'; base-uri 'none'; form-action 'none'"
            ),
        }.items():
            self.send_header(key, value)
        self.end_headers()
        self.wfile.write(body)

    def do_GET(self):
        host = f"{HOST}:{self.server.server_port}"
        if self.headers.get_all("Host") != [host] or self.headers.get("Origin", "http://" + host) != "http://" + host:
            return self.send_bytes(403)
        try:
            target = urlsplit(self.path)
            query = parse_qs(target.query, max_num_fields=16)
        except ValueError:
            return self.send_bytes(400)
        path = target.path
        if path == "/health":
            return self.send_bytes(body=PRODUCT)
        if path == "/api/tasks":
            key = self.headers.get("X-Pulse", "")
            if (self.headers.get("Sec-Fetch-Site", "same-origin") != "same-origin" or
                    not key.isascii() or not secrets.compare_digest(key, self.server.key)):
                return self.send_bytes(403)
            try:
                data = self.server.tasks("1" in query.get("privacy", ()))
            except (OSError, ValueError, TypeError, RuntimeError):
                return self.send_bytes(503)
            return self.send_bytes(200, data, "application/json; charset=utf-8")
        if path not in ASSETS:
            return self.send_bytes(404)
        name, mime = ASSETS[path]
        try:
            data = (WEB / name).read_bytes()
        except OSError:
            return self.send_bytes(404)
        if path == "/":
            data = data.replace(b"__LOCAL_KEY__", self.server.key.encode())
        return self.send_bytes(200, data, mime)


def existing(port):
    conn = http.client.HTTPConnection(HOST, port, timeout=1)
    try:
        conn.request("GET", "/health")
        return conn.getresponse().read(64) == PRODUCT
    except (OSError, http.client.HTTPException):
        return False
    finally:
        conn.close()


def main():
    parser = argparse.ArgumentParser(description="Pulse Island Open · 本机任务看板")
    parser.add_argument("--port", type=int, default=PORT, help="Port for stand-alone web use")
    parser.add_argument("--open", action="store_true", help="Open the browser")
    parser.add_argument("--redact", action="store_true", help="Omit task names from the API")
    args = parser.parse_args()
    if not 1 <= args.port <= 65535:
        parser.error("Port out of range")
    url = f"http://{HOST}:{args.port}/"
    try:
        service = Service(args.port, redact=args.redact)
    except OSError:
        if existing(args.port) and not args.redact:
            print("Already running · 已在运行", url)
            if args.open:
                webbrowser.open(url)
            return
        parser.error("Port unavailable · 端口不可用")
    print("Pulse Island Open", url, "\nStop with Control-C · 按 Control-C 停止", flush=True)
    if args.open:
        threading.Timer(0.2, webbrowser.open, (url,)).start()
    with service:
        try:
            service.serve_forever()
        except KeyboardInterrupt:
            pass


if __name__ == "__main__":
    main()

