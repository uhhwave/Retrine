static NSData *exportP12(PKCS12 *container) {
    unsigned char *bytes = NULL;
    int length = i2d_PKCS12(container, &bytes);
    CHECK(length > 0);
    NSData *data = [NSData dataWithBytes:bytes length:length];
    OPENSSL_clear_free(bytes, length);
    PKCS12_free(container);
    return data;
}

static NSData *berP12(NSData *der) {
    const unsigned char *cursor = der.bytes, *end = cursor + der.length;
    const unsigned char indefinite[] = {0x30, 0x80}, stop[] = {0, 0};
    NSMutableData *ber = [NSMutableData data];
    // Rewrap PFX, ContentInfo, [0] and the authSafe OCTET STRING without changing the MAC input.
    const int tags[] = {V_ASN1_SEQUENCE, V_ASN1_INTEGER, V_ASN1_SEQUENCE, V_ASN1_OBJECT, 0, V_ASN1_OCTET_STRING};
    for (size_t i = 0; i < sizeof(tags) / sizeof(*tags); i++) {
        const unsigned char *start = cursor;
        long length;
        int tag, cls;
        int flags = ASN1_get_object(&cursor, &length, &tag, &cls, end - cursor);
        CHECK(!(flags & 0x81) && tag == tags[i] && length <= end - cursor);
        if (flags & V_ASN1_CONSTRUCTED) {
            const unsigned char header[] = {*start, 0x80};
            [ber appendBytes:header length:sizeof(header)];
        } else {
            if (tag == V_ASN1_OCTET_STRING) {
                const unsigned char constructed[] = {0x24, 0x80};
                [ber appendBytes:constructed length:sizeof(constructed)];
            }
            cursor += length;
            [ber appendBytes:start length:cursor - start];
        }
    }
    for (int i = 0; i < 3; i++) [ber appendBytes:stop length:sizeof(stop)];
    [ber appendBytes:cursor length:end - cursor];
    [ber appendBytes:stop length:sizeof(stop)];
    CHECK(!memcmp(ber.bytes, indefinite, sizeof(indefinite)));
    return ber;
}

typedef NS_OPTIONS(unsigned, OmittedParameters) {
    CertificatePRF = 1,
    KeyPRF = 2,
    BothPRFs = CertificatePRF | KeyPRF
};

static void omitPRFParameters(X509_ALGOR *algorithm) {
    PBE2PARAM *pbe = ASN1_TYPE_unpack_sequence(ASN1_ITEM_rptr(PBE2PARAM), algorithm->parameter);
    CHECK(pbe);
    PBKDF2PARAM *kdf = ASN1_TYPE_unpack_sequence(ASN1_ITEM_rptr(PBKDF2PARAM), pbe->keyfunc->parameter);
    CHECK(kdf && kdf->prf && ASN1_TYPE_get(kdf->prf->parameter) == V_ASN1_NULL);
    ASN1_TYPE_free(kdf->prf->parameter);
    kdf->prf->parameter = NULL;
    CHECK(ASN1_TYPE_pack_sequence(ASN1_ITEM_rptr(PBKDF2PARAM), kdf, &pbe->keyfunc->parameter));
    CHECK(ASN1_TYPE_pack_sequence(ASN1_ITEM_rptr(PBE2PARAM), pbe, &algorithm->parameter));
    PBKDF2PARAM_free(kdf);
    PBE2PARAM_free(pbe);
}

static PKCS12 *omittedP12(EVP_PKEY *key, X509 *cert, NSString *password, OmittedParameters omit, const EVP_MD *digest) {
    PKCS12 *container = PKCS12_create(password.UTF8String, NULL, key, cert, NULL, 0, 0, 0, 0, 0);
    CHECK(container);
    STACK_OF(PKCS7) *safes = PKCS12_unpack_authsafes(container);
    CHECK(safes && sk_PKCS7_num(safes) == 2);
    PKCS7 *certs = sk_PKCS7_value(safes, 0), *keys = sk_PKCS7_value(safes, 1);
    CHECK(PKCS7_type_is_encrypted(certs) && PKCS7_type_is_data(keys));
    if (omit & CertificatePRF) omitPRFParameters(certs->d.encrypted->enc_data->algorithm);
    if (omit & KeyPRF) {
        STACK_OF(PKCS12_SAFEBAG) *bags = PKCS12_unpack_p7data(keys);
        CHECK(bags && sk_PKCS12_SAFEBAG_num(bags) == 1);
        X509_SIG *shrouded = (X509_SIG *)PKCS12_SAFEBAG_get0_pkcs8(sk_PKCS12_SAFEBAG_value(bags, 0));
        CHECK(shrouded);
        X509_ALGOR *algorithm = NULL;
        X509_SIG_getm(shrouded, &algorithm, NULL);
        omitPRFParameters(algorithm);
        PKCS7 *updated = PKCS12_pack_p7data(bags);
        CHECK(updated && sk_PKCS7_set(safes, 1, updated));
        PKCS7_free(keys);
        sk_PKCS12_SAFEBAG_pop_free(bags, PKCS12_SAFEBAG_free);
    }
    CHECK(PKCS12_pack_authsafes(container, safes));
    sk_PKCS7_pop_free(safes, PKCS7_free);
    CHECK(PKCS12_set_mac(container, password.UTF8String, -1, NULL, 0, 2048, digest));
    CHECK(PKCS12_verify_mac(container, password.UTF8String, -1));
    return container;
}
