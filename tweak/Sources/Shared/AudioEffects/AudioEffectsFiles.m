// The audio effects' file libraries: Documents/Retrine/Audio effects/<Convolver|DDC|Liveprog>, where the
// file effects find their files by name. Documents, which the app's backups keep. Every file in them is
// one the user imported.
//
// Threading: any thread (the engine's queue reads the paths too); a library is made once.
#import <os/lock.h>
#import <fcntl.h>
#import <sys/stat.h>
#import <unistd.h>
#import "Core/SGCore.h"
#import "Core/SGDataRoot.h"
#import "Core/SGFileName.h"
#import "AudioEffects.h"
#import "AudioEffectsApply.h"
#import "SGDSPDDCTables.h"

static NSString *const SGDSPFileErrorDomain = @"spotifyglass.dsp.files";

static NSString *libraryName(SGDSPFileKind kind) {
    switch (kind) {
    case SGDSPFileImpulseResponse: return @"Convolver";
    case SGDSPFileDDC: return @"DDC";
    case SGDSPFileLiveprog: return @"Liveprog";
    }
    return @"Other";
}

// The key naming the file an effect uses, and its switch, for a library.
NSString *SGDSPFileKey(SGDSPFileKind kind) {
    switch (kind) {
    case SGDSPFileImpulseResponse: return SGKeyDSPConvolverFile;
    case SGDSPFileDDC: return SGKeyDSPDDCFile;
    case SGDSPFileLiveprog: return SGKeyDSPLiveprogFile;
    }
    return nil;
}

NSArray<NSString *> *SGDSPFileExtensions(SGDSPFileKind kind) {
    switch (kind) {
    case SGDSPFileImpulseResponse: return @[@"wav", @"flac", @"irs"];
    case SGDSPFileDDC: return @[@"vdc"];
    case SGDSPFileLiveprog: return @[@"eel"];
    }
    return @[];
}

// Files imported into the library's earlier home move over once; the ones the old engine installed itself stay.
static void adoptEarlierLibrary(SGDSPFileKind kind, NSString *documents, NSString *directory) {
    static NSSet<NSString *> *installedByEngine;
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        installedByEngine = [NSSet setWithArray:@[
            @"Butterworth.vdc", @"FrontRearContrast.vdc", @"mh750.vdc", @"3bandSplitting.eel", @"8bandSplitting.eel",
            @"Joe0Bloggs DRX10K compander-HR.eel", @"audioGlitchGenerator.eel", @"autoWideness.eel",
            @"autopeakfilter.eel", @"butterworth3Band.eel", @"butterworth8Band.eel", @"dc_remove.eel", @"decimate.eel",
            @"delayChorus.eel", @"depthsurround.eel", @"downmixer.eel", @"fftConvolution2x4x2.eel",
            @"fftConvolutionHRTF.eel", @"firFilter.eel", @"firlsProc.eel", @"fractionalDelayline.eel",
            @"gainControl.eel", @"hadamVerb.eel", @"highpass.eel", @"lofiDistortionMangler.eel", @"lowpass.eel",
            @"metallic-reverb.eel", @"msCentreBoost.eel", @"phaseshifter.eel", @"pitchDownshift.eel",
            @"polyphaseFilterbank.eel", @"polyphaseFilterbankEqualization.eel", @"stereoFieldManipulator.eel",
            @"stereoPhaseInvert.eel", @"stereowide.eel", @"stftCentreBoost.eel", @"stftCentreCut.eel",
            @"stftDenoise.eel", @"stftFilter.eel", @"swapChannels.eel", @"timeAdjustment.eel",
            @"viper_dynamicbass.eel", @"viper_dynamicbass_preset.eel"
        ]];
    });
    NSFileManager *files = NSFileManager.defaultManager;
    NSUInteger moved = 0;
    for (NSString *home in @[@"spoti.pw/JamesDSP", @"spoti.pw/Audio effects"]) {
        NSString *earlier = [[documents stringByAppendingPathComponent:home] stringByAppendingPathComponent:libraryName(kind)];
        for (NSString *name in [files contentsOfDirectoryAtPath:earlier error:nil]) {
            if ([name hasPrefix:@"."] || [installedByEngine containsObject:name]) continue;
            NSString *from = [earlier stringByAppendingPathComponent:name];
            BOOL isDirectory = NO;
            if (![files fileExistsAtPath:from isDirectory:&isDirectory] || isDirectory) continue;
            if ([files moveItemAtPath:from toPath:[directory stringByAppendingPathComponent:name] error:nil]) moved++;
        }
    }
    if (moved) SGLog(@"dsp: %lu files moved into the %@ library", (unsigned long)moved, libraryName(kind));
}

