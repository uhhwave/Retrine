// Zsign: archo.cpp (BuildCodeSignature), signing.cpp (requirements, CodeDirectory). See vendor/zsign/LICENSE.
#import "SGZSign.h"
#import <CommonCrypto/CommonDigest.h>
#import <mach-o/fat.h>
#import <mach-o/loader.h>
#import <sys/mman.h>
#import <sys/stat.h>
#import <fcntl.h>
#import <unistd.h>

enum {
    codeDirectoryMagic = 0xfade0c02, requirementsMagic = 0xfade0c01, requirementMagic = 0xfade0c00,
    entitlementsMagic = 0xfade7171, derEntitlementsMagic = 0xfade7172, signatureMagic = 0xfade0cc0,
    cmsMagic = 0xfade0b01, codeDirectorySlot = 0, requirementsSlot = 2, resourcesSlot = 3,
    entitlementsSlot = 5, derEntitlementsSlot = 7, cmsSlot = 0x10000,
    pageShift = 12, pageBytes = 1 << pageShift, arm64VMPage = 16384, signatureAlignment = 16,
};

static uint64_t Align(uint64_t value, uint64_t alignment) {
    return (value + alignment - 1) & ~(alignment - 1);
}

static void Word(NSMutableData *out, uint32_t value) {
    uint32_t be = CFSwapInt32HostToBig(value);
    [out appendBytes:&be length:sizeof(be)];
}

static NSData *Blob(uint32_t magic, NSData *data) {
    NSMutableData *output = [NSMutableData data];
    Word(output, magic);
    Word(output, 8 + (uint32_t)data.length);
    [output appendData:data];
    return output;
}

static NSData *SuperBlob(uint32_t magic, NSDictionary<NSNumber *, NSData *> *slots) {
    NSMutableData *header = [NSMutableData data];
    Word(header, (uint32_t)slots.count);
    NSMutableData *body = [NSMutableData data];
    for (NSNumber *slot in [slots.allKeys sortedArrayUsingSelector:@selector(compare:)]) {
        Word(header, slot.unsignedIntValue);
        Word(header, (uint32_t)(12 + slots.count * 8 + body.length));
        [body appendData:slots[slot]];
    }
    [header appendData:body];
    return Blob(magic, header);
}

static void Operand(NSMutableData *expression, NSData *value) {
    Word(expression, (uint32_t)value.length);
    [expression appendData:value];
    expression.length = Align(expression.length, 4);
}

static NSData *Requirements(NSData *identifier, SGZSign *signer) {
    enum { expressionForm = 1, designated = 3, opAnd = 6, opIdent = 2, opAnchorHash = 4 };
    NSMutableData *expr = [NSMutableData data];
    Word(expr, expressionForm);
    Word(expr, opAnd);
    Word(expr, opIdent);
    Operand(expr, identifier);
    Word(expr, opAnd);
    Word(expr, opAnchorHash);
    Word(expr, (uint32_t)-1);
    Operand(expr, signer.anchorHash);
    Word(expr, opAnchorHash);
    Word(expr, 0);
    Operand(expr, signer.leafHash);
    return SuperBlob(requirementsMagic, @{@(designated): Blob(requirementMagic, expr)});
}

struct CodeDirectory {
    uint32_t magic, length, version, flags, hashOffset, identOffset, nSpecialSlots, nCodeSlots, codeLimit;
    uint8_t hashSize, hashType, spare1, pageSize;
    uint32_t spare2, scatterOffset, teamOffset, spare3;
    uint64_t codeLimit64, execSegBase, execSegLimit, execSegFlags;
};

