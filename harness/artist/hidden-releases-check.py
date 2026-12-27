#!/usr/bin/env python3
"""Run the artist hidden releases contract (hidden-releases-check.h) on a disposable simulator."""
from contextlib import ExitStack
import os
from pathlib import Path
import runpy
import shutil
import subprocess
import tempfile

ROOT = Path(__file__).resolve().parents[2]


def run(*args, **kwargs):
    return subprocess.run(args, check=True, text=True, **kwargs)


def main():
    with ExitStack() as stack:
        workspace = Path(stack.enter_context(tempfile.TemporaryDirectory(prefix="artist-hidden-releases-")))
        run("sh", str(ROOT / "harness/artist/build.sh"), env=dict(os.environ, HARNESS_BUILD_DIR=str(workspace)), cwd=ROOT)
        for locale in ("uk", "ko"):
            shutil.copytree(ROOT / f"tweak/layout/Library/Application Support/Retrine.bundle/{locale}.lproj",
                            workspace / f"ArtistHarness.app/Retrine.bundle/{locale}.lproj")
        simulator = runpy.run_path(str(ROOT / "harness/sim-pool.py"))["simulator"]
        device = stack.enter_context(simulator("create", "Artist hidden releases check"))
        run("xcrun", "simctl", "install", device, str(workspace / "ArtistHarness.app"))
        for mode in ("sections", "play", "hidden-releases", "releases", "releases-native",
                     "discography", "discography-uk", "discography-ko", "discography-featured"):
            localized = {"discography-uk": "8", "discography-ko": "2"}.get(mode)
            featured = mode == "discography-featured"
            result = subprocess.run([
                "xcrun", "simctl", "launch", "--console", "--terminate-running-process", device, "com.vojta.artistharness",
                "verify-discography" if localized or featured else f"verify-{mode}", "-AppleLanguages", "(en)",
                "-spotifyglass.redesign", "NO" if mode == "releases-native" else "YES",
                "-spotifyglass.redesign.artist.featuredReleases", "YES" if featured else "NO",
                "-spotifyglass.language", localized or "1",
                "-spotifyglass.redesign.artist.logo", "NO", "-spotifyglass.redesign.artist.motion", "NO"],
                capture_output=True, text=True, timeout=120)
            log = result.stdout + result.stderr
            print(log, flush=True)
            marker = f"[harness] PASS artist {mode.replace('-', ' ')}" + (" " if mode == "play" else ":")
            if result.returncode or marker not in log or "[harness] FAIL" in log:
                raise SystemExit(f"{mode} check failed ({result.returncode})")


if __name__ == "__main__":
    main()
