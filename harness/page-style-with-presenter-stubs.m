// Compile the real styling/font owner while callers keep their harness-owned
// presentation transport. These private copies are not used by those callers.
#define SGTopController SGPageStyleTopController
#define SGPresentPopover SGPageStylePresentPopover
#import "../tweak/Sources/Settings/SGPageStyle.m"
#import "shared/settings-bars.m"
