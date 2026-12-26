#!/usr/bin/env python3
"""Adds the actions, enums and App Shortcuts of a Metadata.appintents to the app's own inside an IPA, in place.

  scripts/merge-appintents.py <ipa|app> <Payload/X.app/> <Metadata.appintents dir>

The system looks an intent up in the metadata of the bundle that runs it, and a LiveActivityIntent
runs in the app, so the widget's intents have to be listed in Spotify's file next to its own. Both
supported IPAs have metadata: each list and table gets ours added, and the rest
(an App Shortcuts provider among it) stays the app's where it has its own.
"""
import json
from contextlib import nullcontext
import os
from pathlib import Path
import plistlib
import runpy
import shutil
import subprocess
import sys
import tempfile
import zipfile

ipa, app_dir, ours = sys.argv[1:4]
folder = os.path.isdir(ipa)
if folder:
    app_dir = ""
member = f"{app_dir}Metadata.appintents/extract.actionsdata"
version = f"{app_dir}Metadata.appintents/version.json"

if folder:
    path = os.path.join(ipa, member)
    theirs = None
    if os.path.isfile(path):
        with open(path) as f:
            theirs = json.load(f)
else:
    with zipfile.ZipFile(ipa) as z:
        theirs = json.loads(z.read(member)) if member in z.namelist() else None
with open(os.path.join(ours, "extract.actionsdata")) as f:
    added = json.load(f)

def merge(key):
    mine, app = added[key], theirs.get(key)
    if isinstance(mine, dict) and isinstance(app, dict):
        return {**app, **mine}
    if isinstance(mine, list) and isinstance(app, list):
        return app + mine
    return mine if app is None else app


merged = added if theirs is None else {**theirs, **{key: merge(key) for key in added}}

load_strings = runpy.run_path(str(Path(__file__).with_name("patch-infoplist-ko.py")))["load_strings"]
resources = Path(ours).parent
tables = {}
with nullcontext(None) if folder else zipfile.ZipFile(ipa) as archive:
    host = Path(ipa) if folder else zipfile.Path(archive)
    for locale in resources.glob("*.lproj"):
        for name in ("AppShortcuts.strings", "RetrineDJ.strings"):
            entry = f"{app_dir}{locale.name}/{name}"
            existing = host / entry
            raw = (locale / name).read_bytes()
            if existing.exists():
                # Spotify's own shortcuts and translations take precedence on any shared key.
                original = load_strings(existing.read_bytes())
                raw = plistlib.dumps({**load_strings(raw), **original}, fmt=plistlib.FMT_BINARY)
            tables[entry] = raw

with (nullcontext(ipa) if folder else tempfile.TemporaryDirectory()) as tmp:
    os.makedirs(os.path.join(tmp, os.path.dirname(member)), exist_ok=True)
    with open(os.path.join(tmp, member), "w") as f:
        json.dump(merged, f)
    entries = [member]
    for entry, raw in tables.items():
        target = Path(tmp, entry)
        target.parent.mkdir(parents=True, exist_ok=True)
        target.write_bytes(raw)
        entries.append(entry)
    if theirs is None:
        shutil.copy(os.path.join(ours, "version.json"), os.path.join(tmp, version))
        entries.append(version)
    if not folder:
        subprocess.run(["zip", "-q", os.path.abspath(ipa), *entries], cwd=tmp, check=True)

print(f"    {len(added['actions'])} actions added to {len(merged['actions']) - len(added['actions'])} of the app's")
