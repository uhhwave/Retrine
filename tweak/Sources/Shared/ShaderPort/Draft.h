// Portions adapted from SpyGdev/Clover, commit 3c1fc529d5a4b653ba562360229e7c3407057da1 (GPL-3.0).
#import <Foundation/Foundation.h>

// Returns a self-contained Workshop package; never extracts paths from the archive.
NSData *CloverDraftPackage(NSData *zip, NSString **problem);

typedef NSData *(^CloverZipRead)(void);
BOOL CloverZipEntries(NSData *zip, void (^visit)(NSString *name, NSUInteger size, CloverZipRead read));
static const NSUInteger CloverShaderBytes = 8 << 20;
