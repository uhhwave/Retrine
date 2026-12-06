"""Host checks for tools/port_target.py against a synthetic arm64 image.

The tool is mechanical: it finds the old target's byte signatures, places the
short or duplicated ones by their offset from a site that did match, packs the
caves and guesses the manager field shift. These fixtures plant those bytes in
a minimal Mach-O so the whole path is exercised without a new Spotify IPA.
"""
from __future__ import annotations

import hashlib
import importlib.util
import json
import struct
import sys
import tempfile
import unittest
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]
# Load tools/port_target.py by path: this file has the same name, so a plain
# import would find itself first when the suite runs it as a script.
_spec = importlib.util.spec_from_file_location("pixie_port_target", ROOT / "tools/port_target.py")
port_target = importlib.util.module_from_spec(_spec)
sys.modules["pixie_port_target"] = port_target
_spec.loader.exec_module(port_target)
draft_target = port_target.draft_target

BASE = 0x100000000
FIRST = 0x400
TAIL = 0x2000
OLD_SHIFT = 0x1000  # every old address sits this far below its new one
FIELD_MOVE = 0x40   # the quota fields moved this far beyond the source shift


def signature(name: str, length: int) -> bytes:
    """Distinct reproducible bytes; accidental collisions would make the scan lie."""
    out = b""
    counter = 0
    while len(out) < length:
        out += hashlib.sha256(f"{name}:{counter}".encode()).digest()
        counter += 1
    return out[:length]


def planted() -> dict:
    """Offsets inside the synthetic __text, in the order the target records them."""
    window = bytearray(signature("window", 20))
    window[12:16] = bytes.fromhex("02008052")  # key request mode store
    callback = signature("callback", 16)
    sites = {
        "setter": (0x100, signature("setter", 16)),
        "window": (0x200, bytes(window)),
        "provider": (0x300, signature("provider", 48)),
        "mapping": (0x380, signature("mapping", 18)),
        "dlsym": (0x400, signature("dlsym", 12)),
        "request": (0x20C, bytes.fromhex("02008052")),
        "success": (0x500, callback),
        "failure": (0x520, callback),
        "export.CacheKey": (0x700, signature("CacheKey", 16)),
        "export.StreamKey": (0x780, signature("StreamKey", 16)),
        "export.CacheCipher": (0x800, signature("CacheCipher", 16)),
        "export.CacheCipherApple": (0x880, signature("CacheCipherApple", 16)),
        "export.MediaKeyPath": (0x900, signature("MediaKeyPath", 16)),
        "export.MediaKeyBlob": (0x980, signature("MediaKeyBlob", 16)),
        "export.MediaContext": (0xA00, bytes.fromhex("a15e4039")),
        "export.MediaRecord": (0xA80, bytes.fromhex("fd7b42a9")),
        "export.UnsealedMediaKey": (0xB00, bytes.fromhex("e003803d")),
        "window.cache_key_body": (0x710, signature("cache_key_body", 24)),
        "window.unseal_guard": (0xAF8, signature("unseal_guard", 8) + bytes.fromhex("e003803d")),
        "window.unseal_caller": (0xA50, signature("unseal_caller", 16)),
        "window.share_wrapper_guard": (0xB80, signature("share_wrapper_guard", 16)),
        "window.share_constructor_guard": (0xBA0, signature("share_constructor_guard", 14)),
        "window.layout0": (0xC80, signature("layout0", 18)),
        "window.layout1": (0xD00, signature("layout1", 13)),
        "window.layout2": (0xD80, signature("layout2", 12)),
        "window.layout3": (0xE00, signature("layout3", 13)),
        "window.cache_storage_owner": (0xE80, signature("cache_storage_owner", 69)),
    }
    return sites