static NSMutableData *Directory(NSData *identifier, NSString *team, uint32_t length, uint64_t textLength,
                                NSData *info, NSData *resources, NSDictionary<NSNumber *, NSData *> *slots) {
    NSData *teamID = [team dataUsingEncoding:NSUTF8StringEncoding];
    BOOL main = slots[@(entitlementsSlot)] != nil;
    uint32_t special = main ? derEntitlementsSlot : resources ? resourcesSlot : requirementsSlot;
    uint32_t pages = (uint32_t)(Align(length, pageBytes) >> pageShift);
    uint32_t teamOffset = sizeof(struct CodeDirectory) + (uint32_t)identifier.length + 1;
    uint32_t hashOffset = teamOffset + (uint32_t)teamID.length + 1 + special * CC_SHA256_DIGEST_LENGTH;
    struct CodeDirectory directory = {
        .magic = CFSwapInt32HostToBig(codeDirectoryMagic),
        .length = CFSwapInt32HostToBig(hashOffset + pages * CC_SHA256_DIGEST_LENGTH),
        .version = CFSwapInt32HostToBig(0x20400),
        .hashOffset = CFSwapInt32HostToBig(hashOffset),
        .identOffset = CFSwapInt32HostToBig(sizeof(directory)),
        .nSpecialSlots = CFSwapInt32HostToBig(special),
        .nCodeSlots = CFSwapInt32HostToBig(pages),
        .codeLimit = CFSwapInt32HostToBig(length),
        .hashSize = CC_SHA256_DIGEST_LENGTH, .hashType = 2, .pageSize = pageShift,
        .teamOffset = CFSwapInt32HostToBig(teamOffset),
        .execSegLimit = CFSwapInt64HostToBig(textLength),
        .execSegFlags = CFSwapInt64HostToBig(main ? 1 : 0)
    };
    NSMutableData *output = [NSMutableData dataWithBytes:&directory length:sizeof(directory)];
    [output appendData:identifier];
    [output increaseLengthBy:1];
    [output appendData:teamID];
    [output increaseLengthBy:1];
    for (uint32_t slot = special; slot; slot--) {
        NSData *content = slot == 1 ? info : slot == resourcesSlot ? resources : slots[@(slot)];
        if (content) [output appendData:SGZHash(content)];
        else [output increaseLengthBy:CC_SHA256_DIGEST_LENGTH];
    }
    return output;
}

static struct linkedit_data_command *PrepareSlice(uint8_t *base, uint32_t length, BOOL main,
                                                  struct segment_command_64 **link, uint64_t *textLength) {
    struct mach_header_64 *header = (void *)base;
    if (length < sizeof(*header) || header->magic != MH_MAGIC_64 || header->cputype != CPU_TYPE_ARM64 ||
        header->filetype != (main ? MH_EXECUTE : MH_DYLIB) || header->sizeofcmds > length - sizeof(*header)) return NULL;
    uint32_t end = sizeof(*header) + header->sizeofcmds, pos = sizeof(*header), first = length;
    struct linkedit_data_command *signature = NULL;
    for (uint32_t i = 0; i < header->ncmds; i++) {
        struct load_command *command = (void *)(base + pos);
        if (end - pos < sizeof(*command) || command->cmdsize < sizeof(*command) ||
            command->cmdsize % 8 || command->cmdsize > end - pos) return NULL;
        if (command->cmd == LC_CODE_SIGNATURE) {
            if (signature || command->cmdsize != sizeof(*signature)) return NULL;
            signature = (void *)command;
        } else if (command->cmd == LC_ENCRYPTION_INFO_64) {
            struct encryption_info_command_64 *encryption = (void *)command;
            if (command->cmdsize != sizeof(*encryption) || encryption->cryptid) return NULL;
        } else if (command->cmd == LC_SEGMENT_64) {
            struct segment_command_64 *segment = (void *)command;
            if (command->cmdsize < sizeof(*segment) || segment->fileoff > length ||
                segment->filesize > length - segment->fileoff ||
                segment->nsects > (command->cmdsize - sizeof(*segment)) / sizeof(struct section_64)) return NULL;
            if (!strncmp(segment->segname, SEG_LINKEDIT, sizeof(segment->segname))) {
                if (*link || segment->fileoff < end) return NULL;
                *link = segment;
            } else if (!strncmp(segment->segname, SEG_TEXT, sizeof(segment->segname))) {
                if (*textLength || segment->fileoff || segment->filesize < end) return NULL;
                *textLength = segment->filesize;
                struct section_64 *sections = (void *)(segment + 1);
                for (uint32_t j = 0; j < segment->nsects; j++)
                    if (sections[j].offset) first = MIN(first, sections[j].offset);
            }
        }
        pos += command->cmdsize;
    }
    if (pos != end || !*link || !*textLength || (*link)->fileoff < *textLength) return NULL;
    if (signature) {
        if (signature->dataoff < (*link)->fileoff || signature->dataoff > length ||
            signature->datasize != length - signature->dataoff) return NULL;
    } else {
        if (first > *textLength || first < end || first - end < sizeof(*signature) ||
            memcmp(base + end, &(struct linkedit_data_command){0}, sizeof(*signature))) return NULL;
        signature = (void *)(base + end);
        signature->cmd = LC_CODE_SIGNATURE;
        signature->cmdsize = sizeof(*signature);
        signature->dataoff = (uint32_t)Align(length, signatureAlignment);
        header->ncmds++;
        header->sizeofcmds += sizeof(*signature);
    }
    return signature;
}