NSString *SGDSPLibraryDirectory(SGDSPFileKind kind) {
    static os_unfair_lock lock = OS_UNFAIR_LOCK_INIT;
    NSURL *root = SGDataRoot(NSDocumentDirectory);
    if (!root) return nil;
    NSString *documents = root.URLByDeletingLastPathComponent.path;
    NSString *directory = [[root.path stringByAppendingPathComponent:@"Audio effects"] stringByAppendingPathComponent:libraryName(kind)];
    os_unfair_lock_lock(&lock);
    BOOL isDirectory = NO;
    if (![NSFileManager.defaultManager fileExistsAtPath:directory isDirectory:&isDirectory] || !isDirectory) {
        NSError *error = nil;
        if (![NSFileManager.defaultManager createDirectoryAtPath:directory withIntermediateDirectories:YES attributes:nil error:&error]) {
            SGLog(@"dsp: the %@ library could not be made: %@", libraryName(kind), SGErrorCode(error));
        } else {
            adoptEarlierLibrary(kind, documents, directory);
        }
    }
    os_unfair_lock_unlock(&lock);
    return directory;
}

NSArray<NSString *> *SGDSPLibraryFiles(SGDSPFileKind kind) {
    NSString *directory = SGDSPLibraryDirectory(kind);
    if (!directory) return @[];
    NSArray<NSString *> *extensions = SGDSPFileExtensions(kind);
    NSMutableArray<NSString *> *names = [NSMutableArray array];
    for (NSString *name in [NSFileManager.defaultManager contentsOfDirectoryAtPath:directory error:nil]) {
        if ([name hasPrefix:@"."] || ![extensions containsObject:name.pathExtension.lowercaseString]) continue;
        BOOL isDirectory = NO;
        if ([NSFileManager.defaultManager fileExistsAtPath:[directory stringByAppendingPathComponent:name] isDirectory:&isDirectory] && !isDirectory) {
            [names addObject:name];
        }
    }
    return [names sortedArrayUsingSelector:@selector(localizedStandardCompare:)];
}

static NSError *fileError(NSString *message) {
    return [NSError errorWithDomain:SGDSPFileErrorDomain code:1 userInfo:@{NSLocalizedDescriptionKey: message}];
}

// Shared by import and re-opening a library entry: validate and read the same
// descriptor. A file growing after fstat must not lift the allocation limit.
NSMutableData *SGDSPReadTextFile(NSURL *url, NSError **error) {
    const NSUInteger limit = 1 << 20;
    int fd = url.isFileURL ? open(url.fileSystemRepresentation, O_RDONLY | O_NONBLOCK | O_NOFOLLOW | O_CLOEXEC) : -1;
    struct stat st;
    NSMutableData *data = nil;
    if (fd >= 0 && fstat(fd, &st) == 0 && S_ISREG(st.st_mode) && st.st_size >= 0 && st.st_size <= limit) {
        data = [NSMutableData dataWithCapacity:(NSUInteger)st.st_size];
        char bytes[16384];
        for (;;) {
            ssize_t n = read(fd, bytes, MIN(sizeof bytes, limit + 1 - data.length));
            if (n < 0 && errno == EINTR) continue;
            if (n < 0 || data.length + (NSUInteger)n > limit) data = nil;
            if (!data || !n) break;
            [data appendBytes:bytes length:(NSUInteger)n];
        }
    }
    if (fd >= 0) close(fd);
    if (!data && error) *error = fileError(@"Choose a regular text file of at most 1 MiB.");
    return data;
}

