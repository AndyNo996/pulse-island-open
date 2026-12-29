import http.client
import json
import re
import threading
import unittest

from test_board import Fixture
from server import HOST, Service


class TestHTTP(Fixture):
    def setUp(self):
        super().setUp()
        self.http = Service(0, self.home)
        self.thread = threading.Thread(target=self.http.serve_forever, kwargs={"poll_interval": 0.02})
        self.thread.start()
        self.addCleanup(self.http.server_close)
        self.addCleanup(self.thread.join)
        self.addCleanup(self.http.shutdown)

    def fetch(self, path, headers=None, method="GET"):
        client = http.client.HTTPConnection(HOST, self.http.server_port, timeout=4)
        try:
            client.request(method, path, headers=headers or {})
            response = client.getresponse()
            return response.status, response.read()
        finally:
            client.close()

    def test_frontend_and_token(self):
        code, page = self.fetch("/?lang=en")
        self.assertEqual(code, 200)
        key = re.search(rb'<meta name="pulse" content="([A-Za-z0-9_-]{32})">', page)[1].decode()
        headers = {"X-Pulse": key}
        for asset in ("/app.js", "/board.css"):
            self.assertEqual(self.fetch(asset)[0], 200)
        for privacy in (False, True, False):
            code, body = self.fetch("/api/tasks?privacy=" + str(int(privacy)), headers)
            self.assertEqual(code, 200)
            task = json.loads(body)["tasks"][0]
            self.assertIs(task["unread"], True)
            self.assertEqual(task["title"], "" if privacy else "A new nebula")

    def test_reject_non_local_requests_and_mutations(self):
        auth = {"X-Pulse": self.http.key}
        for headers in ({}, {"X-Pulse": "invalid"}, {**auth, "Host": "example.invalid"},
                        {**auth, "Origin": "https://example.invalid"},
                        {**auth, "Sec-Fetch-Site": "cross-site"}):
            self.assertEqual(self.fetch("/api/tasks", headers)[0], 403)
        self.assertEqual(self.fetch("/api/tasks", auth, "POST")[0], 501)
        for path in ("/../board.py", "/api/mark-read", "/state_5.sqlite"):
            self.assertEqual(self.fetch(path, auth)[0], 404)


if __name__ == "__main__":
    unittest.main()
