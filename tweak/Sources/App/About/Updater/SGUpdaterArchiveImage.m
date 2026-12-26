#import "SGUpdaterArchive.h"
#import <mach-o/loader.h>
#import <sys/stat.h>

NSString *const SGUpdaterTweakPath = @"Frameworks/spotifyglass.dylib";
NSString *const SGUpdaterGroupPath = @"Frameworks/SpotifyGlassAppGroups.dylib";
NSString *const SGUpdaterSubstratePath = @"Frameworks/CydiaSubstrate.framework";

typedef NS_ENUM(NSUInteger, ImageRole) {
    Installed, Base, Shared, Library, Extension, Widget
};

static BOOL checkImage(FILE *file, ImageRole role, BOOL stage, BOOL *needsSubstrate) {
    struct stat st;
    struct mach_header_64 header;
    if (fstat(fileno(file), &st) || !S_ISREG(st.st_mode) ||
        fread(&header, 1, sizeof header, file) != sizeof header || header.magic != MH_MAGIC_64 ||
        header.cputype != CPU_TYPE_ARM64 || header.filetype != (role == Shared || role == Library ? MH_DYLIB : MH_EXECUTE) ||
        header.sizeofcmds > SGUpdaterPlistBytes || header.sizeofcmds + sizeof header > (uint64_t)st.st_size) return NO;
    NSMutableData *commands = [NSMutableData dataWithLength:header.sizeofcmds];
    uint8_t *bytes = commands.mutableBytes;
    if (fread(bytes, 1, header.sizeofcmds, file) != header.sizeofcmds) return NO;
    BOOL uuid = NO, tweak = NO, groups = NO, changed = NO;
    NSUInteger at = 0;
    uint32_t first = UINT32_MAX;
    for (uint32_t i = 0; i < header.ncmds; ++i) {
        if (header.sizeofcmds - at < sizeof(struct load_command)) return NO;
        struct load_command *cmd = (void *)(bytes + at);
        if (cmd->cmdsize < sizeof *cmd || (cmd->cmdsize & 7) || cmd->cmdsize > header.sizeofcmds - at) return NO;
        if (cmd->cmd == LC_ENCRYPTION_INFO_64 || cmd->cmd == LC_ENCRYPTION_INFO) {
            if (cmd->cmdsize < sizeof(struct encryption_info_command) ||
                ((struct encryption_info_command *)cmd)->cryptid) return NO;
        } else if (cmd->cmd == LC_UUID) {
            if (uuid || cmd->cmdsize != sizeof(struct uuid_command)) return NO;
            uuid = YES;
        } else if (cmd->cmd == LC_SEGMENT_64) {
            struct segment_command_64 *seg = (void *)cmd;
            if (cmd->cmdsize < sizeof *seg || (cmd->cmdsize - sizeof *seg) != (uint64_t)seg->nsects * sizeof(struct section_64) ||
                seg->fileoff > (uint64_t)st.st_size || seg->filesize > (uint64_t)st.st_size - seg->fileoff) return NO;
            struct section_64 *sections = (void *)(seg + 1);
            for (uint32_t j = 0; j < seg->nsects; ++j) {
                if (sections[j].offset) first = MIN(first, sections[j].offset);
            }
        } else if (cmd->cmd == LC_LOAD_DYLIB || cmd->cmd == LC_LOAD_WEAK_DYLIB || cmd->cmd == LC_REEXPORT_DYLIB ||
                   cmd->cmd == LC_LOAD_UPWARD_DYLIB || cmd->cmd == LC_LAZY_LOAD_DYLIB) {
            struct dylib_command *load = (void *)cmd;
            if (cmd->cmdsize < sizeof *load || load->dylib.name.offset < sizeof *load ||
                load->dylib.name.offset >= cmd->cmdsize) return NO;
            char *name = (char *)cmd + load->dylib.name.offset;
            size_t n = cmd->cmdsize - load->dylib.name.offset;
            if (!memchr(name, 0, n)) return NO;
            NSString *path = [NSString stringWithUTF8String:name];
            if (!path) return NO;
            if ([path.lastPathComponent isEqual:SGUpdaterTweakPath.lastPathComponent]) tweak = YES;
            if ([path.lastPathComponent isEqual:SGUpdaterGroupPath.lastPathComponent]) {
                if (role == Widget && ![path isEqual:@"@rpath/SpotifyGlassAppGroups.dylib"]) return NO;
                groups = YES;
            }
            if (role == Library && [path.lastPathComponent isEqual:@"CydiaSubstrate"]) {
                static const char relocated[] = "@rpath/CydiaSubstrate.framework/CydiaSubstrate";
                if (!strcmp(name, "/Library/Frameworks/CydiaSubstrate.framework/CydiaSubstrate")) {
                    memset(name, 0, n);
                    memcpy(name, relocated, sizeof relocated);
                    changed = YES;
                } else if (strcmp(name, relocated)) return NO;
                *needsSubstrate = YES;
            }
        }
        at += cmd->cmdsize;
    }
    if (at != header.sizeofcmds || !uuid || first > st.st_size || first < sizeof header + at) return NO;
    if (role == Installed) return tweak && groups;
    if (role == Widget) return groups;
    if (role == Base) {
        if (tweak || groups) return NO;
        NSMutableData *loads = [NSMutableData data];
        for (NSString *path in @[SGUpdaterTweakPath, SGUpdaterGroupPath]) {
            const char *name = [@"@executable_path/" stringByAppendingString:path].UTF8String;
            size_t n = strlen(name) + 1;
            struct dylib_command load = { .cmd = LC_LOAD_DYLIB, .cmdsize = (uint32_t)((sizeof load + n + 7) & ~7) };
            load.dylib.name.offset = sizeof load;
            load.dylib.timestamp = 2;
            [loads appendBytes:&load length:sizeof load];
            [loads appendBytes:name length:n];
            [loads increaseLengthBy:load.cmdsize - sizeof load - n];
            ++header.ncmds;
        }
        // Only unused, zero-filled load command padding is eligible. No section moves.
        if (sizeof header + at + loads.length > first) return NO;
        for (NSUInteger i = 0; i < loads.length; ++i) if (fgetc(file) != 0) return NO;
        if (!stage) return YES;
        header.sizeofcmds += loads.length;
        return !fseeko(file, sizeof header + at, SEEK_SET) &&
            fwrite(loads.bytes, 1, loads.length, file) == loads.length &&
            !fseeko(file, 0, SEEK_SET) && fwrite(&header, 1, sizeof header, file) == sizeof header;
    }
    return !changed || (!fseeko(file, sizeof header, SEEK_SET) && fwrite(bytes, 1, at, file) == at);
}

static BOOL image(NSURL *url, ImageRole role, BOOL stage, BOOL *needsSubstrate) {
    FILE *file = fopen(url.fileSystemRepresentation, stage ? "r+b" : "rb");
    if (!file) return NO;
    BOOL ok = checkImage(file, role, stage, needsSubstrate);
    return !fclose(file) && ok && (!stage || !chmod(url.fileSystemRepresentation, 0755));
}

BOOL SGUpdaterSpotifyImages(NSURL *app, BOOL local, BOOL stage) {
    return image([app URLByAppendingPathComponent:SGUpdaterSharedPath], Shared, NO, NULL) &&
        image([app URLByAppendingPathComponent:@"Spotify"], local ? Base : Installed, local && stage, NULL);
}

BOOL SGUpdaterLibrary(NSURL *url, BOOL *needsSubstrate) {
    return image(url, Library, YES, needsSubstrate);
}

BOOL SGUpdaterExtension(NSURL *url, BOOL spotifyWidget) {
    return image(url, spotifyWidget ? Widget : Extension, NO, NULL) && !chmod(url.fileSystemRepresentation, 0755);
}
