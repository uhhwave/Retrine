#!/usr/bin/env python3
"""Generate an AltStore/Feather/SideStore compatible source from fork releases.

Builds apps.json from the fork's GitHub Releases (.ipa assets only), newest first.
Only the fork hosts these IPAs; upstream does not publish a signed build.
"""
import argparse
import json
import re
import subprocess
from datetime import datetime
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
REPO = "uhhwave/Retrine"
BUNDLE_ID = "com.spotify.client"
EMAIL = "https://github.com/uhhwave/Retrine"
ICON = "https://raw.githubusercontent.com/uhhwave/Retrine/main/docs/icon.png"
TINT = "#DF4068"
IPA_RE = re.compile(r"^retrine-([0-9][0-9A-Za-z.\-]*?)(?:-([0-9a-f]{8}))?\.ipa$")


def load_releases(repo, releases_json=None):
    if releases_json:
        data = Path(releases_json).read_text(encoding="utf-8")
    else:
        data = subprocess.check_output(
            ["gh", "api", f"repos/{repo}/releases?per_page=100"], text=True)
    return json.loads(data)


def build_source(releases, repo=REPO):
    versions = []
    for release in releases:
        assets = [a for a in release.get("assets", [])
                  if a.get("name", "").endswith(".ipa") and IPA_RE.match(a["name"])]
        for asset in assets:
            match = IPA_RE.match(asset["name"])
            versions.append({
                "version": match.group(1),
                "date": release["published_at"],
                "size": asset["size"],
                "downloadURL": asset["browser_download_url"],
                "sha": match.group(2) or "",
                "url": f"https://github.com/{repo}/releases/tag/{release['tag_name']}",
            })
    versions.sort(key=lambda v: datetime.fromisoformat(v["date"].replace("Z", "+00:00")), reverse=True)
    if not versions:
        raise SystemExit("no published IPA assets found")
    latest = versions[0]
    return {
        "name": "Retrine",
        "identifier": "com.uhhwave.retrine",
        "subtitle": "Liquid Glass Spotify IPA builds",
        "description": "Retrine builds assembled from your own decrypted Spotify IPA.",
        "website": EMAIL,
        "iconURL": ICON,
        "tintColor": TINT,
        "nsfw": False,
        "apps": [{
            "name": "Retrine",
            "bundleIdentifier": BUNDLE_ID,
            "developerName": "uhhwave",
            "subtitle": "Liquid Glass Spotify IPA",
            "localizedDescription": (
                "Retrine tweak built into Spotify. Bundle ID com.spotify.client: "
                "turn off PPQ protection in your signing app before installing, "
                "and supply a decrypted IPA when signing yourself."
            ),
            "iconURL": ICON,
            "tintColor": TINT,
            "category": "entertainment",
            "version": latest["version"],
            "versionDate": latest["date"],
            "size": latest["size"],
            "downloadURL": latest["downloadURL"],
            "appPermissions": {},
            "screenshotURLs": [],
            "versions": [
                {k: v[k] for k in ("version", "date", "size", "downloadURL")}
                for v in versions
            ],
        }],
    }


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--repo", default=REPO)
    parser.add_argument("--releases-json", help="local gh api releases JSON (offline test)")
    parser.add_argument("--out", type=Path, default=ROOT / "apps.json")
    args = parser.parse_args()
    source = build_source(load_releases(args.repo, args.releases_json), args.repo)
    args.out.parent.mkdir(parents=True, exist_ok=True)
    args.out.write_text(json.dumps(source, ensure_ascii=False, indent=2) + "\n", encoding="utf-8")
    print(f"wrote {args.out}: {len(source['apps'][0]['versions'])} version(s), latest {source['apps'][0]['version']}")


if __name__ == "__main__":
    main()
