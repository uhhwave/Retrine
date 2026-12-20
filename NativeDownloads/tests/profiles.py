"""Static proofs and admission negatives against both supplied clean IPAs."""
from dataclasses import replace
import hashlib
from pathlib import Path
import plistlib
import struct
import subprocess
import sys
import tempfile
import unittest
from unittest.mock import patch
from zipfile import ZipFile

ROOT=Path(__file__).resolve().parents[1]
sys.path.insert(0,str(ROOT/"tools"))
from pixie_target import V9190,V9200,V9202,V9204,V9206,V9210,TARGETS,select_profile,artifact_name,target_from_json
from build_retrine_9190 import prepare_native,read_input,input_profile,verify_caves,clean_input
from generate_target import generate_headers,validate_headers,data_header
from discover_target import discover
import patch_native_restrictions as quota
import patch_key_request_mode as key
import patch_native_trace as trace
import patch_imports as audio
import os

# Clean IPAs live outside the worktree. Prefer RETRINE_TEST_IPA, then the worktree ipa/,
# then the main checkout path; a missing archive skips rather than fails the case.
VITRINE_IPA = Path("/Users/oneul/Workspace/vitrine/ipa")


def test_ipa(version):
    name = f"Spotify-{version}.ipa"
    candidates = []
    env = os.environ.get("RETRINE_TEST_IPA")
    if env:
        candidates += [Path(env) / name, Path(env)]
    candidates += [ROOT.parent / "ipa" / name, VITRINE_IPA / name]
    return next((c for c in candidates if c.is_file()), None)


def require_ipa(version):
    path = test_ipa(version)
    if path is None:
        raise unittest.SkipTest(f"Spotify-{version}.ipa not available (set RETRINE_TEST_IPA)")
    return path


class Metadata(unittest.TestCase):
    def test_unsafe_identity_rejected_before_binary_access_or_output(self):
        for version, build in (("../../9.2.6", "920602785"), ('9.2.6"\n#define X', "920602785"),
                               ("9.2.6", "920602785\n"), ("9.2.6", 920602785), ("9.2.6", "９")):
            info = {"CFBundleShortVersionString": version, "CFBundleVersion": build}
            profile = replace(V9206, version=version, build=build)
            for function, args in ((target_from_json, ({"spotify_version": version, "spotify_build": build},)),
                                   (discover, (b"", info, b"")), (data_header, (profile,)),
                                   (artifact_name, ("1.2.3", profile))):
                with self.subTest(version=version, build=build, function=function.__name__):
                    with self.assertRaisesRegex(ValueError, "Malformed Spotify"):
                        function(*args)

    def test_truncated_binary_reports_discovery_failure(self):
        info = {"CFBundleShortVersionString": "9.2.8", "CFBundleVersion": "920802900"}
        with self.assertRaisesRegex(ValueError, "discovery failed.*clean IPA"):
            select_profile(info, bytes(16), bytes(16), native=b"")


class HeldProfile(unittest.TestCase):
    def test_matching_layout_with_disabled_admission_is_never_patchable(self):
        disabled = replace(V9190, enabled=False)
        info = {"CFBundleShortVersionString": disabled.version, "CFBundleVersion": disabled.build}
        with patch("pixie_target.TARGETS", (disabled,)):
            for options in ({}, {"require_enabled": False}, {"jailbreak": True, "require_enabled": False}):
                with self.subTest(options=options), self.assertRaises(ValueError):
                    select_profile(info, disabled.main_uuid, disabled.shared_uuid, **options)