// Whether the bytes look like a file of the kind, before it goes into the library: a WAV (RIFF, RF64) or
// FLAC stream, a DDC file's two rates, a Liveprog script's @sample section.
static BOOL looksLike(SGDSPFileKind kind, NSData *data) {
    if (kind == SGDSPFileImpulseResponse) {
        if (data.length < 12) return NO;
        const char *bytes = data.bytes;
        return !memcmp(bytes, "RIFF", 4) || !memcmp(bytes, "RF64", 4) || !memcmp(bytes, "fLaC", 4);
    }
    NSString *text = [[NSString alloc] initWithData:data encoding:NSUTF8StringEncoding]
                     ?: [[NSString alloc] initWithData:data encoding:NSISOLatin1StringEncoding];
    if (kind == SGDSPFileDDC) {
        SGDSPDDCTables tables;
        return text.length && !SGDSPReadDDCTables(text.UTF8String, &tables);
    }
    return [text containsString:@"@sample"];
}

NSString *SGDSPImportFile(SGDSPFileKind kind, NSURL *url, NSError **error) {
    NSString *name = url.lastPathComponent;
    NSArray<NSString *> *extensions = SGDSPFileExtensions(kind);
    NSString *invalid = [NSString stringWithFormat:kind == SGDSPFileImpulseResponse
        ? SGL(@"settings.audioeffects.library.error.impulse", @"%@ is not an impulse response")
        : kind == SGDSPFileDDC ? SGL(@"settings.audioeffects.library.error.ddc", @"%@ is not a DDC file")
        : SGL(@"settings.audioeffects.library.error.liveprog", @"%@ is not a Liveprog script"),
        name ?: SGL(@"settings.audioeffects.library.error.file", @"The file")];
    if (!SGIsFileName(name) || [name hasPrefix:@"."] || ![extensions containsObject:name.pathExtension.lowercaseString]) {
        if (error) *error = fileError([NSString stringWithFormat:@"%@. %@", invalid,
                                       [NSString stringWithFormat:SGL(@"settings.audioeffects.library.invalidfile.message", @"Pick a %@ file."), [@"." stringByAppendingString:[extensions componentsJoinedByString:@", ."]]]]);
        return nil;
    }
    BOOL scoped = [url startAccessingSecurityScopedResource];
    NSError *readError = nil;
    NSData *data = kind == SGDSPFileImpulseResponse
        ? [NSData dataWithContentsOfURL:url options:NSDataReadingMappedIfSafe error:&readError]
        : SGDSPReadTextFile(url, &readError);
    if (scoped) [url stopAccessingSecurityScopedResource];
    if (!data) {
        if (error) *error = fileError([NSString stringWithFormat:SGL(@"settings.audioeffects.library.error.read", @"%@ could not be read. Download it to this iPhone, then pick it again."), name]);
        return nil;
    }
    if (!looksLike(kind, data)) {
        if (error) *error = fileError([NSString stringWithFormat:@"%@. %@", invalid, SGL(@"settings.audioeffects.library.error.pick_another", @"Pick another file.")]);
        return nil;
    }
    NSString *path = [SGDSPLibraryDirectory(kind) stringByAppendingPathComponent:name];
    NSError *writeError = nil;
    if (!path) {
        if (error) *error = fileError(@"The audio effects library is unavailable.");
        return nil;
    }
    if (![data writeToFile:path options:NSDataWritingAtomic error:&writeError]) {
        SGLog(@"dsp: a file not written to the %@ library: %@", libraryName(kind), SGErrorCode(writeError));
        if (error) *error = fileError([NSString stringWithFormat:SGL(@"settings.audioeffects.library.error.save", @"%@ could not be saved. Free some space on this device and try again."), name]);
        return nil;
    }
    SGLog(@"dsp: a file added to the %@ library (%lu bytes)", libraryName(kind), (unsigned long)data.length);
    return name;
}

BOOL SGDSPDeleteFile(SGDSPFileKind kind, NSString *name) {
    if (!SGIsFileName(name) || [name hasPrefix:@"."]) return NO;
    NSString *path = [SGDSPLibraryDirectory(kind) stringByAppendingPathComponent:name];
    NSError *error = nil;
    if (![NSFileManager.defaultManager removeItemAtPath:path error:&error]) {
        SGLog(@"dsp: a file could not be deleted: %@", SGErrorCode(error));
        return NO;
    }
    SGLog(@"dsp: a file deleted from the %@ library", libraryName(kind));
    // The effect using it lets it go (and says the file is gone).
    if ([SGDSPString(SGDSPFileKey(kind)) isEqualToString:name]) SGDSPApply(SGDSPEffectOf(SGDSPFileKey(kind)));
    return YES;
}
