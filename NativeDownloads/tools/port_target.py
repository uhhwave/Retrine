#!/usr/bin/env python3
"""Draft a Pixie target for a new Spotify build from an older target's signatures.

A target JSON is a map of fixed addresses inside one exact Spotify executable:
the quota setter, the key-request caller, the export observation guards, the
caves and the manager field shift. Spotify moves all of that between builds.
This tool does the mechanical half of the port:

  1. read the new IPA's version, build, main UUID and SpotifyShared UUID;
  2. search the new executable for every byte signature the old target records;
  3. where a signature is short or duplicated, place it by its old distance
     from a site that did match, and only accept a candidate whose bytes match;
  4. allocate the caves in executable padding and check every branch reaches;
  5. suggest the manager field shift from the setter's load/store offsets;
  6. write a draft JSON with admission disabled and a report of what is left.

It cannot decide whether a layout is correct for the account, and it cannot
infer the C++ vtable or the render callback, which carry no byte signature.
The draft is always written with "enabled": false so it can be reviewed before
it patches anything. Nothing here edits pixie_target.py or the test fixture
constants; the report lists those steps.

Usage:
    python3 -B NativeDownloads/tools/port_target.py \
        --ipa ipa/Spotify-9.2.6.ipa \
        --from targets/spotify-9.2.2.json \
        --out targets/spotify-9.2.6.json
"""
from __future__ import annotations

import argparse
import copy
import json
import multiprocessing
import os
import plistlib
import struct
import sys
from concurrent.futures import ProcessPoolExecutor, ThreadPoolExecutor
from dataclasses import dataclass
from pathlib import Path
from typing import Optional
from zipfile import ZipFile

ROOT = Path(__file__).resolve().parents[1]
TOOLS = ROOT / "tools"
if str(TOOLS) not in sys.path:
    sys.path.insert(0, str(TOOLS))

from patch_layout import text_tail_padding  # noqa: E402
from patch_native_restrictions import branch, layout  # noqa: E402
from pixie_target import load_target  # noqa: E402

TEXT = b"__TEXT"
# Quota-block field offsets before manager_field_shift is added: the runtime's
# quota_block_base (0x2b0 in targets/runtime-1.2.json) plus 8,16,24,32,40. The
# setter loads them relative to the manager, so with shift 8 (9.2.0) they sit
# at 0x2c0..0x2e0, with 136 (9.2.2) at 0x340..0x360, with 152 (9.2.6) at
# 0x350..0x370. (The 9.2.0 absolute offsets are base+shift already; adding the
# source shift to them again voted one field step low: 144 instead of 152.)
CANONICAL_FIELDS = (0x2B8, 0x2C0, 0x2C8, 0x2D0, 0x2D8)
# Conservative reservations, larger than any emitted trampoline today. The
# patchers still enforce the real capacity; these only keep caves from touching.
RESERVED = {"quota": 48, "key": 256, "trace": 256}
CHUNK = 40
CHUNK_STRIDE = 16
MAIN_BINARY = "Payload/Spotify.app/Spotify"
SHARED_BINARY = "Payload/Spotify.app/Frameworks/SpotifyShared.framework/SpotifyShared"


@dataclass(frozen=True)
class Image:
    """A thin arm64 Mach-O, addressed by VM address rather than file offset."""

    raw: bytes
    segments: tuple
    uuid: bytes
    first_section: int

    @classmethod
    def parse(cls, raw: bytes) -> "Image":
        _, first_section, segments, uuid = layout(raw)
        if uuid is None:
            raise ValueError("Executable has no LC_UUID")
        return cls(bytes(raw), tuple(segments), uuid, first_section)

    def file_offset(self, address: int, size: int = 1) -> Optional[int]:
        for _, vm, _, fileoff, filesize, _ in self.segments:
            if filesize and vm <= address and address + size <= vm + filesize:
                return fileoff + address - vm
        return None

    def read(self, address: int, size: int) -> Optional[bytes]:
        offset = self.file_offset(address, size)
        return None if offset is None else self.raw[offset:offset + size]

    def find(self, signature: bytes, executable: bool = True, limit: int = 0) -> list:
        """VM addresses of a signature in file-backed, executable segments.

        Every target signature is code. Restricting the scan to executable
        segments keeps a short guard from matching identical bytes that happen
        to sit in __DATA. A positive `limit` stops after that many hits, which
        matters when a 40-byte function chunk recurs in copied code.
        """
        found = []
        for _, vm, _, fileoff, filesize, protection in self.segments:
            if not filesize or (executable and protection & 5 != 5):
                continue
            # A header or load command can contain a short guard by accident.
            start = self.first_section if fileoff == 0 else fileoff
            cursor = self.raw.find(signature, start, fileoff + filesize)
            while cursor >= 0:
                found.append(vm + cursor - fileoff)
                if limit and len(found) >= limit:
                    return sorted(set(found))
                cursor = self.raw.find(signature, cursor + 1, fileoff + filesize)
        return sorted(set(found))

    def data_segments(self):
        """File-backed segments that can hold pointers (everything but __TEXT)."""
        return tuple(segment for segment in self.segments
                     if segment[4] and (segment[5] & 5) != 5)

    def executable_range(self, address: int, size: int = 4) -> bool:
        return any(filesize and protection & 5 == 5
                   and vm <= address and address + size <= vm + filesize
                   for _, vm, _, _, filesize, protection in self.segments)

    def vm_for_file_offset(self, offset: int) -> Optional[int]:
        for _, vm, _, fileoff, filesize, _ in self.segments:
            if filesize and fileoff <= offset < fileoff + filesize:
                return vm + offset - fileoff
        return None


@dataclass(frozen=True)
class Site:
    key: str
    old: int
    signature: Optional[bytes]
    original: Optional[bytes]
    critical: bool


@dataclass
class Resolution:
    site: Site
    new: Optional[int]
    status: str
    detail: str = ""
    descriptor: Optional[int] = None


def source_sites(profile) -> list:
    """Everything the old target knows how to look for in a new executable."""
    sites = [
        Site("native.setter", profile.setter, profile.setter_head, profile.setter_head, True),
        Site("native.window", profile.window, profile.request_bytes, profile.request_bytes, True),
        Site("native.provider", profile.provider, profile.provider_head, profile.provider_head, True),
        Site("native.mapping", profile.mapping, profile.mapping_bytes, profile.mapping_bytes, True),
        Site("native.dlsym_stub", profile.dlsym, profile.dlsym_head, profile.dlsym_head, True),
        Site("native.manager_vtable", profile.vtable, None, None, True),
        Site("native.render_callback", profile.render_callback, None, None, False),
    ]
    for name, address, _, original, _ in profile.trace_points[1:]:
        sites.append(Site(f"trace.{name}", address, original, original, True))
    for name, address, _, original, _ in profile.export_points:
        sites.append(Site(f"export.{name}", address, original, original, True))
    for name, address, code in profile.export_windows:
        sites.append(Site(f"export.windows.{name}", address, code, code, True))
    return sites


def propose(image: Image, old: int, original: bytes, anchors) -> set:
    """Offsets are stable inside a function; try every matched site as an anchor.

    Only candidates whose bytes at the computed address still equal the old
    signature are accepted, and only the closest anchor distance is used: a
    local anchor keeps the delta meaningful when the whole image shifted.
    """
    ranked = []
    for anchor_old, anchor_new in anchors:
        candidate = anchor_new + (old - anchor_old)
        if image.read(candidate, len(original)) == original:
            ranked.append((abs(old - anchor_old), candidate))
    if not ranked:
        return set()
    ranked.sort()
    nearest = ranked[0][0]
    return {candidate for distance, candidate in ranked if distance == nearest}


def function_match(old_image: "Image", new_image: "Image", address: int,
                   span: int = 0x300) -> tuple:
    """Find the copy of the function at `address` in the new image.

    Recorded guards are often generic prologues that recur thousands of times,
    so their bytes cannot place a site on their own. Sample 40-byte chunks
    through the body instead: unchanged instructions vote for one new start
    address, and the winner is re-checked chunk by chunk. Returns
    (new address or None, agreeing chunk count, detail).
    """
    body = old_image.read(address, span)
    if body is None:
        return None, 0, "old function is not file-backed"
    offsets = list(range(0x10, len(body) - CHUNK + 1, CHUNK_STRIDE))
    if not offsets:
        return None, 0, "function is too short to fingerprint"
    votes = {}
    for offset in offsets:
        signature = body[offset:offset + CHUNK]
        for hit in new_image.find(signature, limit=4):
            start = hit - offset
            if start > 0 and not start & 3:
                votes[start] = votes.get(start, 0) + 1

    scored = []
    for start in votes:
        score = sum(1 for offset in offsets
                    if new_image.read(start + offset, CHUNK) == body[offset:offset + CHUNK])
        if score >= 2:
            scored.append((score, start))
    if not scored:
        return None, 0, "no two chunks of the old function are in one new place"
    scored.sort(reverse=True)
    best_score = scored[0][0]
    winners = sorted(start for score, start in scored if score == best_score)
    if len(winners) > 1:
        shown = ", ".join(f"0x{start:x}" for start in winners[:4])
        return None, best_score, f"{len(winners)} functions agree ({shown})"
    return winners[0], best_score, f"{best_score} of {len(offsets)} function chunks agree"


try:
    import numpy as _np
except ImportError:  # Fuzzy matching is optional; exact matching still works.
    _np = None

_NORMALIZED = {}


