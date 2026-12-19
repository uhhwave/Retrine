#!/usr/bin/env python3
"""Build the prebuilt kit a Linux IPA assembly uses, and check one against its digests, manifest and sources."""
import argparse
from concurrent.futures import ThreadPoolExecutor
import gzip
import hashlib
import importlib.util
import io
import json
import os
from pathlib import Path
import plistlib
import re
import shutil
import stat
import subprocess
import sys
import tarfile
import tempfile
import unicodedata
import zipfile
from contextlib import ExitStack

from macho_inspect import MachO


ROOT = Path(__file__).resolve().parents[1]
INPUTS = (
    "tweak/Sources/", "tweak/Makefile", "tweak/layout/", "extension/", "WireGuard/",
    "NativeDownloads/src/", "NativeDownloads/targets/", "NativeDownloads/tools/",
    "vendor/audio/", "vendor/clover-wgsl/", "icons/*.png", "scripts/build-extension.sh", "scripts/whats-new.sh",
    "scripts/build-appgroups.sh", "scripts/add-icons.sh", "scripts/prebuilt_kit.py",
    "version.txt", "CHANGELOG.md",
)
GENERATED = {
    "tweak/Sources/Shared/Flags/SGFlagList.m", "tweak/Sources/App/Onboarding/SGWhatsNewNotes.h",
    "WireGuard/build", "vendor/audio/build", "vendor/clover-wgsl/build",
}
FORMAT_VERSION = 1
SOURCE_REQUIRED = 3
ARCHIVE = "retrine-prebuilt-kit.tar.gz"


def sha256(stream):
    digest = hashlib.sha256()
    for chunk in iter(lambda: stream.read(1024 * 1024), b""):
        digest.update(chunk)
    return digest.hexdigest()


def input_files(root, path, *, compiled=False):
    if compiled and (path.name in (".DS_Store", "__pycache__") or path.relative_to(root).as_posix() in GENERATED):
        return
    mode = path.lstat().st_mode
    if stat.S_ISDIR(mode):
        for child in path.iterdir():
            yield from input_files(root, child, compiled=compiled)
    elif stat.S_ISREG(mode):
        yield os.fsencode(path.relative_to(root)), mode
    else:
        raise ValueError(f"non-regular source input: {path}")


def inputs_sha256(root, files):
    digest = hashlib.sha256()
    for name, mode in sorted(files):
        with (root / os.fsdecode(name)).open("rb") as source:
            content = sha256(source)
        digest.update(name + b"\0" + (b"100755" if mode & stat.S_IXUSR else b"100644") +
                      b"\0" + content.encode("ascii") + b"\n")
    return digest.hexdigest()


def compiled_inputs_sha256(root=ROOT):
    # Source archives and working trees must include the same inputs, including untracked tweak sources.
    return inputs_sha256(root, (entry for pattern in INPUTS for path in root.glob(pattern)
                                for entry in input_files(root, path, compiled=True)))


def shader_inputs_sha256(root):
    folder = root / "tweak/CloverShaders"
    if folder.is_symlink() or not folder.is_dir():
        raise ValueError("missing or invalid CloverShaders directory")
    files = list(input_files(folder, folder))
    if not files:
        raise ValueError("empty CloverShaders directory")
    return inputs_sha256(folder, files)


def unique_map(pairs):
    result = {}
    for key, value in pairs:
        if key in result:
            raise ValueError("duplicate manifest key")
        result[key] = value
    return result


def canonical(name):
    if not isinstance(name, str) or "\\" in name or "\0" in name or any(
            part in ("", ".", "..") for part in name.split("/")):
        raise ValueError("unsafe kit path")
    return unicodedata.normalize("NFC", name).casefold()


def valid_hash(value):
    return isinstance(value, str) and re.fullmatch("[0-9a-f]{64}", value)