class StaticProfile922(unittest.TestCase):
    """Spotify 9.2.2: fields moved +0x80 and every cave sits after the last __TEXT section."""
    @classmethod
    def setUpClass(cls):
        with ZipFile(require_ipa("9.2.2")) as archive:
            cls.raw,cls.profile=input_profile(archive)

    def test_selection_shift_and_artifact(self):
        self.assertEqual(self.profile,V9202)
        self.assertEqual(artifact_name("1.2.3",V9202),"retrine-1.2.3-pixie-spotify-9.2.2.ipa")
        with ZipFile(require_ipa("9.2.2")) as archive,self.assertRaisesRegex(ValueError,"Jailbreak"):
            input_profile(archive,jailbreak=True)
        # Independent setter loads: 9.2.0's +0x2c8/+0x2c0/+0x2d8/+0x2d0/+0x2e0, each +0x80.
        for address,expected in {
            0x1098eb380:"08a441f9",0x1098eb384:"194043b9",0x1098eb394:"68ae41f9",
            0x1098eb3a4:"685243b9",0x1098eb3b4:"68b241f9",
            0x10972d6a4:"fc0308aa08404239",
        }.items():
            start=address-0x100000000
            self.assertEqual(self.raw[start:start+len(bytes.fromhex(expected))].hex(),expected)
        self.assertEqual(V9202.quota_block,0x2b0+0x88)

    def test_tail_caves_branches(self):
        result=prepare_native(self.raw,V9202)[0]
        tail_start,tail_end=0xd11a894,0xd11c000
        for address,cave in [(V9202.setter,V9202.caves[4])]+[(p[1],p[2]) for p in V9202.trace_points]:
            word=struct.unpack_from("<I",result,address-0x100000000)[0]
            delta=word&0x3ffffff
            if delta&(1<<25):delta-=1<<26
            self.assertEqual(address+4*delta,cave)
            self.assertTrue(tail_start<=cave-0x100000000<tail_end)
        changed=bytearray(self.raw);changed[V9202.caves[4]-0x100000000]=1
        with self.assertRaises(ValueError):prepare_native(bytes(changed),V9202)

    def test_tail_caves_need_mapped_text(self):
        # The same bytes and UUID, but __TEXT mapping a page less than it stores: its tail caves are not executable.
        shrunk=bytearray(self.raw);cursor=32
        for _ in range(struct.unpack_from("<I",shrunk,16)[0]):
            command,length=struct.unpack_from("<II",shrunk,cursor)
            if command==0x19 and shrunk[cursor+8:cursor+24].split(b"\0")[0]==b"__TEXT":
                filesize=struct.unpack_from("<Q",shrunk,cursor+48)[0]
                struct.pack_into("<Q",shrunk,cursor+32,filesize-0x4000)
                break
            cursor+=length
        else:self.fail("no __TEXT")
        with self.assertRaisesRegex(ValueError,"maps less"):prepare_native(bytes(shrunk),V9202)


class StaticProfile92x(unittest.TestCase):
    """Spotify 9.2.4 and 9.2.6: setter loads move +0x8 and +0x10 over 9.2.2; caves split between header and tail."""
    CASES={
        V9204:(0x88+0x8,{0x104dc5c1c:"08a841f9",0x104dc5c20:"194843b9",0x104dc5c30:"68b241f9",
                          0x104dc5c40:"685a43b9",0x104dc5c50:"68b641f9",0x106e336a4:"fc0308aa08404239"}),
        V9206:(0x88+0x10,{0x109de60a4:"08ac41f9",0x109de60a8:"195043b9",0x109de60b8:"68b641f9",
                           0x109de60c8:"686243b9",0x109de60d8:"68ba41f9",0x105f00358:"fc0308aa08404239"}),
    }

    def test_selection_shift_caves_and_branches(self):
        for profile,(shift,loads) in self.CASES.items():
            path=test_ipa(profile.version)
            with self.subTest(version=profile.version):
                if path is None:
                    self.skipTest(f"Spotify-{profile.version}.ipa not available (set RETRINE_TEST_IPA)")
                with ZipFile(path) as archive:
                    raw,selected=input_profile(archive)
                    self.assertEqual(selected,profile)
                    expected_name="retrine-1.2.3-pixie.ipa" if profile == V9206 else "retrine-1.2.3-pixie-spotify-9.2.4.ipa"
                    self.assertEqual(artifact_name("1.2.3",profile),expected_name)
                    with self.assertRaisesRegex(ValueError,"Jailbreak"):input_profile(archive,jailbreak=True)
                    for address,expected in loads.items():
                        start=address-0x100000000
                        self.assertEqual(raw[start:start+len(bytes.fromhex(expected))].hex(),expected)
                    self.assertEqual(profile.quota_block,0x2b0+shift)
                    result=prepare_native(raw,profile)[0]
                    for address,cave in [(profile.setter,profile.caves[4])]+[(p[1],p[2]) for p in profile.trace_points]:
                        word=struct.unpack_from("<I",result,address-0x100000000)[0]
                        delta=word&0x3ffffff
                        if delta&(1<<25):delta-=1<<26
                        self.assertEqual(address+4*delta,cave)
                    changed=bytearray(raw);changed[profile.caves[4]-0x100000000]=1
                    with self.assertRaises(ValueError):prepare_native(bytes(changed),profile)


