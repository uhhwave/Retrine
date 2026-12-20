"""Discover a Pixie target profile for a Spotify build with no checked-in JSON.

Native, trace and export sites come from target_patterns, whose finders prove
each site by instruction shape and data flow (as upstream discover_target.py,
My-Name-Is-Jeff/vitrine f4cb8584a9a444ed77d039f86f85752889225f45, GPL-3.0).
Fields only Retrine's patchers use are derived here. Every unproven site raises
ValueError, and the patchers verify all bytes again when they apply the result.

    python3 tools/discover_target.py Spotify.ipa   # print the profile as JSON
"""
import json
import struct
from pathlib import Path

from generate_target import owner_descriptor_offset
from patch_key_request_mode import verify_dlsym_stub
from patch_layout import text_tail_padding
from patch_native_restrictions import layout
from pixie_target import ROOT, PROFILES, bundle_metadata
import target_patterns as patterns

CATALOG = json.loads((ROOT / "targets/discovery-patterns.json").read_text())
RUNTIME = "runtime-1.2.json"
# The primary target's replayed instructions and guarded request window.
REFERENCE, = (profile for profile in PROFILES if profile.primary)
# Header caves start past the load commands the IPA build inserts.
HEADER_CAVES = 0x20000
REACH = 0x8000000 - 0x1000
SLOTS = {"setter": 0x30, "selector": 0xc0, "trace": (0xf0, 0x100, 0x100), "export": 0x1a0}
# Spotify 9.2.2's render callback; the diagnostic source graph treats 0 as unknown.
RENDER_CALLBACK = bytes.fromhex(
    "a3050035f85fbca9f65701a9f44f02a9fd7b03a9fdc30091f30305aa16700291c8fe5f88"
    "08050011c87e0988a9ffff35083c40f9080300b4176c40b9f57e041b142448a9290114cb"
    "bf0a89eba9000054600a40f9610e40b9")
SHARE_CONSTRUCTOR = bytes.fromhex("e00314aae20313aae30316aa")
BL = 0x94000000


def one(label, candidates):
    if len(candidates) != 1:
        raise ValueError(f"{label}: expected one candidate, found {len(candidates)}")
    return candidates[0]


def branch_target(address, word):
    if word & 0xfc000000 != BL:
        raise ValueError(f"No call at {address:#x}")
    displacement = word & 0x3ffffff
    if displacement & 0x2000000:
        displacement -= 0x4000000
    return address + displacement * 4


class Text:
    def __init__(self, native):
        self.native = native
        self.end, self.first, segments, self.uuid = layout(native)
        if not self.uuid:
            raise ValueError("Executable UUID missing")
        _, self.vm, _, self.fileoff, self.size, protection = one(
            "text segment", [s for s in segments if s[0] == b"__TEXT"])
        if self.vm != REFERENCE.preferred or protection & 5 != 5:
            raise ValueError("Unsupported preferred address or text permissions")

    def code(self, address, length):
        if address < self.vm or address + length > self.vm + self.size:
            raise ValueError(f"Code outside text: {address:#x}")
        start = self.fileoff + address - self.vm
        return self.native[start:start + length]

    def word(self, address):
        return struct.unpack("<I", self.code(address, 4))[0]

    def find(self, pattern):
        found, cursor, stop = [], self.fileoff, self.fileoff + self.size
        while (hit := self.native.find(pattern, cursor, stop)) >= 0:
            cursor = hit + 1
            if (hit - self.fileoff) % 4 == 0:
                found.append(self.vm + hit - self.fileoff)
        return found


class Caves:
    """Disjoint trampoline slots in zero padding, each within direct branch range of its site."""
    def __init__(self, text):
        tail_start, tail_end = text_tail_padding(text.native)
        self.regions = []
        if text.end <= HEADER_CAVES < text.first:
            self.regions.append([text.vm + HEADER_CAVES, text.vm + text.first])
        tail = text.vm + tail_start - text.fileoff
        self.regions.append([(tail + 15) & ~15, text.vm + tail_end - text.fileoff])
        self.text = text

    def allocate(self, site, size):
        for region in self.regions:
            cursor, stop = region
            if cursor + size <= stop and abs(cursor - site) < REACH:
                if any(self.text.code(cursor, size)):
                    raise ValueError(f"Cave padding at {cursor:#x} is not empty")
                region[0] = cursor + size
                return cursor
        raise ValueError(f"No branch-reachable cave for {site:#x} ({size:#x} bytes)")


