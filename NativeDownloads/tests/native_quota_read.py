"""Compile and run nativeState's manager resolution and quota/queue read against each profile's header.

Only the production sections are extracted (the enclosing file links private iOS UI hooks).
A holder profile (9.2.10) follows wrapper+8 to the holder and then the manager at its holder
offset; older profiles use wrapper+8 directly. Inline profiles read one contiguous block plus
the queue flags; pointer-indirected profiles dereference each quota field and each queue flag
fail-closed.
"""
from pathlib import Path
import subprocess
import sys
import tempfile

ROOT = Path(__file__).resolve().parents[1]
sys.path.insert(0, str(ROOT / "tools"))
from pixie_target import V9206, V9210
from generate_target import generate_headers

source = (ROOT / "src/Spotify/NativeOfflineAdapter.m").read_text()
read_memory = source[source.index("static BOOL readMemory("):source.index("static BOOL supportedImage(")]
state = source[source.index("static BOOL nativeState("):source.index("static void requestQuotaRaise(")]
quota = state[state.index("    int32_t currentTracks"):]
resolve = state[state.index("    uintptr_t pointer=0,table=0;"):state.index("    if(!readMemory(pointer,&table,8))")]
hex_macro = source[source.index("#define SAPHex("):source.index("static BOOL nativeState(")]
fixture = r'''
#import <Foundation/Foundation.h>
#import <mach/mach.h>
#include <string.h>
#include "Generated/TargetProfile.h"
''' + read_memory + hex_macro + r'''
@interface Wrapper:NSObject {@public void *slot;}
@end
@implementation Wrapper
@end
static BOOL resolveManager(id wrapper,uintptr_t *resolved,NSMutableDictionary *out) {
''' + resolve + r'''    (void)table;*resolved=pointer;return YES;
}
static BOOL quotaState(uintptr_t pointer,void **manager,NSMutableDictionary *out) {
''' + quota + r'''
static uint8_t holderBytes[0x1000] __attribute__((aligned(8)));
static uint8_t managerBytes[0x400] __attribute__((aligned(8)));
static uint64_t cells[7];
static int fail(const char *what) {fprintf(stderr,"%s\n",what);return 1;}
int main(void) {@autoreleasepool {
    const int64_t values[7]={7,3,10000,3600,50,1200,900};
    const uint16_t inlineOffsets[7]={0,4,8,0x10,0x18,0x20,0x28};
    const uint8_t widths[7]={4,4,4,8,4,8,8};
    uintptr_t base=(uintptr_t)managerBytes;
    for(int i=0;i<7;i++) {
        if(SAPProfileQuotaIndirect) {
            // High half of 4-byte cells holds garbage: the read must honor the field width.
            cells[i]=widths[i]==4?(UINT64_C(0xdeadbeef)<<32)|(uint32_t)values[i]:(uint64_t)values[i];
            uintptr_t cell=(uintptr_t)&cells[i];
            memcpy(managerBytes+SAPProfileQuotaBlockOffset+i*8,&cell,8);
        } else memcpy(managerBytes+SAPProfileQuotaBlockOffset+inlineOffsets[i],&values[i],widths[i]);
    }
    // 9.2.10 flag slots from the 0xc0 base (static proof in profiles.py:StaticProfile9210).
    const uint8_t flagSlots[8]={0x08,0x10,0x20,0x28,0x48,0x80,0x88,0xa0};
    static uint32_t flagCells[8];const uint32_t flagValues[8]={1,1,0,0,0,7,1,1};
    if(SAPProfileQueueFlagsIndirect) {
        for(int i=0;i<8;i++){
            // Garbage above each one-byte flag: the read must honor the field width.
            flagCells[i]=i==5?flagValues[i]:(0xabcdef00u|flagValues[i]);
            uintptr_t cell=(uintptr_t)&flagCells[i];memcpy(managerBytes+SAPProfileQueueFlagsOffset+flagSlots[i],&cell,8);
        }
    } else {managerBytes[SAPProfileQueueFlagsOffset+1]=1;managerBytes[SAPProfileQueueFlagsOffset+2]=1;}
    Wrapper *wrapper=[Wrapper new];NSMutableDictionary *failure=[NSMutableDictionary dictionary];uintptr_t resolved=0;
    if(SAPProfileManagerHolderOffset) {
        if(SAPProfileManagerHolderOffset+8>sizeof(holderBytes))return fail("holder fixture too small");
        wrapper->slot=holderBytes;
        if(resolveManager(wrapper,&resolved,failure)||![failure[@"native_failure"] isEqual:@"holder_manager_null"])return fail("null holder manager admitted");
        memcpy(holderBytes+SAPProfileManagerHolderOffset,&base,8);
    } else wrapper->slot=managerBytes;
    failure=[NSMutableDictionary dictionary];
    if(!resolveManager(wrapper,&resolved,failure)||resolved!=base)return fail("manager not resolved through the profile's holder layout");
    wrapper->slot=NULL;failure=[NSMutableDictionary dictionary];
    if(resolveManager(wrapper,&resolved,failure)||![failure[@"native_failure"] isEqual:SAPProfileManagerHolderOffset?@"wrapper_holder_null":@"wrapper_manager_null"])
        return fail("null wrapper slot admitted");
    void *manager=NULL;NSMutableDictionary *out=[NSMutableDictionary dictionary];
    if(!quotaState(base,&manager,out)||manager!=(void *)base)return fail("valid manager rejected");
    NSArray *keys=@[@"current_tracks",@"current_episodes",@"music_limit",@"music_duration_seconds",
                    @"episode_limit",@"episode_duration_seconds",@"abp_duration_seconds"];
    for(int i=0;i<7;i++)if([out[keys[i]]longLongValue]!=values[i])return fail([keys[i] UTF8String]);
    if(![out[@"queue_flags_valid"]boolValue]||![out[@"online"]boolValue]||![out[@"connection_allows_offlining"]boolValue])return fail("queue flags");
    if(SAPProfileQueueFlagsIndirect) {
        if([out[@"sync_level"]intValue]!=7||![out[@"allow_spotify_tracks"]boolValue]||[out[@"track_license_expired"]boolValue]||
           [out[@"disk_full"]boolValue]||![out[@"token_flag"]boolValue])return fail("indirect queue flag values");
        uintptr_t saved;memcpy(&saved,managerBytes+SAPProfileQueueFlagsOffset+flagSlots[0],8);
        const uintptr_t broken[2]={0,8};
        for(int n=0;n<2;n++) {
            memcpy(managerBytes+SAPProfileQueueFlagsOffset+flagSlots[0],&broken[n],8);
            NSMutableDictionary *flags=[NSMutableDictionary dictionary];
            if(!quotaState(base,&manager,flags))return fail("broken flag pointer rejected the quota read");
            if([flags[@"queue_flags_valid"]boolValue]||flags[@"online"]!=nil)return fail("null/unreadable flag pointer admitted");
        }
        memcpy(managerBytes+SAPProfileQueueFlagsOffset+flagSlots[0],&saved,8);
        // connection_allows_offlining, episode_license_expired, disk_full and token_flag, each alone.
        const int invalidCells[4]={1,3,4,7};
        for(int n=0;n<4;n++) {
            uint32_t kept=flagCells[invalidCells[n]];flagCells[invalidCells[n]]=2;
            NSMutableDictionary *flags=[NSMutableDictionary dictionary];
            if(!quotaState(base,&manager,flags)||flags[@"music_limit"]==nil)return fail("out-of-range flag rejected the quota read");
            if([flags[@"queue_flags_valid"]boolValue]||flags[@"online"]!=nil)return fail("out-of-range flag admitted");
            flagCells[invalidCells[n]]=kept;
        }
    }
    if(SAPProfileQuotaIndirect) {
        uintptr_t saved;memcpy(&saved,managerBytes+SAPProfileQuotaBlockOffset+3*8,8);
        const uintptr_t broken[2]={0,8};
        for(int n=0;n<2;n++) {
            memcpy(managerBytes+SAPProfileQuotaBlockOffset+3*8,&broken[n],8);
            failure=[NSMutableDictionary dictionary];
            if(quotaState(base,&manager,failure))return fail("null/unreadable field pointer admitted");
            if(![failure[@"native_failure"] isEqual:@"quota_field_unreadable"]||[failure[@"quota_field_index"]intValue]!=3)
                return fail("quota failure stage not recorded");
        }
        memcpy(managerBytes+SAPProfileQuotaBlockOffset+3*8,&saved,8);
    }
    int32_t negative=-1;memcpy(SAPProfileQuotaIndirect?(void *)&cells[0]:(void *)(managerBytes+SAPProfileQuotaBlockOffset),&negative,4);
    NSMutableDictionary *range=[NSMutableDictionary dictionary];
    if(quotaState(base,&manager,range))return fail("negative counter admitted");
    if(![range[@"native_failure"] isEqual:@"quota_values_out_of_range"])return fail("range failure stage not recorded");
    printf("PASS Spotify %s %s manager, %s quota read, fail-closed pointers and queue flags\n",SAPProfileVersion,
           SAPProfileManagerHolderOffset?"holder-resolved":"direct",SAPProfileQuotaIndirect?"pointer-indirected":"inline");
    return 0;
}}
'''

with tempfile.TemporaryDirectory(prefix="pixie-quota-read-") as temporary:
    root = Path(temporary)
    for profile in (V9206, V9210):
        folder = root / profile.version
        generate_headers(folder, profile)
        (folder / "check.m").write_text(fixture)
        subprocess.run(["xcrun", "clang", "-fobjc-arc", "-Wall", "-Werror", "-I" + str(folder), "-framework", "Foundation",
                        str(folder / "check.m"), "-o", str(folder / "check")], check=True)
        result = subprocess.run([str(folder / "check")], capture_output=True, text=True)
        if result.returncode:
            raise AssertionError(f"{profile.version}: {result.stderr}")
        print(result.stdout, end="")
