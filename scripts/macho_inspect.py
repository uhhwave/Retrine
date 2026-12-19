"""Read-only, file-backed thin arm64 Mach-O metadata."""
import struct
from typing import NamedTuple


class Malformed(ValueError):
    pass


class Unsupported(ValueError):
    pass


class Segment(NamedTuple):
    name: bytes
    address: int
    size: int
    offset: int
    file_size: int


class Method(NamedTuple):
    owner: str
    is_class: bool
    selector: str
    implementation: int


class Import(NamedTuple):
    name: str
    ordinal: int
    library: str


def check(offset, size, end, what):
    if offset < 0 or size < 0 or offset + size > end:
        raise Malformed(f"{what} outside declared range")


def string(data, offset, end):
    check(offset, 1, end, "string")
    stop = data.find(b"\0", offset, end)
    if stop <= offset:
        raise Malformed("empty or unterminated string")
    try:
        return data[offset:stop].decode("utf-8")
    except UnicodeDecodeError as error:
        raise Malformed("invalid UTF-8 string") from error


class MachO:
    def __init__(self, data):
        self.data = data
        check(0, 32, len(data), "Mach-O header")
        magic, cpu, _, self.filetype, count, size = struct.unpack_from("<6I", data)
        if magic != 0xFEEDFACF or cpu != 0x100000C:
            raise Unsupported("Expected thin arm64 Mach-O")
        check(32, size, len(data), "load commands")
        self.uuid = self.code_signature = self.fixups = None
        self.cryptids = []
        self.commands = set()
        self.segments = []
        self.sections = {}
        self.libraries = []
        self.formats = {}
        offset, end = 32, 32 + size
        for _ in range(count):
            check(offset, 8, end, "load command")
            cmd, length = struct.unpack_from("<II", data, offset)
            if length < 8 or length % 8:
                raise Malformed("invalid load command length")
            check(offset, length, end, "load command")
            if cmd in (0x1B, 0x1D, 0x80000034, 0x2C) and cmd in self.commands:
                raise Malformed(f"duplicate load command {cmd:#x}")
            self.commands.add(cmd)
            if cmd == 0x19:
                self._segment(offset, length)
            elif cmd == 0x1B:
                check(8, 16, length, "UUID")
                self.uuid = data[offset + 8:offset + 24].hex()
            elif cmd == 0x2C:
                check(8, 16, length, "encryption info")
                start, size, cryptid = struct.unpack_from("<3I", data, offset + 8)
                check(start, size, len(data), "encrypted region")
                self.cryptids.append(cryptid)
            elif cmd in (0x1D, 0x80000034):
                check(8, 8, length, "linkedit command")
                start, size = struct.unpack_from("<II", data, offset + 8)
                if start < end or not size:
                    raise Malformed("invalid linkedit region")
                check(start, size, len(data), "linkedit region")
                if cmd == 0x1D:
                    self.code_signature = start, size
                else:
                    self.fixups = start, size
            elif cmd in (0xC, 0x80000018, 0x8000001F, 0x20, 0x80000023):
                check(8, 16, length, "dylib command")
                name = struct.unpack_from("<I", data, offset + 8)[0]
                if name < 24:
                    raise Malformed("invalid dylib name offset")
                self.libraries.append(string(data, offset + name, offset + length))
            offset += length
        if offset != end:
            raise Malformed("load command count/size mismatch")
        self.base = next((s.address for s in self.segments if not s.offset and s.file_size), None)
        if self.fixups:
            self._chained_header()

    def _segment(self, offset, length):
        check(0, 72, length, "segment")
        name, vm, mem, fileoff, size, _, _, count = struct.unpack_from("<16s4Q3I", self.data, offset + 8)
        check(fileoff, size, len(self.data), "segment")
        if size > mem or vm + mem > 1 << 64 or length != 72 + count * 80:
            raise Malformed("invalid segment size or section count")
        for segment in self.segments:
            if mem and segment.size and vm < segment.address + segment.size and segment.address < vm + mem:
                raise Malformed("overlapping virtual segments")
        self.segments.append(Segment(name.rstrip(b"\0"), vm, mem, fileoff, size))
        for i in range(count):
            pos = offset + 72 + 80 * i
            key, segment, addr, n, start = struct.unpack_from("<16s16sQQI", self.data, pos)
            if segment != name:
                raise Malformed("section segment name mismatch")
            check(addr - vm, n, mem, "section")
            flags = struct.unpack_from("<I", self.data, pos + 64)[0]
            if flags & 0xFF in (1, 0xC, 0x12):  # zero-fill
                continue
            check(start - fileoff, n, size, "section contents")
            if n and start - fileoff != addr - vm:
                raise Malformed("inconsistent section mapping")
            self.sections.setdefault(key.rstrip(b"\0"), []).append((addr, n))

    def _chained_header(self):
        start, size = self.fixups
        check(0, 28, size, "chained fixups header")
        version, starts, imports, symbols, count, fmt, compression = struct.unpack_from("<7I", self.data, start)
        if version or compression or fmt not in (1, 2, 3):
            raise Unsupported("unsupported chained fixups header")
        if not 28 <= starts < imports <= symbols <= size:
            raise Malformed("invalid chained fixup offsets")
        stride = {1: 4, 2: 8, 3: 16}[fmt]
        check(imports, stride * count, symbols, "chained imports")
        self._imports = start + imports, count, stride, start + symbols
        check(starts, 4, imports, "starts in image")
        n = struct.unpack_from("<I", self.data, start + starts)[0]
        check(starts + 4, 4 * n, imports, "segment starts")
        if n > len(self.segments):
            raise Malformed("too many chained fixup segments")
        for i in range(n):
            rel = struct.unpack_from("<I", self.data, start + starts + 4 + i * 4)[0]
            if not rel:
                continue
            if rel < 4 + 4 * n:
                raise Malformed("overlapping chained starts")
            check(starts + rel, 22, imports, "segment starts")
            length, page, pointer, vm, _, pages = struct.unpack_from("<IHHQIH", self.data, start + starts + rel)
            check(starts + rel, length, imports, "segment starts")
            check(22, 2 * pages, length, "page starts")
            if pointer not in (2, 6):
                raise Unsupported(f"unsupported chained pointer format {pointer}")
            segment = self.segments[i]
            if (self.base is None or segment.address != self.base + vm or not page or
                    (pages and (pages - 1) * page >= segment.file_size)):
                raise Malformed("invalid chained segment mapping")
            self.formats[segment.address] = pointer

    def imports(self):
        if not self.fixups:
            raise Unsupported("missing LC_DYLD_CHAINED_FIXUPS")
        offset, count, stride, symbols = self._imports
        if not count:
            raise Malformed("no chained imports")
        for i in range(count):
            word = struct.unpack_from("<Q" if stride == 16 else "<I", self.data, offset + stride * i)[0]
            bits = 16 if stride == 16 else 8
            ordinal = word & ((1 << bits) - 1)
            if ordinal > (1 << bits) - 16:
                ordinal -= 1 << bits
            name = string(self.data, symbols + (word >> (32 if stride == 16 else 9)), sum(self.fixups))
            if ordinal > len(self.libraries) or ordinal < -3:
                raise Malformed("invalid chained import library ordinal")
            library = self.libraries[ordinal - 1] if ordinal > 0 else {
                0: "self", -1: "main-executable", -2: "flat-lookup", -3: "weak-lookup"
            }[ordinal]
            yield Import(name, ordinal, library)

    def _mapping(self, address, size):
        for seg in self.segments:
            delta = address - seg.address
            if 0 <= delta < seg.file_size and 0 <= size <= seg.file_size - delta:
                return seg, seg.offset + delta
        raise Malformed(f"unmapped address {address:#x}")

    def offset(self, address, size=1):
        return self._mapping(address, size)[1]

    def cstring(self, address):
        seg, offset = self._mapping(address, 1)
        return string(self.data, offset, seg.offset + seg.file_size)

    def pointer(self, address):
        seg, offset = self._mapping(address, 8)
        value = struct.unpack_from("<Q", self.data, offset)[0]
        fmt = self.formats.get(seg.address)
        if not fmt or not value:
            return value
        if value >> 63:
            raise Unsupported("external binding is not an in-image pointer")
        target = value & ((1 << 36) - 1)
        if fmt == 6:  # DYLD_CHAINED_PTR_64_OFFSET
            target += self.base
        return target | ((value >> 36) & 0xFF) << 56

    def _methods(self, owner, is_class, address):
        if not address:
            return
        flags, count = struct.unpack_from("<II", self.data, self.offset(address, 8))
        relative = bool(flags & 0x80000000)
        stride = flags & 0xFFFC
        if stride != (12 if relative else 24):
            raise Unsupported(f"unsupported Objective-C method list {flags:#x}")
        offset = self.offset(address, 8 + count * stride)
        for i in range(count):
            delta = 8 + i * stride
            entry = address + delta
            if relative:
                name, _, imp = struct.unpack_from("<iii", self.data, offset + delta)
                selector = entry + name
                if not flags & 0x40000000:
                    selector = self.pointer(selector)
                implementation = entry + 8 + imp
            else:
                selector = self.pointer(entry)
                implementation = self.pointer(entry + 16)
            self.offset(implementation, 4)
            yield Method(owner, is_class, self.cstring(selector), implementation)

    def objc_methods(self, classes=None, include_class=True):
        lists = self.sections.get(b"__objc_classlist")
        if not lists:
            raise Unsupported("missing __objc_classlist")
        seen = False
        for start, size in lists:
            if not size or size % 8:
                raise Malformed("invalid __objc_classlist size")
            for pos in range(start, start + size, 8):
                cls = self.pointer(pos)
                ro = self.pointer(cls + 32) & ~7
                name = self.cstring(self.pointer(ro + 24))
                if classes is not None and name not in classes:
                    continue
                for is_class in ((False, True) if include_class else (False,)):
                    if is_class:
                        ro = self.pointer(self.pointer(cls) + 32) & ~7
                    for method in self._methods(name, is_class, self.pointer(ro + 32)):
                        seen = True
                        yield method
        if not seen:
            raise Malformed("no Objective-C methods found")