def provider_context_register(text, provider):
    """The register the key provider keeps its x8 context in: `mov xN, x8` at +0x28 (9.1.90 to 9.2.6), or in 9.2.10
    inside the outlined prologue helper its first call reaches, before that helper returns."""
    def saved(word):
        return word & 0x1f if word & 0xffffffe0 == 0xaa0803e0 else None
    def keeps_x8(word):  # mov xD, xM with D != x8
        return word & 0xffe0ffe0 == 0xaa0003e0 and word & 0x1f != 8
    register = saved(text.word(provider + 0x28))
    if register is not None:
        return register
    cursor = provider + 0x28
    while cursor < provider + 0x40 and keeps_x8(text.word(cursor)):
        cursor += 4
    if text.word(cursor) & 0xfc000000 == BL:
        helper = branch_target(cursor, text.word(cursor))
        for offset in range(0, 0x20, 4):
            word = text.word(helper + offset)
            if (register := saved(word)) is not None:
                return register
            if not keeps_x8(word):
                break
    raise ValueError("Key provider context register changed")


def share_guards(text):
    """mov x0,x20; bl; mov x1,#0; mov x20,x24; bl, and the constructor call 0x60 into its second callee."""
    wrappers = [address - 8 for address in text.find(bytes.fromhex("010080d2f40318aa"))
                if text.word(address - 8) == 0xaa1403e0
                and text.word(address - 4) & 0xfc000000 == BL and text.word(address + 8) & 0xfc000000 == BL]
    wrapper = one("share wrapper", wrappers)
    constructor = branch_target(wrapper + 16, text.word(wrapper + 16)) + 0x60
    if text.code(constructor, 12) != SHARE_CONSTRUCTOR or text.word(constructor + 12) & 0xfc000000 != BL:
        raise ValueError("Share constructor call changed")
    return wrapper, constructor


