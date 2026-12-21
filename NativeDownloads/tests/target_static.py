"""Static target verification against the clean IPAs, without a toolchain.

Every enabled Pixie target must describe its own clean executable exactly:
guard bytes at every site, reachable zero-filled caves, a manager field
shift the setter's own loads vote for (a fixed point of field_shift_hint --
the check that would have caught the 9.2.6 shift-144 draft), an owner
descriptor the header generator can decode, and the provider context
register its prologue actually uses. Profiles whose IPA is not in ipa/ are
skipped. Unlike profiles.py/target_foundation.py this needs no xcrun, so it
also runs on a plain Windows/Linux checkout that has the IPAs.
"""
import json
import plistlib
import re
import struct
import sys
import unittest
from pathlib import Path
from zipfile import ZipFile

ROOT = Path(__file__).resolve().parents[1]
sys.path.insert(0, str(ROOT / "tools"))
from pixie_target import TARGETS, select_profile  # noqa: E402
from port_target import Image, field_shift_hint, provider_context_register  # noqa: E402
from generate_target import layout_headers  # noqa: E402
from patch_imports import patch as patch_imports  # noqa: E402
from patch_native_restrictions import layout  # noqa: E402
from patch_layout import text_tail_padding  # noqa: E402

BASE = 0x100000000
SHARED = "Payload/Spotify.app/Frameworks/SpotifyShared.framework/SpotifyShared"


def reachable(site: int, cave: int) -> bool:
    delta = (cave - site) // 4
    return cave % 4 == 0 and -(1 << 25) <= delta < (1 << 25)


