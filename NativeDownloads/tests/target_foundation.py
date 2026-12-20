"""Every clean IPA: independent ABI-2 byte/flow proofs and fail-closed boundaries.

Expected entry addresses are from the pinned upstream patch sources. Replay
bytes come from the unmodified supplied IPA, not from emitted code or headers.
No output artifact is published; every compiler input belongs to a tempdir.
"""
from dataclasses import replace
from concurrent.futures import ThreadPoolExecutor
from pathlib import Path
import os
import struct
import subprocess
import sys
import tempfile
import unittest
from zipfile import ZipFile

ROOT = Path(__file__).resolve().parents[1]
sys.path.insert(0, str(ROOT / "tools"))
from pixie_target import V9190, V9200, V9202, V9204, V9206, V9210

# Clean IPAs live outside the worktree; prefer RETRINE_TEST_IPA, then worktree, then the Vitrine path.
VITRINE_IPA = Path("/Users/oneul/Workspace/vitrine/ipa")


def test_ipa(version):
    name = f"Spotify-{version}.ipa"
    candidates = []
    env = os.environ.get("RETRINE_TEST_IPA")
    if env:
        candidates += [Path(env) / name, Path(env)]
    candidates += [ROOT.parent / "ipa" / name, VITRINE_IPA / name]
    return next((c for c in candidates if c.is_file()), None)
from generate_target import generate_headers, validate_headers
from build_retrine_9190 import prepare_foundation, verify_caves, reject_native_overlay, offline_backup
from patch_native_restrictions import layout
from patch_offline_access_default import reject_existing as reject_access
from patch_offline_backup_default import patch as patch_backup
from patch_lyrics_offline_cache import patch as patch_offline_lyrics
import patch_export
import patch_imports

BASE = 0x100000000
ENTRIES = {
    "9.1.90": (0x101daf0d0, 0x1012e2658, 0x1046ff01c, 0x1003dfb38,
               0x103594d70, 0x1020fd560, 0x107970fe8, 0x1020fd5f0, 0x103cc61f8),
    "9.2.0": (0x10559a704, 0x10985aad8, 0x101a51d8c, 0x1027929f4,
              0x1061407a4, 0x10774139c, 0x10503253c, 0x10774142c, 0x1059344f4),
    "9.2.2": (0x1092c36e8, 0x109ee7bcc, 0x10936b554, 0x10936b8a8,
              0x1098d054c, 0x10993139c, 0x109361888, 0x10993142c, 0x109362d60),
    # Upstream vitrine f4cb858 tools/discover_target.py on the clean IPAs.
    "9.2.4": (0x103764128, 0x109406844, 0x102e35c7c, 0x100492484,
              0x10643c2c8, 0x105fbd35c, 0x1053ad598, 0x105fbd3ec, 0x1064eca88),
    "9.2.6": (0x10732ab3c, 0x10211fb8c, 0x107fe823c, 0x107601458,
              0x104b38340, 0x1003841c4, 0x109fc2d90, 0x100384254, 0x106053588),
    # tools/discover_target.py on the clean 9.2.10 IPA (pointer-indirected manager layout).
    "9.2.10": (0x1099804c0, 0x10a402844, 0x109a18be8, 0x109a18f3c,
               0x109f44eac, 0x109fadaac, 0x109a0ef24, 0x109fadb3c, 0x109a103fc),
}
# Eevee tools/port/caves_9.2.2.json: tail-padding caves, in ENTRIES order.
# 9.2.4 and 9.2.6 use header padding where a site is within branch range of it, else the text tail.
CAVES = {
    "9.2.2": (0x10d11ace0, 0x10d11ae80, 0x10d11b020, 0x10d11b1c0,
              0x10d11b360, 0x10d11b500, 0x10d11b6a0, 0x10d11b830, 0x10d11b9c0),
    "9.2.4": (0x1000202e0, 0x10d47a9a0, 0x100020480, 0x100020620,
              0x1000207c0, 0x100020960, 0x100020b00, 0x100020ca0, 0x100020e40),
    "9.2.6": (0x1000202b0, 0x100020450, 0x1000205f0, 0x100020790,
              0x100020930, 0x100020ad0, 0x10d5d6ae0, 0x100020c70, 0x100020e10),
    "9.2.10": (0x10d922e60, 0x10d923000, 0x10d9231a0, 0x10d923340,
               0x10d9234e0, 0x10d923680, 0x10d923820, 0x10d9239c0, 0x10d923b60),
}
DLSYM = {"9.1.90": 0x109b65b68, "9.2.0": 0x10a7bc268, "9.2.2": 0x10a868de0,
         "9.2.4": 0x10aab7640, "9.2.6": 0x10abe6eb4, "9.2.10": 0x10af51a64}