def discover(native, info, shared_uuid):
    version, build = bundle_metadata(info)
    text = Text(native)
    vm, code = text.vm, text.code
    context = patterns.scan_context(native, CATALOG)
    setter = one("restriction setter", patterns.setter_candidates(native))[0]
    limits = patterns.setter_limit_fields(native, setter)
    # 9.2.10 stores the manager's limit/counter fields behind pointers; the quota
    # block becomes the pointer-array base and its runtime profile marks it indirect.
    indirect = patterns.setter_is_indirect(native, setter)
    runtime_name = "runtime-1.3.json" if indirect else RUNTIME
    quota_block_base = json.loads((ROOT / "targets" / runtime_name).read_text())["quota_block_base"]
    reservation = one("reservation check",
                      context["reservation_check_indirect"] if indirect else context["reservation_check"])
    counters = patterns.reservation_fields(native, reservation, limits)
    if not indirect:
        patterns.reservation_flag_offsets(native, reservation)
    if counters["tracks"] + (0x10 if indirect else 8) != limits["music_tracks"]:
        raise ValueError("Reservation and limit fields are not contiguous")
    shift = counters["tracks"] - quota_block_base
    if shift < 0:
        raise ValueError("Reservation counters precede the runtime quota block")
    reservation_entry = reservation - (0x90 if indirect else 0x7c)
    table = one("manager vtable", patterns.manager_vtable_candidates(native, setter, reservation_entry))
    provider = one("key provider", patterns.provider_candidates(native))
    register = provider_context_register(text, provider["provider"])
    window = one("key request window", text.find(REFERENCE.request_bytes))
    request = one("key request function", patterns.request_function_candidates(native, window))
    success = one("success callback", context["trace_success_body"])
    failure = patterns.request_failure_callback(native, window)
    blob = one("media-key blob", context["export_blob_body"])
    unseal = one("unseal body", context["export_unseal_body"])
    dlsym = one("dlsym import stub", patterns.find_import_stubs(native, b"_dlsym"))
    verify_dlsym_stub(code(dlsym, 12))
    success_layout = patterns.offline_success_layout(native, success)
    stream = one("stream-key function", patterns.stream_key_candidates(native))["entry"]
    stream_layout = patterns.stream_success_layout(native, stream)
    cache_map = patterns.cache_map_profile(native)
    storage = patterns.cache_storage_profile(native, CATALOG, int(cache_map["owner_field"], 16))
    wrapper, constructor = share_guards(text)
    renders = text.find(RENDER_CALLBACK)
    render = renders[0] if len(renders) == 1 else 0

    caves = Caves(text)
    native_fields = {
        "setter": hex(setter), "setter_cave": hex(caves.allocate(setter, SLOTS["setter"])),
        "setter_original": code(setter, 16).hex(), "manager_vtable": hex(table["address"]),
        "window": hex(window), "call_site": hex(window + 12), "window_original": code(window, 24).hex(),
        "provider": hex(provider["provider"]), "provider_head": code(provider["provider"], 48).hex(),
        "mapping": hex(provider["mapping"]), "mapping_original": code(provider["mapping"], 24).hex(),
        "selector_cave": hex(caves.allocate(window + 12, SLOTS["selector"])),
        "dlsym_stub": hex(dlsym), "dlsym_stub_head": code(dlsym, 12).hex(),
        "render_callback": hex(render), "manager_field_shift": shift, "provider_context_register": register,
    }
    traces = []
    for (name, _, _, original, kind), address, slot in zip(
            REFERENCE.trace_points, (window + 12, success, failure), SLOTS["trace"]):
        if kind and code(address, len(original)) != original:
            raise ValueError(f"{name} callback instructions cannot be replayed")
        traces.append({"name": name, "address": hex(address), "cave": hex(caves.allocate(address, slot)),
                       "original": original.hex(), "kind": kind})
    sites = {
        "CacheKey": one("cache-key function", patterns.cache_key_candidates(native))["entry"],
        "StreamKey": stream,
        "CacheCipher": one("cache cipher", context["export_cache_cipher_body"]),
        "CacheCipherApple": one("Apple cache cipher", context["export_cache_cipher_apple_body"]),
        "MediaKeyPath": request, "MediaKeyBlob": blob,
        "MediaContext": one("media context", context["export_MediaContext"]),
        "MediaRecord": blob + 0x90, "UnsealedMediaKey": unseal + 8,
    }
    points = {}
    for name, _, _, original, kind in REFERENCE.export_points:
        address = sites[name]
        if code(address, len(original)) != original:
            raise ValueError(f"{name} displaced instructions changed")
        points[name] = {"address": hex(address), "original": original.hex(), "kind": kind,
                        "cave": hex(caves.allocate(address, SLOTS["export"]))}
    # Each branch site displaces its replayed instructions; one site inside another would chain trampolines.
    displaced = sorted([(setter, 16, "setter")] +
                       [(int(site["address"], 16), len(site["original"]) // 2, site["name"]) for site in traces] +
                       [(int(site["address"], 16), len(site["original"]) // 2, name) for name, site in points.items()])
    for (first, length, first_name), (second, _, second_name) in zip(displaced, displaced[1:]):
        if first + length > second:
            raise ValueError(f"{first_name} and {second_name} patch sites overlap")

    def window_at(address, length):
        return {"address": hex(address), "bytes": code(address, length).hex()}

    def guard(entry):
        address = vm + int(entry["offset"], 16)
        return {"address": hex(address), "bytes": entry["bytes"]}

    windows = {"layout0": guard(success_layout["guard0"]), "layout1": guard(success_layout["guard1"]),
               "layout2": guard(stream_layout[0]), "layout3": guard(stream_layout[1]),
               "layout_entry": guard(success_layout["entry_guard"])}
    if "helper_guard" in success_layout:
        windows["layout_helper"] = guard(success_layout["helper_guard"])
    cache_key_body = vm + int(cache_map["guard_offset"], 16)
    windows.update({
        "cache_storage_owner": guard({"offset": storage["guard_offset"], "bytes": storage["guard"]}),
        "unseal_guard": window_at(unseal, 12), "unseal_caller": window_at(blob + 0x60, 24),
        "share_wrapper_guard": window_at(wrapper, 20), "share_constructor_guard": window_at(constructor, 16),
        "cache_key_body": window_at(cache_key_body, 28),
    })
    decoded = owner_descriptor_offset({name: (int(entry["address"], 16), bytes.fromhex(entry["bytes"]))
                                       for name, entry in windows.items()})
    if decoded != int(success_layout["owner_descriptor"], 16):
        raise ValueError(f"Owner descriptor load {decoded:#x} differs from the success callback's "
                         f"descriptor field {success_layout['owner_descriptor']}")
    return {
        "id": f"retrine-spotify-{version}-discovered", "spotify_version": version, "spotify_build": build,
        "uuid": text.uuid.hex(), "shared_uuid": shared_uuid.hex(), "pixie_version": "1.4",
        "primary": False, "minimum_ios": "15.0", "preferred_address": hex(vm),
        "provenance": {"discovery": "tools/discover_target.py on the clean IPA"},
        "runtime": runtime_name,
        "admission": {"enabled": True, "reservation_counters_verified": True,
                      "runtime_layout_verified": True, "jailbreak": False},
        "native": native_fields, "trace_points": traces,
        "export": {"cave_base": hex(min(int(p["cave"], 16) for p in points.values())),
                   "cave_stride": REFERENCE.export_cave_capacity, "points": points, "windows": windows},
    }


if __name__ == "__main__":
    import argparse
    import plistlib
    from zipfile import ZipFile
    parser = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    parser.add_argument("ipa", type=Path)
    args = parser.parse_args()
    with ZipFile(args.ipa) as archive:
        app = next(name for name in archive.namelist()
                   if name.startswith("Payload/") and name.endswith(".app/Spotify")).removesuffix("Spotify")
        profile = discover(archive.read(app + "Spotify"), plistlib.loads(archive.read(app + "Info.plist")),
                           layout(archive.read(app + "Frameworks/SpotifyShared.framework/SpotifyShared"))[3])
    print(json.dumps(profile, indent=2))
