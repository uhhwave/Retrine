"""Turn the core's Offline Backup switch on by default, any version.

Vitrine (AdNetwork.x) sets core-offline.offline_playable_cache in the remote configuration, but the core reads a fetched
configuration only at its next launch: the first launch of a fresh install runs on the built-in default (off),
so Offline access cannot be turned on until a relaunch. This patch makes the built-in default on.

The default is located by shape, not by address or UUID:

    "core-offline\\0offline_playable_cache\\0"      the flag's scope and name strings
    fragment:  adrp x3 ; add x3, x3, name ...     an outlined fragment that loads the name (and the scope) and returns
    call site: bl fragment ; bl H                 H = movz w5, #0 ; b T   (T registers or reads a bool flag)
    twin:      H1 = movz w5, #1 ; b T             an existing default-true twin of H for the same T

Every call site's `bl H` becomes `bl H1`. Every call site must have that shape and a twin, otherwise nothing
changes and the report says why. The nearest twin in branch range is used. Verified on Spotify 9.2.2 and 9.2.6
(two call sites: registration and read).

Spotify 9.2.10 outlines the whole call instead:

    fragment:  adrp x1, scope ; add x1, x1, scope ; adrp x3, name ; add x3, x3, name ; b H
    H:         movz w2, #12 ; movz w4, #22 ; movz w5, #0 ; b T     shared with core-offline.always_allow_key_cache

H is shared and no default-true twin with the same lengths exists, so each fragment's `b H` goes to a cave holding
H with `movz w5, #1`, one per T, in the last bytes of the zero padding after __TEXT's final section (Pixie's
profile caves fill that padding from its start). Verified on Spotify 9.2.10 (registration and read).
"""
import argparse
import json
import re
import struct
from pathlib import Path

from macho_text import _commands, _text_section, _uuid
from patch_layout import text_tail_padding

LC_SEGMENT_64 = 0x19
SCOPE = b"core-offline"
NAME = SCOPE + b"\0offline_playable_cache\0"
NAME_OFFSET = len(SCOPE) + 1
NAME_LENGTH = len(b"offline_playable_cache")
MOVZ_W5_0 = 0x52800005
MOVZ_W5_1 = 0x52800025
RET = 0xD65F03C0
CAVE_SIZE = 16


def _segments(data):
    for cmd, offset in _commands(data):
        if cmd == LC_SEGMENT_64:
            vmaddr, vmsize, fileoff, filesize = struct.unpack_from("<QQQQ", data, offset + 24)
            if filesize:
                yield vmaddr, fileoff, filesize


def _address(data, fileoff):
    for vmaddr, start, size in _segments(data):
        if start <= fileoff < start + size:
            return vmaddr + fileoff - start
    return None


def _branch_target(word, pc):
    """Destination of b/bl at pc, or None for another instruction."""
    if (word & 0x7C000000) != 0x14000000:
        return None
    delta = word & 0x3FFFFFF
    if delta & (1 << 25):
        delta -= 1 << 26
    return pc + delta * 4


def _bl(source, destination):
    delta = destination - source
    if delta % 4 or not -(1 << 27) <= delta < (1 << 27):
        raise ValueError("Branch target out of range")
    return 0x94000000 | ((delta >> 2) & 0x3FFFFFF)


def _b(source, destination):
    return _bl(source, destination) & ~0x80000000


def _in_range(source, destination):
    return -(1 << 27) <= destination - source < (1 << 27)


def _adrp_page(word, pc):
    """(register, page) of an adrp, or None."""
    if (word & 0x9F000000) != 0x90000000:
        return None
    imm = ((word >> 5) & 0x7FFFF) << 2 | (word >> 29) & 3
    if imm & (1 << 20):
        imm -= 1 << 21
    return word & 31, (pc & ~0xFFF) + (imm << 12)