def read_manifest(raw):
    manifest = json.loads(raw, object_pairs_hook=unique_map)
    if (not isinstance(manifest, dict) or type(manifest.get("format_version")) is not int or
            manifest["format_version"] != FORMAT_VERSION):
        raise ValueError("unsupported kit format")
    if not valid_hash(manifest.get("compiled_inputs_sha256")):
        raise ValueError("invalid compiled inputs digest")
    files = manifest.get("files")
    if not isinstance(files, dict) or not files or "manifest.json" in files:
        raise ValueError("invalid kit file map")
    for name, record in files.items():
        canonical(name)
        if (not isinstance(record, dict) or not valid_hash(record.get("sha256")) or
                type(record.get("size")) is not int or record["size"] < 0 or
                type(record.get("mode")) is not int or not 0 <= record["mode"] <= 0o777):
            raise ValueError("invalid kit file metadata")
    return manifest


def verify_outer(stream, path, checksum_file, expected):
    if checksum_file is None and expected is None:
        checksum_file = Path(str(path) + ".sha256")
    checks = []
    if checksum_file is not None:
        parts = checksum_file.read_text(encoding="utf-8").strip().split(maxsplit=1)
        if not parts or (len(parts) == 2 and parts[1].lstrip("*") != path.name):
            raise ValueError("invalid release checksum file")
        checks.append(parts[0])
    if expected is not None:
        checks.append(expected.removeprefix("sha256:"))
    digest = sha256(stream)
    if not checks or any(value.lower() != digest for value in checks):
        raise ValueError("release SHA-256 mismatch")
    stream.seek(0)


def unpack(archive, stage):
    members, directories, seen = {}, set(), set()
    for item in archive:
        key = canonical(item.name)
        if key in seen:
            raise ValueError("duplicate or colliding kit paths")
        seen.add(key)
        if item.isdir() and item.size == 0:
            directories.add(item.name)
        elif item.type in (tarfile.REGTYPE, tarfile.AREGTYPE) and not item.issparse() and item.size >= 0:
            members[item.name] = item
        else:
            raise ValueError("non-regular kit member")
    if "manifest.json" not in members:
        raise ValueError("missing kit manifest")
    with archive.extractfile(members.pop("manifest.json")) as source:
        raw = source.read()
    manifest = read_manifest(raw)
    files = manifest["files"]
    if members.keys() != files.keys():
        raise ValueError("missing or unexpected kit file")
    parents = {str(p) for name in files for p in Path(name).parents if p != Path(".")}
    if not directories <= parents or seen.intersection(map(canonical, parents - directories)):
        raise ValueError("unexpected directory or file/directory conflict")
    (stage / "manifest.json").write_bytes(raw)
    for name, record in files.items():
        member = members[name]
        if member.size != record["size"] or member.mode != record["mode"]:
            raise ValueError("kit file mode or size mismatch")
        path = stage / name
        path.parent.mkdir(parents=True, exist_ok=True)
        with archive.extractfile(member) as source, path.open("xb") as output:
            shutil.copyfileobj(source, output)
        with path.open("rb") as source:
            if sha256(source) != record["sha256"]:
                raise ValueError("kit file SHA-256 mismatch")
        path.chmod(member.mode)
    return manifest


def source_compatibility(manifest, *, check_compiled, check_shaders):
    compiled_match = not check_compiled or compiled_inputs_sha256(ROOT) == manifest["compiled_inputs_sha256"]
    # Older kits predate the shader digest and must still route different sources to the source build.
    if not compiled_match and "clover_shaders_sha256" not in manifest:
        return "source_required"
    shaders = manifest.get("clover_shaders_sha256")
    if not valid_hash(shaders):
        raise ValueError("missing or invalid CloverShaders digest")
    shader_match = not check_shaders or shader_inputs_sha256(ROOT) == shaders
    return "ready" if compiled_match and shader_match else "source_required"


