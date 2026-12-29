#import <UIKit/UIKit.h>
#import "Home.h"

// Persistence & catalog (main thread).
NSArray<NSDictionary<NSString *, NSString *> *> *SGRHomeCustomShortcuts(void);
void SGRHomeSaveCustomShortcuts(NSArray<NSDictionary<NSString *, NSString *> *> *shortcuts);
BOOL SGRHomeAddCustomShortcut(NSDictionary<NSString *, NSString *> *shortcut);
void SGRHomeRemoveCustomShortcutWithID(NSString *identifier);
NSInteger SGRHomeStoredShortcutRows(void);
void SGRHomeSetShortcutRows(NSInteger rows);
BOOL SGRHomeRadioShortcutAvailable(void);
NSArray<NSDictionary<NSString *, NSString *> *> *SGRHomeBuiltInShortcutCatalog(void);
NSString *SGRHomeShortcutDisplaySubtitle(NSDictionary<NSString *, NSString *> *shortcut);

// Execution & Home strip UI (main thread).
BOOL SGRHomeExecuteShortcut(NSDictionary<NSString *, NSString *> *shortcut, UIView *sourceView);

// Runtime bridge for Home files compiled in standalone harnesses without HomeShortcuts.m.
@interface SGRHomeShortcuts : NSObject
+ (UIView *)stripUpdating:(UIView *)strip width:(CGFloat)width;
@end

#define SGRHomeStripHeightChanged @"SGRHomeStripHeightChanged"
