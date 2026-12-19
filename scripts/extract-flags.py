#!/usr/bin/env python3
"""Write out/flags.plist, the table of Spotify's remote-config flags, from a decrypted IPA.

Every generated SPT*ImplProperties class reads its flags in initWithConfigurationProvider: through
boolValueForId:defaultValue:, intValueForId:lower:upper:defaultValue: or
enumValueForId:values:defaultValue:. The keys are cstrings, the defaults are immediates in the
initializer (or in the small outlined helpers it calls), so a linear walk over the arm64 code with
the leaf calls inlined recovers key, type and default for nearly every flag.

    scripts/extract-flags.py ipa/Spotify-9.2.0.ipa
"""
import argparse, plistlib, re, struct, zipfile
from pathlib import Path
from macho_inspect import MachO, Malformed, Unsupported

ROOT = Path(__file__).resolve().parent.parent
SELS = {'boolValueForId:defaultValue:': 'Bool', 'intValueForId:lower:upper:defaultValue:': 'Int',
        'enumValueForId:values:defaultValue:': 'Enum'}


class Binary(MachO):
    def __init__(self, data):
        super().__init__(data)
        if any(self.cryptids) or not self.uuid or self.filetype != 2:
            raise ValueError("expected a decrypted executable with a UUID")
        self.keys = {}
        for segment in self.segments:
            for m in re.compile(rb'ios-[a-z0-9-]+\.[A-Za-z0-9_.-]+(?![ -~])').finditer(
                    data, segment.offset, segment.offset + segment.file_size):
                if len(m[0]) >= 8 and not (m.start() and 32 <= data[m.start() - 1] <= 126):
                    self.keys[segment.address + m.start() - segment.offset] = m[0].decode("ascii")
        self.thunks = [method.implementation for method in self.objc_methods(include_class=False)
                       if method.selector == 'initWithConfigurationProvider:']
        if not self.keys or not self.thunks:
            raise Unsupported("missing flag keys or configuration initializers")

    def insn(self, addr):
        return struct.unpack_from('<I', self.data, self.offset(addr, 4))[0]

    def selector(self, addr):
        # The speculative instruction walk also encounters loads unrelated to selectors.
        try:
            target = self.pointer(addr)
            return self.cstring(target) if target else None
        except (Malformed, Unsupported):
            return None


def sext(v, bits):
    return v - (1 << bits) if v & (1 << (bits - 1)) else v