def verify_extract(path, destination, checksum_file=None, expected=None, check_inputs=False):
    with path.open("rb") as source, tempfile.TemporaryDirectory(prefix="kit-") as directory:
        verify_outer(source, path, checksum_file, expected)
        stage = Path(directory)
        with tarfile.open(fileobj=source, mode="r:gz") as archive:
            manifest = unpack(archive, stage)
        outcome = source_compatibility(manifest, check_compiled=check_inputs, check_shaders=check_inputs)
        if outcome != "ready":
            return outcome
        shutil.copytree(stage, destination)
    return "ready"


def verify_kit(kit, check_inputs=False):
    """An extracted kit exactly as its manifest records it, before anything is taken from it."""
    manifest = read_manifest((kit / "manifest.json").read_bytes())
    present = {path.relative_to(kit).as_posix() for path in kit.rglob("*") if path.is_symlink() or not path.is_dir()}
    if present - {"manifest.json"} != manifest["files"].keys():
        raise ValueError("the kit has files its manifest does not list, or lacks some it lists; "
                         "extract it again with prebuilt_kit.py verify-extract")
    for name, record in manifest["files"].items():
        path = kit / name
        info = path.lstat()
        if not stat.S_ISREG(info.st_mode) or info.st_size != record["size"] or info.st_mode & 0o777 != record["mode"]:
            raise ValueError(f"kit file mode or size mismatch: {name}")
        with path.open("rb") as source:
            if sha256(source) != record["sha256"]:
                raise ValueError(f"kit file SHA-256 mismatch: {name}")
    return manifest, source_compatibility(manifest, check_compiled=check_inputs, check_shaders=True)


def check_ipa(ipa, kit, enable_pixie, enable_wireguard, check_inputs=False, *, enable_clover=True):
    if not enable_clover:
        raise ValueError("prebuilt kits include Clover; CLOVER=0 requires building from source without --prebuilt")
    manifest, outcome = verify_kit(kit, check_inputs)
    if outcome != "ready":
        return outcome
    variant = "wireguard" if enable_wireguard else "standard"
    if f"tweak/{variant}/spotifyglass.dylib" not in manifest["files"]:
        raise ValueError("kit lacks requested variant")
    validation = subprocess.run([sys.executable, "-B", ROOT / "scripts/validate-ipa.py", ipa],
                                capture_output=True)
    if validation.returncode:
        raise ValueError("invalid Spotify IPA")
    spec = importlib.util.spec_from_file_location("transport", ROOT / "scripts/spotify-transport-scan.py")
    transport = importlib.util.module_from_spec(spec)
    spec.loader.exec_module(transport)
    if enable_wireguard:
        identity = transport.scan(ipa, wireguard_compatible=True)["wireguard_target"]
    else:
        with ExitStack() as stack:
            read = transport.reader(ipa, stack)
            info = plistlib.loads(read("Info.plist", transport.MAX_PLIST_BYTES))
            identity = {"version": info["CFBundleShortVersionString"], "build": info["CFBundleVersion"]}
            for key, name, filetype in (("main", "Spotify", 2), ("shared", transport.SHARED, 6)):
                image = MachO(read(name, transport.MAX_IMAGE_BYTES))
                if image.filetype != filetype or not image.uuid or any(image.cryptids):
                    raise ValueError("invalid IPA image identity")
                identity[key] = image.uuid
    if not isinstance(identity["build"], str) or not identity["build"].isdigit():
        raise ValueError("invalid Spotify build")
    if not enable_pixie:
        return "ready"
    companions = manifest.get("pixie_companions")
    if not isinstance(companions, list):
        raise ValueError("missing kit companion inventory")
    available = False
    for item in companions:
        if not isinstance(item, dict) or item.keys() != identity.keys() | {"path"} or item["path"] not in manifest["files"]:
            raise ValueError("invalid kit companion entry")
        if not all(isinstance(item.get(k), str) and item[k] for k in identity):
            raise ValueError("missing kit companion identity")
        if all(item[k] == v for k, v in identity.items()):
            if available:
                raise ValueError("duplicate kit companion")
            available = True
        elif item["main"] == identity["main"] or (item["version"], item["build"]) == (
                identity["version"], identity["build"]):
            raise ValueError("Spotify identity conflicts with a kit profile")
    if not available:
        sys.path.insert(0, str(ROOT / "NativeDownloads/tools"))
        from pixie_target import PROFILES
        if any(identity == {"version": p.version, "build": p.build, "main": p.main_uuid.hex(),
                            "shared": p.shared_uuid.hex()} for p in PROFILES):
            raise ValueError("kit lacks the companion of a checked-in Pixie profile")
        return "source_required"
    return "ready"


