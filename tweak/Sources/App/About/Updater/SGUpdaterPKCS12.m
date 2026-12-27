#define __STDC_WANT_LIB_EXT1__ 1
#import "SGUpdaterIdentity.h"
#import "SGUpdaterDER.h"
#import <CommonCrypto/CommonDigest.h>
#import <CommonCrypto/CommonHMAC.h>
#include <string.h>

static const uint32_t maxIterations = 1000000;

static NSData *onlyField(NSData *input, uint8_t tag) {
    NSUInteger pos = 0;
    NSData *value = ReadField(input, &pos, tag, YES);
    return pos == input.length ? value : nil;
}

static uint32_t positiveInteger(NSData *input, NSUInteger *pos) {
    NSData *value = ReadField(input, pos, 2, YES);
    const uint8_t *bytes = value.bytes;
    if (!value.length || value.length > sizeof(uint32_t) || bytes[0] & 0x80 ||
        (value.length > 1 && !bytes[0] && !(bytes[1] & 0x80))) return 0;
    uint32_t result = 0;
    for (NSUInteger i = 0; i < value.length; i++) result = (result << 8) | bytes[i];
    return result;
}

static BOOL nullOrAbsent(NSData *algorithm, NSUInteger pos) {
    if (pos == algorithm.length) return YES;
    NSData *parameters = ReadField(algorithm, &pos, 5, YES);
    return parameters && !parameters.length && pos == algorithm.length;
}

static NSData *dataOID(void) {
    return Bytes(0x2a,0x86,0x48,0x86,0xf7,0x0d,1,7,1);
}

static NSData *encryptionAlgorithm(NSData *algorithm, uint32_t *remainingIterations) {
    NSUInteger pos = 0;
    NSData *oid = ReadField(algorithm, &pos, 6, YES);
    NSData *params = ReadField(algorithm, &pos, 0x30, YES);
    if (!oid.length || !params || pos != algorithm.length) return nil;
    BOOL pbes2 = [oid isEqual:Bytes(0x2a,0x86,0x48,0x86,0xf7,0x0d,1,5,13)];
    NSData *kdfOID = nil, *cipher = nil, *derivation = params;
    if (pbes2) {
        pos = 0;
        NSData *kdf = ReadField(params, &pos, 0x30, YES);
        cipher = ReadField(params, &pos, 0x30, NO);
        if (!cipher || pos != params.length) return nil;
        pos = 0;
        kdfOID = ReadField(kdf, &pos, 6, YES);
        derivation = ReadField(kdf, &pos, 0x30, YES);
        if (![kdfOID isEqual:Bytes(0x2a,0x86,0x48,0x86,0xf7,0x0d,1,5,12)] || !derivation || pos != kdf.length) return nil;
    }
    pos = 0;
    if (!ReadField(derivation, &pos, 4, YES)) return nil;
    uint32_t rounds = positiveInteger(derivation, &pos);
    if (!rounds || rounds > maxIterations || rounds > *remainingIterations) return nil;
    *remainingIterations -= rounds;
    if (pos == derivation.length) return algorithm;
    if (!pbes2) return nil;
    if (((const uint8_t *)derivation.bytes)[pos] == 2 && !positiveInteger(derivation, &pos)) return nil;
    if (pos == derivation.length) return algorithm;
    NSUInteger prefix = pos;
    NSData *prf = ReadField(derivation, &pos, 0x30, YES);
    if (!prf || pos != derivation.length) return nil;
    pos = 0;
    NSData *hmac = ReadField(prf, &pos, 6, YES);
    if (!hmac.length || !nullOrAbsent(prf, pos)) return nil;
    if (pos != prf.length) return algorithm;
    const uint8_t *bytes = hmac.bytes;
    // RFC 8018: id-hmacWithSHA1, SHA224, SHA256, SHA384 and SHA512.
    if (hmac.length != 8 || bytes[7] < 7 || bytes[7] > 11 ||
        ![hmac isEqual:Bytes(0x2a,0x86,0x48,0x86,0xf7,0x0d,2,bytes[7])]) return nil;
    NSData *fixed = Sequence(@[[derivation subdataWithRange:NSMakeRange(0, prefix)], Sequence(@[prf, Bytes(5,0)])]);
    NSData *kdf = Sequence(@[DER(6, kdfOID), fixed]);
    return Join(@[DER(6, oid), Sequence(@[kdf, cipher])]);
}

static NSData *encryptedPayload(NSData *input, BOOL contentInfo, uint32_t *remainingIterations) {
    NSUInteger pos = 0;
    NSData *type = contentInfo ? ReadField(input, &pos, 6, NO) : NSData.data;
    if (contentInfo && ![type isEqual:DER(6, dataOID())]) return nil;
    NSData *algorithm = encryptionAlgorithm(ReadField(input, &pos, 0x30, YES), remainingIterations);
    NSData *encrypted = ReadField(input, &pos, contentInfo ? 0x80 : 4, NO);
    if (!algorithm || !encrypted || pos != input.length) return nil;
    return Join(@[type, DER(0x30, algorithm), encrypted]);
}