def bitmask(i):
    n, immr, imms, sf = (i >> 22) & 1, (i >> 16) & 0x3f, (i >> 10) & 0x3f, (i >> 31) & 1
    if n:
        length = 6
    else:
        ni = (~imms) & 0x3f
        length = ni.bit_length() - 1
        if length < 0:
            return None
    esize = 1 << length
    levels = esize - 1
    s, r = imms & levels, immr & levels
    welem = (1 << (s + 1)) - 1
    elem = ((welem >> r) | (welem << (esize - r))) & ((1 << esize) - 1)
    v = 0
    for _ in range((64 if sf else 32) // esize):
        v = (v << esize) | elem
    return v


def decode(i, pc):
    if (i & 0x9F000000) == 0x90000000:
        return ('adrp', i & 31, (pc & ~0xfff) + (sext((((i >> 5) & 0x7FFFF) << 2) | ((i >> 29) & 3), 21) << 12))
    if (i & 0x7F800000) in (0x11000000, 0x51000000):
        imm = ((i >> 10) & 0xfff) << (12 if (i >> 22) & 1 else 0)
        return ('add', i & 31, (i >> 5) & 31, imm if (i & 0x7F800000) == 0x11000000 else -imm)
    width = 0xffffffffffffffff if i >> 31 else 0xffffffff
    if (i & 0x7F800000) == 0x52800000:
        return ('movz', i & 31, (((i >> 5) & 0xffff) << (((i >> 21) & 3) * 16)) & width)
    if (i & 0x7F800000) == 0x12800000:
        return ('movz', i & 31, ~(((i >> 5) & 0xffff) << (((i >> 21) & 3) * 16)) & width)
    if (i & 0x7F800000) == 0x72800000:
        return ('movk', i & 31, ((i >> 5) & 0xffff) << (((i >> 21) & 3) * 16), ((i >> 21) & 3) * 16)
    if (i & 0x7FE0FFE0) == 0x2A0003E0:
        return ('mov', i & 31, (i >> 16) & 31)
    if (i & 0x7F800000) == 0x32000000:
        return ('orri', i & 31, (i >> 5) & 31, bitmask(i))
    if (i & 0xFFC00000) == 0xF9400000:
        return ('ldr', i & 31, (i >> 5) & 31, ((i >> 10) & 0xfff) << 3)
    if (i & 0xFC000000) == 0x94000000:
        return ('bl', pc + sext(i & 0x3FFFFFF, 26) * 4)
    if (i & 0xFC000000) == 0x14000000:
        return ('b', pc + sext(i & 0x3FFFFFF, 26) * 4)
    if i == 0xD65F03C0:
        return ('ret',)
    if (i & 0xFFFFFC1F) == 0xD61F0000:
        return ('br',)
    return ('other',)


class Walker:
    def __init__(self, binary):
        self.bin = binary
        self.regs = {}
        self.pending = None
        self.found = []
        self.steps = 0

    def is_leaf(self, addr):
        for _ in range(40):
            i = self.bin.insn(addr)
            d = decode(i, addr)
            if (i & 0xFFC07FFF) in (0xA9007BFD, 0xA9807BFD) or d[0] == 'br':
                return False
            if d[0] in ('ret', 'b'):
                return True
            addr += 4
        return False

    def call(self):
        regs, keys = self.regs, self.bin.keys
        sel = regs.get(1)
        if isinstance(sel, tuple) and sel[1] in SELS:
            nums = [v if isinstance(v, int) else None for v in (regs.get(3), regs.get(4), regs.get(5))]
            if self.pending:
                self.found.append((self.pending, SELS[sel[1]], *nums))
            self.pending = None
        else:
            # Swift passes the key to the bridge as (string address - 0x20) | immortal bit.
            for v in regs.values():
                if isinstance(v, int) and (v in keys or v + 0x20 in keys):
                    # v + 0x20 first: two keys can sit 0x20 apart, and then v is the address of the wrong one.
                    self.pending = keys.get(v + 0x20) or keys.get(v)
                    break
        self.regs = {r: v for r, v in regs.items() if r >= 19}

    def run(self, pc, depth=0):
        regs = self.regs
        while self.steps < 8000:
            self.steps += 1
            d = decode(self.bin.insn(pc), pc)
            op = d[0]
            if op == 'adrp':
                regs[d[1]] = d[2]
            elif op == 'add':
                v = regs.get(d[2])
                regs[d[1]] = v + d[3] if isinstance(v, int) else None
            elif op == 'movz':
                regs[d[1]] = d[2]
            elif op == 'movk':
                v = regs.get(d[1])
                if isinstance(v, int):
                    regs[d[1]] = (v & ~(0xffff << d[3])) | d[2]
            elif op == 'mov':
                regs[d[1]] = 0 if d[2] == 31 else regs.get(d[2])
            elif op == 'orri':
                regs[d[1]] = d[3] if d[2] == 31 else regs.get(d[2])
            elif op == 'ldr':
                v = regs.get(d[2])
                name = self.bin.selector(v + d[3]) if isinstance(v, int) else None
                regs[d[1]] = ('sel', name) if name else None
            elif op in ('bl', 'b'):
                if op == 'b' and depth == 0:
                    return
                if depth < 3 and self.is_leaf(d[1]):
                    self.run(d[1], depth + 1)
                    regs = self.regs
                else:
                    self.call()
                    regs = self.regs
                if op == 'b':
                    return
            elif op == 'ret':
                return
            elif op == 'br':
                self.call()
                return
            pc += 4


def signed(v):
    return v - (1 << 64) if v >= 1 << 63 else v


def swift_init(binary, thunk):
    target = None
    for _ in range(40):
        d = decode(binary.insn(thunk), thunk)
        if d[0] == 'bl':
            target = d[1]
        if d[0] == 'ret':
            break
        thunk += 4
    # From 9.2 the linker can put the initializer out of bl's range and reach it through a one-jump island.
    for _ in range(4):
        d = decode(binary.insn(target), target) if target else ('other',)
        if d[0] != 'b':
            break
        target = d[1]
    return target


def catalog(ipa):
    with zipfile.ZipFile(ipa) as z:
        names = [n for n in z.namelist() if re.fullmatch(r'Payload/[^/]+\.app/Spotify', n)]
        if len(names) != 1:
            raise ValueError("expected one Spotify executable")
        info = plistlib.loads(z.read(names[0].rsplit('/', 1)[0] + '/Info.plist'))
        binary = Binary(z.read(names[0]))
    version, build = info['CFBundleShortVersionString'], info['CFBundleVersion']
    if not all(isinstance(s, str) and s for s in (version, build)):
        raise ValueError("expected nonempty version and build strings")
    flags = {}
    for thunk in binary.thunks:
        target = swift_init(binary, thunk)
        if not target:
            continue
        walker = Walker(binary)
        walker.run(target)
        for key, kind, a, b, c in walker.found:
            if kind == 'Bool':
                flags[key] = ('Bool', a or 0, 0, 0)
            elif kind == 'Int':
                flags[key] = ('Int', c or 0, a or 0, b or 0)
            else:
                flags[key] = ('Enum', 0, 0, 0)
    if not flags:
        raise Unsupported("no typed flags found")
    for key in binary.keys.values():
        flags.setdefault(key, ('Unknown', 0, 0, 0))
    return encode_catalog(version, build, binary.uuid, flags)


def encode_catalog(version, build, uuid, flags):
    records = []
    for key, (kind, value, lower, upper) in sorted(flags.items()):
        value, lower, upper = signed(value), signed(lower), signed(upper)
        if ((kind == 'Bool' and value not in (0, 1)) or
                (kind == 'Int' and not lower <= value <= upper)):
            raise ValueError(f"invalid numeric flag: {key}")
        records.append(dict(key=key, type=kind, value=value, lower=lower, upper=upper))
    return plistlib.dumps(dict(schemaVersion=1, spotifyVersion=version, spotifyBuild=build,
                               mainUUID=uuid, flags=records), fmt=plistlib.FMT_BINARY)


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('ipa', type=Path)
    parser.add_argument('-o', '--output', type=Path, default=ROOT / 'out/flags.plist')
    args = parser.parse_args()
    try:
        data = catalog(args.ipa)
        args.output.parent.mkdir(parents=True, exist_ok=True)
        args.output.write_bytes(data)
    except (ValueError, OSError, KeyError, zipfile.BadZipFile) as error:
        parser.exit(1, f"flag extraction failed: {error}\n")
    print(f'{args.output}: flag catalog written')


if __name__ == '__main__':
    main()
