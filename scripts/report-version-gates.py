#!/usr/bin/env python3
"""Report hardcoded version gates that lag behind SGSpotifySupportedVersions.

Read-only: it never extends a gate. A gate that pins a verified build must be
proven on a device before it can name a new version, so this script only makes
the gap visible. Exit status is always zero.
"""
import re
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
ONBOARDING = ROOT / "tweak/Sources/App/Onboarding/Onboarding.h"

GATES = (
    ("tweak/Sources/Redesigned/Player/PlayerControls.x", "slider rail model binding"),
    ("tweak/Sources/Shared/LocalFiles/LocalMusicPlaybackRules.m", "local-file playback rule"),
    ("tweak/Sources/Shared/WireGuard/SGWGAdmission.m", "WireGuard test-admission build"),
)

text = ONBOARDING.read_text(encoding="utf-8")
match = re.search(r"#define SGSpotifySupportedVersions @\[([^\]]*)\]", text)
if match is None:
    raise SystemExit("SGSpotifySupportedVersions not found")
supported = re.findall(r'@"([^"]+)"', match[1])

for rel, label in GATES:
    gate = (ROOT / rel).read_text(encoding="utf-8")
    missing = [version for version in supported if f'@"{version}"' not in gate]
    print(f"{rel}: {label}" + (f" -- not mentioned: {', '.join(missing)}" if missing else " -- covers all supported versions"))