static NSData *safeContents(NSData *encoded, uint32_t *remainingIterations) {
    NSData *bags = onlyField(encoded, 0x30);
    if (!bags) return nil;
    NSMutableData *result = [NSMutableData data];
    NSUInteger pos = 0;
    while (pos < bags.length) {
        NSData *bag = ReadField(bags, &pos, 0x30, YES);
        NSUInteger field = 0;
        NSData *oid = ReadField(bag, &field, 6, YES);
        NSData *value = ReadField(bag, &field, 0xa0, YES);
        NSData *attributes = field < bag.length ? ReadField(bag, &field, 0x31, NO) : NSData.data;
        if (!oid.length || !value || !attributes || field != bag.length) return nil;
        if ([oid isEqual:Bytes(0x2a,0x86,0x48,0x86,0xf7,0x0d,1,12,10,1,2)]) {
            NSData *key = encryptedPayload(onlyField(value, 0x30), NO, remainingIterations);
            if (!key) return nil;
            value = DER(0x30, key);
        }
        [result appendData:Sequence(@[DER(6, oid), DER(0xa0, value), attributes])];
    }
    return DER(0x30, result);
}

static NSData *authenticatedSafe(NSData *encoded) {
    NSData *contents = onlyField(encoded, 0x30);
    if (!contents.length) return nil;
    // Bound aggregate work as well as each visible key/certificate KDF before reimport.
    uint32_t remainingIterations = 2 * maxIterations;
    NSMutableData *result = [NSMutableData data];
    NSUInteger pos = 0;
    while (pos < contents.length) {
        NSData *info = ReadField(contents, &pos, 0x30, YES);
        NSUInteger field = 0;
        NSData *oid = ReadField(info, &field, 6, YES);
        NSData *value = ReadField(info, &field, 0xa0, YES);
        if (!oid || !value || field != info.length) return nil;
        if ([oid isEqual:dataOID()]) {
            NSData *safe = safeContents(onlyField(value, 4), &remainingIterations);
            if (!safe) return nil;
            value = DER(4, safe);
        } else if ([oid isEqual:Bytes(0x2a,0x86,0x48,0x86,0xf7,0x0d,1,7,6)]) {
            NSData *encrypted = onlyField(value, 0x30);
            field = 0;
            NSData *version = ReadField(encrypted, &field, 2, NO);
            NSData *payload = encryptedPayload(ReadField(encrypted, &field, 0x30, YES), YES, &remainingIterations);
            if (![version isEqual:Bytes(2,1,0)] || !payload || field != encrypted.length) return nil;
            value = Sequence(@[version, DER(0x30, payload)]);
        } else return nil;
        [result appendData:Sequence(@[DER(6, oid), DER(0xa0, value)])];
    }
    return DER(0x30, result);
}

typedef struct {
    CCHmacAlgorithm hmac;
    unsigned char *(*digest)(const void *, CC_LONG, unsigned char *);
    size_t length, block;
} MACAlgorithm;

static MACAlgorithm macAlgorithm(NSData *idBytes) {
    NSUInteger pos = 0;
    NSData *oid = ReadField(idBytes, &pos, 6, YES);
    if (!oid || !nullOrAbsent(idBytes, pos)) return (MACAlgorithm){0};
#define SHA(bits) (MACAlgorithm){kCCHmacAlgSHA##bits, CC_SHA##bits, CC_SHA##bits##_DIGEST_LENGTH, CC_SHA##bits##_BLOCK_BYTES}
    if ([oid isEqual:Bytes(0x2b,0x0e,3,2,26)]) return SHA(1);
    if ([oid isEqual:Bytes(0x60,0x86,0x48,1,0x65,3,4,2,4)]) return SHA(224);
    if ([oid isEqual:Bytes(0x60,0x86,0x48,1,0x65,3,4,2,1)]) return SHA(256);
    if ([oid isEqual:Bytes(0x60,0x86,0x48,1,0x65,3,4,2,2)]) return SHA(384);
    if ([oid isEqual:Bytes(0x60,0x86,0x48,1,0x65,3,4,2,3)]) return SHA(512);
#undef SHA
    return (MACAlgorithm){0};
}