class StaticProfile9210(unittest.TestCase):
    """Spotify 9.2.10: limit and counter fields moved behind pointers; the quota block is their pointer-array base."""

    def test_indirect_fields_quota_and_branches(self):
        path=test_ipa("9.2.10")
        if path is None:
            self.skipTest("Spotify-9.2.10.ipa not available (set RETRINE_TEST_IPA)")
        with ZipFile(path) as archive:
            raw,selected=input_profile(archive)
            self.assertEqual(selected,V9210)
            self.assertFalse(V9210.primary)
            self.assertTrue(V9210.quota_indirect)
            self.assertEqual(artifact_name("1.2.3",V9210),"retrine-1.2.3-pixie-spotify-9.2.10.ipa")
            with self.assertRaisesRegex(ValueError,"Jailbreak"):input_profile(archive,jailbreak=True)
        # The setter and reservation compares load each field through a pointer, then dereference it.
        for address,expected in {
            0x109f5f9ec:"080c41f9",0x109f5f9f4:"090841f9",0x109f5fa08:"681641f9",
            0x109f5fa1c:"681241f9",0x109f5fa30:"681a41f9",
            0x109f55ca8:"680241f9",0x109f55cb0:"6a0a41f9",
            # The wrapper ivar's holder stores the manager (str x25,[x19,#0xf38]) and reads it back (ldr x0,[x0,#0xf38]).
            0x109f6b9a0:"799e07f9",0x109f6c714:"009c47f9",
            # Queue flags sit behind pointer slots from 0xc0. The sync-level updater logs online
            # (ldr x8,[x0,#0xc8]), connection_allows_offlining (#0xd0), has_device_token (#0x160) and
            # allow_spotify_tracks (ldp x12,x10,[x19,#0x140]), and stores sync_level through #0x140.
            0x109f553f8:"086440f9",0x109f55408:"696a40f9",0x109f55418:"69b240f9",
            0x109f55424:"6c2a54a9",0x109f554a8:"68a240f9",
            # wantToSyncTrack's track/episode token-expired checks (#0xe0/#0xe8), the disk-full
            # setter (#0x108) and the allow-offline-spotify-tracks setter (#0x148).
            0x109f5b078:"a97240f9",0x109f5b0fc:"a87640f9",0x109f60240:"088440f9",0x109f552b8:"08a440f9",
        }.items():
            start=address-0x100000000
            self.assertEqual(raw[start:start+4].hex(),expected)
        self.assertEqual(V9210.quota_block,0x200)
        self.assertEqual((V9210.manager_holder_offset,V9206.manager_holder_offset),(0xf38,0))
        self.assertEqual((V9210.queue_flags_offset,V9210.queue_flags_indirect,V9206.queue_flags_indirect),(0xc0,True,False))
        result=prepare_native(raw,V9210)[0]
        for address,cave in [(V9210.setter,V9210.caves[4])]+[(p[1],p[2]) for p in V9210.trace_points]:
            word=struct.unpack_from("<I",result,address-0x100000000)[0]
            delta=word&0x3ffffff
            if delta&(1<<25):delta-=1<<26
            self.assertEqual(address+4*delta,cave)
        changed=bytearray(raw);changed[V9210.caves[4]-0x100000000]=1
        with self.assertRaises(ValueError):prepare_native(bytes(changed),V9210)


