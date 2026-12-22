import os
from pathlib import Path
import shutil
import subprocess
import tempfile
import unittest


class QuickBuild(unittest.TestCase):
    def setUp(self):
        tmp = tempfile.TemporaryDirectory()
        self.addCleanup(tmp.cleanup)
        self.root = Path(tmp.name)
        self.app = "out/quick/Payload/Spotify.app/"
        self.write(self.app + "Retrine.bundle/flags.plist")
        ref = self.write("out/quick/.from", str(self.root / "out/moved.ipa"))
        os.utime(ref, (1, 1))
        self.write("bin/gmake", "#!/bin/sh\nexit 23\n").chmod(0o755)
        self.quick = self.write("scripts/quick.sh")
        shutil.copyfile(Path(__file__).with_name("quick.sh"), self.quick)

    def write(self, name, text=""):
        path = self.root / name
        path.parent.mkdir(parents=True, exist_ok=True)
        path.write_text(text)
        return path

    def quick_build(self, pixie="0", wireguard="0", stale=None):
        env = dict(os.environ, PATH=f"{self.root}/bin:{os.environ['PATH']}", PIXIE=pixie, WIREGUARD=wireguard)
        result = subprocess.run(["bash", str(self.quick)], env=env, capture_output=True, text=True)
        if stale:
            self.assertEqual(result.returncode, 1, result)
            self.assertIn(stale, result.stderr)
            self.assertNotIn("building tweak", result.stdout)
        else:
            self.assertEqual(result.returncode, 23, result)
        return result.stdout

    def test_tweak_only_swift_and_absent_optional_directories(self):
        self.write("tweak/Sources/Shared/LiveActivity/LiveActivityBridge.swift")
        self.quick_build()

    def test_full_build_inputs(self):
        for name in ("tweak/Sources/Shared/LiveActivity/LiveActivityShared.swift",
                     "tweak/Sources/Shared/LiveActivity/AppShortcuts.swift",
                     "tweak/Sources/Shared/Navigation/LinkURL.m", "scripts/build-extension.sh"):
            with self.subTest(name=name):
                path = self.write(name)
                self.quick_build(stale=name)
                path.unlink()

    def test_companion_only_when_enabled(self):
        name = "NativeDownloads/src/Cell.m"
        self.write(name)
        self.quick_build()
        self.write(self.app + "Frameworks/SpotifyAudioProbe.dylib")
        self.quick_build(pixie="1", stale=name)

    def test_companion_metadata_is_ignored(self):
        self.write(self.app + "Frameworks/SpotifyAudioProbe.dylib")
        for name in ("__pycache__/file", ".DS_Store", "tool.pyc", "tool.pyo"):
            self.write("NativeDownloads/tools/" + name)
        self.quick_build(pixie="1")

    def test_wireguard_scans_before_every_compile(self):
        for name in ("Spotify", "Frameworks/SpotifyShared.framework/SpotifyShared", "Info.plist"):
            self.write(self.app + name)
        self.write("scripts/macho_inspect.py")
        self.write("scripts/spotify-transport-scan.py", "import sys\nprint(sys.argv[-1])\n")
        for _ in range(2):
            self.assertEqual(self.quick_build(wireguard="1").splitlines(),
                             ["--wireguard-compatible", "==> building tweak"])
        self.assertFalse((self.root / "out/quick.transport-scan-ok").exists())
        self.assertEqual(self.quick_build().splitlines(), ["==> building tweak"])
