#import <Foundation/Foundation.h>

#define Bytes(...) [NSData dataWithBytes:(const uint8_t[]){__VA_ARGS__} length:sizeof((const uint8_t[]){__VA_ARGS__})]

static inline NSData *Join(NSArray<NSData *> *parts) {
    NSMutableData *output = [NSMutableData data];
    for (NSData *part in parts) [output appendData:part];
    return output;
}

static inline NSData *DER(uint8_t tag, NSData *data) {
    NSUInteger length = data.length;
    uint8_t header[2 + sizeof(length)];
    NSUInteger count = sizeof(header);
    if (length < 128) {
        header[--count] = length;
    } else {
        for (; length; length >>= 8) header[--count] = length & 0xff;
        uint8_t bytes = sizeof(header) - count;
        header[--count] = 0x80 | bytes;
    }
    header[--count] = tag;
    NSMutableData *encoded = [NSMutableData dataWithBytes:header + count length:sizeof(header) - count];
    [encoded appendData:data];
    return encoded;
}

static inline NSData *Sequence(NSArray *items) {
    return DER(0x30, Join(items));
}

static inline NSData *ReadField(NSData *input, NSUInteger *cursor, uint8_t tag, BOOL contentOnly) {
    const uint8_t *bytes = input.bytes;
    NSUInteger start = *cursor;
    if (start > input.length || input.length - start < 2 || bytes[start] != tag) return nil;
    NSUInteger pos = start + 2, length = bytes[start + 1];
    if (length & 0x80) {
        NSUInteger count = length & 0x7f;
        if (!count || count > sizeof(length) || count > input.length - pos || !bytes[pos]) return nil;
        length = 0;
        while (count--) length = (length << 8) | bytes[pos++];
        if (length < 128) return nil;
    }
    if (length > input.length - pos) return nil;
    *cursor = pos + length;
    if (contentOnly) start = pos;
    return [input subdataWithRange:NSMakeRange(start, *cursor - start)];
}
