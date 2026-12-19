#!/usr/bin/env python3
"""Read-only Spotify IPA transport preflight. Does not execute or patch the app."""
import argparse
import json
import plistlib
import zipfile
from contextlib import ExitStack
from pathlib import Path
from macho_inspect import MachO

# Info.plist key the runtime admission reads (tweak/Sources/Shared/WireGuard/SGWGCore.h).
TARGET_KEY = "RetrineWireGuardTarget"
SHARED = "Frameworks/SpotifyShared.framework/SpotifyShared"
REQUIRED = {
    "Spotify": ["SPTCoreURLSessionDataDelegate", "_TtC26Connectivity_HttpClientKit20HttpClientURLSession"],
    SHARED: ["SPTDataLoaderService"],
}
SELECTORS = ["URLSession:task:didCompleteWithError:", "URLSession:dataTask:didReceiveData:"]
NATIVE_IMPORTS = ["nw_connection_create", "connect", "getaddrinfo", "sendto", "sendmsg"]
MAX_PLIST_BYTES = 1024 * 1024
MAX_IMAGE_BYTES = 512 * 1024 * 1024


def bounded_member(archive, name, limit):
    members = [entry for entry in archive.infolist() if entry.filename == name]
    if len(members) != 1:
        raise ValueError(f"Expected one ZIP member: {name}")
    entry = members[0]
    if entry.file_size > limit:
        raise ValueError(f"ZIP member exceeds size limit: {name}")
    with archive.open(entry) as stream:
        data = stream.read(limit + 1)
    if len(data) > limit:
        raise ValueError(f"ZIP member exceeds size limit: {name}")
    return data


def bounded_file(path, limit):
    if path.stat().st_size > limit:
        raise ValueError(f"App member exceeds size limit: {path.name}")
    with path.open("rb") as stream:
        data = stream.read(limit + 1)
    if len(data) > limit:
        raise ValueError(f"App member exceeds size limit: {path.name}")
    return data


def macho(image, packaged_host=False):
    if packaged_host and image.filetype != 2:
        raise ValueError("Expected host executable")
    if packaged_host and 0x27 in image.commands:
        raise ValueError("Unexpected LC_DYLD_ENVIRONMENT in packaged host")
    if any(image.cryptids):
        raise ValueError("Executable is still encrypted")
    return {"uuid": image.uuid, "cryptid": image.cryptids}


def reader(path, stack):
    if path.is_dir():
        return lambda name, limit: bounded_file(path / name, limit)
    archive = stack.enter_context(zipfile.ZipFile(path))
    return lambda name, limit: bounded_member(archive, "Payload/Spotify.app/" + name, limit)


def check_packaged_host(path):
    # Neither qualified distribution host needs any embedded dyld directive.
    with ExitStack() as stack:
        read_member = reader(Path(path), stack)
        info = plistlib.loads(read_member("Info.plist", MAX_PLIST_BYTES))
        executable = info["CFBundleExecutable"]
        if not executable or Path(executable).name != executable:
            raise ValueError("Invalid host executable name")
        macho(MachO(read_member(executable, MAX_IMAGE_BYTES)), packaged_host=True)
    return {"packaged_host": "no embedded dyld environment"}


def scan(path, require_version=None, wireguard_compatible=False):
    with ExitStack() as stack:
        read_member = reader(path, stack)
        info = plistlib.loads(read_member("Info.plist", MAX_PLIST_BYTES))
        # install.sh signs quick's cached .app in place under the provisioning App ID, so only an IPA input must
        # still carry Spotify's own identifier; the build, UUID and transport checks below apply to both.
        if not path.is_dir() and info.get("CFBundleIdentifier") != "com.spotify.client":
            raise ValueError("Expected original Spotify bundle identifier")
        version = info.get("CFBundleShortVersionString")
        if require_version and version != require_version:
            raise ValueError(f"Expected Spotify {require_version}; got {version}")
        build = info.get("CFBundleVersion")
        if wireguard_compatible and not (isinstance(version, str) and version and isinstance(build, str) and build):
            raise ValueError("Spotify version or build missing from Info.plist")
        result = {"version": version, "build": build, "images": {}}
        images = {name: MachO(read_member(name, MAX_IMAGE_BYTES)) for name in REQUIRED}
        for name, image in images.items():
            result["images"][name] = record = macho(image)
            if (wireguard_compatible and not record["uuid"]):
                raise ValueError(f"Spotify {version} {name} has no Mach-O UUID")
        if wireguard_compatible:
            # The identity the IPA build records for runtime admission.
            target = {"version": version, "build": build, "main": result["images"]["Spotify"]["uuid"],
                      "shared": result["images"][SHARED]["uuid"]}
            result["wireguard_target"] = target
            # A built app must still carry the identity of the Spotify it holds.
            if path.is_dir() and info.get(TARGET_KEY) != target:
                raise ValueError("The app's recorded WireGuard target is missing or names other Spotify images; "
                                 "rebuild it with the full pipeline (make install)")
        for name, classes in REQUIRED.items():
            image, record = images[name], result["images"][name]
            declared = {(method.owner, method.selector) for method in image.objc_methods(classes)}
            record["classes"] = {}
            for cls in classes:
                methods = {sel: (cls, sel) in declared for sel in SELECTORS}
                if not all(methods.values()):
                    raise ValueError(f"Required transport selectors missing: {cls}")
                record["classes"][cls] = methods
            if name == "Spotify":
                imported = {entry.name for entry in image.imports()}
                record["native_imports"] = {
                    symbol: "_" + symbol in imported
                    for symbol in NATIVE_IMPORTS
                }
                if (wireguard_compatible or require_version) and not all(record["native_imports"].values()):
                    raise ValueError(f"Required native transport import missing from Spotify {version}")
        result["evidence"] = "Static class/selector/import presence only; runtime ABI, all Retrine features and device playback must also be checked."
        return result


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("ipa", type=Path)
    parser.add_argument("--require-version")
    parser.add_argument("--wireguard-compatible", action="store_true")
    parser.add_argument("--check-packaged-host", action="store_true")
    parser.add_argument("--out", type=Path)
    args = parser.parse_args()
    try:
        result = check_packaged_host(args.ipa) if args.check_packaged_host else scan(args.ipa, args.require_version, args.wireguard_compatible)
    except (ValueError, KeyError, OSError, zipfile.BadZipFile) as error:
        parser.exit(1, f"Spotify transport preflight failed: {error}\n")
    text = json.dumps(result, indent=2) + "\n"
    print(text, end="")
    if args.out:
        args.out.write_text(text)