class StaticTarget(unittest.TestCase):
    def test_version_lists_agree(self):
        """Pixie targets, the install-warning lists and WireGuard admission
        must name the same Spotify versions; a new target that forgets one
        list fails here instead of shipping a silent warning mismatch."""
        versions = {profile.version for profile in TARGETS}
        onboarding = (ROOT.parent / "tweak/Sources/App/Onboarding/Onboarding.h").read_text()
        made_for = re.search(r'#define SGSpotifyMadeFor @"([^"]+)"', onboarding).group(1)

        def version_list(name):
            line = re.search(rf"#define {name} @\[([^\]]*)\]", onboarding).group(1)
            found = re.findall(r'@"([^"]+)"', line)
            if "SGSpotifyMadeFor" in line:
                found.append(made_for)
            return set(found)

        # Every Pixie target must skip the install warning; the lists may
        # legitimately name tweak-only versions (e.g. 9.2.4 likely-works)
        # that have no Pixie profile.
        self.assertLessEqual(versions, version_list("SGSpotifySupportedVersions")
                             | version_list("SGSpotifyLikelyWorksVersions"))
        self.assertIn(made_for, version_list("SGSpotifySupportedVersions"))
        wireguard = ROOT.parent / "tweak/Sources/Shared/WireGuard/SGWGTargets.inc"
        if wireguard.is_file():
            self.assertLessEqual(versions,
                                 set(re.findall(r'SGWG_TARGET\("([^"]+)"', wireguard.read_text())))
        on_disk = {path.name.removeprefix("spotify-").removesuffix(".json")
                   for path in (ROOT / "targets").glob("spotify-*.json")}
        self.assertEqual(on_disk, versions)

    def test_every_target_against_its_ipa(self):
        for profile in TARGETS:
            ipa = ROOT.parent / "ipa" / f"Spotify-{profile.version}.ipa"
            with self.subTest(version=profile.version):
                if not ipa.is_file():
                    self.skipTest(f"no {ipa} to verify {profile.version} against")
                with ZipFile(ipa) as archive:
                    info = plistlib.loads(archive.read("Payload/Spotify.app/Info.plist"))
                    image = Image.parse(archive.read("Payload/Spotify.app/Spotify"))
                    shared = Image.parse(archive.read(SHARED))
                if not profile.enabled:
                    # A disabled draft is still checked for identity; its
                    # sites stay unverified until a person admits it.
                    self.assertEqual(info.get("CFBundleShortVersionString"), profile.version)
                    self.assertEqual(info.get("CFBundleVersion"), profile.build)
                    self.assertEqual(image.uuid, profile.main_uuid)
                    self.assertEqual(shared.uuid, profile.shared_uuid)
                    return

                self.assertEqual(select_profile(info, image.uuid, shared.uuid), profile)

                def expect(label, address, code):
                    self.assertEqual(image.read(address, len(code)), code,
                                     f"{profile.version} {label} bytes differ at {address:#x}")

                expect("setter", profile.setter, profile.setter_head)
                expect("window", profile.window, profile.request_bytes)
                expect("provider", profile.provider, profile.provider_head)
                expect("mapping", profile.mapping, profile.mapping_bytes)
                expect("dlsym_stub", profile.dlsym, profile.dlsym_head)
                for name, address, _cave, displaced, _kind in profile.trace_points:
                    if name == "Request":
                        # Clean-image bytes: the key-mode patch rewrites this
                        # word to the profile's recorded displaced value later.
                        displaced = profile.request_bytes[12:16]
                    expect(f"trace.{name}", address, displaced)
                for name, address, _cave, displaced, _kind in profile.export_points:
                    expect(f"export.{name}", address, displaced)
                for name, address, code in profile.export_windows:
                    expect(f"window.{name}", address, code)

                # Emitted trampoline sizes (templates are profile-independent;
                # see tests/profiles.py and tests/target_foundation.py).
                caves = [(profile.setter, profile.caves[4], 48, "setter"),
                         (profile.call_site, profile.caves[3], 185, "selector")]
                caves += [(address, cave, 239 if kind == 0 else 235 + len(displaced),
                           f"trace.{name}")
                          for name, address, cave, displaced, kind in profile.trace_points]
                caves += [(address, cave, 407 if len(displaced) > 4 else 395, f"export.{name}")
                          for name, address, cave, displaced, _k in profile.export_points]
                # Cave bounds are judged against the post-injection layout:
                # audio-import injection grows the load commands into the
                # header padding (validate_allocations in the packager).
                imported, _report = patch_imports(image.raw)
                head_end, first_section, _segments, _uuid = layout(imported)
                tail_start, tail_end = text_tail_padding(image.raw)
                intervals = []
                for site, cave, size, label in caves:
                    with self.subTest(cave=label):
                        self.assertTrue(reachable(site, cave), f"{label} cave unreachable")
                        self.assertTrue(image.executable_range(cave, size),
                                        f"{label} cave not in executable segment")
                        data = image.read(cave, size)
                        self.assertIsNotNone(data)
                        self.assertFalse(any(data), f"{label} cave is not zero padding")
                        start = cave - BASE
                        self.assertTrue(
                            head_end <= start and start + size <= first_section
                            or tail_start <= start and start + size <= tail_end,
                            f"{label} cave outside post-injection padding")
                        intervals.append((cave, cave + size, label))
                intervals.sort()
                for (start, stop, label), (next_start, _ns, _nl) in zip(intervals, intervals[1:]):
                    self.assertLessEqual(stop, next_start, f"{label} cave overlaps the next cave")

                shift, _votes, _observed = field_shift_hint(
                    image, profile.setter, profile.manager_field_shift)
                if shift is not None:
                    self.assertEqual(shift, profile.manager_field_shift,
                                     f"{profile.version} setter loads vote shift {shift}")
                layout_headers(profile)  # must decode every window

                # The register can be saved directly at provider+0x28 or in
                # the outlined helper the prologue calls (9.2.10 uses x19).
                self.assertEqual(provider_context_register(image, profile.provider),
                                 profile.provider_context_register)

                # Runtime ABI presence: every pinned class/selector/encoding
                # string must exist in one of the two images. The FreeTier
                # row is absent from 9.2.6 entirely (class removed); its hook
                # is nil-guarded in NativeOfflineAdapter.m.
                runtime = json.loads((ROOT / "targets" / json.loads(
                    (ROOT / "targets" / f"spotify-{profile.version}.json").read_text()
                )["runtime"]).read_text())
                for cls, selector, encoding, _argc in runtime["objc_abi"]:
                    with self.subTest(abi=f"{cls}.{selector}"):
                        present = ((cls.encode() in image.raw or cls.encode() in shared.raw)
                                   and (selector.encode() in image.raw
                                        or selector.encode() in shared.raw))
                        known_absent = (profile.version in ("9.2.6", "9.2.10") and cls ==
                                        "SPTFreeTierOfflineStatusUpdatingContentOperation")
                        self.assertTrue(present or known_absent,
                                        f"{profile.version} ABI row {cls}.{selector} vanished")


if __name__ == "__main__":
    unittest.main(verbosity=2)