def build_image(omit=None) -> bytes:
    sites = planted()
    payload = bytearray(0x1000)
    for name, (offset, code) in sites.items():
        if name == omit:
            continue
        payload[offset:offset + len(code)] = code
    # Decoy for the short MediaContext guard, far from its anchored neighbours.
    payload[0xC00:0xC04] = sites["export.MediaContext"][1]
    # Setter field accesses: the source shift moved further by FIELD_MOVE.
    # Canonical offsets are quota_block_base + 8,16,24,32,40 (see the tool).
    for index, canonical in enumerate((0x2B8, 0x2C0, 0x2C8, 0x2D0, 0x2D8)):
        displacement = canonical + 8 + FIELD_MOVE
        word = 0xF9000000 | (((displacement // 8) & 0xFFF) << 10) | (19 << 5) | index
        struct.pack_into("<I", payload, 0x140 + index * 4, word)

    total = FIRST + len(payload) + TAIL
    body = bytearray(total)
    struct.pack_into("<IiiIIIII", body, 0, 0xFEEDFACF, 0x100000C, 0, 2, 2, 176, 0, 0)
    cursor = 32
    struct.pack_into("<II16sQQQQIIII", body, cursor, 0x19, 152, b"__TEXT",
                     BASE, total, 0, total, 7, 5, 1, 0)
    struct.pack_into("<16s16sQQIIIIIIII", body, cursor + 72, b"__text", b"__TEXT",
                     BASE + FIRST, len(payload), FIRST, 2, 0, 0, 0x80000400, 0, 0, 0)
    cursor += 152
    struct.pack_into("<II16s", body, cursor, 0x1B, 24, bytes(range(16)))
    body[FIRST:FIRST + len(payload)] = payload
    return bytes(body)


def synthetic_shifted(address_offset: int) -> int:
    return BASE + FIRST + address_offset


def source_json() -> dict:
    """A real target's schema, with every address and signature replaced."""
    source = json.loads((ROOT / "targets/spotify-9.2.0.json").read_text())
    sites = planted()

    def old(name):
        return synthetic_shifted(sites[name][0]) - OLD_SHIFT

    def new(name):
        return synthetic_shifted(sites[name][0])

    native = source["native"]
    native["setter"] = hex(old("setter"))
    native["setter_original"] = sites["setter"][1].hex()
    native["window"] = hex(old("window"))
    native["call_site"] = hex(new("request") - OLD_SHIFT)
    native["window_original"] = sites["window"][1].hex()
    native["provider"] = hex(old("provider"))
    native["provider_head"] = sites["provider"][1].hex()
    native["mapping"] = hex(old("mapping"))
    native["mapping_original"] = sites["mapping"][1].hex()
    native["dlsym_stub"] = hex(old("dlsym"))
    native["dlsym_stub_head"] = sites["dlsym"][1].hex()
    native["manager_vtable"] = hex(BASE + 0x9000)
    native["selector_cave"] = hex(BASE + 0x8000)
    native["setter_cave"] = hex(BASE + 0x8100)
    native["render_callback"] = hex(BASE + 0x9200)

    source["trace_points"][0]["address"] = hex(old("request"))
    source["trace_points"][0]["original"] = "02008052"
    source["trace_points"][1]["address"] = hex(old("success"))
    source["trace_points"][1]["original"] = sites["success"][1].hex()
    source["trace_points"][2]["address"] = hex(old("failure"))
    source["trace_points"][2]["original"] = sites["failure"][1].hex()

    for name, entry in source["export"]["points"].items():
        entry["address"] = hex(old(f"export.{name}"))
        entry["original"] = sites[f"export.{name}"][1].hex()
    names = {"layout0", "layout1", "layout2", "layout3", "cache_storage_owner",
             "unseal_guard", "unseal_caller", "share_wrapper_guard",
             "share_constructor_guard", "cache_key_body"}
    for name in names:
        source["export"]["windows"][name]["address"] = hex(old(f"window.{name}"))
        source["export"]["windows"][name]["bytes"] = sites[f"window.{name}"][1].hex()
    return source


class PortTarget(unittest.TestCase):
    def write_source(self, folder: Path) -> Path:
        path = folder / "source.json"
        path.write_text(json.dumps(source_json()))
        return path

    def test_scans_anchors_packs_and_shift(self):
        with tempfile.TemporaryDirectory(prefix="pixie-port-") as folder:
            source = self.write_source(Path(folder))
            draft, report, results, caves, shift = draft_target(
                source, build_image(), b"\x22" * 16, "9.2.6", "920602000")

        def new(name):
            return synthetic_shifted(planted()[name][0])

        self.assertEqual(results["native.setter"].status, "matched")
        self.assertEqual(results["native.setter"].new, new("setter"))
        self.assertEqual(results["native.window"].status, "matched")
        self.assertEqual(results["native.call_site"].new, new("request"))
        # Identical callback prologues are located by their offset from a
        # matched neighbour, or paired in address order when they stand alone.
        self.assertIn(results["trace.Success"].status, ("paired", "anchored"))
        self.assertEqual(results["trace.Success"].new, new("success"))
        self.assertEqual(results["trace.Failure"].new, new("failure"))
        # The decoy 4-byte MediaContext guard is rejected by its anchored neighbours.
        self.assertEqual(results["export.MediaContext"].new, new("export.MediaContext"))
        self.assertEqual(results["export.windows.unseal_guard"].status, "matched")
        # The vtable has no signature and must stay manual.
        self.assertEqual(results["native.manager_vtable"].status, "manual")

        self.assertEqual(draft["native"]["setter"], hex(new("setter")))
        self.assertEqual(draft["native"]["call_site"], hex(new("request")))
        self.assertEqual(draft["native"]["manager_vtable"], "0x0")
        self.assertEqual(draft["admission"]["enabled"], False)
        self.assertEqual(draft["native"]["manager_field_shift"], 8 + FIELD_MOVE)
        self.assertEqual(shift, 8 + FIELD_MOVE)
        self.assertIn("header", caves["region"])
        self.assertIn("tail", caves["region"])
        for label in ("setter", "selector", "Request", "Success", "Failure"):
            address = caves["caves"][label]
            self.assertGreaterEqual(address, BASE)  # header or tail padding
        self.assertEqual(draft["export"]["points"]["MediaContext"]["address"],
                         hex(new("export.MediaContext")))
        self.assertIn("manager_vtable", report)
        self.assertIn("admission disabled", report)

    def test_missing_critical_site_refuses_by_default(self):
        with tempfile.TemporaryDirectory(prefix="pixie-port-") as folder:
            source = self.write_source(Path(folder))
            with self.assertRaisesRegex(ValueError, "native.provider"):
                draft_target(source, build_image(omit="provider"), b"\x22" * 16,
                             "9.2.6", "920602000")
            draft, _, _, _, _ = draft_target(source, build_image(omit="provider"),
                                             b"\x22" * 16, "9.2.6", "920602000",
                                             allow_incomplete=True)
            self.assertEqual(draft["admission"]["enabled"], False)


if __name__ == "__main__":
    unittest.main(verbosity=2)