def _normalize(words):
    """Blank the fields that move between builds: branch and memory addresses.

    Field offsets and branch targets change, while opcode, register allocation
    and constants usually survive a rebuild. Comparing this stream finds a
    function whose layout moved even when no long run of bytes is identical.
    """
    if _np is None:
        return None
    out = words.copy()
    is_branch = (words & 0x7C000000) == 0x14000000           # B, BL
    is_cond = (words & 0xFF000010) == 0x54000000             # B.cond
    is_cbz = (words & 0x7E000000) == 0x34000000              # CBZ, CBNZ
    is_tbz = (words & 0x7E000000) == 0x36000000              # TBZ, TBNZ
    is_adr = (words & 0x1F000000) == 0x10000000              # ADR, ADRP
    is_mem = (words & 0x3A000000) == 0x38000000              # LDR/STR, all forms
    is_lit = (words & 0x3B000000) == 0x18000000              # LDR (literal)
    out[is_branch] &= _np.uint32(0xFC000000)
    out[is_cond] &= _np.uint32(0xFF000010)
    out[is_cbz] &= _np.uint32(0x7F000000)
    out[is_tbz] &= _np.uint32(0x7F000000)
    out[is_adr] &= _np.uint32(0x9F00001F)
    out[is_mem] &= _np.uint32(0xFFC003FF)
    out[is_lit] &= _np.uint32(0xFF00001F)
    return out


def _normalized_segments(image: "Image"):
    """Cached normalized instruction streams, still addressed by VM address."""
    key = (id(image), len(image.raw))
    cached = _NORMALIZED.get(key)
    if cached is not None:
        return cached
    segments = []
    for _, vm, _, fileoff, filesize, protection in image.segments:
        if not filesize or protection & 5 != 5 or filesize % 4:
            continue
        words = _np.frombuffer(image.raw[fileoff:fileoff + filesize], dtype="<u4")
        segments.append((vm, _normalize(words).tobytes()))
    _NORMALIZED[key] = segments
    return segments


def fuzzy_match(old_image: "Image", new_image: "Image", address: int,
                span: int = 0x300, width: int = 8) -> tuple:
    """Match a function ignoring branch targets and load/store displacements."""
    if _np is None:
        return None, 0, "numpy is not installed"
    body = old_image.read(address, span)
    if body is None or len(body) < width * 4 + 16:
        return None, 0, "old function is not file-backed"
    words = _np.frombuffer(body[:len(body) - len(body) % 4], dtype="<u4")
    normalized = _normalize(words)
    offsets = list(range(2, len(words) - width, 4))
    votes = {}
    streams = _normalized_segments(new_image)

    def verify(start):
        candidate = new_image.read(start, len(words) * 4)
        if candidate is None or len(candidate) != len(words) * 4:
            return 0
        return int((_normalize(_np.frombuffer(candidate, dtype="<u4")) == normalized).sum())

    needed = max(width * 3, int(len(words) * 0.4))
    for offset in offsets:
        pattern = normalized[offset:offset + width].tobytes()
        for vm, stream in streams:
            cursor = stream.find(pattern)
            hits = 0
            while cursor >= 0 and hits < 8:
                hits += 1
                start = vm + cursor - offset * 4
                votes[start] = votes.get(start, 0) + 1
                cursor = stream.find(pattern, cursor + 4)
    scored = []
    for start, _ in votes.items():
        score = verify(start)
        if score >= needed:
            scored.append((score, start))
    if not scored:
        return None, 0, "no instruction-normalized match"
    scored.sort(reverse=True)
    best_score = scored[0][0]
    winners = sorted(start for score, start in scored if score == best_score)
    if len(winners) > 1:
        shown = ", ".join(f"0x{start:x}" for start in winners[:4])
        return None, best_score, f"{len(winners)} identical instruction streams ({shown})"
    return winners[0], best_score, f"{best_score} of {len(words)} instructions agree"


def _prefix_run(old_image: "Image", new_image: "Image", address: int,
                candidate: Optional[int], span: int = 0x300) -> int:
    """Length of the normalized instruction run from `address` at `candidate`."""
    if candidate is None:
        return 0
    body = old_image.read(address, span)
    fresh = new_image.read(candidate, span)
    if body is None or fresh is None:
        return 0
    run = 0
    for new_word, old_word in zip(
            _normalize(_np.frombuffer(fresh, dtype="<u4")),
            _normalize(_np.frombuffer(body, dtype="<u4"))):
        if new_word != old_word:
            break
        run += 1
    return run


def prefix_match(old_image: "Image", new_image: "Image", address: int,
                 span: int = 0x300, widths=(24, 16, 12, 8)) -> tuple:
    """Find a site by a long normalized run starting exactly at the site.

    Block reordering can move a function's body away from its entry block, so
    whole-span exact and fuzzy scores fail even when the entry instructions
    are unchanged (Spotify 9.2.6 CacheCipher: the entry block is identical
    except branch targets, the body blocks moved; its Success callback kept
    only its first 16 instructions). Search for the site's first instructions
    as one normalized pattern, largest width first; only a unique hit at some
    width is accepted, and the agreeing run is measured before reporting it.
    """
    if _np is None:
        return None, 0, "numpy is not installed"
    body = old_image.read(address, span)
    if body is None:
        return None, 0, "old function is not file-backed"
    words = _np.frombuffer(body, dtype="<u4")
    counts = []
    for width in widths:
        if len(words) < width:
            continue
        pattern = _normalize(words[:width]).tobytes()
        hits = []
        for vm, stream in _normalized_segments(new_image):
            cursor = stream.find(pattern)
            while cursor >= 0:
                if cursor % 4 == 0:
                    hits.append(vm + cursor)
                cursor = stream.find(pattern, cursor + 4)
        counts.append(len(hits))
        if len(hits) == 1:
            run = _prefix_run(old_image, new_image, address, hits[0], span)
            return hits[0], run, f"first {run} instructions agree (normalized)"
    detail = ", ".join(f"width {width}: {count}" for width, count in zip(widths, counts))
    return None, max(counts, default=0), f"no unique prefix ({detail})"


def chained_address(value: int, base: int, image: "Image"):
    """Decode a chained-fixup slot, falling back to a plain pointer."""
    for candidate in (value, (value & 0xFFFFFFFFF) + base):
        if image.executable_range(candidate):
            return candidate
    return None


def pointer_sites(image: "Image", target: int, limit: int = 64) -> list:
    """Addresses of pointer slots that hold `target`, plain or chained-fixup.

    A chained slot stores only the low 36 bits of the rebased target, with the
    chain link in the upper bits, so an exact 8-byte search misses it. Match
    the low word and check the next nibble instead.
    """
    base = next((vm for name, vm, _, _, _, _ in image.segments if name == TEXT), 0x100000000)
    low = (target - base) & 0xFFFFFFFFF
    plain = struct.pack("<Q", target)
    low_word = struct.pack("<I", low & 0xFFFFFFFF)
    high_nibble = (low >> 32) & 0xF
    found = []
    for _, vm, _, fileoff, filesize, _ in image.data_segments():
        data = image.raw[fileoff:fileoff + filesize]
        cursor = data.find(plain)
        while cursor >= 0:
            found.append(vm + cursor)
            if len(found) >= limit:
                return sorted(set(found))
            cursor = data.find(plain, cursor + 1)
        cursor = data.find(low_word)
        while cursor >= 0:
            if cursor % 8 == 0 and cursor + 8 <= len(data) and data[cursor + 4] & 0xF == high_nibble:
                found.append(vm + cursor)
                if len(found) >= limit:
                    return sorted(set(found))
            cursor = data.find(low_word, cursor + 1)
    return sorted(set(found))


def find_vtable(old_image: "Image", new_image: "Image", old_vtable: int) -> tuple:
    """Follow the first methods of the old vtable into the new image.

    The vtable has no byte signature, but its slots point at virtual methods.
    Match a few of those functions, then look for a data slot whose following
    entries point at the same functions in the same order.
    """
    old_base = next((vm for name, vm, _, _, _, _ in old_image.segments if name == TEXT), 0x100000000)
    new_base = next((vm for name, vm, _, _, _, _ in new_image.segments if name == TEXT), 0x100000000)
    old_methods = []
    for index in range(4):
        raw = old_image.read(old_vtable + index * 8, 8)
        if raw is None:
            return None, f"old vtable slot {index} is not file-backed"
        target = chained_address(struct.unpack("<Q", raw)[0], old_base, old_image)
        if target is None:
            return None, f"old vtable slot {index} does not decode to code"
        old_methods.append(target)

    new_methods = []
    for target in old_methods:
        new, _, detail = function_match(old_image, new_image, target, span=0x100)
        if new is None:
            new, _, detail = fuzzy_match(old_image, new_image, target, span=0x100)
        new_methods.append(new)
    known = [(index, address) for index, address in enumerate(new_methods) if address is not None]
    if len(known) < 2:
        return None, "fewer than two virtual methods could be matched"

    confirmed = []
    for slot in pointer_sites(new_image, known[0][1]):
        if slot % 8:
            continue
        matches = True
        for index, address in known[1:]:
            raw = new_image.read(slot + index * 8, 8)
            decoded = None if raw is None else chained_address(
                struct.unpack("<Q", raw)[0], new_base, new_image)
            if decoded != address:
                matches = False
                break
        if matches:
            confirmed.append(slot)
    if len(confirmed) == 1:
        return confirmed[0], f"followed {len(known)} virtual methods"
    if confirmed:
        return None, "several vtables agree: " + ", ".join(f"0x{slot:x}" for slot in confirmed[:4])
    return None, "no pointer run matches the old methods"


