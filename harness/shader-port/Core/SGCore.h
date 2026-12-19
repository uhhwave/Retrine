// Portions adapted from SpyGdev/Clover, commit 3c1fc529d5a4b653ba562360229e7c3407057da1 (GPL-3.0).
#define SGLog NSLog
#define SGFlag(k,f) f
#define SGL(key,english) english
#define SGPrefsChanged()
static inline NSBundle *SGResourceBundle(void) { return nil; }
#import "../../harness-fail.h"
#define CHECK HARNESS_CHECK
