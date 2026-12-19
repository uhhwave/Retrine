#!/usr/bin/env python3
"""Write an app extension's Info.plist from its template and the host app's Info.plist, as a binary plist.

  scripts/extension-plist.py <host Info.plist> <template Info.plist> <output Info.plist>
"""
import plistlib
import sys
from pathlib import Path

PLACEHOLDERS = (("HOST_BUNDLE_ID", "CFBundleIdentifier"), ("HOST_SHORT_VERSION", "CFBundleShortVersionString"),
                ("HOST_VERSION", "CFBundleVersion"))


def main():
    if len(sys.argv) != 4:
        sys.exit(__doc__.strip())
    host = plistlib.loads(Path(sys.argv[1]).read_bytes())
    text = Path(sys.argv[2]).read_text(encoding="utf-8")
    for placeholder, key in PLACEHOLDERS:
        text = text.replace(placeholder, host[key])
    Path(sys.argv[3]).write_bytes(plistlib.dumps(plistlib.loads(text.encode()), fmt=plistlib.FMT_BINARY))


if __name__ == "__main__":
    main()
