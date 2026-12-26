import hashlib
import io
import json
import plistlib
import stat
import struct
import sys
import tarfile
import zipfile
from pathlib import Path

repo = Path(__file__).resolve().parents[2]
sys.path.insert(0, str(repo / "scripts"))
import prebuilt_kit

root = Path(sys.argv[1])
installed = root / "installed"
kit = root / "kit"
archive = "retrine-prebuilt-kit.tar.gz"
lib = "Frameworks/spotifyglass.dylib"
groups = "Frameworks/SpotifyGlassAppGroups.dylib"
shared = "Frameworks/SpotifyShared.framework/SpotifyShared"
payload = "Payload/Spotify.app/"


def write(path, data):
    path.parent.mkdir(parents=True, exist_ok=True)
    path.write_bytes(data)


def image(kind, marker, loads=(), encrypted=False):
    cmds = [struct.pack("<II16s", 0x1b, 24, b"fixture"),
            struct.pack("<6I", 0x2c, 24, 0, 0, int(encrypted), 0),
            struct.pack("<II16s4Q4I", 0x19, 152, b"__TEXT", 0, 4096, 0, 4096, 5, 5, 1, 0)
            + struct.pack("<16s16sQQ8I", b"__text", b"__TEXT", 4096, 1, 4096, 0, 0, 0, 0, 0, 0, 0)]
    for path in loads:
        name = (path if path.startswith("@") else "@executable_path/" + path).encode() + b"\0"
        length = (24 + len(name) + 7) & ~7
        cmds.append((struct.pack("<6I", 12, length, 24, 2, 0, 0) + name).ljust(length, b"\0"))
    header = struct.pack("<8I", 0xfeedfacf, 0x100000c, 0, kind, len(cmds), sum(map(len, cmds)), 0, 0)
    return (header + b"".join(cmds)).ljust(4096, b"\0") + marker


def ipa(case, info):
    with zipfile.ZipFile(root / (case + ".ipa"), "w", zipfile.ZIP_DEFLATED) as z:
        z.writestr(payload + "Info.plist", plistlib.dumps(info))
        z.writestr(payload + "Spotify", image(2, b"original section", encrypted=case == "encrypted"))
        z.writestr(payload + shared, image(6, b"shared", encrypted=case == "shared-encrypted"))
        z.writestr(payload + "PlugIns/Other.appex/Other", b"unsupported")
        z.writestr(payload + "data", b"resource" * 40000)
        if case == "escape":
            z.writestr(payload + "../../outside", b"bad")
        if case == "link":
            link = zipfile.ZipInfo(payload + "evil")
            link.external_attr = stat.S_IFLNK << 16
            z.writestr(link, "/")
        if case == "collision":
            z.writestr(payload + "info.plist", b"bad")
    if case == "crc":
        path = root / "crc.ipa"
        raw = bytearray(path.read_bytes())
        raw[raw.index(b"PK\x01\x02") - 5] ^= 1
        path.write_bytes(raw)


def invalid_kit(case, original):
    path = root / case / archive
    path.parent.mkdir()
    with tarfile.open(original) as src, tarfile.open(path, "w:gz") as dst:
        for entry in src:
            contents = src.extractfile(entry).read()
            if entry.name == "manifest.json" and case == "version":
                contents = contents.replace(b"1.2.3-beta.2", b"1.2.3-beta.3")
            if entry.name == "tweak/standard/spotifyglass.dylib" and case == "digest":
                contents = contents[:-1] + b"?"
            dst.addfile(entry, io.BytesIO(contents))
        if case in ("traversal", "symlink"):
            item = tarfile.TarInfo("../outside" if case == "traversal" else "bad")
            if case == "symlink":
                item.type, item.linkname = tarfile.SYMTYPE, "../outside"
            dst.addfile(item)
    digest = "0" * 64 if case == "checksum" else hashlib.sha256(path.read_bytes()).hexdigest()
    Path(str(path) + ".sha256").write_text(f"{digest}  {archive}\n")