def _outlined(data, words, base, fileoff, length, scope, name):
    """9.2.10 shape: (sites, caves, reason), or None when no fragment tail-branches to a helper."""
    def word_at(address):
        index = (address - base) // 4
        return words[index] if 0 <= index < len(words) else None

    load_scope = 0x91000021 | ((scope & 0xFFF) << 10)
    load_name = struct.pack("<I", 0x91000063 | ((name & 0xFFF) << 10))
    branches = []
    for match in re.finditer(re.escape(load_name), data[fileoff:fileoff + length]):
        index = match.start() // 4
        if match.start() % 4 or index < 3 or index + 1 >= len(words):
            continue
        if (_adrp_page(words[index - 1], base + (index - 1) * 4) == (3, name & ~0xFFF)
                and words[index - 2] == load_scope
                and _adrp_page(words[index - 3], base + (index - 3) * 4) == (1, scope & ~0xFFF)
                and (words[index + 1] & 0xFC000000) == 0x14000000):
            branches.append(index + 1)
    if not branches:
        return None
    tail_start, tail_end = text_tail_padding(data)
    text_vm = base - fileoff
    if _address(data, tail_start) != text_vm + tail_start:
        return [], "__TEXT does not map from the start of the file"
    helper_head = (0x52800002 | (len(SCOPE) << 5), 0x52800004 | (NAME_LENGTH << 5))

    def cave_code(address, target):
        return struct.pack("<4I", *helper_head, MOVZ_W5_1, _b(address + 12, target))

    targets, plans = [], []
    for index in branches:
        address = base + index * 4
        destination = _branch_target(words[index], address)
        if word_at(destination) is None:
            offset = destination - text_vm
            plans.append((index, address, destination, None))
            if not tail_start <= offset <= tail_end - CAVE_SIZE:
                return [], "the fragment at %s branches outside __text" % hex(address)
            continue
        head = tuple(word_at(destination + i * 4) for i in range(4))
        if head[:3] != (*helper_head, MOVZ_W5_0) or head[3] is None or (head[3] & 0xFC000000) != 0x14000000:
            return [], "the default helper at %s has another shape" % hex(destination)
        target = _branch_target(head[3], destination + 12)
        if target not in targets:
            targets.append(target)
        plans.append((index, address, destination, target))
    if any(plan[3] is None for plan in plans):
        # A fragment already branching into the padding is this patch's cave, whole or partial.
        raise ValueError("Existing Pixie Offline Backup patch or partial overlay")
    # Registration and read: both or neither, so the flag is never registered on and read off (or the reverse).
    if len(plans) != 2 or len(targets) != 2:
        return [], "expected the registration and read fragments, found %d fragment(s) for %d target(s)" % (
            len(plans), len(targets))
    caves = {target: text_vm + tail_end - CAVE_SIZE * (number + 1) for number, target in enumerate(targets)}
    changes = []
    for target, cave in caves.items():
        offset = cave - text_vm
        if offset < tail_start:
            return [], "no free padding for the default-true cave at %s" % hex(cave)
        if not _in_range(cave + 12, target):
            return [], "the default-true cave at %s cannot reach %s" % (hex(cave), hex(target))
        code = cave_code(cave, target)
        present = data[offset:offset + CAVE_SIZE]
        if any(present[i:i + 4] == code[i:i + 4] for i in range(0, CAVE_SIZE, 4)):
            raise ValueError("Existing Pixie Offline Backup patch or partial overlay")
        if any(present):
            return [], "no free padding for the default-true cave at %s" % hex(cave)
        changes.append((offset, code, {"cave": hex(cave), "to": hex(target)}))
    for index, address, helper, target in plans:
        if not _in_range(address, caves[target]):
            return [], "the fragment at %s cannot reach its cave" % hex(address)
        changes.append((fileoff + index * 4, struct.pack("<I", _b(address, caves[target])),
                        {"address": hex(address), "from": hex(helper), "to": hex(caves[target])}))
    return changes, None


