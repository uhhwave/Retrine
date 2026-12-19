"""Exercise the three native row owners on one disposable device."""
import argparse
from contextlib import nullcontext
import json
import os
from pathlib import Path
import runpy
import subprocess
import tempfile

ROOT = Path(__file__).resolve().parents[2]


def run(*args, **kwargs):
    return subprocess.run(args, cwd=ROOT, check=True, text=True, **kwargs)


def simulator_profile(runtimes, device_types):
    phones = {t["identifier"] for t in device_types if t["productFamily"] == "iPhone"}
    candidates = [(tuple(map(int, r["version"].split("."))), r)
                  for r in runtimes if r["isAvailable"] and r["platform"] == "iOS"]
    for version, runtime in sorted(candidates, key=lambda pair: pair[0], reverse=True):
        if version < (17,):
            break
        for device in runtime["supportedDeviceTypes"]:
            if device["identifier"] in phones:
                return runtime["identifier"], device["identifier"]
    raise RuntimeError("An available iOS 17 or newer runtime with a supported iPhone device type is required")


def main():
    parser = argparse.ArgumentParser()
    parser.add_argument("--udid", help="use this freshly created, booted disposable simulator")
    supplied = parser.parse_args().udid
    with tempfile.TemporaryDirectory(prefix="playing-bars-") as workspace:
        for page in ("album", "playlist", "artist"):
            run("sh", f"harness/{page}/build.sh",
                env=dict(os.environ, HARNESS_BUILD_DIR=str(Path(workspace) / page)))
        if supplied:
            lease = nullcontext(supplied)
        else:
            inventory = json.loads(run("xcrun", "simctl", "list", "-j", capture_output=True).stdout)
            runtime, phone = simulator_profile(inventory["runtimes"], inventory["devicetypes"])
            simulator = runpy.run_path(str(ROOT / "harness/sim-pool.py"))["simulator"]
            lease = simulator("create", "Playing bars", phone, runtime)
        with lease as device:
            for page in ("playlist", "artist", "album"):
                run("xcrun", "simctl", "install", device, Path(workspace) / page / f"{page.title()}Harness.app")
                if page != "artist":
                    run("python3", "harness/sim-launch.py", "--timeout", "60", device,
                        f"com.vojta.{page}harness", "verify-ink")
                if page == "playlist":
                    run("python3", "harness/sim-launch.py", "--timeout", "60", device,
                        "com.vojta.playlistharness", "liked", "check-clip")
                    for direction in ((), ("rtl",)):
                        run("python3", "harness/sim-launch.py", "--timeout", "60", device,
                            "com.vojta.playlistharness", "verify-detail", "other", *direction,
                            "-spotifyglass.redesign.playlist.fullCover", "YES")
                cases = [()] if page != "album" else [
                    ("ordinal-layout",), ("ordinal-layout", "rtl"),
                    ("ordinal-layout", "bars-batch", "-spotifyglass.redesign.album.trackNumbers", "YES"),
                    ("ordinal-layout", "cold-ordinal", "-spotifyglass.redesign.album.trackNumbers", "YES",
                     "-spotifyglass.redesign.album.hide.trackArtists", "NO", "-spotifyglass.redesign.album.playCounts.place", "0"),
                    ("ordinal-layout", "two-digits", "rtl", "-spotifyglass.redesign.album.trackNumbers", "YES",
                     "ordinal-count", "-spotifyglass.redesign.album.playCounts.place", "1")]
                for options in cases:
                    if page == "album":
                        options = (*options, "-spotifyglass.redesign.album.motion", "NO")
                    if "rtl" in options:
                        # The rows' own direction, which the page's forced one does not reach.
                        options = (*options, "-AppleTextDirection", "YES", "-NSForceRightToLeftWritingDirection", "YES")
                    result = subprocess.run(["python3", "harness/sim-launch.py", "--timeout", "60", "--terminate-running-process",
                                             device, f"com.vojta.{page}harness", "playing-bars", *options],
                                            cwd=ROOT, stdout=subprocess.PIPE, stderr=subprocess.STDOUT, text=True)
                    expected = [f"PASS {page} playing bars"]
                    if "bars-batch" in options:
                        expected = ["PASS album playing bars " + v for v in
                                    ("normal", "duplicate-uri", "two-digits emoji-title", "indented-title", "no-index")]
                    if result.returncode or not all(s in result.stdout for s in expected) or "[harness] FAIL" in result.stdout:
                        raise RuntimeError(result.stdout)
                    print(f"PASS {page} playing bars {options}", flush=True)


if __name__ == "__main__":
    main()
