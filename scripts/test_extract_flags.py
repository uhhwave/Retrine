import importlib.util
from pathlib import Path
import plistlib
import unittest

spec = importlib.util.spec_from_file_location("extract", Path(__file__).with_name("extract-flags.py"))
extract = importlib.util.module_from_spec(spec)
spec.loader.exec_module(extract)


class FlagCatalogTests(unittest.TestCase):
    def test_binary_catalog_keeps_identity_and_sorted_signed_records(self):
        raw = extract.encode_catalog("1.2.3", "123", "ab" * 16, {
            "ios-z.unknown": ("Unknown", 0, 0, 0),
            "ios-a.steps": ("Int", 0xffffffffffffffff, 0xfffffffffffffffe, 5),
        })
        self.assertEqual(plistlib.loads(raw, fmt=plistlib.FMT_BINARY), {
            "schemaVersion": 1, "spotifyVersion": "1.2.3", "spotifyBuild": "123", "mainUUID": "ab" * 16,
            "flags": [
                {"key": "ios-a.steps", "type": "Int", "value": -1, "lower": -2, "upper": 5},
                {"key": "ios-z.unknown", "type": "Unknown", "value": 0, "lower": 0, "upper": 0},
            ],
        })

    def test_invalid_defaults_are_not_published(self):
        for record in (("Int", 4, -1, 3), ("Bool", 2, 0, 0)):
            with self.subTest(record=record), self.assertRaises(ValueError):
                extract.encode_catalog("1", "2", "ab" * 16, {"ios-a.enabled": record})


if __name__ == "__main__":
    unittest.main()
