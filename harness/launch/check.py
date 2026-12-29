import os
from pathlib import Path
import plistlib
import subprocess
import tempfile


with tempfile.TemporaryDirectory() as tmp:
    subprocess.run(["sh", Path(__file__).with_name("build.sh")], env=dict(os.environ, OUT=tmp), check=True)
    binary = Path(tmp, "launch-check")
    subprocess.run([binary], check=True)
    plist = Path(tmp, "Retrine.bundle", "flags.plist")
    catalog = plistlib.loads(plist.read_bytes())
    rows = catalog["flags"]
    for case, flags in (
        ("unsorted", rows[::-1]),
        ("duplicate", rows + rows[-1:]),
        ("invalid type", [*rows[:-1], {**rows[-1], "type": "Text"}]),
        ("invalid number", [{**rows[0], "value": True}]),
        ("out of range", [{**rows[1], "value": 11}]),
    ):
        plist.write_bytes(plistlib.dumps(dict(catalog, flags=flags), fmt=plistlib.FMT_BINARY))
        subprocess.run([binary, "--check-empty"], check=True)
        print(f"PASS {case}")
    plist.unlink()
    subprocess.run([binary, "--check-empty"], check=True)
    print("PASS missing catalog")
    subprocess.run([Path(tmp, "guard-check")], check=True)
    print("PASS launch guard")