PROFILES = (V9190, V9200, V9202, V9204, V9206, V9210)


def branch_target(word, pc):
    if word >> 26 != 0b000101:
        raise AssertionError("Not an unconditional ARM64 branch")
    delta = word & 0x3ffffff
    if delta & (1 << 25):
        delta -= 1 << 26
    return pc + delta * 4


class Foundation(unittest.TestCase):
    def test_every_export_image(self):
        for profile in PROFILES:
            path = test_ipa(profile.version)
            if path is None:
                with self.subTest(version=profile.version):
                    self.skipTest(f"Spotify-{profile.version}.ipa not available (set RETRINE_TEST_IPA)")
                continue
            with self.subTest(version=profile.version), ZipFile(path) as z:
                raw = z.read("Payload/Spotify.app/Spotify")
                imported, imports = patch_imports.patch(raw)
                patched, report = prepare_foundation(raw, profile)
                self.assertEqual(len(patched), len(raw))
                self.assertEqual(len(report["export"]["boundaries"]), 9)
                # Independently inspect post-injection header and __TEXT section ends.
                command_end = 32 + struct.unpack_from("<I", imported, 20)[0]
                cursor, sections, text_size = 32, [], 0
                for _ in range(struct.unpack_from("<I", imported, 16)[0]):
                    command, size = struct.unpack_from("<II", imported, cursor)
                    if command == 0x19 and imported[cursor+8:cursor+14] == b"__TEXT":
                        vm, _, fileoff, text_size = struct.unpack_from("<QQQQ", imported, cursor+24)
                        self.assertEqual((vm, fileoff), (BASE, 0))
                        self.assertEqual(struct.unpack_from("<I", imported, cursor+60)[0] & 5, 5)
                        for i in range(struct.unpack_from("<I", imported, cursor+64)[0]):
                            at = cursor+72+i*80
                            length = struct.unpack_from("<Q", imported, at+40)[0]
                            offset = struct.unpack_from("<I", imported, at+48)[0]
                            if offset:
                                sections.append((offset, offset+length))
                    cursor += size
                first, last = min(a for a, b in sections), max(b for a, b in sections)
                restored = bytearray(patched)
                occupied = []
                for index, entry in enumerate(ENTRIES[profile.version]):
                    kind = index if index < 8 else 10
                    cave = (CAVES[profile.version][index] if profile.version in CAVES else
                            0x10d11f000 if profile.version == "9.2.0" and index == 1 else 0x10001e000 + kind*512)
                    displaced_length = 16 if index < 6 else 4
                    code_length = 407 if index < 6 else 395
                    at, dest = entry-BASE, cave-BASE
                    code = patched[dest:dest+code_length]
                    self.assertEqual(branch_target(struct.unpack_from("<I", patched, at)[0], entry), cave)
                    self.assertTrue(command_end <= dest and dest+code_length <= first or
                                    last <= dest and dest+code_length <= text_size)
                    self.assertFalse(any(raw[dest:dest+code_length]))
                    occupied.append((dest, dest+code_length))
                    symbol = code.index(b"SAPObserveExportBoundaryV2\0")
                    self.assertEqual(symbol + 27, code_length)
                    final = symbol-4
                    self.assertEqual(code[final-displaced_length:final], raw[at:at+displaced_length])
                    self.assertEqual(branch_target(struct.unpack_from("<I", code, final)[0], cave+final),
                                     entry+displaced_length)
                    # ADR names the helper; ADRP+ADD names the actual checked import stub.
                    for pos in range(0, final-displaced_length, 4):
                        word = struct.unpack_from("<I", code, pos)[0]
                        if word & 0x9f00001f == 0x10000001:
                            imm = ((word >> 29) & 3) | (((word >> 5) & 0x7ffff) << 2)
                            if imm & (1 << 20):
                                imm -= 1 << 21
                            self.assertEqual(pos+imm, symbol)
                        if word & 0x9f00001f == 0x90000010:
                            pages = ((word >> 29) & 3) | (((word >> 5) & 0x7ffff) << 2)
                            if pages & (1 << 20):
                                pages -= 1 << 21
                            add = struct.unpack_from("<I", code, pos+4)[0]
                            destination = ((cave+pos) & ~4095) + pages*4096 + ((add >> 10) & 4095)
                            self.assertEqual(destination, DLSYM[profile.version])
                    restored[at:at+4] = raw[at:at+4]
                    restored[dest:dest+code_length] = raw[dest:dest+code_length]
                occupied.sort()
                self.assertTrue(all(a[1] <= b[0] for a, b in zip(occupied, occupied[1:])))
                # Every changed byte belongs to a reported entry/cave or import injection.
                for boundary in report["trace"]["boundaries"]:
                    at, dest, length = int(boundary["address"], 16)-BASE, int(boundary["cave"], 16)-BASE, boundary["bytes"]
                    restored[at:at+4], restored[dest:dest+length] = raw[at:at+4], raw[dest:dest+length]
                at, dest = int(report["native_limits"]["setter"], 16)-BASE, int(report["native_limits"]["trampoline"], 16)-BASE
                restored[at:at+4], restored[dest:dest+48] = raw[at:at+4], raw[dest:dest+48]
                self.assertEqual(restored, imported)
                with tempfile.TemporaryDirectory(prefix="pixie-export-proof-") as temp:
                    binary = Path(temp)/"Spotify"
                    binary.write_bytes(patched)
                    subprocess.run(["xcrun", "dyld_info", "-validate_only", str(binary)], check=True)
                    binding = subprocess.check_output(["xcrun", "dyld_info", "-imports", str(binary)], text=True)
                    for item in imports["changes"]:
                        lines = [line for line in binding.splitlines() if item["symbol"] in line.split()]
                        self.assertTrue(lines)
                        self.assertTrue(all("SpotifyAudioProbe" in line for line in lines))

    def test_export_rejections_preserve_input(self):
        for profile in PROFILES:
            path = test_ipa(profile.version)
            if path is None:
                with self.subTest(version=profile.version):
                    self.skipTest(f"Spotify-{profile.version}.ipa not available (set RETRINE_TEST_IPA)")
                continue
            with ZipFile(path) as z:
                raw = z.read("Payload/Spotify.app/Spotify")
            imported = patch_imports.patch(raw)[0]
            # Last byte, not just the beginning, must be within a zero-filled cave.
            for index, point in enumerate(profile.export_points):
                length = 407 if index < 6 else 395
                for address in (point[1], point[2]+length-1):
                    changed = bytearray(raw)
                    changed[address-BASE] ^= 1
                    before = bytes(changed)
                    with self.subTest(version=profile.version, address=hex(address)), self.assertRaises(ValueError):
                        prepare_foundation(changed, profile)
                    self.assertEqual(changed, before)
            for name, address, expected in profile.export_windows:
                changed = bytearray(raw)
                changed[address-BASE+len(expected)-1] ^= 1
                with self.subTest(window=name, version=profile.version), self.assertRaises(ValueError):
                    prepare_foundation(changed, profile)
            exported = patch_export.patch(raw, profile)[0]
            with self.assertRaisesRegex(ValueError, "partial overlay"):
                reject_native_overlay(exported, layout(exported)[2])
            # Entry-only overlay remains detectable after its helper/cave is removed.
            partial = bytearray(raw)
            first = ENTRIES[profile.version][0]-BASE
            partial[first:first+4] = exported[first:first+4]
            with self.assertRaisesRegex(ValueError, "partial overlay"):
                reject_native_overlay(partial, layout(partial)[2])
            points = list(profile.export_points)
            point = points[1]
            points[1] = (point[0], point[1], points[0][2], point[3], point[4])
            with self.assertRaises(ValueError):
                verify_caves(imported, replace(profile, export_points=tuple(points)))
            for broken in (replace(profile, dlsym=0x900000000),
                           replace(profile, export_cave_capacity=394)):
                with self.assertRaises(ValueError):
                    verify_caves(imported, broken)

    def test_concurrent_headers_and_compiled_manager_shift(self):
        with tempfile.TemporaryDirectory(prefix="pixie-targets-") as temp:
            root = Path(temp)
            with ThreadPoolExecutor(max_workers=len(PROFILES)) as pool:
                jobs = [pool.submit(generate_headers, root/p.version, p) for p in PROFILES]
                for job in jobs:
                    job.result()
            for profile, expected in ((V9190, "0 688 111"), (V9200, "8 696 222"), (V9202, "136 824 333"),
                                      (V9204, "144 832 444"), (V9206, "152 840 555")):
                folder = root/profile.version
                validate_headers(folder, profile)
                source = root/"read.c"
                source.write_text('''#include <stdio.h>
#include <stddef.h>
#include <string.h>
#include <Generated/TargetProfile.h>
int main(void) {
    unsigned char manager[900]={0};
    int first=111,second=222,third=333,fourth=444,fifth=555,value=0;
    memcpy(manager+688,&first,4);memcpy(manager+696,&second,4);memcpy(manager+824,&third,4);
    memcpy(manager+832,&fourth,4);memcpy(manager+840,&fifth,4);
    memcpy(&value,manager+SAPProfileQuotaBlockOffset,4);
    printf("%d %d %d",SAP_TARGET_MANAGER_FIELD_SHIFT,SAPProfileQuotaBlockOffset,value);
    return 0;
}
''')
                subprocess.run(["xcrun", "clang", "-I"+str(folder), str(source), "-o", str(root/"read")], check=True)
                self.assertEqual(subprocess.check_output([str(root/"read")], text=True), expected)
                other = V9200 if profile == V9190 else V9190
                for name in ("Generated/TargetProfile.h", "ExportObservationV2Patch.h", "ExportMediaUnsealPatch.h"):
                    original = (folder/name).read_bytes()
                    (folder/name).write_bytes((root/other.version/name).read_bytes())
                    with self.assertRaisesRegex(ValueError, "Cross-profile"):
                        validate_headers(folder, profile)
                    (folder/name).write_bytes(original)

    def test_offline_lyrics_patch(self):
        for profile in PROFILES:
            path = test_ipa(profile.version)
            if path is None:
                with self.subTest(version=profile.version):
                    self.skipTest(f"Spotify-{profile.version}.ipa not available (set RETRINE_TEST_IPA)")
                continue
            with self.subTest(version=profile.version), ZipFile(path) as z:
                raw = z.read("Payload/Spotify.app/Spotify")
                base, _ = prepare_foundation(raw, profile)
                patched, report = patch_offline_lyrics(base, profile.version)
                self.assertTrue(report["applied"], report)
                changed = sum(patched[i:i + 4] != base[i:i + 4] for i in range(0, len(base), 4))
                self.assertEqual(changed, 2)
                with self.assertRaises(ValueError):
                    patch_offline_lyrics(patched, profile.version)
                with self.assertRaisesRegex(ValueError, "partial overlay"):
                    reject_native_overlay(patched, layout(patched)[2])

    def assert_access_subsets_rejected(self, base, sites):
        reject_access(base)
        for mask in range(1, 1 << len(sites)):
            chosen = [site for n, site in enumerate(sites) if mask >> n & 1]
            if len(chosen) == len(sites):
                continue
            with self.subTest(access_sites=[site["address"] for site in chosen]):
                existing = bytearray(base)
                for site in chosen:
                    existing[site["file_offset"]:site["file_offset"] + 4] = bytes.fromhex(site["new_bytes"])
                with self.assertRaisesRegex(ValueError, "Existing Pixie Offline access patch or partial overlay"):
                    reject_access(bytes(existing))
                with self.assertRaisesRegex(ValueError, "partial overlay"):
                    reject_native_overlay(bytes(existing), layout(existing)[2])

    def test_offline_backup_defaults(self):
        # 9.2.6 and 9.2.10 take both patches. 9.2.0 has no automatic Offline access default. 9.2.10's access-default
        # reason store goes through a register, and its Offline Backup default helper is shared with
        # always_allow_key_cache with no default-true twin, so its fragments go to default-true caves instead.
        expected = {V9200.version: False, V9206.version: True, V9210.version: True}
        backup_sites = {V9206.version: 2, V9210.version: 4}
        for profile in (V9200, V9206, V9210):
            path = test_ipa(profile.version)
            if path is None:
                with self.subTest(version=profile.version):
                    self.skipTest(f"Spotify-{profile.version}.ipa not available (set RETRINE_TEST_IPA)")
                continue
            with self.subTest(version=profile.version), ZipFile(path) as z:
                base = z.read("Payload/Spotify.app/Spotify")
                patched, report = offline_backup(base)
                self.assertEqual(report["applied"], expected[profile.version], report)
                if not report["applied"]:
                    self.assertIs(patched, base)
                    self.assertFalse(report["access_default"]["applied"] or report["backup_default"]["applied"], report)
                    continue
                access, backup = report["access_default"]["sites"], report["backup_default"]["sites"]
                self.assertEqual((len(access), len(backup)), (3, backup_sites[profile.version]))
                if profile is V9210:
                    self.assertEqual([s["address"] for s in access], ["0x109f6bee0", "0x109f6beec", "0x109f6bef0"])
                    self.assertEqual([(s.get("cave"), s.get("address"), s["to"]) for s in backup],
                                     [("0x10d923ff0", None, "0x109a61488"), ("0x10d923fe0", None, "0x109a61398"),
                                      (None, "0x109f3193c", "0x10d923ff0"), (None, "0x109f319a4", "0x10d923fe0")])
                    self.assertTrue(all(int(s["cave"], 16) >= 0x10d923d00 for s in backup if "cave" in s))
                    # A default that matched while the other cannot apply ships nothing and is not reported applied.
                    occupied = bytearray(base)
                    occupied[backup[0]["file_offset"]] = 1
                    unchanged, withheld = offline_backup(bytes(occupied))
                    self.assertFalse(withheld["applied"] or withheld["access_default"]["applied"]
                                     or withheld["backup_default"]["applied"], withheld)
                    self.assertEqual(unchanged, bytes(occupied))
                    # Registration and read fragments go together; a malformed helper withholds the patch too.
                    preferred = V9210.preferred
                    for label, address, word, reason in (
                            ("read fragment", 0x109f319a0, "1f2003d5", "registration and read"),
                            ("registration fragment", 0x109f31938, "1f2003d5", "registration and read"),
                            ("read helper", 0x10adefb90, "45008052", "another shape"),
                            ("helper branch", 0x10adefba4, "1f2003d5", "another shape")):
                        with self.subTest(broken=label):
                            broken = bytearray(base)
                            broken[address - preferred:address - preferred + 4] = bytes.fromhex(word)
                            broken = bytes(broken)
                            same, alone = patch_backup(broken)
                            self.assertIs(same, broken)
                            self.assertFalse(alone["applied"], alone)
                            self.assertIn(reason, alone["reason"])
                            same, combined = offline_backup(broken)
                            self.assertIs(same, broken)
                            self.assertFalse(combined["applied"] or combined["access_default"]["applied"]
                                             or combined["backup_default"]["applied"], combined)
                self.assert_access_subsets_rejected(base, access)
                sites = access + backup
                for site in sites:
                    at, size = site["file_offset"], len(site["new_bytes"]) // 2
                    self.assertEqual(base[at:at + size].hex(), site["old_bytes"])
                    self.assertEqual(patched[at:at + size].hex(), site["new_bytes"])
                kinds = [[site] for site in backup] + [access, backup, sites]
                for chosen in kinds:
                    with self.subTest(existing=[site.get("address") or site.get("cave") for site in chosen]):
                        existing = bytearray(base)
                        for site in chosen:
                            at, size = site["file_offset"], len(site["new_bytes"]) // 2
                            existing[at:at + size] = patched[at:at + size]
                        with self.assertRaisesRegex(ValueError, "partial overlay"):
                            reject_native_overlay(existing, layout(existing)[2])
                with self.assertRaisesRegex(ValueError, "partial overlay"):
                    offline_backup(patched)


if __name__ == "__main__":
    unittest.main(verbosity=2)
