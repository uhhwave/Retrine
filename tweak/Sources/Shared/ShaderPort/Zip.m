// Portions adapted from SpyGdev/Clover, commit 3c1fc529d5a4b653ba562360229e7c3407057da1 (GPL-3.0).
#import "Draft.h"
#import <zlib.h>

static unsigned u16(const uint8_t *b) { return b[0] | (b[1] << 8); }
static unsigned u32(const uint8_t *b) { return u16(b) | (u16(b+2) << 16); }

// Central-directory sizes also work for archives using data descriptors.
BOOL CloverZipEntries(NSData *zip, void (^visit)(NSString *name, NSUInteger size, CloverZipRead read)) {
    const uint8_t *b = zip.bytes;
    NSUInteger n = zip.length;
    if (n < 22) return NO;
    NSUInteger end = n-22;
    while (u32(b+end) != 0x06054b50 || end+22+u16(b+end+20) != n) {
        if (!end || n-end >= 65557) return NO;
        end--;
    }
    NSUInteger count = u16(b+end+10), directory = u32(b+end+16), offset = directory;
    if (directory + u32(b+end+12) != end || u32(b+end+4) || u16(b+end+8) != count) return NO;
    for (NSUInteger i=0; i<count; i++) @autoreleasepool {
        if (offset+46 > end || u32(b+offset) != 0x02014b50) return NO;
        const uint8_t *h = b+offset;
        NSUInteger len = u16(h+28);
        offset += 46 + len + u16(h+30) + u16(h+32);
        if (offset > end) return NO;
        if (!len || len >= PATH_MAX || memchr(h+46, 0, len) || memchr(h+46, '\\', len)) continue;
        NSString *name = [[NSString alloc] initWithBytes:h+46 length:len encoding:NSUTF8StringEncoding];
        if (!name && !(u16(h+8) & 0x800))
            name = [[NSString alloc] initWithBytes:h+46 length:len encoding:CFStringConvertEncodingToNSStringEncoding(kCFStringEncodingDOSLatinUS)];
        name = name.precomposedStringWithCanonicalMapping;
        if (!name.length || [name hasPrefix:@"/"] || [name hasSuffix:@"/"] || [name hasPrefix:@"__MACOSX/"] ||
            [name.pathComponents containsObject:@".."] || [name.pathComponents containsObject:@"."]) continue;
        NSUInteger size = u32(h+24), packed = u32(h+20);
        visit(name, size, ^NSData *{
            const uint8_t *bytes = zip.bytes;
            NSUInteger pos = u32(h+42);
            if (!size || (u16(h+8)&1) || pos+30 > directory || u32(bytes+pos) != 0x04034b50 ||
                (u16(bytes+pos+6)&1) || u16(bytes+pos+8) != u16(h+10) || u16(bytes+pos+26) != len ||
                pos+30+len > directory || memcmp(bytes+pos+30,h+46,len)) return nil;
            pos += 30 + len + u16(bytes+pos+28);
            if (pos+packed > directory) return nil;
            NSMutableData *out = [NSMutableData dataWithLength:size];
            if (u16(h+10) == 0 && size == packed) memcpy(out.mutableBytes,bytes+pos,size);
            else if (u16(h+10) == 8) {
                z_stream stream = {.next_in=(Bytef *)(bytes+pos), .avail_in=(uInt)packed,
                                   .next_out=out.mutableBytes, .avail_out=(uInt)size};
                if (inflateInit2(&stream,-MAX_WBITS) != Z_OK) return nil;
                int status = inflate(&stream,Z_FINISH);
                inflateEnd(&stream);
                if (status != Z_STREAM_END || stream.total_out != size || stream.total_in != packed) return nil;
            } else return nil;
            return crc32(0,out.bytes,(uInt)size) == u32(h+16) ? out : nil;
        });
    }
    return offset == end;
}
