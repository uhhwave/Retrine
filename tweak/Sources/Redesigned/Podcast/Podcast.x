#import "Core/SGCore.h"
#import "Redesigned/Kit/SGRPass.h"
#import "Podcast.h"

%ctor {
    if (!SGRedesignedUI()) return;
    if (!SGEnabled(SGRKeyPodcast)) return;
    SGRPodcastPresent = SGRPresentPodcastSheet;
    SGRPassView(NSClassFromString(@"_TtC28CreativeWorkPlatform_PageKit24CreativeWorkTemplateView"),
                ^(UIView *page) { SGRPodcastLayoutPage(page); });
    Class cell = NSClassFromString(@"_TtC12Element_List18CollectionViewCell");
    if ([cell isSubclassOfClass:UICollectionViewCell.class])
        SGRPassView(cell, ^(UIView *view) { SGRPodcastStyleCell((UICollectionViewCell *)view); });
}
