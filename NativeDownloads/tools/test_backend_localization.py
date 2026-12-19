"""Check real backend error/summary paths against Retrine's Korean resources."""
from pathlib import Path
import plistlib
import shutil
import subprocess
import tempfile

from settings_fixture import fixture_includes
from test14 import Fixture, fixture_sources

root = Path(__file__).resolve().parents[1]
build = root / "build/tests"
build.mkdir(parents=True, exist_ok=True)


def run(*args):
    subprocess.run([str(arg) for arg in args], cwd=root, check=True, timeout=60)


with tempfile.TemporaryDirectory(prefix="backend-localization-", dir=build) as temporary:
    includes = fixture_includes(Path(temporary))
    sdk = subprocess.check_output(["xcrun", "--sdk", "macosx", "--show-sdk-path"], text=True).strip()
    for fixture in [
        Fixture("track_download", "transport", ("PlayerTrace.m", "tests/track_download.m"),
                groups=("manual_download",), diagnostics=True),
        Fixture("track_journal", "diagnostics", ("PlayerTrace.m", "NativeErrorLog.m", "tests/track_journal.m"),
                groups=("journal",), diagnostics=True),
    ]:
        name = fixture.name
        contents = Path(temporary) / (name + ".app") / "Contents"
        binary = contents / "MacOS/BackendLocalization"
        binary.parent.mkdir(parents=True)
        (contents / "Info.plist").write_bytes(plistlib.dumps({
            "CFBundleIdentifier": "local.pixie.backend." + name.replace("_", "-"),
            "CFBundleExecutable": binary.name, "CFBundlePackageType": "APPL",
            "CFBundleLocalizations": ["en"],
        }))
        shutil.copytree(root.parent / "tweak/layout/Library/Application Support/Retrine.bundle",
                        contents / "Resources/Retrine.bundle")
        run("xcrun", "clang", "-isysroot", sdk, "-arch", "arm64", "-fobjc-arc", "-std=gnu11", "-O1", "-g",
            *includes, "-DSAP_TESTING", "-fsanitize=address,undefined",
            *fixture_sources(fixture),
            root.parent / "tweak/Sources/Core/SGLocalize.m",
            "-framework", "Foundation", "-o", binary)
        run(binary, "-SAPLocalizationOnly", "YES", "-AppleLanguages", "(ko-KR)")