def pack(stage, archive, extra):
    """Write stage's regular files and their manifest as a kit archive with its .sha256 sidecar."""
    files = {}
    for path in sorted(stage.rglob("*")):
        if path.is_dir() and not path.is_symlink():
            continue
        if path.is_symlink() or not path.is_file():
            raise ValueError("kit files must be regular files")
        with path.open("rb") as source:
            files[path.relative_to(stage).as_posix()] = {
                "sha256": sha256(source), "size": path.stat().st_size,
                "mode": 0o755 if path.stat().st_mode & stat.S_IXUSR else 0o644}
    raw = json.dumps({"format_version": FORMAT_VERSION, **extra, "files": files}, indent=2, sort_keys=True).encode()
    read_manifest(raw)

    def member(name, size, mode):
        entry = tarfile.TarInfo(name)
        entry.size, entry.mode, entry.mtime = size, mode, 0
        return entry

    with archive.open("wb") as output, gzip.GzipFile(fileobj=output, mode="wb", mtime=0, filename="") as compressed, \
            tarfile.open(fileobj=compressed, mode="w", format=tarfile.PAX_FORMAT) as tar:
        tar.addfile(member("manifest.json", len(raw), 0o644), io.BytesIO(raw))
        for name, record in files.items():
            with (stage / name).open("rb") as source:
                tar.addfile(member(name, record["size"], record["mode"]), source)
    with archive.open("rb") as source:
        Path(str(archive) + ".sha256").write_text(f"{sha256(source)}  {archive.name}\n")


def stage_bundle(stage, variant, bundle):
    shutil.copytree(bundle, stage / "tweak" / variant / "Retrine.bundle",
                    ignore=shutil.ignore_patterns("CloverShaders"))


