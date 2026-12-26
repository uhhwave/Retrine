"""Rename the bundled test faces without installing fonts or depending on fontTools."""
from pathlib import Path
import struct
import sys

source, out, family = sys.argv[1:]


def checksum(table):
    table += b"\0" * (-len(table) % 4)
    return sum(struct.unpack(f">{len(table) // 4}I", table)) & 0xFFFFFFFF


def named(style):
    data = (Path(source) / f"SpaceMono-{style}.ttf").read_bytes()
    count, = struct.unpack(">H", data[4:6])
    tables = {}
    for i in range(count):
        tag, _, offset, length = struct.unpack_from(">4sIII", data, 12 + 16 * i)
        tables[tag] = data[offset:offset + length]
    postscript = "ArialMT" if family == "My Arial" else family.replace(" ", "") + "-" + style
    names = {1: family, 2: style, 3: postscript + ";1", 4: f"{family} {style}", 5: "Version 1.0", 6: postscript} if family else {}
    records = strings = b""
    for key, value in names.items():
        text = value.encode("utf-16-be")
        records += struct.pack(">6H", 3, 1, 0x409, key, len(text), len(strings))
        strings += text
    tables[b"name"] = struct.pack(">3H", 0, len(names), 6 + len(records)) + records + strings
    tables.pop(b"DSIG", None)
    tables[b"head"] = tables[b"head"][:8] + bytes(4) + tables[b"head"][12:]
    power = 1 << (len(tables).bit_length() - 1)
    header = data[:4] + struct.pack(">4H", len(tables), power * 16, power.bit_length() - 1, (len(tables) - power) * 16)
    body = b""
    for tag, table in sorted(tables.items()):
        offset = 12 + 16 * len(tables) + len(body)
        if tag == b"head":
            adjustment = offset + 8
        header += struct.pack(">4sIII", tag, checksum(table), offset, len(table))
        body += table + b"\0" * (-len(table) % 4)
    result = bytearray(header + body)
    struct.pack_into(">I", result, adjustment, (0xB1B0AFBA - checksum(result)) & 0xFFFFFFFF)
    (Path(out) / f"{style}.ttf").write_bytes(result)


named("Regular")
if family and family != "My Arial":
    named("Bold")
