import os
from pathlib import Path
import runpy
import subprocess
import sys
from tempfile import TemporaryDirectory
import unittest
from unittest.mock import patch


SCRIPTS = Path(__file__).resolve().parent


class InstallToolsTests(unittest.TestCase):
    def test_media_tools_use_native_downloads_and_reject_bad_digest_without_brew(self):
        for machine, arch in (("x86_64", "x64"), ("arm64", "arm64")):
            with self.subTest(machine=machine), TemporaryDirectory() as root:
                github_path = Path(root) / "path"
                result = subprocess.run(["bash", "-c", """
                    uname() { echo "$MACHINE"; }
                    brew() { echo 'unexpected brew'; exit 1; }
                    curl() { echo "$2"; echo corrupt > "$4"; }
                    source "$1"
                """, "bash", SCRIPTS / "install-ffmpeg.sh"], capture_output=True, text=True,
                    env=dict(os.environ, MACHINE=machine, RUNNER_TEMP=root, GITHUB_PATH=str(github_path)))
                self.assertIn(f"/ffmpeg-darwin-{arch}.gz", result.stdout)
                self.assertNotIn("unexpected brew", result.stdout)
                self.assertIn("FAILED", result.stdout)
                self.assertNotEqual(result.returncode, 0)
                self.assertFalse(github_path.exists())

    def install(self, args, deps, paths):
        script = str(SCRIPTS / "install-bottles.py")
        with patch.dict(os.environ), patch.object(sys, "argv", [script, *args]), \
                patch("subprocess.check_output", side_effect=[deps, paths]):
            runpy.run_path(script, run_name="__main__")

    @patch("subprocess.run")
    def test_missing_intel_dependency_never_starts_install(self, install):
        with self.assertRaisesRegex(SystemExit, "ffmpeg"):
            self.install(["ffmpeg"], "dav1d\n", "ffmpeg.tahoe.bottle.tar.gz\n")
        install.assert_not_called()

    @patch("subprocess.run")
    def test_optional_tool_skips_source_dependency(self, install):
        self.install(["ccache", "--optional"], "zstd\n", "zstd.tar.gz\nccache.arm64_tahoe.bottle.tar.gz\n")
        install.assert_not_called()

    @patch("subprocess.run")
    def test_force_bottles_for_entire_chain_on_new_macos(self, install):
        self.install(["ccache"], "zstd\n", "zstd.arm64_tahoe.bottle.tar.gz\nccache.arm64_golden_gate.bottle.1.tar.gz\n")
        install.assert_called_once_with(["brew", "install", "--force-bottle", "zstd", "ccache"], check=True)