static NSData *SignSlice(SGZSign *signer, uint8_t *base, uint32_t length, NSString *identifier,
                         NSData *info, NSData *resources, NSDictionary *entitlements, uint32_t *limit, NSProgress *progress) {
    struct segment_command_64 *link = NULL;
    uint64_t textLength = 0;
    struct linkedit_data_command *command = PrepareSlice(base, length, entitlements != nil, &link, &textLength);
    if (!command || !command->dataoff) return nil;
    NSData *name = [identifier dataUsingEncoding:NSUTF8StringEncoding];
    NSMutableDictionary *slots = [@{@(requirementsSlot): Requirements(name, signer)} mutableCopy];
    if (entitlements) {
        NSData *xml = SGZXML(entitlements), *der = SGZDEREntitlements(entitlements);
        if (!xml || !der) return nil;
        slots[@(entitlementsSlot)] = Blob(entitlementsMagic, xml);
        slots[@(derEntitlementsSlot)] = Blob(derEntitlementsMagic, der);
    }
    *limit = command->dataoff;
    NSMutableData *directory = Directory(name, signer.team, *limit, textLength, info, resources, slots);
    NSUInteger hashes = directory.length;
    directory.length += (Align(*limit, pageBytes) >> pageShift) * CC_SHA256_DIGEST_LENGTH;
    NSData *template = [signer cmsForCodeDirectoryHash:nil];
    if (!template) return nil;
    NSUInteger size = 12 + (slots.count + 2) * 8 + directory.length + 8 + template.length;
    for (NSData *slot in slots.allValues) size += slot.length;
    size = Align(size, signatureAlignment);
    if (size > UINT32_MAX - *limit) return nil;
    command->datasize = (uint32_t)size;
    link->filesize = *limit + size - link->fileoff;
    link->vmsize = Align(link->filesize, arm64VMPage);
    uint8_t *hash = (uint8_t *)directory.mutableBytes + hashes;
    for (NSUInteger pos = 0; pos < *limit; pos += pageBytes, hash += CC_SHA256_DIGEST_LENGTH) {
        if (progress.cancelled) return nil;
        CC_LONG bytes = (CC_LONG)MIN(pageBytes, *limit - pos);
        if (pos + bytes > length) {
            uint8_t last[pageBytes] = {0};
            memcpy(last, base + pos, length - pos);
            CC_SHA256(last, bytes, hash);
        } else {
            CC_SHA256(base + pos, bytes, hash);
        }
    }
    if (progress.cancelled) return nil;
    NSData *digest = SGZHash(directory);
    if (!digest || progress.cancelled) return nil;
    NSData *cms = [signer cmsForCodeDirectoryHash:digest];
    if (!cms || progress.cancelled) return nil;
    slots[@(codeDirectorySlot)] = directory;
    slots[@(cmsSlot)] = Blob(cmsMagic, cms);
    NSMutableData *signature = [SuperBlob(signatureMagic, slots) mutableCopy];
    if (signature.length > size) return nil;
    signature.length = size;
    return signature;
}

static BOOL WriteAndCheck(int fd, const uint8_t *data, size_t size, off_t offset, NSProgress *progress) {
    uint8_t buffer[64 * 1024];
    for (size_t pos = 0; pos < size; pos += sizeof(buffer)) {
        size_t bytes = MIN(sizeof(buffer), size - pos);
        if (progress.cancelled || pwrite(fd, data + pos, bytes, offset + pos) != (ssize_t)bytes ||
            progress.cancelled || pread(fd, buffer, bytes, offset + pos) != (ssize_t)bytes ||
            memcmp(data + pos, buffer, bytes)) return NO;
    }
    return YES;
}