def build(out, driver=False):
    """Compile everything a Linux assembly needs; macOS with Xcode, Theos and Go only."""
    sys.path.insert(0, str(ROOT / "NativeDownloads/tools"))
    import assembled_template
    import patch_export
    import patch_key_request_mode
    import patch_native_trace
    from companion_build import build_companion, companion_identity
    from pixie_target import PROFILES

    inputs = compiled_inputs_sha256()
    env = {key: value for key, value in os.environ.items() if key != "MAKELEVEL"}
    env.setdefault("THEOS", str(Path.home() / "theos"))
    run = lambda *command: subprocess.run([str(part) for part in command], cwd=ROOT, env=env, check=True)
    out.mkdir(parents=True, exist_ok=True)
    with tempfile.TemporaryDirectory(prefix="kit-build-") as directory:
        stage = Path(directory) / "kit"
        variants = [("standard", 0, 0), ("wireguard", 1, 0)]
        if driver:
            variants += [("standard-driver", 0, 1), ("wireguard-driver", 1, 1)]
        for variant, wireguard, with_driver in variants:
            run("gmake", "-C", "tweak", "stage", "CLOVER=1", f"WIREGUARD={wireguard}", f"SG_DRIVER={with_driver}")
            target = stage / "tweak" / variant
            target.mkdir(parents=True)
            shutil.copy(ROOT / "tweak/.theos/obj/spotifyglass.dylib", target)
            bundle, = (ROOT / "tweak/.theos/_").rglob("Library/Application Support/Retrine.bundle")
            stage_bundle(stage, variant, bundle)
            if wireguard:
                (stage / "wireguard").mkdir(exist_ok=True)
                shutil.copy(ROOT / "WireGuard/build/libsgwg.dylib", stage / "wireguard")
        run("scripts/build-extension.sh", "--template", stage / "extension")
        (stage / "appgroups").mkdir()
        run("scripts/build-appgroups.sh", stage / "appgroups/SpotifyGlassAppGroups.dylib")
        run("scripts/add-icons.sh", "--render", stage / "icons")

        for profile in PROFILES:
            for point in profile.export_points:
                patch_export.template(point[4])
            for point in profile.trace_points:
                patch_native_trace.template(point[4])
        patch_key_request_mode._compiled_template()
        (stage / "pixie/templates").mkdir(parents=True)
        for name, blob in assembled_template.assembled.items():
            (stage / "pixie/templates" / f"{name}.bin").write_bytes(blob)

        companions, jobs = [], []
        (stage / "pixie/companions").mkdir()
        for profile in PROFILES:
            path = f"pixie/companions/spotify-{profile.version}-{profile.build}.dylib"
            companions.append({"path": path, **companion_identity(profile)})
            jobs.append((stage / path, Path(directory) / "companion-work" / Path(path).stem, profile))
        with ThreadPoolExecutor(max_workers=min(len(jobs), os.cpu_count() or 4)) as pool:
            for future in [pool.submit(build_companion, *job) for job in jobs]:
                future.result()

        if compiled_inputs_sha256() != inputs:
            raise ValueError("compiled inputs changed during the kit build")
        archive = out / ARCHIVE
        pack(stage, archive, {"compiled_inputs_sha256": inputs, "clover_shaders_sha256": shader_inputs_sha256(ROOT),
                              "pixie_companions": companions,
                              "retrine_version": (ROOT / "version.txt").read_text().strip()})
    return archive


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    commands = parser.add_subparsers(dest="command", required=True)
    make = commands.add_parser("build")
    make.add_argument("--out", type=Path, required=True)
    make.add_argument("--driver", action="store_true", help="also the phone-driver variants FLEX builds use")
    verify = commands.add_parser("verify-extract")
    verify.add_argument("archive", type=Path)
    verify.add_argument("--out", type=Path, required=True)
    verify.add_argument("--sha256", type=Path)
    verify.add_argument("--expected-digest")
    verify.add_argument("--check-inputs", action="store_true")
    check = commands.add_parser("check-ipa")
    check.add_argument("ipa", type=Path)
    check.add_argument("--kit", required=True, type=Path)
    check.add_argument("--enable-pixie", type=int, choices=(0, 1), required=True)
    check.add_argument("--enable-wireguard", type=int, choices=(0, 1), required=True)
    check.add_argument("--enable-clover", type=int, choices=(0, 1), default=1)
    check.add_argument("--check-inputs", action="store_true")
    args = parser.parse_args()
    if args.command == "build":
        print(build(args.out.resolve(), args.driver))
        return 0
    try:
        if args.command == "verify-extract":
            outcome = verify_extract(args.archive, args.out, args.sha256, args.expected_digest, args.check_inputs)
        else:
            outcome = check_ipa(args.ipa, args.kit, args.enable_pixie, args.enable_wireguard, args.check_inputs,
                                enable_clover=args.enable_clover)
    except (OSError, ValueError, KeyError, EOFError, tarfile.TarError, zipfile.BadZipFile, subprocess.CalledProcessError) as error:
        print(json.dumps({"outcome": "error", "message": str(error)}))
        return 1
    print(json.dumps({"outcome": outcome}))
    return SOURCE_REQUIRED if outcome == "source_required" else 0


if __name__ == "__main__":
    sys.exit(main())
