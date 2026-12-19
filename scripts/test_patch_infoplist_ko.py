import importlib.util
from pathlib import Path
import plistlib
import shutil
import subprocess
import sys
import unittest
from unittest.mock import patch


spec = importlib.util.spec_from_file_location("localize", Path(__file__).with_name("patch-infoplist-ko.py"))
localize = importlib.util.module_from_spec(spec)
spec.loader.exec_module(localize)


class PermissionStringsTests(unittest.TestCase):
    TABLE = r'''/* first */
        "이름" = "Test\n\"\\\UAC00\UD83D\UDE80"; // comment
        'url' /* unused */ = "https://example.org/*literal*/";
        bare;
    '''

    def fallback(self, raw):
        with patch.dict("os.environ", PATH=""):
            return localize.load_strings(raw)

    def test_comments_escapes_and_byte_order(self):
        for encoding in ("utf-8", "utf-8-sig", "utf-16-le", "utf-16-be"):
            with self.subTest(encoding=encoding):
                text = "\ufeff" + self.TABLE if encoding.startswith("utf-16") else self.TABLE
                self.assertEqual(self.fallback(text.encode(encoding)), {
                    "이름": 'Test\n"\\가🚀', "url": "https://example.org/*literal*/", "bare": "bare"})

    def test_fallback_preserves_plist_tables(self):
        for fmt in (plistlib.FMT_BINARY, plistlib.FMT_XML):
            with self.subTest(fmt=fmt):
                self.assertEqual(self.fallback(plistlib.dumps({"key": "값"}, fmt=fmt)), {"key": "값"})

    def test_no_partial_table_for_malformed_tail(self):
        for tail in ('"open', "/* unfinished", 'x="y"', 'x="\\U00gg";', 'x=;', '}'):
            with self.subTest(tail=tail), self.assertRaises(ValueError):
                self.fallback(('a="first";' + tail).encode())

    @unittest.skipUnless(sys.platform == "darwin" and shutil.which("plutil"), "needs Apple plutil")
    def test_matches_apple_strings_reader(self):
        for raw in (self.TABLE.encode(), self.TABLE.encode("utf-16"), ("\ufeff" + self.TABLE).encode("utf-16-be")):
            converted = subprocess.run(["plutil", "-convert", "binary1", "-o", "-", "--", "-"],
                                       input=raw, capture_output=True, check=True)
            self.assertEqual(self.fallback(raw), plistlib.loads(converted.stdout))


if __name__ == "__main__":
    unittest.main()
