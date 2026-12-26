import http.server
import os
from pathlib import Path
import subprocess
import sys
import threading
import time


SIZES = {"one/small": 2000, "one/weights/big": 24000000, "two/big": 6000000}
CHUNK = 200000
requests = []
changed = threading.Condition()


class Handler(http.server.BaseHTTPRequestHandler):
    protocol_version = "HTTP/1.1"

    def do_GET(self):
        path = self.path.lstrip("/")
        print("GET entry:", path, flush=True)
        size = SIZES.get(path)
        if size is None:
            self.send_error(404)
            return
        asked = self.headers.get("Range")
        start = int(asked.split("=")[1].split("-")[0]) if asked else 0
        self.send_response(206 if asked else 200)
        self.send_header("ETag", '"1"')
        self.send_header("Accept-Ranges", "bytes")
        self.send_header("Content-Length", str(size - start))
        if asked:
            self.send_header("Content-Range", f"bytes {start}-{size - 1}/{size}")
        self.end_headers()
        name = (path + "\n").encode()
        body = (name * (size // len(name) + 1))[:size]
        at = start
        try:
            while at < size:
                self.wfile.write(body[at:at + CHUNK])
                at = min(size, at + CHUNK)
                if at < size:
                    time.sleep(0.05)
        except (BrokenPipeError, ConnectionResetError):
            self.close_connection = True
        with changed:
            requests.append((path, start, at))
            changed.notify_all()


def complete(*paths):
    with changed:
        if not changed.wait_for(lambda: len(requests) >= len(paths), timeout=90):
            raise TimeoutError(requests)
        if sorted(requests) != sorted((path, 0, SIZES[path]) for path in paths):
            raise RuntimeError(requests)


def host(app, repo):
    env = dict(os.environ, CFFIXED_USER_HOME=str(app.parent))

    def run(*args):
        subprocess.run([app / "Contents/MacOS/Background", *args[:1], repo, *args[1:]], check=True, env=env, timeout=120)

    def reset():
        run("empty")
        requests.clear()

    one = ("one/small", "one/weights/big")
    try:
        run("leave", "0.3", "0")
        run("open", "0.3")
        complete(*one)
        reset()
        run("leave", "0.3")
        complete(*SIZES)
        run("events", "1")
        complete(*SIZES)
        reset()
        run("leave", "0.3", "0")
        complete(*one)
        run("open", "0")
        complete(*one)
        reset()
        run("leave", "0.2", "0")
        run("stop", "0.4")
        run("paused")
        if not any(path == one[1] and start > 0 for path, start, end in requests):
            raise RuntimeError(f"not resumed: {requests}")
        reset()
        run("between")
        complete("two/big")
        reset()
        run("leave", "0.2", "0")
        run("other")
        with changed:
            if not changed.wait_for(lambda: any(path == one[1] for path, start, end in requests), timeout=90):
                raise TimeoutError(requests)
            if not any(path == one[1] and end < SIZES[path] for path, start, end in requests):
                raise RuntimeError(f"old task kept running: {requests}")
        reset()
        run("events", "0")
    finally:
        run("empty")


def simulator(app, repo, bundle, device, own):
    def sim(command, *args):
        return subprocess.check_output(["xcrun", "simctl", command, device, *args], text=True).strip()

    sim("install", app)
    try:
        sim("launch", bundle, "leave", repo)
        log = Path(sim("get_app_container", bundle, "data")) / "Documents/log.txt"
        deadline = time.monotonic() + 90
        events = []
        interrupted = False
        while time.monotonic() < deadline:
            if log.exists():
                text = log.read_text().rpartition("\n")[0]
                events = [line.split(" ", 1) for line in text.splitlines()]
                if any(event.startswith("failed:") for pid, event in events):
                    raise RuntimeError((events, requests))
                if not interrupted and any(event.startswith("left ") for pid, event in events):
                    with changed:
                        interrupted = len(requests) < len(SIZES)
                if any(event == "done" for pid, event in events):
                    break
            time.sleep(0.1)
        launches = [pid for pid, event in events if event == "launch"]
        if not interrupted or len(launches) != 2 or launches[0] == launches[1]:
            raise RuntimeError((events, requests))
        first, second = launches
        launched = ["launch", *(["own com.spotify.other"] if own else []), "answered"]
        expected = [(first, event) for event in launched + ["active", "left"]]
        expected += [(second, event) for event in launched + ["background", "done"]]
        observed = [(pid, "left" if event.startswith("left ") else event) for pid, event in events]
        if observed != expected:
            raise RuntimeError((events, requests))
        complete(*SIZES)
        print("Simulator lifecycle:", events, "transfers:", requests)
    finally:
        sim("uninstall", bundle)


app, bundle, device, own = sys.argv[1:]
with http.server.ThreadingHTTPServer(("127.0.0.1", 0), Handler) as server:
    worker = threading.Thread(target=server.serve_forever)
    worker.start()
    try:
        repo = f"http://127.0.0.1:{server.server_port}/"
        if device:
            simulator(Path(app), repo, bundle, device, own)
        else:
            host(Path(app), repo)
    finally:
        server.shutdown()
        worker.join()
print("PASS background downloads")
