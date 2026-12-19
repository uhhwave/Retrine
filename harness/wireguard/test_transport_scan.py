"""The IPA preflight checks transport shape, not a version list, and a built app must carry its recorded target."""
import importlib.util
import plistlib
import os
import shutil
import struct
import subprocess
import sys
import tempfile
import unittest
import zipfile
from pathlib import Path

ROOT = Path(__file__).resolve().parents[2]
sys.path.insert(0, str(ROOT / "scripts"))
SPEC = importlib.util.spec_from_file_location("transport_scan", ROOT / "scripts/spotify-transport-scan.py")
SCAN = importlib.util.module_from_spec(SPEC)
SPEC.loader.exec_module(SCAN)
MAIN_UUID, SHARED_UUID = "11" * 16, "22" * 16
INFO = {"CFBundleIdentifier": "com.example.spotify", "CFBundleShortVersionString": "9.9.9", "CFBundleVersion": "999"}


def macho(uuid):
    """A thin arm64 executable header with only an LC_UUID."""
    return struct.pack("<7I4x", 0xFEEDFACF, 0x100000C, 0, 2, 1, 24, 0) + struct.pack("<II", 0x1B, 24) + bytes.fromhex(uuid)


def built_app(app, recorded):
    (app / "Frameworks/SpotifyShared.framework").mkdir(parents=True)
    (app / "Spotify").write_bytes(macho(MAIN_UUID))
    (app / SCAN.SHARED).write_bytes(macho(SHARED_UUID))
    (app / "Info.plist").write_bytes(plistlib.dumps({**INFO, **({SCAN.TARGET_KEY: recorded} if recorded else {})}))


class TransportPreflightTests(unittest.TestCase):
    def test_quick_rejects_cached_app_without_recorded_target_before_build(self):
        with tempfile.TemporaryDirectory(prefix="sgwg-quick-") as directory:
            root = Path(directory)
            for name in ("scripts", "extension", "plist", "icons", "tweak/Sources", "out/quick/Payload/Spotify.app"):
                (root / name).mkdir(parents=True, exist_ok=True)
            for name in ("scripts/quick.sh", "scripts/spotify-transport-scan.py", "scripts/macho_inspect.py"):
                shutil.copyfile(ROOT / name, root / name)
            app = root / "out/quick/Payload/Spotify.app"
            (app / "Retrine.bundle").mkdir()
            built_app(app, None)
            (root / "out/quick/.from").write_text(str(root / "out/moved.ipa"))
            quick = lambda: subprocess.run(["bash", str(root / "scripts/quick.sh")],
                                           env=dict(os.environ, WIREGUARD="1", PIXIE="0"), capture_output=True, text=True)
            result = quick()
            self.assertNotEqual(result.returncode, 0)
            self.assertIn("the cached app has no flag catalog", result.stderr)
            self.assertNotIn("building tweak", result.stdout)
            (app / "Retrine.bundle/flags.plist").write_bytes(b"")
            result = quick()
            self.assertNotEqual(result.returncode, 0)
            self.assertIn("recorded WireGuard target is missing", result.stderr)
            self.assertNotIn("building tweak", result.stdout)

    def test_built_app_target_must_name_its_images(self):
        target = {"version": "9.9.9", "build": "999", "main": MAIN_UUID, "shared": SHARED_UUID}
        for field in target:
            with self.subTest(field=field), tempfile.TemporaryDirectory(prefix="sgwg-scan-") as directory:
                built_app(Path(directory), {**target, field: target[field] + "0"})
                with self.assertRaisesRegex(ValueError, "names other Spotify images"):
                    SCAN.scan(Path(directory), wireguard_compatible=True)

    def test_unlisted_version_reaches_transport_checks(self):
        with tempfile.TemporaryDirectory(prefix="sgwg-scan-") as directory:
            ipa = Path(directory) / "Spotify.ipa"
            with zipfile.ZipFile(ipa, "w") as archive:
                archive.writestr("Payload/Spotify.app/Info.plist", plistlib.dumps(
                    {**INFO, "CFBundleIdentifier": "com.spotify.client"}))
            with self.assertRaisesRegex(ValueError, "Expected one ZIP member: Payload/Spotify.app/Spotify"):
                SCAN.scan(ipa, wireguard_compatible=True)

    def test_oversized_compressed_plist_is_rejected(self):
        with tempfile.TemporaryDirectory(prefix="sgwg-scan-") as directory:
            ipa = Path(directory) / "Spotify.ipa"
            with zipfile.ZipFile(ipa, "w", compression=zipfile.ZIP_DEFLATED) as archive:
                archive.writestr("Payload/Spotify.app/Info.plist", b" " * 1048577)
            with self.assertRaisesRegex(ValueError, "ZIP member exceeds size limit"):
                SCAN.scan(ipa, wireguard_compatible=True)

    def test_renamed_ipa_is_rejected(self):
        with tempfile.TemporaryDirectory(prefix="sgwg-scan-") as directory:
            ipa = Path(directory) / "Spotify.ipa"
            with zipfile.ZipFile(ipa, "w") as archive:
                archive.writestr("Payload/Spotify.app/Info.plist", plistlib.dumps({
                    "CFBundleIdentifier": "com.example.spotify", "CFBundleShortVersionString": "9.1.90",
                }))
            with self.assertRaisesRegex(ValueError, "Expected original Spotify bundle identifier"):
                SCAN.scan(ipa, wireguard_compatible=True)


if __name__ == "__main__":
    unittest.main()
