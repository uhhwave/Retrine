"""Relocation-free __text of a trampoline template: assembled with Xcode, or read from a prebuilt kit."""
from pathlib import Path
import struct
import subprocess
import tempfile

_kit = None
assembled = {}


def use_kit(directory):
    global _kit
    _kit = Path(directory) / "pixie/templates"


def text(name, source):
    """source is assembly text or the path of a .S file."""
    if _kit is not None:
        return (_kit / f"{name}.bin").read_bytes()
    with tempfile.TemporaryDirectory(prefix=f"pixie-{name}-") as temporary:
        obj = Path(temporary) / "template.o"
        if isinstance(source, str):
            path = Path(temporary) / "template.S"
            path.write_text(source)
            source = path
        sdk = subprocess.check_output(["xcrun", "--sdk", "iphoneos", "--show-sdk-path"], text=True).strip()
        subprocess.run(["xcrun", "clang", "-c", "-arch", "arm64", "-target", "arm64-apple-ios15.0",
                        "-isysroot", sdk, str(source), "-o", str(obj)], check=True)
        raw = obj.read_bytes()
    cursor = 32
    for _ in range(struct.unpack_from("<I", raw, 16)[0]):
        command, size = struct.unpack_from("<II", raw, cursor)
        if command == 0x19:
            for n in range(struct.unpack_from("<I", raw, cursor + 64)[0]):
                at = cursor + 72 + n * 80
                if raw[at:at + 16].split(b"\0")[0] == b"__text":
                    if struct.unpack_from("<I", raw, at + 60)[0]:
                        raise ValueError(f"Unresolved {name} template relocation")
                    length = struct.unpack_from("<Q", raw, at + 40)[0]
                    offset = struct.unpack_from("<I", raw, at + 48)[0]
                    assembled[name] = raw[offset:offset + length]
                    return assembled[name]
        cursor += size
    raise ValueError(f"{name} template text not found")
