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
UIView *SGRHomeCustomShortcutsStrip(void);
CGFloat SGRHomeCustomShortcutsStripHeight(CGFloat width);
void SGRHomeRefreshCustomShortcutsStrip(UIView *strip);

// Runtime bridge for Home files compiled in standalone harnesses without HomeShortcuts.m.
@interface SGRHomeShortcuts : NSObject
+ (BOOL)shouldShowStrip;
+ (UIView *)makeStrip;
+ (CGFloat)stripHeightForWidth:(CGFloat)width;
+ (void)refreshStrip:(UIView *)strip;
@end
