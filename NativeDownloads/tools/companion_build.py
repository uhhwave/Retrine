"""Build the source-only 1.4 companion using one invocation's target headers."""
import hashlib
import json
from pathlib import Path
import shutil
import subprocess
import sys
from generate_target import generate_headers, validate_headers
from build_native_share import build_native_share
from pixie_target import ROOT

FRAMEWORKS = ("Foundation", "UIKit", "AudioToolbox", "AVFAudio", "CoreGraphics",
              "AVFoundation", "CoreMedia", "Network", "ImageIO", "QuartzCore",
              "LinkPresentation", "Security", "MessageUI", "UniformTypeIdentifiers")


def sources():
    # The only unlinked translation units are the separately packaged jailbreak bootstrap.
    return sorted(p for p in (ROOT/"src").rglob("*")
                  if p.suffix in (".m", ".c") and p.name not in ("JailbreakPatches.c", "JailbreakSupport.m"))


def include_directories(folder):
    return [Path(folder), Path(folder)/"Generated", ROOT/"src",
            *sorted({p.parent for p in (ROOT/"src").rglob("*.h")})]


def build_companion(library, workdir, target):
    library, workdir = Path(library), Path(workdir)
    sdk = subprocess.check_output(["xcrun", "--sdk", "iphoneos", "--show-sdk-path"], text=True).strip()
    include = workdir/"include"
    generate_headers(include, target)
    validate_headers(include, target)
    swift = build_native_share(workdir/"NativeShareBridge.o", sdk)
    command = ["xcrun", "clang", "-dynamiclib", "-arch", "arm64", "-target", "arm64-apple-ios15.0",
               "-isysroot", sdk, "-fobjc-arc", "-std=gnu11", "-O2", "-fvisibility=hidden",
               "-Wall", "-Wextra", "-Wno-unused-parameter", "-Wno-nullability-completeness",
               "-Werror=implicit-function-declaration", "-DSAP_ENABLE_WAV_CAPTURE=0"]
    command += ["-I"+str(p) for p in include_directories(include)]
    command += [str(p) for p in sources()]
    command += ["-lm", "-lsqlite3", "-lz", *swift["link_args"]]
    for framework in FRAMEWORKS:
        command += ["-framework", framework]
    command += ["-Wl,-install_name,@rpath/SpotifyAudioProbe.dylib", "-o", str(library)]
    subprocess.run(command, check=True)
    sign_companion(library)


def sign_companion(library):
    if not shutil.which("codesign"):
        subprocess.run(["ldid", "-S", "-Cadhoc", str(library)], check=True)
        return
    subprocess.run(["codesign", "--force", "--sign", "-", "--timestamp=none", str(library)], check=True)
    subprocess.run(["codesign", "--verify", "--strict", str(library)], check=True)
    subprocess.run(["xcrun", "dyld_info", "-validate_only", str(library)], check=True)


def configure_companion(library, *, lyrics, backup):
    """Bind a fresh companion to the two patch results, never modifying the kit."""
    sys.path.insert(0, str(ROOT.parent / "scripts"))
    from macho_inspect import MachO
    original = library.read_bytes()
    image = MachO(original)
    sections = image.sections.get(b"__sap_offline", [])
    if len(sections) != 1 or sections[0][1] != 2:
        raise ValueError("Invalid companion offline patch section")
    offset = image.offset(*sections[0])
    if original[offset:offset+2] != b"\0\0":
        raise ValueError("Companion offline patches must default to off")
    flags = bytes((lyrics is True, backup is True))
    if not any(flags):
        return
    library.write_bytes(original[:offset] + flags + original[offset+2:])
    sign_companion(library)


def companion_identity(target):
    return {"version": target.version, "build": target.build, "main": target.main_uuid.hex(),
            "shared": target.shared_uuid.hex()}


def copy_prebuilt_companion(library, kit, target):
    """Take the companion a prebuilt kit compiled for exactly this target."""
    kit = Path(kit)
    identity = companion_identity(target)
    manifest = json.loads((kit/"manifest.json").read_text())
    matches = [item["path"] for item in manifest.get("pixie_companions", [])
               if item == {"path": item["path"], **identity}]
    if len(matches) != 1:
        raise ValueError(f"The prebuilt kit has no companion for Spotify {target.version} ({target.build})")
    shutil.copyfile(kit/matches[0], library)
    if hashlib.sha256(Path(library).read_bytes()).hexdigest() != manifest["files"][matches[0]]["sha256"]:
        raise ValueError("The prebuilt kit's companion does not match its manifest")
    Path(library).chmod(0o755)
