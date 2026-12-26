#!/usr/bin/env python3
"""Verify that the built Retrine dylib exports Pixie's dynamically resolved settings API."""
from pathlib import Path
import re
import subprocess
import sys

SOURCE = Path(__file__).resolve().parents[1] / "NativeDownloads/src"


def imports():
    header = (SOURCE / "UI/RetrineLook.h").read_text()
    look = set(re.findall(r"^\s+(?:X\([^,]+,\s*|N\()(SG\w+)", header, re.M))
    source = "\n".join(p.read_text() for p in SOURCE.rglob("*.[hm]"))
    others = set(re.findall(r'dlsym\(RTLD_DEFAULT,\s*"(SG\w+)"\)', source))
    if not look or not others:
        sys.exit(f"check-pixie: cannot read symbol names from {SOURCE}")
    return look | others


def main(dylib):
    required = imports()
    symbols = subprocess.check_output(["xcrun", "nm", "-gU", dylib], text=True)
    missing = required - {line.split()[-1][1:] for line in symbols.splitlines() if line.strip()}
    if missing:
        sys.exit("Missing Retrine exports for Pixie: " + ", ".join(sorted(missing)))
    strings = subprocess.check_output(["strings", "-a", "-n", "4", dylib], text=True)
    missing = {"Retrine", "page.mod"} - set(strings.splitlines())
    if missing:
        sys.exit("Missing Mod Settings anchors for Pixie: " + ", ".join(sorted(missing)))
    print(f"    Pixie: {len(required)} exports and Mod Settings anchors found in the tweak")


if __name__ == "__main__":
    main(sys.argv[1])