def find(data):
    """Returns (changes, reason). Each change: (file_offset, new bytes, report fields)."""
    text = _text_section(data)
    if not text:
        return None, "not a thin arm64 Mach-O with __TEXT,__text"
    base, length, fileoff = text
    words = memoryview(data)[fileoff:fileoff + length - length % 4].cast("I")
    def word_at(address):
        index = (address - base) // 4
        return words[index] if 0 <= index < len(words) else None

    position = data.find(NAME)
    if position < 0 or data.find(NAME, position + 1) >= 0:
        return [], "the flag's name is missing or not unique"
    scope = _address(data, position)
    name = _address(data, position + NAME_OFFSET)
    outlined = _outlined(data, words, base, fileoff, length, scope, name)
    if outlined is not None:
        return outlined
    # add x3, x3, #lo12(name), preceded within the fragment by adrp x3, page(name).
    add = struct.pack("<I", 0x91000063 | ((name & 0xFFF) << 10))
    fragments = []
    for match in re.finditer(re.escape(add), data[fileoff:fileoff + length]):
        if match.start() % 4:
            continue
        index = match.start() // 4
        for back in range(1, 4):
            page = _adrp_page(words[index - back], base + (index - back) * 4) if index >= back else None
            if page == (3, name & ~0xFFF):
                break
        else:
            continue
        start = index
        while start > 0 and index - start < 8 and words[start - 1] != RET:
            start -= 1
        if words[start - 1] == RET:
            fragments.append(base + start * 4)
    if len(fragments) != 1:
        return [], "the flag's fragment is missing or ambiguous (%d)" % len(fragments)
    fragment = fragments[0]

    # Search only the opcode byte of each aligned instruction during input admission.
    opcodes = data[fileoff + 3:fileoff + length:4]
    branches = (match.start() for match in re.finditer(rb"[\x94-\x97]", opcodes))
    calls = [i for i in branches if _branch_target(words[i], base + i * 4) == fragment]
    if not calls:
        return [], "the flag's fragment is never called"
    twins = {}
    sites = []
    for index in calls:
        address = base + (index + 1) * 4
        helper = _branch_target(words[index + 1], address)
        if helper is not None and (words[index + 1] & 0xFC000000) == 0x94000000 and word_at(helper) == MOVZ_W5_1:
            raise ValueError("Existing Pixie Offline Backup patch or partial overlay")
        if helper is None or (words[index + 1] & 0xFC000000) != 0x94000000 or word_at(helper) != MOVZ_W5_0:
            return [], "a call site at %s has another shape" % hex(address)
        target = _branch_target(word_at(helper + 4), helper + 4)
        if target is None or (word_at(helper + 4) & 0xFC000000) != 0x14000000:
            return [], "the default helper at %s has another shape" % hex(helper)
        if target not in twins:
            twins[target] = []
            for match in re.compile(re.escape(struct.pack("<I", MOVZ_W5_1))).finditer(data, fileoff, fileoff + length):
                offset = match.start() - fileoff
                if offset % 4 or offset + 8 > length:
                    continue
                branch = words[offset // 4 + 1]
                if (branch & 0xFC000000) == 0x14000000 and _branch_target(branch, base + offset + 4) == target:
                    twins[target].append(base + offset)
        # Any twin does the same; the nearest one keeps the bl in range (Spotify 9.2.6's first twin is 149 MiB away).
        reachable = [twin for twin in twins[target] if -(1 << 27) <= twin - address < (1 << 27)]
        if not reachable:
            return [], "no default-true twin for %s within branch range" % hex(target)
        twin = min(reachable, key=lambda twin: abs(twin - address))
        sites.append((fileoff + (index + 1) * 4, struct.pack("<I", _bl(address, twin)),
                      {"address": hex(address), "from": hex(helper), "to": hex(twin)}))
    return sites, None


def patch(data):
    """Point every call site of the flag's default at its default-true twin, or on the outlined shape every fragment
    at its default-true cave. An unknown shape never raises: the executable is returned unchanged with the reason."""
    report = {"applied": False}
    changes, reason = find(data)
    if not changes:
        report["reason"] = reason
        return data, report
    report["uuid"] = _uuid(data)
    result = bytearray(data)
    patched = []
    for offset, new, fields in changes:
        old = bytes(result[offset:offset + len(new)])
        result[offset:offset + len(new)] = new
        patched.append({"file_offset": offset, **fields, "old_bytes": old.hex(), "new_bytes": new.hex()})
    report.update({"applied": True, "sites": patched, "scope": "core-offline.offline_playable_cache defaults to on"})
    return bytes(result), report


def main():
    parser = argparse.ArgumentParser(description=__doc__.splitlines()[0])
    parser.add_argument("executable", type=Path, help="decrypted Spotify executable")
    parser.add_argument("--output", type=Path, help="write the patched executable here")
    args = parser.parse_args()
    patched, report = patch(args.executable.read_bytes())
    if args.output and report["applied"]:
        args.output.write_bytes(patched)
    print(json.dumps(report, indent=2))


if __name__ == "__main__":
    main()
