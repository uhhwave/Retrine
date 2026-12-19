import struct
import unittest

from macho_inspect import MachO, Malformed, Unsupported


def header(commands):
    body = b"".join(commands)
    return struct.pack("<8I", 0xFEEDFACF, 0x100000C, 0, 2, len(commands), len(body), 0, 0) + body


def objc_image():
    data = bytearray(1024)
    base = 0x100000000
    segment = struct.pack("<II16s4Q4I", 0x19, 152, b"__DATA", base, 1024, 0, 1024, 3, 3, 1, 0)
    section = struct.pack("<16s16sQQI28x", b"__objc_classlist", b"__DATA", base + 256, 8, 256)
    image = header([segment + section])
    data[:len(image)] = image
    struct.pack_into("<Q", data, 256, base + 272)
    struct.pack_into("<Q24xQ", data, 272, base + 320, base + 387)
    struct.pack_into("<Q", data, 352, base + 456)
    struct.pack_into("<QQ", data, 408, base + 800, base + 552)
    struct.pack_into("<QQ", data, 480, base + 800, base + 592)
    struct.pack_into("<IIQQQ", data, 552, 24, 1, base + 808, 0, base + 952)
    struct.pack_into("<IIiii", data, 592, 0x8000000C, 1, 40, 0, 352)
    struct.pack_into("<Q", data, 640, base + 816)
    data[800:824] = b"Fixture\0example\0shared:\0"
    return bytes(data)


def import_image(ordinal=1, fmt=1):
    dylib = struct.pack("<6I16s", 0xC, 40, 24, 0, 0, 0, b"/lib/Test")
    fixups = struct.pack("<8II", 0, 28, 32, 36, 1, fmt, 0, 0, ordinal) + b"_foo\0"
    return header([dylib, struct.pack("<4I", 0x80000034, 16, 88, len(fixups))]) + fixups


class MachOTests(unittest.TestCase):
    def test_absolute_instance_and_relative_class_methods(self):
        self.assertEqual(list(MachO(objc_image()).objc_methods()), [
            ("Fixture", False, "example", 0x1000003b8),
            ("Fixture", True, "shared:", 0x1000003c0),
        ])

    def test_import_ordinal_names_library(self):
        self.assertEqual(list(MachO(import_image()).imports()), [("_foo", 1, "/lib/Test")])

    def test_external_ordinal_out_of_range_is_malformed(self):
        with self.assertRaises(Malformed):
            list(MachO(import_image(ordinal=2)).imports())

    def test_unknown_import_format_is_unsupported(self):
        with self.assertRaises(Unsupported):
            MachO(import_image(fmt=7))

    def test_load_commands_cannot_read_past_declared_end(self):
        with self.assertRaises(Malformed):
            MachO(header([struct.pack("<II", 0x1B, 24)]) + bytes(16))

    def test_bad_method_pointer_is_not_treated_as_an_empty_list(self):
        data = bytearray(objc_image())
        struct.pack_into("<Q", data, 416, 0x1000003FC)
        with self.assertRaises(Malformed):
            list(MachO(data).objc_methods())

    def test_unmapped_file_offsets_are_not_vm_addresses(self):
        with self.assertRaises(Malformed):
            MachO(objc_image()).offset(256)


if __name__ == "__main__":
    unittest.main()
