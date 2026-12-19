#!/usr/bin/env python3
import base64
import json
import os
import re
from urllib.request import Request, urlopen


def main():
    tag = os.environ.get("TAG_NAME")
    if not tag:
        return

    repo = os.environ["GITHUB_REPOSITORY"]
    url = f"https://api.github.com/repos/{repo}/contents/release-please-config.json"
    headers = {
        "Authorization": "Bearer " + os.environ["GITHUB_TOKEN"],
        "Accept": "application/vnd.github+json",
        "Content-Type": "application/json",
    }
    with urlopen(Request(url + "?ref=main", headers=headers), timeout=90) as response:
        blob = json.load(response)
    config = json.loads(base64.b64decode(blob["content"]))
    packages = config.get("packages")
    package = packages.get(".") if isinstance(packages, dict) else None
    if not isinstance(package, dict) or package.get("prerelease") is not True:
        return

    pin = package.get("release-as")
    if not isinstance(pin, str) or tag != "v" + pin:
        return
    match = re.fullmatch(r"(\d+\.\d+\.\d+-beta\.)(\d+)", pin)
    if not match:
        return

    next_beta = match[1] + str(int(match[2]) + 1)
    package["release-as"] = next_beta
    content = json.dumps(config, ensure_ascii=False, indent=2) + "\n"
    payload = {
        "message": f"chore: 다음 베타 프리릴리스 버전을 {next_beta}로 고정",
        "branch": "main",
        "sha": blob["sha"],
        "content": base64.b64encode(content.encode()).decode(),
    }
    update = Request(url, method="PUT", headers=headers, data=json.dumps(payload).encode())
    with urlopen(update, timeout=90) as response:
        response.read()


if __name__ == "__main__":
    main()
