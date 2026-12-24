#!/usr/bin/env python3
"""Run the artist listeners contract."""
from contextlib import ExitStack
import os
from pathlib import Path
import runpy
import subprocess
import tempfile

ROOT = Path(__file__).resolve().parents[2]


def run(*args, **kwargs):
    return subprocess.run(args, check=True, text=True, **kwargs)


def check_case(device, enabled, hidden, shown):
    result = subprocess.run([
        "xcrun", "simctl", "launch", "--console", "--terminate-running-process",
        device, "com.vojta.artistharness", "verify-listeners",
        *(["expect-listeners"] if shown else []),
        *(["-spotifyglass.redesign.artist.listenersInAbout", enabled] if enabled else []),
        "-spotifyglass.redesign.artist.hide.about", hidden,
        "-spotifyglass.redesign.artist.logo", "NO",
        "-spotifyglass.redesign.artist.motion", "NO"],
        capture_output=True, text=True, timeout=60)
    log = result.stdout + result.stderr
    print(log, flush=True)
    if result.returncode or "[harness] PASS artist listeners:" not in log or "[harness] FAIL" in log:
        raise RuntimeError(f"listeners option={enabled} hideAbout={hidden} failed ({result.returncode})")


def main():
    with ExitStack() as stack:
        workspace = Path(stack.enter_context(tempfile.TemporaryDirectory(prefix="artist-listeners-")))
        env = dict(os.environ, HARNESS_BUILD_DIR=str(workspace / "normal"))
        run("sh", str(ROOT / "harness/artist/build.sh"), env=env, cwd=ROOT)
        # Boot only for the device checks, not while the builds are running.
        simulator = runpy.run_path(str(ROOT / "harness/sim-pool.py"))["simulator"]
        device = stack.enter_context(simulator("create", "Artist listeners check"))
        app = workspace / "normal/ArtistHarness.app"
        run("xcrun", "simctl", "install", device, str(app))
        for case in (("YES", "NO", False), (None, "NO", True), ("YES", "YES", True)):
            check_case(device, *case)


if __name__ == "__main__":
    main()