// RFC 7292 B.2: the MAC key is one digest long, so no subsequent diversifier blocks are needed.
static BOOL macKey(MACAlgorithm algorithm, NSString *password, NSData *salt, uint32_t rounds, uint8_t *key) {
    if (!salt.length || salt.length > UINT32_MAX || password.length >= UINT32_MAX / sizeof(unichar)) return NO;
    size_t block = algorithm.block;
    size_t saltBytes = ((salt.length + block - 1) / block) * block;
    size_t passwordBytes = (password.length + 1) * sizeof(unichar);
    size_t length = block + saltBytes + ((passwordBytes + block - 1) / block) * block;
    if (length > UINT32_MAX) return NO;
    uint8_t *input = calloc(1, length);
    if (!input) return NO;
    memset(input, 3, block);
    for (size_t i = 0; i < saltBytes; i++) input[block + i] = ((const uint8_t *)salt.bytes)[i % salt.length];
    uint8_t *encoded = input + block + saltBytes;
    unichar *characters = (unichar *)encoded;
    [password getCharacters:characters range:NSMakeRange(0, password.length)];
    for (size_t i = 0; i < password.length; i++) characters[i] = CFSwapInt16HostToBig(characters[i]);
    for (size_t i = passwordBytes; i < length - block - saltBytes; i++) encoded[i] = encoded[i % passwordBytes];
    BOOL ok = algorithm.digest(input, (CC_LONG)length, key) != NULL;
    memset_s(input, length, 0, length);
    free(input);
    for (uint32_t i = 1; ok && i < rounds; i++) ok = algorithm.digest(key, (CC_LONG)algorithm.length, key) != NULL;
    return ok;
}

static NSData *normalizedP12(NSData *p12, NSString *password) {
    NSData *body = onlyField(p12, 0x30);
    NSUInteger pos = 0;
    if (positiveInteger(body, &pos) != 3) return nil;
    NSData *content = ReadField(body, &pos, 0x30, YES);
    NSData *macData = ReadField(body, &pos, 0x30, YES);
    if (!content || !macData || pos != body.length) return nil;
    pos = 0;
    if (![ReadField(content, &pos, 6, YES) isEqual:dataOID()]) return nil;
    NSData *safe = onlyField(ReadField(content, &pos, 0xa0, YES), 4);
    if (!safe || pos != content.length) return nil;
    pos = 0;
    NSData *digestInfo = ReadField(macData, &pos, 0x30, YES);
    NSData *saltAndRounds = [macData subdataWithRange:NSMakeRange(pos, macData.length - pos)];
    NSData *salt = ReadField(macData, &pos, 4, YES);
    uint32_t rounds = pos == macData.length ? 1 : positiveInteger(macData, &pos);
    if (!digestInfo || !salt || !rounds || rounds > maxIterations || pos != macData.length) return nil;
    pos = 0;
    NSData *identifier = ReadField(digestInfo, &pos, 0x30, YES);
    NSData *expected = ReadField(digestInfo, &pos, 4, YES);
    MACAlgorithm algorithm = macAlgorithm(identifier);
    if (!algorithm.digest || expected.length != algorithm.length || pos != digestInfo.length) return nil;

    uint8_t key[CC_SHA512_DIGEST_LENGTH], mac[CC_SHA512_DIGEST_LENGTH];
    NSData *fixed = nil;
    if (macKey(algorithm, password, salt, rounds, key)) {
        CCHmac(algorithm.hmac, key, algorithm.length, safe.bytes, safe.length, mac);
        if (timingsafe_bcmp(mac, expected.bytes, algorithm.length) == 0) {
            fixed = authenticatedSafe(safe);
            if ([fixed isEqual:safe]) fixed = nil;
            if (fixed) CCHmac(algorithm.hmac, key, algorithm.length, fixed.bytes, fixed.length, mac);
        }
    }
    memset_s(key, sizeof(key), 0, sizeof(key));
    NSData *digest = fixed ? [NSData dataWithBytes:mac length:algorithm.length] : nil;
    memset_s(mac, sizeof(mac), 0, sizeof(mac));
    if (!fixed) return nil;
    NSData *authSafe = Sequence(@[DER(6, dataOID()), DER(0xa0, DER(4, fixed))]);
    NSData *info = Sequence(@[DER(0x30, identifier), DER(4, digest)]);
    return Sequence(@[Bytes(2,1,3), authSafe, Sequence(@[info, saltAndRounds])]);
}

NSArray *SGUpdaterImportIdentities(NSData *p12, NSString *password) {
    NSMutableDictionary *options = [@{(__bridge id)kSecImportExportPassphrase: password} mutableCopy];
#if TARGET_OS_OSX
    if (@available(macOS 15, *)) options[(__bridge id)kSecImportToMemoryOnly] = @YES;
    else return nil;
#endif
    CFArrayRef imported = NULL;
    OSStatus status = SecPKCS12Import((__bridge CFDataRef)p12, (__bridge CFDictionaryRef)options, &imported);
    if (status == errSecDecode) {
        if (imported) CFRelease(imported);
        imported = NULL;
        NSData *fixed = normalizedP12(p12, password);
        if (!fixed) return nil;
        status = SecPKCS12Import((__bridge CFDataRef)fixed, (__bridge CFDictionaryRef)options, &imported);
    }
    NSArray *items = CFBridgingRelease(imported);
    return status == errSecSuccess ? items : nil;
}
