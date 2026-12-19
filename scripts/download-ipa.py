"""Fetch a workflow's private IPA link without echoing it in errors."""
import os
from pathlib import Path
import re
import subprocess
from urllib.parse import parse_qsl, urlencode, urlsplit, urlunsplit


def normalize(raw):
    url = raw.strip().replace(r"\&", "&")
    parts = urlsplit(url)
    if parts.scheme not in ("http", "https") or not parts.hostname or "\n" in url or "\r" in url:
        raise ValueError("expected a direct HTTP(S) download")
    if parts.scheme == "https" and parts.hostname in {"dropbox.com", "www.dropbox.com", "dl.dropboxusercontent.com"}:
        query = [(k, v) for k, v in parse_qsl(parts.query, keep_blank_values=True) if k != "dl"]
        query.append(("dl", "1"))
        return urlunsplit(parts._replace(netloc="dl.dropboxusercontent.com", query=urlencode(query)))
    if parts.scheme == "https" and parts.hostname in {"drive.google.com", "docs.google.com", "drive.usercontent.google.com"}:
        match = re.search(r"/file/d/([\w-]+)", parts.path) or re.search(r"[?&]id=([\w-]+)", "?" + parts.query)
        if match:
            query = [("id", match.group(1)), ("export", "download"), ("confirm", "t")]
            resource_key = dict(parse_qsl(parts.query)).get("resourcekey")
            if resource_key:
                query.append(("resourcekey", resource_key))
            return "https://drive.usercontent.google.com/download?" + urlencode(query)
    return url


def mask(text):
    if os.environ.get("GITHUB_ACTIONS") == "true":
        escaped = text.replace("%", "%25").replace("\r", "%0D").replace("\n", "%0A")
        print("::add-mask::" + escaped, flush=True)


def main():
    raw = os.environ.pop("IPA_URL")
    mask(raw)
    try:
        url = normalize(raw)
    except ValueError:
        raise SystemExit("Invalid IPA link")
    mask(url)
    out = Path("ipa/spotify.ipa")
    out.parent.mkdir(exist_ok=True)
    result = subprocess.run([
        "curl", "-q", "-fsL", "--globoff", "--proto", "=http,https", "--connect-timeout", "20",
        "--max-time", "480", "--retry", "10", "--retry-all-errors", "--retry-delay", "3",
        "--retry-max-time", "540", "-o", out, "--url", url,
    ])
    if result.returncode:
        raise SystemExit(f"IPA download failed (curl exit {result.returncode})")


if __name__ == "__main__":
    main()
