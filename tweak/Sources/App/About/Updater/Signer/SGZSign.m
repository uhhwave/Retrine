// Zsign: signing.cpp (_DER, SlotBuildCMSSignature), openssl.cpp (GenerateCMS). See vendor/zsign/LICENSE.
#import "SGZSign.h"
#import <CommonCrypto/CommonDigest.h>

NSData *SGZHash(NSData *data) {
    if (!data || data.length > UINT32_MAX) return nil;
    unsigned char digest[CC_SHA256_DIGEST_LENGTH];
    CC_SHA256(data.bytes, (CC_LONG)data.length, digest);
    return [NSData dataWithBytes:digest length:sizeof(digest)];
}

NSData *SGZXML(NSDictionary *plist) {
    return [NSPropertyListSerialization dataWithPropertyList:plist format:NSPropertyListXMLFormat_v1_0
                                                    options:0 error:nil];
}

#define Bytes(...) [NSData dataWithBytes:(const uint8_t[]){__VA_ARGS__} length:sizeof((const uint8_t[]){__VA_ARGS__})]

static NSData *Join(NSArray<NSData *> *parts) {
    NSMutableData *output = [NSMutableData data];
    for (NSData *part in parts) [output appendData:part];
    return output;
}

static NSData *DER(uint8_t tag, NSData *data) {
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

static NSData *Sequence(NSArray *items) {
    return DER(0x30, Join(items));
}

static NSData *SortedSetBody(NSArray *items) {
    return Join([items sortedArrayUsingComparator:^NSComparisonResult(NSData *a, NSData *b) {
        int order = memcmp(a.bytes, b.bytes, MIN(a.length, b.length));
        if (order == 0) return [@(a.length) compare:@(b.length)];
        return order < 0 ? NSOrderedAscending : NSOrderedDescending;
    }]);
}

static NSData *EntitlementValue(id value) {
    if ([value isKindOfClass:NSString.class]) return DER(0x0c, [value dataUsingEncoding:NSUTF8StringEncoding]);
    if ([value isKindOfClass:NSArray.class]) {
        NSMutableArray *strings = [NSMutableArray array];
        for (NSString *string in value) {
            if (![string isKindOfClass:NSString.class]) return nil;
            [strings addObject:EntitlementValue(string)];
        }
        return Sequence(strings);
    }
    return nil;
}

NSData *SGZDEREntitlements(NSDictionary *entitlements) {
    NSMutableArray *entries = [NSMutableArray array];
    for (NSString *key in [entitlements.allKeys sortedArrayUsingSelector:@selector(compare:)]) {
        NSData *value = EntitlementValue(entitlements[key]);
        if (!value) return nil;
        [entries addObject:Sequence(@[EntitlementValue(key), value])];
    }
    return DER(0x70, Join(@[Bytes(2, 1, 1), DER(0xb0, Join(entries))]));
}

// CMS IssuerAndSerialNumber needs the original Name, not Security's normalized issuer.
static NSData *ReadField(NSData *input, NSUInteger *cursor, uint8_t tag, BOOL contentOnly) {
    const uint8_t *bytes = input.bytes;
    NSUInteger start = *cursor;
    if (start > input.length || input.length - start < 2 || bytes[start] != tag) return nil;
    NSUInteger pos = start + 2, length = bytes[start + 1];
    if (length & 0x80) {
        NSUInteger count = length & 0x7f;
        if (!count || count > sizeof(length) || count > input.length - pos) return nil;
        length = 0;
        while (count--) length = (length << 8) | bytes[pos++];
    }
    if (length > input.length - pos) return nil;
    *cursor = pos + length;
    if (contentOnly) start = pos;
    return [input subdataWithRange:NSMakeRange(start, *cursor - start)];
}

static NSData *IssuerAndSerial(NSData *leaf) {
    NSUInteger pos = 0;
    NSData *certificate = ReadField(leaf, &pos, 0x30, YES);
    pos = 0;
    NSData *body = ReadField(certificate, &pos, 0x30, YES);
    pos = 0;
    if (!ReadField(body, &pos, 0xa0, NO)) return nil;
    NSData *serial = ReadField(body, &pos, 2, NO);
    if (!serial || !ReadField(body, &pos, 0x30, NO)) return nil;
    NSData *issuer = ReadField(body, &pos, 0x30, NO);
    return issuer ? Sequence(@[issuer, serial]) : nil;
}

static NSData *Attribute(NSData *oid, NSData *value) {
    return Sequence(@[DER(6, oid), DER(0x31, value)]);
}

// The designated requirement's anchor-hash operand is a SHA-1 certificate fingerprint.
static NSData *Fingerprint(NSData *certificate) {
    unsigned char hash[CC_SHA1_DIGEST_LENGTH];
    CC_SHA1(certificate.bytes, (CC_LONG)certificate.length, hash);
    return [NSData dataWithBytes:hash length:sizeof(hash)];
}

@implementation SGZSign {
    id _privateKey;
    id _publicKey;
    NSData *_issuerSerial;
    NSData *_certificates;
    SecKeyAlgorithm _algorithm;
}

- (instancetype)initWithIdentity:(SecIdentityRef)identity certificates:(NSArray *)chain team:(NSString *)team {
    if (!(self = [super init])) return nil;
    SecCertificateRef leaf = NULL;
    if (!team.length || !chain.count || SecIdentityCopyCertificate(identity, &leaf) != errSecSuccess) return nil;
    _publicKey = CFBridgingRelease(SecCertificateCopyKey(leaf));
    NSData *certificate = CFBridgingRelease(SecCertificateCopyData(leaf));
    CFRelease(leaf);
    _issuerSerial = IssuerAndSerial(certificate);
    if (!_issuerSerial || !_publicKey) return nil;
    _leafHash = Fingerprint(certificate);
    _anchorHash = Fingerprint(CFBridgingRelease(SecCertificateCopyData((__bridge SecCertificateRef)chain.lastObject)));
    NSMutableArray *all = [NSMutableArray arrayWithObject:certificate];
    for (id item in chain) {
        NSData *encoded = CFBridgingRelease(SecCertificateCopyData((__bridge SecCertificateRef)item));
        if (![all containsObject:encoded]) [all addObject:encoded];
    }
    _certificates = DER(0xa0, SortedSetBody(all));
    SecKeyRef key = NULL;
    if (SecIdentityCopyPrivateKey(identity, &key) != errSecSuccess) return nil;
    _privateKey = CFBridgingRelease(key);
    _algorithm = SecKeyIsAlgorithmSupported(key, kSecKeyOperationTypeSign, kSecKeyAlgorithmRSASignatureMessagePKCS1v15SHA256)
        ? kSecKeyAlgorithmRSASignatureMessagePKCS1v15SHA256 : kSecKeyAlgorithmECDSASignatureMessageX962SHA256;
    if (!SecKeyIsAlgorithmSupported(key, kSecKeyOperationTypeSign, _algorithm)) return nil;
    _team = [team copy];
    return self;
}

- (NSData *)cmsForCodeDirectoryHash:(NSData *)digest {
    BOOL measure = digest == nil;
    if (measure) digest = [NSMutableData dataWithLength:CC_SHA256_DIGEST_LENGTH];
    NSData *dataOID = DER(6, Bytes(0x2a,0x86,0x48,0x86,0xf7,0x0d,1,7,1));
    NSData *signedDataOID = DER(6, Bytes(0x2a,0x86,0x48,0x86,0xf7,0x0d,1,7,2));
    NSData *shaOID = DER(6, Bytes(0x60,0x86,0x48,1,0x65,3,4,2,1));
    NSData *shaAlgorithm = Sequence(@[shaOID, Bytes(5,0)]);
    NSData *hashes = SGZXML(@{@"cdhashes": @[[digest subdataWithRange:NSMakeRange(0, 20)]]});
    if (!hashes) return nil;
    NSData *attributes = SortedSetBody(@[
        Attribute(Bytes(0x2a,0x86,0x48,0x86,0xf7,0x0d,1,9,3), dataOID),
        Attribute(Bytes(0x2a,0x86,0x48,0x86,0xf7,0x0d,1,9,4), DER(4, digest)),
        Attribute(Bytes(0x2a,0x86,0x48,0x86,0xf7,0x63,0x64,9,1), DER(4, hashes)),
        Attribute(Bytes(0x2a,0x86,0x48,0x86,0xf7,0x63,0x64,9,2), Sequence(@[shaOID, DER(4, digest)]))
    ]);
    SecKeyRef key = (__bridge SecKeyRef)_privateKey;
    BOOL rsa = CFEqual(_algorithm, kSecKeyAlgorithmRSASignatureMessagePKCS1v15SHA256);
    NSData *signature;
    if (measure) {
        NSUInteger block = SecKeyGetBlockSize(key);
        signature = rsa ? [NSMutableData dataWithLength:block]
                        : Sequence(@[DER(2, [NSMutableData dataWithLength:block + 1]),
                                     DER(2, [NSMutableData dataWithLength:block + 1])]);
    } else {
        NSData *message = DER(0x31, attributes);
        signature = CFBridgingRelease(SecKeyCreateSignature(key, _algorithm, (__bridge CFDataRef)message, NULL));
        if (!signature || !SecKeyVerifySignature((__bridge SecKeyRef)_publicKey, _algorithm, (__bridge CFDataRef)message,
                                                (__bridge CFDataRef)signature, NULL)) return nil;
    }
    NSData *algorithm = rsa ? Sequence(@[DER(6, Bytes(0x2a,0x86,0x48,0x86,0xf7,0x0d,1,1,1)), Bytes(5,0)])
                            : Sequence(@[DER(6, Bytes(0x2a,0x86,0x48,0xce,0x3d,4,3,2))]);
    NSData *version = Bytes(2,1,1);
    NSData *signer = Sequence(@[version, _issuerSerial, shaAlgorithm, DER(0xa0, attributes), algorithm, DER(4, signature)]);
    NSData *cms = Sequence(@[version, DER(0x31, shaAlgorithm), Sequence(@[dataOID]), _certificates, DER(0x31, signer)]);
    return Sequence(@[signedDataOID, DER(0xa0, cms)]);
}
@end
