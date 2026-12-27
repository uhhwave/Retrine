#import <UIKit/UIKit.h>

@class SGModPage, SGModSection;
NSArray<NSString *> *SGRPlayerPrimaryBackgroundNames(void);
NSArray<SGModSection *> *SGRPlayerSheetSections(SGModPage *(^host)(void));
NSArray<SGModSection *> *SGRPlayerCustomizeSectionsForTab(NSInteger tab, SGModPage *(^host)(void));
dispatch_block_t SGRPlayerBackgroundPresentation(UIView *anchor, BOOL (^isCurrent)(UIView *));
