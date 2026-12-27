#import <UIKit/UIKit.h>
#import "Home.h"

// Persistence, unified visibility sync, and reset (main thread).
NSArray<NSString *> *SGRHomeStoredSectionOrder(void);
void SGRHomeSaveSectionOrder(NSArray<NSString *> *order);
BOOL SGRHomeSectionIsShown(NSString *sectionID);
void SGRHomeSetSectionShown(NSString *sectionID, BOOL shown);
void SGRHomeResetSections(void);
NSArray<NSString *> *SGRHomeEditorSectionIDs(void);

// Presentation (main thread).
void SGRHomePresentEditorFromView(UIView *sourceView);
void SGRHomePresentEditorFromController(UIViewController *owner);

// Runtime bridge for Home files compiled in standalone harnesses without HomeEditor.m.
@interface SGRHomeEditor : NSObject
+ (void)presentFromView:(UIView *)sourceView;
+ (void)presentFromController:(UIViewController *)owner;
+ (NSArray<NSNumber *> *)orderedSectionIndicesForIdentities:(NSArray *)identities savedOrder:(NSArray<NSString *> *)savedOrder;
+ (NSUInteger)customShortcutsSlotIndexForIdentities:(NSArray *)identities savedOrder:(NSArray<NSString *> *)savedOrder;
+ (NSArray<NSString *> *)storedSectionOrder;
@end