def create():
    info = {"CFBundleIdentifier": "com.spotify.client", "CFBundleVersion": "1234",
            "CFBundleShortVersionString": "9.1.90", "CFBundleExecutable": "Spotify",
            "CFBundlePackageType": "APPL", "HostKey": "preserved",
            "CFBundleURLTypes": [{"CFBundleURLName": "spotify", "CFBundleURLSchemes": ["spotify", "spotify-action"]}]}
    for case in ("local", "encrypted", "shared-encrypted", "link", "escape", "collision", "crc"):
        ipa(case, info)
    ipa("other", dict(info, CFBundleIdentifier="com.example.another"))
    write(installed / "Info.plist", plistlib.dumps(dict(info, RetrineWireGuardTarget={"version": "9.1.90"},
          CFBundleURLTypes=info["CFBundleURLTypes"] + [{"CFBundleURLSchemes": ["retrine"]}], NSSupportsLiveActivities=True)))
    write(installed / "Spotify", image(2, b"installed section", (lib, groups)))
    write(installed / shared, image(6, b"shared"))
    for name in (lib, groups, "Frameworks/libsgwg.dylib", "PlugIns/Unsupported.appex/Old", "Retrine.bundle/stale"):
        write(installed / name, b"old")
    substrate = installed / "Frameworks/CydiaSubstrate.framework"
    write(substrate / "CydiaSubstrate", image(6, b"framework"))
    write(substrate / "_CodeSignature/CodeResources", b"old signature")
    widget = installed / "PlugIns/WidgetExtension.appex"
    write(widget / "Info.plist", plistlib.dumps({"CFBundleIdentifier": "com.spotify.client.widget",
         "CFBundlePackageType": "XPC!", "CFBundleExecutable": "WidgetExtension",
         "NSExtension": {"NSExtensionPointIdentifier": "com.apple.widgetkit-extension"}}))
    write(widget / "WidgetExtension", image(2, b"spotify widget", ("@rpath/SpotifyGlassAppGroups.dylib",)))
    write(widget / "_CodeSignature/CodeResources", b"stale")
    write(widget / "embedded.mobileprovision", b"old profile")
    write(installed / "Retrine.bundle/CloverShaders/test", b"shader")
    write(installed / "Retrine.bundle/flags.plist", b"catalog")
    write(installed / "Metadata.appintents/extract.actionsdata", b'{"actions":["host"]}')
    for variant in ("standard", "wireguard"):
        write(kit / "tweak" / variant / "spotifyglass.dylib", image(6, variant.encode()))
        write(kit / "tweak" / variant / "Retrine.bundle/en.lproj/Localizable.strings", b"updated")
        write(kit / "tweak" / variant / "Retrine.bundle" / ("a" * 120), b"long PAX path")
    write(kit / "wireguard/libsgwg.dylib", image(6, b"wg"))
    write(kit / "appgroups/SpotifyGlassAppGroups.dylib", image(6, b"groups"))
    for name in ("SpotifyGlassLiveActivity", "OpenInRetrine", "OpenInRetrineSafari"):
        path = kit / "extension" / (name + ".appex")
        template = "LiveActivity" if name == "SpotifyGlassLiveActivity" else name
        write(path / "Info.plist", (repo / "extension" / template / "Info.plist").read_bytes())
        write(path / name, image(2, b"widget"))
    write(kit / "extension/app/Metadata.appintents/extract.actionsdata", b'{"actions":["widget"]}')
    (root / "valid").mkdir()
    path = root / "valid" / archive
    shaders = hashlib.sha256(b"test\0" + b"100644\0" + hashlib.sha256(b"shader").hexdigest().encode() + b"\n")
    metadata = {"compiled_inputs_sha256": "1" * 64, "retrine_version": "1.2.3-beta.2",
                "clover_shaders_sha256": shaders.hexdigest()}
    prebuilt_kit.pack(kit, path, metadata)
    (root / "replacement").mkdir()
    write(kit / "tweak/wireguard/Retrine.bundle/en.lproj/Localizable.strings", b"replacement")
    prebuilt_kit.pack(kit, root / "replacement" / archive, metadata)
    for case in ("checksum", "digest", "version", "traversal", "symlink"):
        invalid_kit(case, path)
    for asset in root.glob("*/" + archive):
        pair = [asset, Path(str(asset) + ".sha256")]
        pins = {p.name: hashlib.sha256(p.read_bytes()).hexdigest() for p in pair}
        write(asset.parent / "digests.plist", plistlib.dumps(pins))


