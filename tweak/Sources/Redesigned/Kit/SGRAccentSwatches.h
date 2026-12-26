// The redesign's accent color as a row of color circles on the Appearance page: the presets, a few more
// colors that read on black, and a rainbow circle that opens the color picker.
#import "Settings/SGModPage.h"

SGModRow *SGRAccentRow(void);
enum { SGRGlassColorNone = -1, SGRGlassColorAccent = -2 };
SGModRow *SGRGlassColorRow(NSString *title, NSString *key, NSString *accentKey, NSString *asideKey, dispatch_block_t changed);