class DiscoveredProfile(unittest.TestCase):
    """A build without a checked-in JSON is discovered from its IPA, or refused when a site is unproven."""
    @classmethod
    def setUpClass(cls):
        with ZipFile(require_ipa("9.2.6")) as archive:
            cls.info,cls.raw,cls.main,cls.shared,_=clean_input(archive)
        cls.unlisted=patch("pixie_target.TARGETS",tuple(t for t in TARGETS if t is not V9206))

    def test_discovery_reproduces_checked_in_profile(self):
        with self.unlisted:
            self.assertEqual(select_profile(self.info,self.main,self.shared,native=self.raw),replace(V9206,primary=False))

    def test_unproven_site_fails_closed(self):
        changed=bytearray(self.raw);start=V9206.setter-V9206.preferred
        changed[start:start+4]=bytes(4)
        with self.unlisted,self.assertRaisesRegex(ValueError,r"discovery failed for Spotify 9\.2\.6 .*restriction setter"):
            select_profile(self.info,self.main,self.shared,native=bytes(changed))

    def test_dlsym_stub_must_jump_through_its_got_slot(self):
        changed=bytearray(self.raw);start=V9206.dlsym-V9206.preferred+8
        changed[start:start+4]=bytes.fromhex("20021fd6")  # br x17
        with self.unlisted,self.assertRaisesRegex(ValueError,"dlsym stub is not adrp/ldr/br x16"):
            select_profile(self.info,self.main,self.shared,native=bytes(changed))

    def test_owner_descriptor_window_must_match_callback_flow(self):
        import discover_target
        proven=discover_target.patterns.offline_success_layout
        def shifted(*args):
            result=proven(*args);result["owner_descriptor"]=hex(int(result["owner_descriptor"],16)+8)
            return result
        with self.unlisted,patch.object(discover_target.patterns,"offline_success_layout",shifted), \
                self.assertRaisesRegex(ValueError,"Owner descriptor load 0x120 differs"):
            select_profile(self.info,self.main,self.shared,native=self.raw)

    def test_failure_callback_sharing_success_site_is_refused(self):
        import discover_target
        with self.unlisted,patch.object(discover_target.patterns,"request_failure_callback",
                                        lambda *args:V9206.success), \
                self.assertRaisesRegex(ValueError,"Failure and Success patch sites overlap"):
            select_profile(self.info,self.main,self.shared,native=self.raw)

    def test_listed_build_with_another_executable_is_not_discovered(self):
        changed=bytes([self.main[0]^1])+self.main[1:]
        with self.assertRaisesRegex(ValueError,"No exact Pixie profile"):
            select_profile(self.info,changed,self.shared,native=self.raw)


class DiscoveredProfile9210(unittest.TestCase):
    """Pointer-indirected 9.2.10 is reproduced by discovery; a changed dereference is refused."""
    @classmethod
    def setUpClass(cls):
        with ZipFile(require_ipa("9.2.10")) as archive:
            cls.info,cls.raw,cls.main,cls.shared,_=clean_input(archive)
        cls.unlisted=patch("pixie_target.TARGETS",tuple(t for t in TARGETS if t is not V9210))

    def test_discovery_reproduces_checked_in_profile(self):
        with self.unlisted:
            self.assertEqual(select_profile(self.info,self.main,self.shared,native=self.raw),replace(V9210,primary=False))

    def test_provider_context_register_follows_outlined_helper(self):
        # provider+0x28 is mov x26,x3; the prologue's first call (0x10adce694) saves x8 with mov x19,x8 and returns.
        self.assertEqual(V9210.provider_context_register,19)
        start=0x10adce69c-V9210.preferred
        self.assertEqual(self.raw[start:start+4].hex(),"f30308aa")
        changed=bytearray(self.raw);changed[start:start+4]=bytes.fromhex("f30303aa")  # mov x19,x3
        with self.unlisted,self.assertRaisesRegex(ValueError,"Key provider context register changed"):
            select_profile(self.info,self.main,self.shared,native=bytes(changed))

    def test_changed_dereference_fails_closed(self):
        for name,address,original,mutated in (
                # Setter episode_duration: ldr x8,[x8] -> ldr x8,[x8,#8].
                ("setter",V9210.setter+0x50,"080140f9","080540f9"),
                # Setter music_tracks: ldr w25,[x9] -> ldr x25,[x9] (width).
                ("setter",V9210.setter+0x3c,"390140b9","390140f9"),
                # Reservation track counter: ldr w9,[x8] -> ldr w9,[x8,#4].
                ("reservation",0x109f55cac,"090140b9","090540b9")):
            start=address-V9210.preferred
            with self.subTest(site=name,address=hex(address)):
                self.assertEqual(self.raw[start:start+4].hex(),original)
                changed=bytearray(self.raw);changed[start:start+4]=bytes.fromhex(mutated)
                with self.unlisted,self.assertRaisesRegex(ValueError,r"discovery failed for Spotify 9\.2\.10"):
                    select_profile(self.info,self.main,self.shared,native=bytes(changed))


