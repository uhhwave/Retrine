import os
from pathlib import Path
import runpy
import subprocess
import sys
import tempfile

here = Path(__file__).resolve().parent
simulator = runpy.run_path(str(here.parent / "sim-pool.py"))["simulator"]
with tempfile.TemporaryDirectory(prefix="native-player-") as tmp:
    out = Path(tmp) / "build"
    subprocess.run(["sh", here / "build.sh"], env=dict(os.environ, OUT=str(out)), check=True)
    with simulator("create", f"NativePlayer-{os.getpid()}", install=out / "NativePlayerHarness.app") as udid:
        for args in ([], ["preview-hidden"]):
            result = subprocess.run([sys.executable, here.parent / "sim-launch.py", udid, "com.vojta.nativeplayerharness", *args],
                                    stdout=subprocess.PIPE, stderr=subprocess.STDOUT, text=True, errors="replace")
            print(result.stdout, flush=True)
            if result.returncode or not any("native player checks:" in line and "right -- PASS" in line
                                            for line in result.stdout.splitlines()):
                raise SystemExit(f"Native player failed: {args or 'default'}, status {result.returncode}")
