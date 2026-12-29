// Home declutter: sections of Home collapsed and the filter pills hidden, one switch each on the Home &
// Library page. A section is an Element_List cell; a hidden one reports zero height when the list sizes
// it, so the list closes up around it.
//
// Trees (trees/home*.txt): every section is a CollectionViewCell whose content view names the page
// (Home_EvoPageImpl) and whose subtree names the section.
#import "Core/SGCore.h"
#import "Home.h"
#import "Native/Declutter/Declutter.h"
#import "Native/Appearance/NativePreferences.h"

static const SGNativeMarkerRule sections[] = {
    {@"Home_AnchorsAndShortcutsKit", SGHideHomeShortcuts},
    {@"Discovery_PromoElement", SGHideHomePromo},
    {@"Discovery_PreviewElement", SGHideHomePreviews},
    {@"Discovery_DJElement", SGHideHomeDJ},
};

enum { kSections = sizeof(sections) / sizeof(sections[0]) };
static unsigned sectionMask;

static BOOL collapsed(UICollectionViewCell *cell) {
    NSString *key = SGNativeHiddenMarkerIn(cell, sections, kSections, sectionMask);
    if (!key) return NO;
    static dispatch_once_t once;
    dispatch_once(&once, ^{ SGLog(@"home: collapsed the first section, %@", key); });
    return YES;
}

%hook _TtC14Home_PillUIKit14PillScrollView
- (void)didMoveToWindow {
    %orig;
    if (SGHidden(SGHideHomePills)) ((UIView *)self).hidden = YES;
}
%end

%ctor {
    if (!SGNativeUI()) return;
    SGObserveNativePreferences(^{
        sectionMask = SGNativeMarkerMask(sections, kSections);
        SGNativeHomeFilter = sectionMask ? collapsed : NULL;
    });
    %init;
    SGRequireClasses(@[
        @"_TtC14Home_PillUIKit14PillScrollView",
    ]);
}