class StaticProfile(unittest.TestCase):
    @classmethod
    def setUpClass(cls):
        cls.ipa=require_ipa("9.2.0")
        with ZipFile(cls.ipa) as archive:
            cls.raw,cls.profile=input_profile(archive,require_enabled=False)
            cls.info=plistlib.loads(archive.read("Payload/Spotify.app/Info.plist"))
        cls.imported,cls.import_report=audio.patch(cls.raw)

    def test_exact_fingerprint_and_packaging_admission(self):
        for info,main,shared in [
            ({**self.info,"CFBundleShortVersionString":"9.1.90"},V9200.main_uuid,V9200.shared_uuid),
            ({**self.info,"CFBundleVersion":"920002055"},V9200.main_uuid,V9200.shared_uuid),
            (self.info,V9190.main_uuid,V9200.shared_uuid),
            (self.info,V9200.main_uuid,V9190.shared_uuid),
        ]:
            with self.assertRaisesRegex(ValueError,"No exact"):
                select_profile(info,main,shared,require_enabled=False)
        self.assertEqual(read_input(self.ipa,False)[0],self.raw)
        with ZipFile(self.ipa) as archive,self.assertRaisesRegex(ValueError,"Jailbreak"):
            input_profile(archive,require_enabled=False,jailbreak=True)

    def test_primary_compatibility_and_ordinary_artifact_names(self):
        self.assertEqual(artifact_name("1.2.3",V9200),"retrine-1.2.3-pixie-spotify-9.2.0.ipa")
        self.assertEqual(artifact_name("1.2.3",V9190),"retrine-1.2.3-pixie-spotify-9.1.90.ipa")
        self.assertEqual(artifact_name("1.2.3"),"retrine-1.2.3.ipa")

    def test_isolated_headers_reject_cross_profile(self):
        with tempfile.TemporaryDirectory(prefix="pixie-headers-") as temporary:
            old,new=Path(temporary)/"old",Path(temporary)/"new"
            generate_headers(old,V9190);generate_headers(new,V9200)
            validate_headers(old,V9190);validate_headers(new,V9200)
            for name in ("Generated/TargetProfile.h","NativeRestrictionsPatch.h",
                         "NativeKeyModePatch.h","NativeTracePatch.h"):
                original=(new/name).read_bytes()
                (new/name).write_bytes((old/name).read_bytes())
                with self.assertRaisesRegex(ValueError,"Cross-profile"):
                    validate_headers(new,V9200)
                (new/name).write_bytes(original)

    def test_complete_caves_branches_and_abi(self):
        raw=self.raw
        # Independent observed call/provider contract: w2 is the mode, x9 the
        # virtual target. x8's saved context moves from x23 to x28; it is NOT
        # overwritten by transplanting the old provider head.
        for address,expected in {
            0x106140930:"e4e30191e5c30091e00317aa2200805220013fd6a18301d1",
            0x100dc8460:"fc0308aa08404239",
            0x100dc849c:"f60301aa5f080071480080520815881a5f00007113159f1a",
            0x1022d7c88:"e6031eaa9c5a6895fe0306aafd7b11a9",
            0x10a7bc268:"b09c01d010d644f900021fd6",
            0x1022d7cb8:"086441f919c042b9",
            0x1022d7ccc:"686e41f9",
            0x1022d7cdc:"68d242b9",
            0x1022d7cec:"687241f9",
        }.items():
            start=address-0x100000000
            self.assertEqual(raw[start:start+len(bytes.fromhex(expected))].hex(),expected)
        # Chained rebase: first vtable slot resolves into the same file-backed text.
        first=struct.unpack_from("<Q",raw,0xd9c3c08)[0]
        self.assertFalse(first>>63)
        self.assertEqual((first&0xfffffffff)+0x100000000,0x1086ca004)
        end,first_section,segments,_=quota.layout(self.imported)
        result=prepare_native(raw,V9200)[0]
        allocations=[]
        for point,length in zip(V9200.trace_points,(239,251,251)):
            name,address,cave,displaced,kind=point
            code=trace.trampoline(point,V9200)
            self.assertEqual(len(code),length)
            start=key._offset(segments,cave,length)
            self.assertGreaterEqual(start,end)
            self.assertLessEqual(start+length,first_section)
            self.assertEqual(result[start:start+length],code)
            allocations.append((start,start+length))
            word=struct.unpack_from("<I",result,address-0x100000000)[0]
            delta=(word&0x3ffffff)
            if delta&(1<<25):delta-=1<<26
            self.assertEqual(address+4*delta,cave)
            # Final branch follows replayed callback prologue; request restores
            # zero in its saved x2 slot instead of replaying stock mov w2,#1.
            symbol=code.index(b"SAPTraceNativeBoundary\0")
            final=symbol-4
            word=struct.unpack_from("<I",code,final)[0]
            delta=word&0x3ffffff
            if delta&(1<<25):delta-=1<<26
            self.assertEqual(cave+final+delta*4,address+len(displaced))
            if kind:self.assertEqual(code[final-16:final],bytes.fromhex("ff4301d1f44f03a9fd7b04a9fd030191"))
            adrp=next(i for i in range(0,symbol,4) if struct.unpack_from("<I",code,i)[0]&0x9f00001f==0x90000010)
            word,add=struct.unpack_from("<II",code,adrp)
            pages=((word>>29)&3)|(((word>>5)&0x7ffff)<<2)
            if pages&(1<<20):pages-=1<<21
            self.assertEqual(((cave+adrp)&~0xfff)+pages*4096+((add>>10)&0xfff),0x10a7bc268)
        allocations.sort()
        self.assertTrue(all(a[1]<=b[0] for a,b in zip(allocations,allocations[1:])))
        self.assertEqual(len(key.trampoline(V9200)),185)
        self.assertEqual(len(quota.trampoline(V9200.caves[4],V9200.setter)),48)
        self.assertEqual(len(result),254464784)

    def test_corruptions_partial_and_repeated_overlays(self):
        sites=[0x22d7c88,0x6140930,0xdc8438,0xdc849c,0xa7bc268,
               0x6ae0060,0x635feb8,0x237ee,0x239fa,0x23bfa,0xd11f6b8,0x23f2f,
               0xdb529a8,0xec64127]
        cursor=32
        for _ in range(struct.unpack_from("<I",self.raw,16)[0]):
            command,size=struct.unpack_from("<II",self.raw,cursor)
            if command==0x1b:sites.append(cursor+8)
            if command==0x2c:sites.append(cursor+16)
            if command==0x80000034:
                fixups=struct.unpack_from("<I",self.raw,cursor+8)[0]
                imports=struct.unpack_from("<I",self.raw,fixups+8)[0]
                sites.append(fixups+imports+4*0x1179)
            if command==0x19 and self.raw[cursor+8:cursor+14]==b"__TEXT":
                text_command=cursor
            cursor+=size
        for at in sites:
            changed=bytearray(self.raw);changed[at]^=1
            with self.subTest(offset=hex(at)),self.assertRaises(ValueError):
                prepare_native(changed,V9200)
        for field,value in ((60,1),(48,0x23000)):
            changed=bytearray(self.imported)
            struct.pack_into("<I",changed,text_command+field,value)
            with self.assertRaises(ValueError):verify_caves(changed,V9200)
        changed=self.raw.replace(b"_dlsym\0",b"_xxxxx\0")
        with self.assertRaisesRegex(ValueError,"another symbol"):
            prepare_native(changed,V9200)
        for item in self.import_report["changes"]:
            changed=bytearray(self.raw);changed[item["offset"]]=0
            with self.assertRaisesRegex(ValueError,"provider"):
                prepare_native(changed,V9200)
        for changed in (
            self.imported,quota.patch(self.raw,V9200)[0],
            key.patch(self.raw,False,V9200)[0],prepare_native(self.raw,V9200)[0],
        ):
            with self.assertRaises(ValueError):prepare_native(changed,V9200)
        for p in (replace(V9200,caves=(0x100023700,)*5),
                  replace(V9200,caves=(*V9200.caves[:4],0x100000020)),
                  replace(V9200,window=0x200000000),
                  replace(V9200,dlsym=0x900000000)):
            with self.assertRaises(ValueError):verify_caves(self.imported,p)

    def test_toolchain_import_validation(self):
        with tempfile.TemporaryDirectory(prefix="pixie-static-") as temporary:
            binary=Path(temporary)/"Spotify"
            binary.write_bytes(prepare_native(self.raw,V9200)[0])
            subprocess.run(["xcrun","dyld_info","-validate_only",str(binary)],check=True)
            imports=subprocess.check_output(["xcrun","dyld_info","-imports",str(binary)],text=True)
            for symbol in ("_AudioUnitSetProperty","_AudioUnitGetProperty","_AudioOutputUnitStart",
                           "_AudioOutputUnitStop","_AudioComponentInstanceDispose"):
                lines=[line for line in imports.splitlines() if symbol in line.split()]
                self.assertTrue(lines,symbol)
                self.assertTrue(all("SpotifyAudioProbe" in line for line in lines),symbol)


if __name__=="__main__":
    unittest.main(verbosity=2)