static BOOL WriteImages(int output, uint8_t *map, uint32_t size, SGZSign *signer, NSString *identifier,
                        NSData *info, NSData *resources, NSDictionary *entitlements, NSProgress *progress) {
    struct fat_header *fat = (void *)map;
    BOOL universal = fat->magic == FAT_CIGAM;
    uint32_t count = universal ? CFSwapInt32BigToHost(fat->nfat_arch) : 1;
    if (!count || (universal && count > (size - sizeof(*fat)) / sizeof(struct fat_arch))) return NO;
    struct fat_arch *architectures = (void *)(fat + 1);
    uint64_t header = universal ? sizeof(*fat) + count * sizeof(*architectures) : 0;
    uint64_t previous = header, destination = header;
    for (uint32_t i = 0; i < count; i++) {
        if (progress.cancelled) return NO;
        struct fat_arch *arch = &architectures[i];
        uint32_t offset = universal ? CFSwapInt32BigToHost(arch->offset) : 0;
        uint32_t length = universal ? CFSwapInt32BigToHost(arch->size) : size;
        if (offset < previous || offset > size || length > size - offset || length < sizeof(struct mach_header_64) ||
            offset % _Alignof(struct mach_header_64)) return NO;
        previous = offset + length;
        if (universal) {
            struct mach_header_64 *mh = (void *)(map + offset);
            uint32_t shift = CFSwapInt32BigToHost(arch->align);
            if (shift >= 32 || offset != Align(offset, 1ULL << shift) ||
                CFSwapInt32BigToHost(arch->cputype) != (uint32_t)mh->cputype ||
                CFSwapInt32BigToHost(arch->cpusubtype) != (uint32_t)mh->cpusubtype) return NO;
            destination = Align(destination, 1ULL << shift);
        }
        uint32_t limit = 0;
        NSData *signature = SignSlice(signer, map + offset, length, identifier, info, resources, entitlements, &limit, progress);
        if (!signature || destination + limit + signature.length > UINT32_MAX ||
            !WriteAndCheck(output, map + offset, MIN(length, limit), destination, progress) ||
            !WriteAndCheck(output, signature.bytes, signature.length, destination + limit, progress)) return NO;
        if (universal) {
            arch->offset = CFSwapInt32HostToBig((uint32_t)destination);
            arch->size = CFSwapInt32HostToBig((uint32_t)(limit + signature.length));
        }
        destination += limit + signature.length;
    }
    return !universal || WriteAndCheck(output, map, header, 0, progress);
}

BOOL SGZSignMachO(SGZSign *signer, NSURL *file, NSString *identifier,
                  NSData *info, NSData *resources, NSDictionary *entitlements, NSProgress *progress) {
    if (progress.cancelled) return NO;
    int input = open(file.fileSystemRepresentation, O_RDONLY | O_NOFOLLOW);
    if (input < 0) return NO;
    struct stat st;
    if (fstat(input, &st) || !S_ISREG(st.st_mode) || st.st_nlink != 1 ||
        st.st_size < (off_t)sizeof(struct mach_header_64) || st.st_size > UINT32_MAX - signatureAlignment) {
        close(input);
        return NO;
    }
    void *map = mmap(NULL, st.st_size, PROT_READ | PROT_WRITE, MAP_PRIVATE, input, 0);
    close(input);
    if (map == MAP_FAILED) return NO;
    NSURL *temp = [file.URLByDeletingLastPathComponent URLByAppendingPathComponent:NSUUID.UUID.UUIDString];
    int output = open(temp.fileSystemRepresentation, O_RDWR | O_CREAT | O_EXCL, 0700);
    BOOL ok = NO;
    @try {
        ok = output >= 0 && WriteImages(output, map, (uint32_t)st.st_size, signer, identifier, info, resources, entitlements, progress) &&
             !progress.cancelled && !fchmod(output, 0755);
    } @finally {
        munmap(map, st.st_size);
        if (output >= 0) {
            if (close(output) || !ok || progress.cancelled || rename(temp.fileSystemRepresentation, file.fileSystemRepresentation)) {
                unlink(temp.fileSystemRepresentation);
                ok = NO;
            }
        }
    }
    return ok;
}