def verify():
    with zipfile.ZipFile(root / "clone/Retrine.ipa") as z:
        assert z.testzip() is None
        assert all(name.startswith(payload) for name in z.namelist())
        assert z.read(payload + "Spotify") == (installed / "Spotify").read_bytes()
        assert z.read(payload + "Info.plist") == (installed / "Info.plist").read_bytes()
        assert z.read(payload + "_CodeSignature/CodeResources") == b"signed"
        assert z.read(payload + lib).endswith(b"wireguard")
        assert z.read(payload + "Frameworks/libsgwg.dylib").endswith(b"wg")
        assert z.getinfo(payload + lib).external_attr >> 16 & stat.S_IXUSR
        assert z.read(payload + "Retrine.bundle/flags.plist") == b"catalog"
        assert z.read(payload + "Retrine.bundle/CloverShaders/test") == b"shader"
        assert z.read(payload + "Retrine.bundle/en.lproj/Localizable.strings") == b"updated"
        assert payload + "Retrine.bundle/stale" not in z.namelist()
        assert not any("Unsupported.appex" in name for name in z.namelist())
        original = payload + "PlugIns/WidgetExtension.appex/"
        assert z.read(original + "WidgetExtension") == (installed / "PlugIns/WidgetExtension.appex/WidgetExtension").read_bytes()
        assert original + "embedded.mobileprovision" not in z.namelist()
        assert original + "_CodeSignature/CodeResources" not in z.namelist()
        changed = plistlib.loads((root / "changed" / original / "Info.plist").read_bytes())
        assert changed["CFBundleIdentifier"] == "app.example.player.widget"
        assert changed["CFBundleVersion"] == "1234" and changed["CFBundleShortVersionString"] == "9.1.90"
        widget = plistlib.loads(z.read(payload + "PlugIns/SpotifyGlassLiveActivity.appex/Info.plist"))
        assert widget["CFBundleIdentifier"] == "com.spotify.client.liveactivity"
        assert json.loads(z.read(payload + "Metadata.appintents/extract.actionsdata"))["actions"] == ["host", "widget"]
    assert (installed / lib).read_bytes() == b"old"
    local = root / "base" / payload
    assert (local / "Spotify").read_bytes() == image(2, b"original section", (lib, groups))
    assert (local / shared).read_bytes() == image(6, b"shared")
    assert (local / lib).read_bytes().endswith(b"standard")
    assert not (local / "PlugIns").exists()
    info = plistlib.loads((local / "Info.plist").read_bytes())
    assert info["CFBundleIdentifier"] == "app.example.player" and info["HostKey"] == "preserved"
    assert info["CFBundleURLTypes"] == [{"CFBundleURLName": "spotify", "CFBundleURLSchemes": ["spotify", "spotify-action"]},
                                       {"CFBundleURLName": "retrine", "CFBundleURLSchemes": ["retrine"]}]
    assert "NSSupportsLiveActivities" not in info
    for case in ("wildcard", "local-ext", "upgrade"):
        staged = root / case / payload
        assert {p.name for p in (staged / "PlugIns").iterdir()} == {
            "OpenInRetrine.appex", "OpenInRetrineSafari.appex", "SpotifyGlassLiveActivity.appex"}
    assert (root / "wildcard" / payload / "Info.plist").read_bytes() == (installed / "Info.plist").read_bytes()
    upgraded = plistlib.loads((root / "upgrade" / payload / "Info.plist").read_bytes())
    assert upgraded.get("NSSupportsLiveActivities") is True, "installed no-extension base missing NSSupportsLiveActivities after wildcard upgrade"
    assert upgraded == dict(info, NSSupportsLiveActivities=True)
    enabled = plistlib.loads((root / "local-ext" / payload / "Info.plist").read_bytes())
    assert enabled["NSSupportsLiveActivities"] is True
    assert enabled["CFBundleURLTypes"] == info["CFBundleURLTypes"]
    print("Updater kit: private clone, local URL and live activity declarations, variants, resources, separate widget and extension profiles, signed Payload ZIP passed")


if sys.argv[2] == "create":
    create()
else:
    verify()
