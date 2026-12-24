from dataclasses import replace
from pathlib import Path
import subprocess
import sys
import tempfile
import unittest

ROOT = Path(__file__).resolve().parents[1]
sys.path.insert(0, str(ROOT / "tools"))
from generate_target import generate_headers, layout_headers
from companion_build import include_directories
from pixie_target import V9190, V9202, V9206, V9210


class GuardBounds(unittest.TestCase):
    def test_reject_unsafe_window_lengths(self):
        for name, lengths in (("layout0", (0, 41)), ("layout1", (0, 41)),
                              ("layout2", (11, 13)), ("layout3", (11, 13))):
            for length in lengths:
                with self.subTest(window=name, length=length):
                    windows = tuple((key, addr, bytes(length) if key == name else code)
                                    for key, addr, code in V9202.export_windows)
                    with self.assertRaisesRegex(ValueError, f"{name} guard"):
                        layout_headers(replace(V9202, export_windows=windows))


def without(profile, name, value=None):
    rows = []
    for key, address, code in profile.export_windows:
        if key != name:
            rows.append((key, address, code))
        elif value is not None:
            rows.append((key, *value(address, code)))
    return replace(profile, export_windows=tuple(rows))


class OutlinedDescriptor(unittest.TestCase):
    """Spotify 9.2.6 loads the owner descriptor (owner+0x120) in a helper called from layout1."""

    def test_helper_supplies_descriptor_and_runtime_guards(self):
        headers = layout_headers(V9206)
        self.assertIn("SAPExportOwnerDescriptorOffset=0x120;", headers["ExportSites.h"])
        self.assertIn("#define SAP_EXPORT_LAYOUT_HAS_HELPER 1", headers["ExportLayout.h"])
        self.assertIn("#define SAP_EXPORT_LAYOUT_HAS_ENTRY 1", headers["ExportLayout.h"])

    def test_9210_helper_first_descriptor(self):
        # 9.2.10 calls the descriptor helper first (it carries the receiver load), still owner+0x120.
        headers = layout_headers(V9210)
        self.assertIn("SAPExportOwnerDescriptorOffset=0x120;", headers["ExportSites.h"])
        self.assertIn("#define SAP_EXPORT_LAYOUT_HAS_HELPER 1", headers["ExportLayout.h"])
        self.assertIn("#define SAP_EXPORT_LAYOUT_HAS_ENTRY 1", headers["ExportLayout.h"])

    def test_helper_must_be_the_called_one(self):
        with self.assertRaisesRegex(ValueError, "needs a layout_helper"):
            layout_headers(without(V9206, "layout_helper"))
        with self.assertRaisesRegex(ValueError, "not the helper called"):
            layout_headers(without(V9206, "layout_helper", lambda address, code: (address + 4, code)))
        with self.assertRaisesRegex(ValueError, "owner descriptor load"):
            layout_headers(without(V9206, "layout_helper", lambda address, code: (address, bytes(len(code)))))


HARNESS = r'''
#import <Foundation/Foundation.h>
#include <string.h>
#import "ExportKeyStore.h"
#import "TrackExport.h"
#import "DiagnosticTrace.h"
BOOL SAPTraceIsActive(void){return NO;}
void SAPTraceEvent(const char *c,const char *s,SAPTraceID o,NSDictionary *f){}
void SAPVaultObserveMedia(NSData *f,NSData *k){}
void SAPVaultObserveMapping(NSData *f,NSString *n){}
NSString *SAPNativeCacheNamespace(NSData *f){return nil;}
int main(int argc,char **argv){@autoreleasepool{
    unsigned descriptorOffset=(unsigned)strtoul(argv[1],NULL,0);
    uint8_t file[20]={7},key[16]={9},descriptor[24]={0},owner[0x200]={0};
    memcpy(descriptor+4,file,20);uintptr_t pointer=(uintptr_t)descriptor;memcpy(owner+descriptorOffset,&pointer,8);
    uintptr_t wrapper[2]={0,(uintptr_t)owner},functor[1]={(uintptr_t)wrapper},storage=(uintptr_t)functor;
    uint64_t r[2]={(uintptr_t)&storage,(uintptr_t)key};
    SAPExportObserveOfflineSuccess(r,0);
    uint8_t copied[16]={0};
    return SAPExportKeyStoreCopyKey([NSData dataWithBytes:file length:20],copied)&&!memcmp(copied,key,16)?0:1;
}}
'''


class OfflineSuccessDescriptorField(unittest.TestCase):
    """The offline-success key is stored only when read through the target's descriptor field."""

    def test_target_descriptor_offset(self):
        with tempfile.TemporaryDirectory(prefix="pixie-offline-success-") as temporary:
            folder = Path(temporary)
            (folder / "check.m").write_text(HARNESS)
            for profile, offset in ((V9190, 0xc8), (V9206, 0x120), (V9210, 0x120)):
                with self.subTest(version=profile.version):
                    include = folder / profile.version
                    generate_headers(include, profile)
                    binary = folder / f"check-{profile.version}"
                    subprocess.run(["xcrun", "clang", "-fobjc-arc", "-DSAP_EXPORT_TESTING",
                                    *["-I" + str(p) for p in include_directories(include)],
                                    str(folder / "check.m"), str(ROOT / "src/Export/ExportKeyStore.m"),
                                    "-framework", "Foundation", "-o", str(binary)], check=True)
                    self.assertEqual(subprocess.run([str(binary), hex(offset)]).returncode, 0)


if __name__ == "__main__":
    unittest.main()
