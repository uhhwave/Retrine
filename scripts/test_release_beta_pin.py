import base64
import io
import json
import os
import runpy
import unittest
from pathlib import Path
from unittest.mock import patch


SCRIPT = Path(__file__).with_name("release-beta-pin.py")
URL = "https://api.github.com/repos/example/project/contents/release-please-config.json"


class BetaPinTests(unittest.TestCase):
    def run_script(self, config, tag):
        env = {"GITHUB_REPOSITORY": "example/project", "GITHUB_TOKEN": "placeholder"}
        if tag is not None:
            env["TAG_NAME"] = tag
        blob = {"sha": "blob-sha", "content": base64.b64encode(config.encode()).decode()}
        responses = [io.BytesIO(json.dumps(blob).encode()), io.BytesIO(b"{}")]
        with patch.dict(os.environ, env, clear=True), patch("urllib.request.urlopen", side_effect=responses) as send:
            runpy.run_path(str(SCRIPT), run_name="__main__")
        return [call.args[0] for call in send.call_args_list]

    def test_advance_matching_beta_on_main(self):
        for pin, expected in [("1.0.3-beta.2", "1.0.3-beta.3"), ("1.0.3-beta.9", "1.0.3-beta.10")]:
            with self.subTest(pin=pin):
                config = """{
  "packages": {
    ".": {
      "prerelease": true,
      "release-as": "%s",
      "prerelease-type": "beta.1"
    },
    "other": {
      "release-as": "%s"
    }
  },
  "title": "베타"
}
"""
                get, put = self.run_script(config % (pin, pin), "v" + pin)
                self.assertEqual((get.get_method(), get.full_url), ("GET", URL + "?ref=main"))
                self.assertEqual((put.get_method(), put.full_url), ("PUT", URL))
                for request in (get, put):
                    self.assertEqual(request.get_header("Authorization"), "Bearer placeholder")
                    self.assertEqual(request.get_header("Accept"), "application/vnd.github+json")
                self.assertEqual(put.get_header("Content-type"), "application/json")
                payload = json.loads(put.data)
                content = base64.b64decode(payload.pop("content")).decode()
                self.assertEqual(content, config % (expected, pin))
                self.assertEqual(payload, {
                    "message": f"chore: 다음 베타 프리릴리스 버전을 {expected}로 고정",
                    "branch": "main",
                    "sha": "blob-sha",
                })

    def test_no_write_unless_tag_matches_enabled_beta_pin(self):
        pin = "1.0.3-beta.2"
        tag = "v" + pin
        for package, released in [
            ({"prerelease": True, "release-as": pin}, "v1.0.3"),
            ({"prerelease": True, "release-as": "1.0.3-beta.3"}, tag),
            ({"prerelease": False, "release-as": pin}, tag),
            ({"prerelease": 1, "release-as": pin}, tag),
            ({"release-as": pin}, tag),
            ({"prerelease": True}, tag),
            ({"prerelease": True, "release-as": 2}, "v2"),
            ({"prerelease": True, "release-as": "1.0.3"}, "v1.0.3"),
            ({"prerelease": True, "release-as": "1.0.3-rc.1"}, "v1.0.3-rc.1"),
            ([], tag),
            (None, tag),
        ]:
            with self.subTest(package=package, tag=released):
                packages = {} if package is None else {".": package}
                requests = self.run_script(json.dumps({"packages": packages}), released)
                self.assertTrue(all(req.get_method() == "GET" for req in requests))

    def test_empty_or_missing_tag_needs_no_api_access(self):
        for tag in ("", None):
            with self.subTest(tag=tag):
                self.assertEqual(self.run_script("{}", tag), [])
