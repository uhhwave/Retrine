"""Run a harness with loopback SponsorBlock servers, never a live database."""
import hashlib
import json
import subprocess
import sys
import threading
from contextlib import ExitStack, contextmanager
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer
from urllib.parse import parse_qs, urlsplit

REFUSALS = {
    403: "Submission rejected due to a tip from a moderator: mock reason",
    409: "Segment has already been submitted before.",
    429: "Submission already in progress",
    502: "<html><body>Bad gateway</body></html>",
}
EPISODE = "0123456789ABCDEFGHIJKL"


class Handler(BaseHTTPRequestHandler):
    def answer(self, status, body=""):
        data = body.encode()
        self.send_response(status)
        self.send_header("Content-Length", str(len(data)))
        self.end_headers()
        self.wfile.write(data)

    def do_GET(self):
        if self.path == "/_last":
            return self.answer(200, json.dumps(self.server.last))
        if self.path == "/_release":
            self.server.release.set()
            return self.answer(200)
        if self.path.startswith("/api/skipSegments/"):
            prefix = urlsplit(self.path).path.rsplit("/", 1)[1]
            if hashlib.sha256(EPISODE.encode()).hexdigest().startswith(prefix):
                asked = json.loads(parse_qs(urlsplit(self.path).query).get("actionTypes", ['["skip"]'])[0])
                with self.server.lock:
                    voted_out = self.server.voted_out.copy()
                segments = [{"segment": [s, e], "category": c, "actionType": a, "UUID": f"{'drop' if a == 'mute' else 'mock'}-{c}-{a}"}
                            for s, e, c, a in ((60, 90, "sponsor", "skip"), (200, 230, "selfpromo", "skip"),
                                               (300, 330, "intro", "mute"), (0, 0, "sponsor", "full"))
                            if a in asked and f"mock-{c}-{a}" not in voted_out]
                return self.answer(200, json.dumps([{"videoID": EPISODE, "segments": segments}]))
        self.answer(404, "Not Found")

    def do_POST(self):
        url = urlsplit(self.path)
        query = {k: v[0] for k, v in parse_qs(url.query).items()}
        raw = self.rfile.read(int(self.headers.get("Content-Length") or 0))
        body = json.loads(raw) if raw else None
        with self.server.lock:
            self.server.last = dict(path=url.path, query=query, body=body, agent=self.headers.get("User-Agent"),
                                    count=self.server.last.get("count", 0) + 1)
        if url.path == "/api/skipSegments":
            target, user = body.get("videoID", ""), body.get("userID", "")
            if not target or not isinstance(body.get("segments"), list) or not body["segments"]:
                return self.answer(400, "Bad Request: missing videoID or segments")
        elif url.path == "/api/voteOnSponsorTime":
            target, user = query.get("UUID", ""), query.get("userID", "")
            if not target or ("type" in query) == ("category" in query):
                return self.answer(400, "Bad Request: UUID and one of type or category")
        else:
            return self.answer(404, "Not Found")
        if target.startswith("redirect:"):
            self.send_response(307)
            self.send_header("Location", target[9:] + self.path)
            self.send_header("Content-Length", "0")
            return self.end_headers()
        if target.startswith("drop"):
            self.close_connection = True
            return
        if target.startswith("slow") and not self.server.release.wait(15):
            return self.answer(504)
        if len(user) < 30:
            return self.answer(400, "No valid userID. userID must be at least 30 characters long")
        if target.startswith("refuse"):
            status = int(target[6:].lstrip("-")[:3])
            return self.answer(status, REFUSALS[status])
        if query.get("type") == "0":
            with self.server.lock:
                self.server.voted_out.add(target)
        self.answer(200, "[]" if url.path == "/api/skipSegments" else "")

    def log_message(self, *args):
        pass


@contextmanager
def mock():
    with ThreadingHTTPServer(("127.0.0.1", 0), Handler) as server:
        server.last = {}
        server.lock = threading.Lock()
        server.voted_out = set()
        server.release = threading.Event()
        thread = threading.Thread(target=server.serve_forever)
        thread.start()
        try:
            yield f"http://127.0.0.1:{server.server_port}"
        finally:
            server.release.set()
            server.shutdown()
            thread.join()


if __name__ == "__main__":
    with ExitStack() as stack:
        addresses = [stack.enter_context(mock()) for _ in range(int(sys.argv[1]))]
        sys.exit(subprocess.call(sys.argv[2:] + addresses))