def find_dlsym_stub(image: "Image"):
    """Locate the stub whose chained GOT entry is bound to `_dlsym`.

    The stub's instructions change with every page layout, but its binding does
    not. Walk __stubs and decode each stub's ADRP/LDR target until the import
    name is `_dlsym`.
    """
    data = image.raw
    ncmds = struct.unpack_from("<I", data, 16)[0]
    cursor, symtab, dysym, fixups, stubs = 32, None, None, None, None
    for _ in range(ncmds):
        command, length = struct.unpack_from("<II", data, cursor)
        if command == 2:
            symtab = struct.unpack_from("<IIII", data, cursor + 8)
        elif command == 0xB:
            dysym = struct.unpack_from("<IIIIIIIIIIIIIIIIII", data, cursor + 8)
        elif command == 0x80000034:
            fixups = struct.unpack_from("<II", data, cursor + 8)
        elif command == 0x19:
            for index in range(struct.unpack_from("<I", data, cursor + 64)[0]):
                section = cursor + 72 + index * 80
                if data[section:section + 16].split(b"\0")[0] == b"__stubs":
                    address, size = struct.unpack_from("<QQ", data, section + 32)
                    first, width = struct.unpack_from("<II", data, section + 68)
                    stubs = (address, size, first, width)
        cursor += length
    if not (symtab and dysym and fixups and stubs):
        return None, "missing __stubs or chained fixups"

    address, size, first, width = stubs
    base, fsize = fixups
    version, starts, imports, symbols, count, fmt, symbol_fmt = struct.unpack_from("<7I", data, base)
    if version or fmt != 1 or symbol_fmt or starts + 4 > fsize:
        return None, "unsupported chained fixup format"
    for index in range(size // width):
        stub = address + index * width
        raw = image.read(stub, 12)
        if raw is None or len(raw) < 12:
            continue
        adrp, ldr = struct.unpack_from("<II", raw)
        if adrp & 0x9F000000 != 0x90000000 or ldr & 0xFFC00000 != 0xF9400000:
            continue
        pages = ((adrp >> 29) & 3) | (((adrp >> 5) & 0x7FFFF) << 2)
        if pages & (1 << 20):
            pages -= 1 << 21
        slot = (stub & ~0xFFF) + pages * 4096 + ((ldr >> 10) & 0xFFF) * 8
        pointer = image.read(slot, 8)
        if pointer is None:
            continue
        value = struct.unpack("<Q", pointer)[0]
        if not value >> 63:
            continue
        import_index = value & 0xFFFFFF
        if import_index >= count or imports + 4 * (import_index + 1) > fsize:
            continue
        record = struct.unpack_from("<I", data, base + imports + 4 * import_index)[0]
        start = base + symbols + (record >> 9)
        end = data.find(b"\0", start, base + fsize)
        if end < 0:
            continue
        if data[start:end] == b"_dlsym":
            return stub, f"stub {index} is bound to _dlsym"
    return None, "no stub is bound to _dlsym"


def provider_context_register(image: Image, provider: int) -> Optional[int]:
    """The register the key provider keeps its x8 context in, in the new image.

    Up to 9.2.6 the prologue saves x8 with `mov xN, x8` at provider+0x28.
    9.2.10 leaves `mov x26, x3` there and does the save inside the first
    outlined helper the prologue calls. Walk the same shapes as
    discover_target.provider_context_register so a port never inherits the
    old build's register.
    """
    def word(address: int) -> Optional[int]:
        raw = image.read(address, 4)
        return None if raw is None else struct.unpack("<I", raw)[0]

    def saved(value: int) -> Optional[int]:
        return value & 31 if value & 0xFFFFFFE0 == 0xAA0803E0 else None

    def keeps_x8(value: int) -> bool:
        return value & 0xFFE0FFE0 == 0xAA0003E0 and value & 31 != 8

    value = word(provider + 0x28)
    register = None if value is None else saved(value)
    if register is not None:
        return register
    cursor = provider + 0x28
    while cursor < provider + 0x40:
        value = word(cursor)
        if value is None or not keeps_x8(value):
            break
        cursor += 4
    value = word(cursor)
    if value is None or value & 0xFC000000 != 0x94000000:  # BL
        return None
    displacement = value & 0x3FFFFFF
    if displacement & 0x2000000:
        displacement -= 0x4000000
    helper = cursor + displacement * 4
    for offset in range(0, 0x20, 4):
        value = word(helper + offset)
        if value is None:
            return None
        register = saved(value)
        if register is not None:
            return register
        if not keeps_x8(value):
            break
    return None


def quota_pointer_offsets(image: Image, setter: int) -> list:
    """Manager offsets the setter reads through a pointer (indirect quota fields).

    9.2.10 loads a pointer from the manager and then dereferences it. There is
    no single field block to shift in that shape; reporting the offsets lets a
    draft pick the pointer-indirected runtime instead of a bogus shift.
    """
    words = []
    for index in range(0, 0x180, 4):
        raw = image.read(setter + index, 4)
        if raw is None:
            break
        words.append(struct.unpack("<I", raw)[0])
    offsets = []
    for current, following in zip(words, words[1:]):
        if current & 0xFFC00000 != 0xF9400000:  # ldr xN, [xM, #imm]
            continue
        if following & 0xFFC00000 not in (0xB9400000, 0xF9400000):  # ldr w/xN, [xN]
            continue
        if (following >> 10) & 0xFFF:  # the dereference is at offset zero
            continue
        if ((following >> 5) & 31) != (current & 31) or (following & 31) != (current & 31):
            continue
        offsets.append(((current >> 10) & 0xFFF) * 8)
    return sorted(set(offsets))


def indirect_runtime() -> Optional[str]:
    """The shared runtime file describing pointer-indirected quota fields."""
    for path in sorted((ROOT / "targets").glob("runtime-*.json")):
        try:
            runtime = json.loads(path.read_text())
        except (OSError, ValueError):
            continue
        if runtime.get("quota_indirect"):
            return path.name
    return None


_MATCH_STATE = None


def load_main_binary(path):
    """Read just the Spotify executable from an IPA, for a worker process."""
    with ZipFile(Path(path)) as archive:
        return Image.parse(archive.read(MAIN_BINARY))


def _match_init_images(old_image, new_image):
    global _MATCH_STATE
    _MATCH_STATE = (old_image, new_image)


def _match_init_paths(old_path, new_path):
    # Spawned workers cannot inherit the parsed images; they load their own
    # copies instead of pickling hundreds of megabytes through a pipe.
    global _MATCH_STATE
    _MATCH_STATE = (load_main_binary(old_path), load_main_binary(new_path))


def _match_site(task):
    """One site in a worker: exact chunks first, then instruction-normalized."""
    key, address = task
    old_image, new_image = _MATCH_STATE
    base = next((vm for name, vm, _, _, _, _ in new_image.segments if name == TEXT), 0x100000000)
    candidate, score, detail = function_match(old_image, new_image, address)
    if candidate is None:
        candidate, score, detail = fuzzy_match(old_image, new_image, address)
    if candidate is not None and candidate < base:
        candidate = None
    # A long normalized run starting at the site beats chunk voting at a
    # shifted alignment (which can land mid-function in a generic lookalike).
    prefix_candidate, prefix_run, prefix_detail = prefix_match(old_image, new_image, address)
    if prefix_candidate is not None and prefix_candidate >= base:
        run = _prefix_run(old_image, new_image, address, candidate)
        if candidate is None or prefix_run > run:
            if candidate is not None:
                prefix_detail += f" (preferred over match at 0x{candidate:x})"
            candidate, score, detail = prefix_candidate, prefix_run, prefix_detail
    return key, candidate if candidate is not None and candidate >= base else None, score, detail


def parallel_matches(image, old_image, tasks, jobs, old_path=None, new_path=None):
    """Resolve several sites at once; each scan of a 260 MB image is independent.

    macOS uses forked processes so the parsed images are shared copy-on-write.
    Windows has no fork: spawned workers load their own copies from the IPAs,
    which costs a few seconds but lets every core actually do work.
    """
    if jobs <= 1 or len(tasks) <= 1:
        _match_init_images(old_image, image)
        return {key: (candidate, score, detail)
                for key, candidate, score, detail in map(_match_site, tasks)}
    if os.name == "posix":
        pool = ProcessPoolExecutor(max_workers=jobs, mp_context=multiprocessing.get_context("fork"),
                                   initializer=_match_init_images, initargs=(old_image, image))
    elif old_path is not None and new_path is not None:
        pool = ProcessPoolExecutor(max_workers=jobs,
                                   initializer=_match_init_paths, initargs=(str(old_path), str(new_path)))
    else:
        pool = ThreadPoolExecutor(max_workers=jobs, initializer=_match_init_images,
                                  initargs=(old_image, image))
    with pool:
        results = pool.map(_match_site, tasks)
    return {key: (candidate, score, detail) for key, candidate, score, detail in results}


def proven_manager_vtable(image: Image, setter: int) -> tuple:
    """Manager vtable proved by two methods and its two-word header.

    The old build's vtable slot number is not stable (9.2.6 has the setter at
    slot 69, 9.2.10 at slot 60), so subtracting the old slot from the setter's
    new pointer site lands on a different class. Discovery proves the table
    from the setter and reservation entry instead; reuse that proof here.
    """
    try:
        import target_patterns
        catalog = json.loads((ROOT / "targets" / "discovery-patterns.json").read_text())
        context = target_patterns.scan_context(image.raw, catalog)
        indirect = target_patterns.setter_is_indirect(image.raw, setter)
        key = "reservation_check_indirect" if indirect else "reservation_check"
        reservations = context.get(key, [])
        if len(reservations) != 1:
            return None, f"{key}: expected one reservation check, found {len(reservations)}"
        entry = reservations[0] - (0x90 if indirect else 0x7C)
        tables = target_patterns.manager_vtable_candidates(image.raw, setter, entry)
        if len(tables) != 1:
            return None, f"manager vtable: expected one table, found {len(tables)}"
        return tables[0]["address"], "proved by the setter and reservation methods"
    except (ImportError, OSError, ValueError) as error:
        return None, f"vtable shape proof unavailable: {error}"


def vtable_from_cluster(image: "Image", setter: int, minimum: int = 32) -> tuple:
    """Find consecutive pointer slots into the setter's code page.

    The virtual methods sit next to the setter in Spotify's own binary. When a
    few individual methods changed too much to match, the vtable can still be
    read straight out of the new data segment as a run of code pointers.
    """
    if _np is None:
        return None, "numpy is needed for vtable clustering"
    base = next((vm for name, vm, _, _, _, _ in image.segments if name == TEXT), 0x100000000)
    low, high = setter & ~0xFFFF, (setter & ~0xFFFF) + 0x10000
    runs = []
    for _, vm, _, fileoff, filesize, _ in image.data_segments():
        size = filesize - filesize % 8
        if size < 8:
            continue
        words = _np.frombuffer(image.raw[fileoff:fileoff + size], dtype="<u8")
        chained = (words & _np.uint64(0xFFFFFFFFF)) + _np.uint64(base)
        ok = ((chained >= low) & (chained < high)) | ((words >= low) & (words < high))
        index = _np.nonzero(ok)[0]
        if not len(index):
            continue
        start = int(index[0])
        previous = start
        for value in index[1:]:
            value = int(value)
            if value != previous + 1:
                if previous - start + 1 >= minimum:
                    runs.append((previous - start + 1, vm + start * 8))
                start = value
            previous = value
        if previous - start + 1 >= minimum:
            runs.append((previous - start + 1, vm + start * 8))
    if not runs:
        return None, "no run of code pointers near the setter"
    runs.sort(reverse=True)
    if len(runs) > 1 and runs[0][0] == runs[1][0]:
        shown = ", ".join(f"0x{address:x}" for _, address in runs[:4])
        return None, f"several pointer runs agree ({shown})"
    count, address = runs[0]
    return address, f"{count} consecutive code pointers near the setter"


def vtable_from_setter_slot(old_image: "Image", image: "Image", old_vtable: int,
                            old_setter: int, new_setter: int, limit: int = 512) -> tuple:
    """Locate the manager vtable through the quota setter's slot.

    The setter is one of the manager's virtual methods: in the old build its
    address appears exactly once in the data segments, in the old vtable.
    The same slot index in the new vtable is therefore its new pointer site
    minus index*8. Accept only a candidate whose slots all decode into the
    new executable; a wrong candidate fails closed like an unset vtable.
    """
    old_base = next((vm for name, vm, _, _, _, _ in old_image.segments if name == TEXT), 0x100000000)
    slot = None
    for index in range(limit):
        raw = old_image.read(old_vtable + index * 8, 8)
        if raw is None:
            break
        if chained_address(struct.unpack("<Q", raw)[0], old_base, old_image) == old_setter:
            slot = index
            break
    if slot is None:
        return None, "setter is not among the old vtable's first slots"
    base = next((vm for name, vm, _, _, _, _ in image.segments if name == TEXT), 0x100000000)
    good = []
    for site in pointer_sites(image, new_setter):
        candidate = site - slot * 8
        if candidate % 8:
            continue
        decoded = 0
        for index in range(max(slot + 16, 80)):
            raw = image.read(candidate + index * 8, 8)
            if raw is None:
                break
            target = chained_address(struct.unpack("<Q", raw)[0], base, image)
            if target is None or not image.executable_range(target):
                break
            decoded += 1
        else:
            good.append(candidate)
            continue
        if decoded == max(slot + 16, 80):
            good.append(candidate)
    if len(good) == 1:
        return good[0], f"setter is slot {slot}; its pointer site gives the vtable"
    return None, f"setter slot {slot} gave {len(good)} plausible vtables"


def _descriptor_from_window(image: "Image", address: int, words) -> Optional[int]:
    """Owner descriptor offset from a `layout1` window's second instruction.

    Usually it is the load itself (`ldr x8,[x19,#imm]`). Spotify 9.2.6 calls
    a stub helper instead; follow that BL (bounded) to the same load there.
    """
    if len(words) < 2:
        return None
    word = words[1]
    if word & 0xFFC003FF == 0xF9400268:
        return ((word >> 10) & 4095) * 8
    if word >> 26 == 0b100101:  # BL helper
        delta = word & 0x3FFFFFF
        if delta & (1 << 25):
            delta -= 1 << 26
        target = address + 4 + delta * 4
        for offset in range(0, 32, 4):
            raw = image.read(target + offset, 4)
            if raw is None:
                return None
            helper = struct.unpack("<I", raw)[0]
            if helper & 0xFFC003FF == 0xF9400268:
                return ((helper >> 10) & 4095) * 8
            if helper == 0xD65F03C0:  # ret: helper ended without the load
                return None
    return None


def find_ldr_window(image: "Image", old_before: Optional[bytes], old_code: bytes,
                    anchor: Optional[int]) -> tuple:
    """Find a rewritten `layout1` window by shape, then by its context.

    `layout1` supplies the owner descriptor offset in its second load. When
    its whole instruction sequence was rewritten, match the normalized shape
    of the entire window (memory displacements blanked) over the whole image
    and take the hit nearest the anchor site, so the generator decodes this
    build's descriptor. The search is not capped: an early-exit cap fills the
    pool with low addresses in file order and picks an arbitrary load.

    If no whole-window shape survives (9.2.6 replaced the descriptor load
    with a call), fall back to the distinctive instructions immediately
    before the window (`old_before`): a unique context hit whose following
    window still matches word for word, except the replaced load and any
    ADD/SUB immediates, places it. Zero hits means manual, never a guess.
    Returns (address, detail, descriptor-or-None).
    """
    if _np is None:
        return None, "numpy is needed for semantic window lookup", None
    pattern = _normalize(_np.frombuffer(old_code, dtype="<u4")).tobytes()
    candidates = []
    for vm, stream in _normalized_segments(image):
        cursor = stream.find(pattern)
        while cursor >= 0:
            if cursor % 4 == 0:
                candidates.append(vm + cursor)
            cursor = stream.find(pattern, cursor + 4)
    if candidates:
        if anchor is not None:
            candidates.sort(key=lambda address: abs(address - anchor))
        chosen = candidates[0]
        raw = image.read(chosen, len(old_code))
        words = ([struct.unpack_from("<I", raw, i * 4)[0] for i in range(len(raw) // 4)]
                 if raw else [])
        descriptor = _descriptor_from_window(image, chosen, words)
        return chosen, (f"{len(candidates)} shape matches, chose 0x{chosen:x} "
                        f"(descriptor {descriptor})"), descriptor
    if not old_before:
        return None, "no normalized-shape match in the new executable", None
    # The window may have been rewritten around the descriptor load (9.2.6:
    # load became a call to a helper that still loads the descriptor, and
    # the following load moved into that helper), so same-index comparison
    # fails. Accept a context hit when its first word still matches, the
    # descriptor can still be extracted, and the window's last instruction
    # (the virtual call) is still present somewhere in the window.
    before_pattern = _normalize(_np.frombuffer(old_before, dtype="<u4")).tobytes()
    wanted = _normalize(_np.frombuffer(old_code, dtype="<u4"))
    accepted = []
    for vm, stream in _normalized_segments(image):
        cursor = stream.find(before_pattern)
        while cursor >= 0:
            if cursor % 4 == 0:
                candidate = vm + cursor + len(old_before)
                raw = image.read(candidate, len(old_code))
                if raw is not None:
                    words = [struct.unpack_from("<I", raw, i * 4)[0]
                             for i in range(len(raw) // 4)]
                    first = int(_normalize(_np.frombuffer(raw[:4], dtype="<u4"))[0])
                    descriptor = _descriptor_from_window(image, candidate, words)
                    if (first == int(wanted[0]) and descriptor is not None
                            and int(wanted[-1]) in words):
                        accepted.append((candidate, descriptor))
            cursor = stream.find(before_pattern, cursor + 4)
    if not accepted:
        return None, "no normalized-shape or context match in the new executable", None
    if anchor is not None:
        accepted.sort(key=lambda item: abs(item[0] - anchor))
    chosen, descriptor = accepted[0]
    return chosen, (f"context match ({len(accepted)} candidates), chose 0x{chosen:x} "
                    f"(descriptor {descriptor})"), descriptor


def find_semantic_window(image: "Image", old_code: bytes, anchor: Optional[int]) -> tuple:
    """Find a rewritten window by its instruction-normalized shape."""
    if _np is None:
        return None, "numpy is needed for semantic window lookup"
    pattern = _normalize(_np.frombuffer(old_code, dtype="<u4")).tobytes()
    candidates = []
    for vm, stream in _normalized_segments(image):
        cursor = stream.find(pattern)
        while cursor >= 0 and len(candidates) < 4096:
            if cursor % 4 == 0 and len(candidates) < 4096:
                candidates.append(vm + cursor)
            cursor = stream.find(pattern, cursor + 4)
    if not candidates:
        return None, "no matching instruction shape"
    if anchor is not None:
        candidates.sort(key=lambda address: abs(address - anchor))
    return candidates[0], f"{len(candidates)} candidates, chose 0x{candidates[0]:x}"


def apply_shape_proofs(image: Image, results: dict) -> None:
    """Place rewritten windows and guards with the proofs discovery uses.

    Short byte signatures and generic function matching land on lookalike
    copies of these fragments. The success callback, the request prologue and
    the share wrapper identify their own neighbours structurally, so trust
    those proofs over a nearby copy.
    """
    try:
        import target_patterns
    except ImportError:
        return
    base = next((vm for name, vm, *_ in image.segments if name in (TEXT, b"__TEXT")),
                0x100000000)
    success = results.get("trace.Success")
    if success is not None and success.new is not None:
        try:
            proof = target_patterns.offline_success_layout(image.raw, success.new)
        except ValueError:
            proof = {}
        for key, name in (("guard0", "layout0"), ("guard1", "layout1"),
                          ("entry_guard", "layout_entry"), ("helper_guard", "layout_helper")):
            part = proof.get(key)
            result = results.get(f"export.windows.{name}")
            if part is None or result is None:
                continue
            address = base + int(part["offset"], 16)
            code = bytes.fromhex(part["bytes"])
            if image.read(address, len(code)) != code:
                continue
            result.new = address
            result.status = "proof"
            result.detail = f"proved from the success callback ({key})"
            if name == "layout1":
                result.descriptor = int(proof.get("owner_descriptor", "0x0"), 16)

    window = results.get("native.window")
    path = results.get("export.MediaKeyPath")
    if window is not None and window.new is not None and path is not None:
        try:
            candidates = target_patterns.request_function_candidates(image.raw, window.new)
        except ValueError:
            candidates = []
        if len(candidates) == 1:
            path.new = candidates[0]
            path.status = "proof"
            path.detail = "proved from the guarded request prologue"

    wrapper = results.get("export.windows.share_wrapper_guard")
    constructor = results.get("export.windows.share_constructor_guard")
    if wrapper is not None and wrapper.new is not None and constructor is not None:
        raw = image.read(wrapper.new + 16, 4)
        if raw is not None:
            word = struct.unpack("<I", raw)[0]
            if word & 0xFC000000 == 0x94000000:
                displacement = word & 0x3FFFFFF
                if displacement & 0x2000000:
                    displacement -= 0x4000000
                address = wrapper.new + 16 + displacement * 4 + 0x60
                guard = bytes.fromhex("e00314aae20313aae30316aa")
                if image.read(address, len(guard)) == guard:
                    constructor.new = address
                    constructor.status = "proof"
                    constructor.detail = "proved from the share wrapper's second call"


def resolve(image: Image, profile, old_image: "Image" = None, jobs: int = 1,
            old_path: Optional[Path] = None, new_path: Optional[Path] = None) -> dict:
    """Locate every recorded signature, then disambiguate the short ones."""
    sites = source_sites(profile)
    results = {}
    for site in sites:
        if site.signature is None:
            results[site.key] = Resolution(site, None, "manual", "no byte signature; locate by hand")
            continue
        matches = image.find(site.signature)
        if len(matches) == 1:
            results[site.key] = Resolution(site, matches[0], "matched", f"unique {len(site.signature)}-byte signature")
        elif not matches:
            results[site.key] = Resolution(site, None, "missing", "signature not found")
        else:
            shown = ", ".join(f"0x{address:x}" for address in matches[:6])
            more = "..." if len(matches) > 6 else ""
            results[site.key] = Resolution(site, None, "ambiguous", f"{len(matches)} matches: {shown}{more}")

    if old_image is not None:
        tasks = []
        for result in results.values():
            if result.new is not None:
                continue
            if result.site.key == "native.manager_vtable":
                vtable, detail = find_vtable(old_image, image, result.site.old)
                if vtable is not None:
                    result.new = vtable
                    result.status = "vtable"
                    result.detail = detail
                else:
                    result.detail = detail
                continue
            if result.site.key == "native.dlsym_stub":
                stub, detail = find_dlsym_stub(image)
                if stub is not None:
                    result.new = stub
                    result.status = "binding"
                    result.detail = detail
                else:
                    result.detail += f"; {detail}"
                continue
            if not old_image.executable_range(result.site.old, 16):
                continue
            tasks.append((result.site.key, result.site.old))
        matches = parallel_matches(image, old_image, tasks, jobs, old_path, new_path)
        for result in results.values():
            match = matches.get(result.site.key)
            if match is None or result.new is not None:
                continue
            candidate, score, detail = match
            if candidate is not None:
                result.new = candidate
                result.status = "function"
                result.detail = detail
            elif score:
                result.detail += f"; {detail}"

    success = results.get("trace.Success")
    failure = results.get("trace.Failure")
    if success is not None and failure is not None and success.new is None and failure.new is not None:
        success.new = failure.new - (failure.site.old - success.site.old)
        success.status = "derived"
        success.detail = "paired with the resolved failure callback at its old distance"

    apply_shape_proofs(image, results)

    vtable = results.get("native.manager_vtable")
    setter = results.get("native.setter")
    if vtable is not None and vtable.new is None and setter is not None and setter.new is not None:
        candidate, detail = proven_manager_vtable(image, setter.new)
        if candidate is None:
            if old_image is not None:
                old_candidate, old_detail = vtable_from_setter_slot(
                    old_image, image, profile.vtable, profile.setter, setter.new)
                detail = (detail + "; " + old_detail).strip("; ")
                candidate = old_candidate
            if candidate is None:
                cluster, cluster_detail = vtable_from_cluster(image, setter.new)
                candidate = cluster
                detail = (detail + "; " + cluster_detail).strip("; ")
        if candidate is not None:
            vtable.new, vtable.status, vtable.detail = candidate, "vtable", detail
        else:
            vtable.detail += f"; {detail}"

    layout1 = results.get("export.windows.layout1")
    if layout1 is not None and layout1.new is None:
        window = results.get("native.window")
        old_code = (old_image.read(layout1.site.old, len(layout1.site.signature or b""))
                    if old_image is not None else None)
        old_before = (old_image.read(layout1.site.old - 16, 16)
                      if old_image is not None else None)
        if old_code:
            candidate, detail, descriptor = find_ldr_window(
                image, old_before, old_code, window.new if window else None)
        else:
            candidate, detail, descriptor = None, "no older image for the semantic lookup", None
        if candidate is not None:
            layout1.new, layout1.status, layout1.detail = candidate, "semantic", detail
            layout1.descriptor = descriptor
        else:
            layout1.detail += f"; {detail}"

    constructor = results.get("export.windows.share_constructor_guard")
    wrapper = results.get("export.windows.share_wrapper_guard")
    if constructor is not None and constructor.new is None and old_image is not None:
        old_code = old_image.read(constructor.site.old, len(constructor.site.signature or b""))
        if old_code:
            anchor = None
            if wrapper is not None and wrapper.new is not None:
                anchor = wrapper.new + (constructor.site.old - wrapper.site.old)
            candidate, detail = find_semantic_window(image, old_code, anchor)
            if candidate is not None:
                constructor.new, constructor.status, constructor.detail = candidate, "semantic", detail
            else:
                constructor.detail += f"; {detail}"

    anchors = [(result.site.old, result.new) for result in results.values()
               if result.status in ("matched", "proof", "function", "vtable", "anchored", "semantic")
               and result.new is not None]
    for result in results.values():
        if result.status not in ("missing", "ambiguous") or result.site.original is None:
            continue
        proposed = propose(image, result.site.old, result.site.original, anchors)
        if len(proposed) == 1:
            result.new = next(iter(proposed))
            result.status = "anchored"
            result.detail = "placed by its old offset from a matched site"
        elif len(proposed) > 1:
            shown = ", ".join(f"0x{address:x}" for address in sorted(proposed))
            result.detail += f"; anchored candidates: {shown}"

    # Some windows move with a matched neighbour but their instructions are
    # rewritten (9.2.10's cache_key_body and layout3). The byte anchor above
    # rejects them; accept a neighbour's offset when at least half of the
    # window's normalized instructions still agree at that address, and
    # record a candidate for a human otherwise.
    if _np is not None:
        for result in results.values():
            if result.status not in ("missing", "ambiguous") or result.site.original is None:
                continue
            neighbours = []
            for other in results.values():
                if other is result or other.new is None or other.site.key == result.site.key:
                    continue
                delta = result.site.old - other.site.old
                if delta and abs(delta) <= 0x1000:
                    neighbours.append((abs(delta), delta, other))
            if not neighbours:
                continue
            _, delta, other = min(neighbours)
            old_words = _normalize(_np.frombuffer(result.site.original, dtype="<u4"))
            total = len(old_words)
            length = len(result.site.original)

            def score(address):
                fresh = image.read(address, length)
                if fresh is None:
                    return -1, 0
                new_words = _normalize(_np.frombuffer(fresh, dtype="<u4"))
                agreeing = sum(1 for a, b in zip(old_words, new_words) if a == b)
                return agreeing, agreeing / total if total else 0

            expected = other.new + delta
            agreeing, share = score(expected)
            if share < 0.5:
                # The delta itself moved (9.2.6 -> 9.2.10 layout3 shifted
                # from +0x144 to +0x110). Scan a small window around the
                # neighbour for the best preserved shape instead of guessing
                # from the old delta alone.
                best = (-1, 0, None)
                for address in range(other.new - 0x200, other.new + 0x201, 4):
                    hit, ratio = score(address)
                    if ratio > best[1]:
                        best = (hit, ratio, address)
                if best[2] is not None and best[1] >= 0.5:
                    agreeing, share, expected = best
            if share >= 0.5:
                result.new = expected
                result.status = "changed"
                result.detail = (f"placed near {other.site.key} (old delta {delta:+#x}); "
                                 f"{agreeing}/{total} instructions agree after rewriting")
            else:
                result.detail += (f"; {other.site.key} at old delta {delta:+#x} expects "
                                  f"0x{expected:x} ({agreeing}/{total} instructions agree)")

    # Same-function neighbours keep their old spacing in a moved copy (the
    # unseal guard sits exactly 8 bytes before its point in every proven
    # target). When the nearest neighbour expects a site whose bytes still
    # match this site's signature, trust the neighbour over a weak
    # function match; otherwise record the changed delta for the reviewer.
    for result in results.values():
        if result.new is None or result.site.original is None or result.status == "proof":
            continue
        neighbours = []
        for other in results.values():
            if other is result or other.new is None:
                continue
            delta = result.site.old - other.site.old
            if delta and abs(delta) <= 0x1000:
                neighbours.append((abs(delta), delta, other))
        if not neighbours:
            continue
        _, delta, other = min(neighbours)
        expected = other.new + delta
        if expected == result.new:
            continue
        if abs(delta) <= 0x100 and image.read(expected, len(result.site.original)) == result.site.original:
            result.detail += (f"; placed by {other.site.key} at old delta {delta:+#x} "
                              f"(own placement at 0x{result.new:x} disagreed)")
            result.new = expected
            result.status = "anchored"
        else:
            result.detail += (f"; neighbour {other.site.key} was {delta:+#x} away in the "
                              f"old build, now expects 0x{expected:x}")

    # Short guards can be unique and still wrong once a function is rewritten.
    # When a nearby matched site disagrees with the direct hit, say so in the
    # report instead of hiding the doubt.
    for result in results.values():
        if result.status != "matched" or result.site.signature is None or len(result.site.signature) > 4:
            continue
        nearest = None
        for other in results.values():
            if other is result or other.new is None or other.site.key == result.site.key:
                continue
            distance = abs(other.site.old - result.site.old)
            if distance <= 0x1000 and (nearest is None or distance < nearest[0]):
                nearest = (distance, other)
        if nearest is not None:
            expected = nearest[1].new + (result.site.old - nearest[1].site.old)
            if expected != result.new:
                result.detail += f"; a nearby matched site expects 0x{expected:x}"

    # Success and Failure prologues are frequently identical. When there are
    # exactly two and they are the only copies, their address order is the
    # order the old target recorded.
    success = results.get("trace.Success")
    failure = results.get("trace.Failure")
    if (success and failure and success.new is None and failure.new is None
            and success.site.original is not None and success.site.original == failure.site.original):
        matches = image.find(success.site.original)
        if len(matches) == 2:
            success.new, failure.new = matches
            success.status = failure.status = "paired"
            success.detail = failure.detail = "identical prologue, assigned in address order"

    # The request boundary is the key-request caller itself, never a separate
    # function: its address is the window's fourth instruction by construction.
    window = results.get("native.window")
    call_old = profile.call_site
    call_site = Site("native.call_site", call_old, None, profile.request_bytes[12:16], True)
    if window and window.new is not None:
        results["native.call_site"] = Resolution(call_site, window.new + 12, "derived", "window + 12")
    else:
        results["native.call_site"] = Resolution(call_site, None, "missing", "window unresolved")
    return results


def field_shift_hint(image: Image, setter: int, source_shift: int) -> tuple:
    """Vote on the quota block's movement from the setter's own field accesses.

    A build that moves the counters behind pointers has no single block to
    shift; voting on its load displacements produces a nonsensical negative
    number. Detect the pointer-chasing shape and refuse the hint instead.
    """
    observed = set()
    words = []
    for index in range(0, 0x180, 4):
        offset = image.file_offset(setter + index, 4)
        if offset is None:
            break
        word = struct.unpack_from("<I", image.raw, offset)[0]
        words.append(word)
        displacement = None
        if word & 0xFFC00000 == 0xF9400000:  # ldr xN
            displacement = ((word >> 10) & 0xFFF) * 8
        elif word & 0xFFC00000 == 0xF9000000:  # str xN
            displacement = ((word >> 10) & 0xFFF) * 8
        elif word & 0xFFC00000 == 0xB9400000:  # ldr wN
            displacement = ((word >> 10) & 0xFFF) * 4
        elif word & 0xFFC00000 == 0xB9000000:  # str wN
            displacement = ((word >> 10) & 0xFFF) * 4
        elif word & 0xFFC00000 == 0x3DC00000:  # ldr qN
            displacement = ((word >> 10) & 0xFFF) * 16
        elif word & 0xFFC00000 == 0x3D800000:  # str qN
            displacement = ((word >> 10) & 0xFFF) * 16
        elif word & 0xFFC00000 == 0x39400000:  # ldrb
            displacement = (word >> 10) & 0xFFF
        elif word & 0xFFC00000 == 0x39000000:  # strb
            displacement = (word >> 10) & 0xFFF
        elif word & 0xFFC00000 == 0x79400000:  # ldrh
            displacement = ((word >> 10) & 0xFFF) * 2
        elif word & 0xFFC00000 == 0x79000000:  # strh
            displacement = ((word >> 10) & 0xFFF) * 2
        elif word & 0xFFE00C00 == 0xF8400000:  # ldur xN
            displacement = (word >> 12) & 0x1FF
            displacement -= 0x200 if displacement & 0x100 else 0
        elif word & 0xFFE00C00 == 0xF8000000:  # stur xN
            displacement = (word >> 12) & 0x1FF
            displacement -= 0x200 if displacement & 0x100 else 0
        elif word & 0xFFE00C00 == 0xB8400000:  # ldur wN
            displacement = (word >> 12) & 0x1FF
            displacement -= 0x200 if displacement & 0x100 else 0
        elif word & 0xFFE00C00 == 0xB8000000:  # stur wN
            displacement = (word >> 12) & 0x1FF
            displacement -= 0x200 if displacement & 0x100 else 0
        if displacement is not None and 0x180 <= displacement <= 0x800:
            observed.add(displacement)

    indirect = 0
    for index, word in enumerate(words[:-1]):
        following = words[index + 1]
        # ldr xN,[xM,#imm] followed by ldr x/wN,[xN] is a pointer chase: the
        # quota fields have both 64-bit durations and 32-bit counters.
        if (word & 0xFFC00000 == 0xF9400000
                and following & 0xFFC00000 in (0xF9400000, 0xB9400000)
                and (following >> 10) & 0xFFF == 0
                and (following >> 5) & 31 == word & 31
                and following & 31 == word & 31):
            indirect += 1
    if indirect >= 3:
        return None, indirect, sorted(observed) + [
            f"indirect quota fields ({indirect} pointer dereferences): the source "
            "reads one contiguous block and needs a layout change"]

    votes = {}
    for displacement in observed:
        for canonical in CANONICAL_FIELDS:
            delta = displacement - (canonical + source_shift)
            votes[delta] = votes.get(delta, 0) + 1
    if not votes:
        return None, 0, sorted(observed)
    best = max(votes.values())
    winners = [delta for delta, count in votes.items() if count == best]
    if len(winners) != 1 or best < 3:
        return None, best, sorted(observed)
    return source_shift + winners[0], best, sorted(observed)


def _regions(image: Image) -> list:
    # Header padding starts after the load commands as the packager leaves
    # them: audio-import injection appends commands and grows that area
    # (0x48 bytes on 9.2.6, which ate the first planned header cave at the
    # clean binary's commands_end). Plan against the injected layout.
    try:
        from patch_imports import patch as _patch_imports
        imported, _report = _patch_imports(image.raw)
        commands_end, first_section, _, _ = layout(imported)
    except ValueError:
        # No chained fixups to inject into (synthetic images): the clean
        # layout is the only header bound available.
        commands_end, first_section, _, _ = layout(image.raw)
    text = next(segment for segment in image.segments if segment[0] == TEXT)
    _, vm, _, fileoff, filesize, protection = text
    if protection & 5 != 5:
        raise ValueError("__TEXT is not executable")
    tail_start, tail_end = text_tail_padding(image.raw)
    regions = []
    for name, start, end in (("tail", tail_start, tail_end), ("header", commands_end, first_section)):
        if end <= start:
            continue
        vm_start = image.vm_for_file_offset(start)
        vm_end = image.vm_for_file_offset(end - 1)
        if vm_start is None or vm_end is None:
            continue
        regions.append((name, start, end, vm_start, vm_end + 1, fileoff, filesize, vm))
    return regions


def plan_caves(image: Image, profile, results: dict) -> dict:
    """Pack every trampoline into one executable padding region."""
    stride = profile.cave_capacity

    def address(key):
        result = results.get(key)
        if result is None or result.new is None:
            raise ValueError(f"cave planning needs a resolved {key}")
        return result.new

    # (label, reserved size, patch site that branches to it)
    order = [
        ("setter", RESERVED["quota"], address("native.setter")),
        ("selector", RESERVED["key"], address("native.call_site")),
        ("Request", RESERVED["trace"], address("native.call_site")),
        ("Success", RESERVED["trace"], address("trace.Success")),
        ("Failure", RESERVED["trace"], address("trace.Failure")),
    ]
    # Emitted export trampolines are 395/407 bytes; a full cave_capacity
    # reservation (512) can overflow a small tail region (Spotify 9.2.10 has
    # only 0x158c bytes). Pack by the real maximum plus alignment instead.
    export_stride = min(stride, 416)
    for name, _, address_value in results_export(profile, results):
        order.append((f"export:{name}", export_stride, address_value))

    cursors = {}
    placements = {}
    failures = []
    regions = {name: (vm_start, vm_end) for name, _, _, vm_start, vm_end, _, _, _ in _regions(image)}
    # Header padding is large and close to most sites; the tail is the fallback
    # for anything more than a 128 MiB branch away from the header.
    for label, size, site in order:
        placed = False
        for name in ("header", "tail"):
            if name not in regions:
                continue
            vm_start, vm_end = regions[name]
            if name == "header":
                # Pack downward from the first section: load-command growth
                # from import/tweak injection eats the header padding from
                # its start (the packager revalidates caves on the injected
                # binary), never from its end.
                base = (cursors.get(name, vm_end) - size) & ~15
                if base < vm_start:
                    failures.append(f"{name}: no room for {label}")
                    continue
            else:
                base = cursors.get(name, (vm_start + 15) & ~15)
                if base + size > vm_end:
                    failures.append(f"{name}: no room for {label}")
                    continue
            try:
                branch(site, base)
            except ValueError:
                continue
            offset = image.file_offset(base, size)
            if offset is None or any(image.raw[offset:offset + size]):
                failures.append(f"{name}: {label} cave occupied at 0x{base:x}")
                continue
            placements[label] = base
            cursors[name] = base if name == "header" else base + size
            placed = True
            break
        if not placed:
            raise ValueError(f"No reachable cave for {label}: " + "; ".join(failures))

    export_caves = {label.split(":", 1)[1]: near for label, near in placements.items()
                    if label.startswith("export:")}
    return {"region": ", ".join(f"{name} 0x{cursors[name]:x}" for name in cursors),
            "caves": placements, "export": export_caves,
            "export_base": min(export_caves.values()), "stride": stride, "notes": failures}


def results_export(profile, results):
    """(name, old address, new address) for every export point, in target order."""
    output = []
    for name, old, _, _, _ in profile.export_points:
        result = results.get(f"export.{name}")
        new = result.new if result else None
        output.append((name, old, new))
    return output


def build_draft(source_json: dict, profile, results: dict, caves: dict, image: Image,
                version: str, build: str, main_uuid: bytes, shared_uuid: bytes,
                shift: Optional[int], quota_offsets: Optional[list] = None) -> dict:
    """Answer sheet in the target schema, deliberately disabled."""
    draft = copy.deepcopy(source_json)
    draft["id"] = f"port-spotify-{version}-pixie-1.4"
    draft["spotify_version"] = version
    draft["spotify_build"] = build
    draft["uuid"] = main_uuid.hex()
    draft["shared_uuid"] = shared_uuid.hex()
    draft["primary"] = False

    draft["admission"] = {
        "enabled": False,
        "reservation_counters_verified": False,
        "runtime_layout_verified": False,
        "jailbreak": False,
        "reason": "Mechanical draft from tools/port_target.py. Finish the manual sites, "
                  "check the ABI and prove the layout before enabling.",
    }

    # Addresses with a signature.
    for key, field in (("native.setter", "setter"), ("native.window", "window"),
                       ("native.call_site", "call_site"), ("native.provider", "provider"),
                       ("native.mapping", "mapping"), ("native.dlsym_stub", "dlsym_stub"),
                       ("native.manager_vtable", "manager_vtable"),
                       ("native.render_callback", "render_callback")):
        result = results.get(key)
        if result is not None and result.new is not None:
            draft["native"][field] = hex(result.new)
        elif field in ("manager_vtable", "render_callback"):
            # Obviously incomplete rather than silently the old build's address.
            draft["native"][field] = "0x0"

    # Read the confirmed bytes back from the new binary: they are what the
    # guards will compare, not the old file's copy. Use the source signature's
    # own length; freezing 20/18 bytes here silently truncated the 9.2.10
    # window and mapping guards.
    for field, key in (("setter_original", "native.setter"),
                       ("window_original", "native.window"),
                       ("provider_head", "native.provider"),
                       ("mapping_original", "native.mapping"),
                       ("dlsym_stub_head", "native.dlsym_stub")):
        result = results.get(key)
        if result is not None and result.new is not None:
            length = len(result.site.signature or b"")
            value = image.read(result.new, length)
            if value is not None:
                draft["native"][field] = value.hex()

    if shift is not None:
        draft["native"]["manager_field_shift"] = shift
    elif quota_offsets:
        # Pointer-indirected quota fields have no single block to shift. The
        # pointer-array base lives in the indirect runtime and the shift is
        # zero; carrying the old build's shift would read the wrong address.
        runtime = indirect_runtime()
        if runtime is not None:
            draft["runtime"] = runtime
        draft["native"]["manager_field_shift"] = 0

    provider = results.get("native.provider")
    if provider is not None and provider.new is not None:
        register = provider_context_register(image, provider.new)
        if register is not None:
            draft["native"]["provider_context_register"] = register

    allocations = caves.get("caves", {})
    if "selector" in allocations:
        draft["native"]["selector_cave"] = hex(allocations["selector"])
    if "setter" in allocations:
        draft["native"]["setter_cave"] = hex(allocations["setter"])

    trace_points = draft.get("trace_points", [])
    trace_caves = tuple(allocations.get(label) for label in ("Request", "Success", "Failure"))
    for index, entry in enumerate(trace_points):
        key = "native.call_site" if entry.get("kind") == 0 else f"trace.{entry.get('name')}"
        result = results.get(key)
        if result is not None and result.new is not None:
            entry["address"] = hex(result.new)
            value = image.read(result.new, len(bytes.fromhex(entry.get("original", "")) or b"\0"))
            if value is not None:
                entry["original"] = value.hex()
        if index < len(trace_caves) and trace_caves[index] is not None:
            entry["cave"] = hex(trace_caves[index])

    export = draft.get("export", {})
    for name, entry in export.get("points", {}).items():
        result = results.get(f"export.{name}")
        if result is not None and result.new is not None:
            entry["address"] = hex(result.new)
            value = image.read(result.new, len(bytes.fromhex(entry.get("original", "")) or b"\0"))
            if value is not None:
                entry["original"] = value.hex()
        if name in caves["export"]:
            entry["cave"] = hex(caves["export"][name])
    if allocations:
        export["cave_base"] = hex(caves["export_base"])
        export["cave_stride"] = caves["stride"]

    for name, entry in export.get("windows", {}).items():
        result = results.get(f"export.windows.{name}")
        if result is not None and result.new is not None:
            entry["address"] = hex(result.new)
            value = image.read(result.new, len(bytes.fromhex(entry.get("bytes", "")) or b"\0"))
            if value is not None:
                entry["bytes"] = value.hex()

    layout1 = results.get("export.windows.layout1")
    if layout1 is not None and getattr(layout1, "descriptor", None) is not None:
        export["owner_descriptor_offset"] = layout1.descriptor

    # The source's runtime evidence belongs to the old build; do not carry its
    # claims forward. Keep only the schema's authorship/license fields.
    source_provenance = source_json.get("provenance", {})
    draft["provenance"] = {
        key: source_provenance[key]
        for key in ("repository", "license")
        if key in source_provenance
    }
    draft["provenance"]["scope"] = (
        f"Mechanical draft for Spotify {version} produced from "
        f"{source_json.get('id', 'an older target')} by tools/port_target.py. "
        "No runtime layout or device evidence is claimed."
    )
    draft["provenance"]["mechanical_port"] = {
        "tool": "NativeDownloads/tools/port_target.py",
        "source_target": source_json.get("id", ""),
        "source_version": profile.version,
        "manager_field_shift": shift if shift is not None else "unchanged: no evidence",
        "verified_on_device": False,
        "notes": "Signatures located by byte scan and by offset from a matched site; "
                 "the C++ vtable, render callback and runtime ABI were not derived.",
    }
    if quota_offsets:
        draft["provenance"]["mechanical_port"]["quota_indirect"] = True
        draft["provenance"]["mechanical_port"]["quota_field_offsets"] = [
            hex(offset) for offset in quota_offsets]
    return draft


def pc_relative(word: int) -> bool:
    """True for instructions whose meaning depends on their own address."""
    return ((word & 0x7C000000) == 0x14000000       # B, BL
            or (word & 0xFF000010) == 0x54000000    # B.cond
            or (word & 0x7E000000) == 0x34000000    # CBZ, CBNZ
            or (word & 0x7E000000) == 0x36000000    # TBZ, TBNZ
            or (word & 0x1F000000) == 0x10000000    # ADR, ADRP
            or (word & 0x3B000000) == 0x18000000)   # LDR (literal)


def replay_unsafe(image, results) -> list:
    """Sites whose displaced instructions cannot be replayed verbatim at a cave.

    The export and trace patchers replay the displaced entry instructions at
    the cave address; a PC-relative instruction there branches to the wrong
    place. The scanner must say so instead of drafting a crashing patch.
    """
    unsafe = []
    if image is None:
        return unsafe
    for result in results.values():
        if result.new is None or result.site.original is None:
            continue
        if not (result.site.key.startswith("export.") and ".windows." not in result.site.key
                or result.site.key.startswith("trace.")):
            continue
        code = image.read(result.new, len(result.site.original))
        if code is None:
            continue
        if any(pc_relative(struct.unpack_from("<I", code, offset)[0])
               for offset in range(0, len(code) - 3, 4)):
            unsafe.append(result.site.key)
    return unsafe


def report_text(source_json: dict, version: str, build: str, main_uuid: bytes, shared_uuid: bytes,
                results: dict, caves: dict, shift, shift_votes, observed, output: Path,
                image=None, shared_raw=None) -> str:
    def status_rank(status):
        return {"matched": 0, "proof": 0, "binding": 1, "function": 2, "vtable": 3, "semantic": 4,
                "anchored": 5, "paired": 6, "derived": 7, "manual": 8,
                "ambiguous": 9, "missing": 10}.get(status, 11)

    lines = [
        f"# Target port report: Spotify {version}",
        "",
        f"- Source target: `{source_json.get('id', '?')}` ({source_json.get('spotify_version')})",
        f"- Build: `{build}`",
        f"- Main UUID: `{main_uuid.hex()}`",
        f"- SpotifyShared UUID: `{shared_uuid.hex()}`",
        f"- Draft: `{output}` (admission disabled)",
        "",
        "## Sites",
        "",
        "| Site | Status | Old | New | Detail |",
        "| --- | --- | --- | --- | --- |",
    ]
    for result in sorted(results.values(), key=lambda item: (status_rank(item.status), item.site.key)):
        old = f"0x{result.site.old:x}"
        new = f"0x{result.new:x}" if result.new is not None else "-"
        detail = result.detail.replace("|", "\\|")
        lines.append(f"| `{result.site.key}` | {result.status} | {old} | {new} | {detail} |")

    lines += ["", "## Caves", "",
              f"Region `{caves['region']}`, export base `0x{caves['export_base']:x}`, "
              f"stride `{caves['stride']}`.", "",
              "| Allocation | Address |", "| --- | --- |"]
    for label, address in sorted(caves["caves"].items()):
        lines.append(f"| `{label}` | `0x{address:x}` |")
    for note in caves.get("notes", []):
        lines.append(f"| rejected region | {note} |")

    lines += ["", "## Manager field shift", ""]
    if shift is None:
        notes = [value if isinstance(value, str) else hex(value) for value in observed]
        indirect = any(isinstance(value, str) and "indirect quota fields" in value
                       for value in observed)
        if indirect:
            lines.append(f"Pointer-indirected quota fields ({', '.join(notes)}): there is no "
                         "single block to shift. The draft selects the indirect runtime and "
                         "sets the field shift to zero; confirm the pointer offsets and holder.")
        else:
            lines.append(f"No consistent movement found ({shift_votes} best votes). "
                         f"Observed offsets: {', '.join(notes) or 'none'}. "
                         "The draft keeps the source value: set this by hand.")
    else:
        source_shift = source_json.get("native", {}).get("manager_field_shift")
        lines.append(f"Suggested `{shift}` (source was `{source_shift}`), "
                     f"from {shift_votes} agreeing setter field accesses. Confirm against the counters.")

    manual = [result.site.key for result in results.values() if result.status == "manual"]
    broken = [result.site.key for result in results.values()
              if result.site.key != "native.manager_vtable" and result.status in ("missing", "ambiguous")]
    lines += ["", "## Still needs a person", ""]
    if broken:
        lines.append("- Unresolved signatures: " + ", ".join(f"`{key}`" for key in broken) + ".")
    if manual:
        lines.append("- No signature, so the tool cannot place: " + ", ".join(f"`{key}`" for key in manual) + ".")
        lines.append("  - `manager_vtable`: find the C++ vtable whose first slot points at the "
                     "offline manager's first virtual method (class dump or debugger).")
        lines.append("  - `render_callback`: read it from the diagnostics/source graph proof, "
                     "or leave the diagnostics gate closed.")
    unsafe = replay_unsafe(image, results)
    if unsafe:
        lines.append("- Replay-unsafe displaced instructions (the patchers replay them verbatim "
                     "at the cave, so a PC-relative instruction would branch to the wrong place): "
                     + ", ".join(f"`{key}`" for key in unsafe) + ".")
    if image is not None:
        runtime_name = source_json.get("runtime", "runtime-1.2.json")
        if any(isinstance(value, str) and "indirect quota fields" in value for value in observed):
            runtime_name = indirect_runtime() or runtime_name
        try:
            runtime = json.loads((ROOT / "targets" / runtime_name).read_text())
        except (OSError, ValueError):
            runtime = {}
        absent = []
        for cls, selector, *_ in runtime.get("objc_abi", []):
            in_main = cls.encode() in image.raw or selector.encode() in image.raw
            in_shared = (shared_raw is not None
                         and (cls.encode() in shared_raw or selector.encode() in shared_raw))
            if not in_main and not in_shared:
                absent.append(f"{cls}.{selector}")
        if absent:
            where = "both executables" if shared_raw is not None else "the main executable (shared image not checked)"
            lines.append(f"- Runtime ABI strings absent from {where}: "
                         + ", ".join(f"`{key}`" for key in absent) + ".")
    provider = results.get("native.provider")
    register = (provider_context_register(image, provider.new)
                if image is not None and provider is not None and provider.new is not None else None)
    if register is not None:
        lines.append(f"- `provider_context_register`: read from the new provider prologue as "
                     f"`{register}` (source was "
                     f"`{source_json.get('native', {}).get('provider_context_register')}`).")
    else:
        lines.append("- `provider_context_register`: confirm from the provider prologue (was "
                     f"`{source_json.get('native', {}).get('provider_context_register')}`).")
    lines.append("- `targets/runtime-*.json`: the ObjC method ABI is not verified by this tool. "
                 "Run the runtime admission checks against the new binary.")
    lines.append("- Header generation: `generate_target.layout_headers` decodes the export windows. "
                 "If one changed instruction shape, `generate_headers` raises instead of guessing; "
                 "that part still needs a person.")
    lines.append("- Device: downloads, restart persistence, offline playback and deletion.")
    lines += ["", "## Next steps", "",
              "1. Review every `anchored`, `paired`, `semantic` and `manual` row above.",
              "2. Register the draft: `load_target(ROOT / \"targets/spotify-%s.json\")` and add it to `TARGETS`." % version,
              "3. Add the version to `tests/target_foundation.py`, `tests/profiles.py` and "
              "`tests/profile_runtime.py`.",
              "4. Only then set `admission.enabled` and the runtime flags, after the device proof.",
              ""]
    return "\n".join(lines)


def draft_target(source_path: Path, raw: bytes, shared_uuid: bytes, version: str, build: str,
                 allow_incomplete: bool = False, output: Optional[Path] = None,
                 old_raw: Optional[bytes] = None, jobs: int = 1,
                 old_path: Optional[Path] = None, new_path: Optional[Path] = None,
                 shared_raw: Optional[bytes] = None):
    """Scan one executable and return (draft, report, results, caves, shift)."""
    profile = load_target(source_path)
    if not hasattr(profile, "setter"):
        raise ValueError(f"{source_path} is an admission-only target; pick an enabled one")
    source_json = json.loads(Path(source_path).read_text())
    image = Image.parse(raw)
    old_image = Image.parse(old_raw) if old_raw is not None else None
    if old_image is not None and old_image.uuid != profile.main_uuid:
        raise ValueError(f"{source_path} describes UUID {profile.main_uuid.hex()}, "
                         f"but --from-ipa is {old_image.uuid.hex()}")

    results = resolve(image, profile, old_image, jobs, old_path, new_path)
    missing = [result.site.key for result in results.values()
               if result.site.signature is not None and result.site.critical
               and result.new is None]
    if missing and not allow_incomplete:
        raise ValueError("Unresolved critical sites: " + ", ".join(missing))

    setter = results["native.setter"].new
    shift, votes, observed = field_shift_hint(
        image, setter, profile.manager_field_shift
    ) if setter is not None else (None, 0, [])
    quota_offsets = []
    if shift is None and setter is not None:
        # The shape proof names every limit pointer, including the 32-bit
        # tracks field a generic pointer-chase scan misses. Fall back to the
        # scan when the verified instruction shape changed in a new build.
        try:
            import target_patterns
            quota_offsets = sorted(target_patterns.setter_limit_fields(image.raw, setter).values())
        except (ImportError, ValueError):
            quota_offsets = quota_pointer_offsets(image, setter)
    if missing:
        caves = {"region": "none", "caves": {}, "export": {}, "export_base": 0,
                 "stride": profile.cave_capacity, "notes": ["not planned: unresolved sites"]}
    else:
        caves = plan_caves(image, profile, results)
    draft = build_draft(source_json, profile, results, caves, image, version, build,
                        image.uuid, shared_uuid, shift, quota_offsets)
    report = report_text(source_json, version, build, image.uuid, shared_uuid, results,
                         caves, shift, votes, observed,
                         output or (ROOT / "targets" / f"spotify-{version}.json"), image, shared_raw)
    return draft, report, results, caves, shift


def read_ipa(path: Path):
    with ZipFile(path) as archive:
        info = plistlib.loads(archive.read("Payload/Spotify.app/Info.plist"))
        raw = archive.read(MAIN_BINARY)
        shared = archive.read(SHARED_BINARY)
    main = Image.parse(raw)
    shared_image = Image.parse(shared)
    version = info.get("CFBundleShortVersionString")
    build = info.get("CFBundleVersion")
    if not isinstance(version, str) or not isinstance(build, str):
        raise ValueError("Malformed Spotify version metadata")
    return main, shared_image, version, build


def main(argv=None) -> int:
    parser = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    parser.add_argument("--ipa", type=Path, required=True, help="clean decrypted Spotify IPA")
    parser.add_argument("--from", dest="source", type=Path, required=True,
                        help="enabled target JSON of an older build, e.g. targets/spotify-9.2.2.json")
    parser.add_argument("--from-ipa", type=Path,
                        help="the older build's own IPA: matches whole functions and follows the vtable")
    parser.add_argument("--out", type=Path, help="draft target path (default: targets/spotify-<version>.json)")
    parser.add_argument("--report", type=Path, help="report path (default: <out>.report.md)")
    parser.add_argument("--allow-incomplete", action="store_true",
                        help="write a draft even when a critical signature is unresolved")
    parser.add_argument("--force", action="store_true", help="overwrite an existing draft")
    parser.add_argument("--jobs", type=int, default=min(16, os.cpu_count() or 1),
                        help="parallel site scans (default: up to 16)")
    args = parser.parse_args(argv)
    if args.jobs < 1:
        parser.error("--jobs must be at least 1")

    source = args.source.resolve()
    if not source.is_file():
        parser.error(f"source target not found: {source}")
    if not args.ipa.is_file():
        parser.error(f"IPA not found: {args.ipa}")

    main_image, shared_image, version, build = read_ipa(args.ipa)
    old_raw = None
    if args.from_ipa is not None:
        if not args.from_ipa.is_file():
            parser.error(f"older IPA not found: {args.from_ipa}")
        old_raw = read_ipa(args.from_ipa)[0].raw
    out = (args.out or (ROOT / "targets" / f"spotify-{version}.json")).resolve()
    if out == source or out.name.startswith("runtime-"):
        parser.error("refusing to overwrite the source or a shared runtime target")
    if out.exists() and not args.force:
        parser.error(f"{out} exists; pass --force to replace it")

    draft, report, results, caves, shift = draft_target(
        source, main_image.raw, shared_image.uuid, version, build,
        args.allow_incomplete, out, old_raw, args.jobs, args.from_ipa, args.ipa,
        shared_image.raw)

    out.parent.mkdir(parents=True, exist_ok=True)
    out.write_text(json.dumps(draft, indent=2) + "\n")
    report_path = (args.report or Path(str(out) + ".report.md")).resolve()
    report_path.write_text(report)

    counts = {}
    for result in results.values():
        counts[result.status] = counts.get(result.status, 0) + 1
    print(f"Draft written: {out}")
    print(f"Report written: {report_path}")
    print(f"Spotify {version} ({build}): " + ", ".join(f"{key} {value}" for key, value in sorted(counts.items())))
    print("Admission stays disabled: finish the report's manual items, then prove the layout on a device.")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
