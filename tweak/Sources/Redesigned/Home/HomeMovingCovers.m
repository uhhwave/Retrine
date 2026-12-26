#import "Core/SGCore.h"
#import "Redesigned/Kit/SGRRestingCovers.h"
#import "Redesigned/Kit/SGRRestyle.h"
#import "Home.h"

@interface SGRHomeCardAlbum : NSObject
+ (NSArray<NSString *> *)albumIn:(UIView *)element;
@end

static UIImageView *pictureOf(UIView *card) {
    static char key;
    UIImageView *large = SGRHomeLargeCardCover(card);
    if (large) return large;
    for (UIView *sub in SGRFindByIdentifier(card, @"Encore.ImageView", &key).subviews)
        if ([sub isKindOfClass:UIImageView.class]) return (UIImageView *)sub;
    return nil;
}

static NSString *artistOf(UIView *card, NSString *title) {
    __block NSString *last = nil;
    __block BOOL skippedTitle = NO;
    SGForEachView(card, ^(UIView *v) {
        if (![v isKindOfClass:UILabel.class] || ![v.superview.accessibilityIdentifier isEqualToString:@"Encore.Label"]) return;
        NSString *text = ((UILabel *)v).text;
        if (!skippedTitle && [text isEqual:title]) skippedTitle = YES;
        else if (text.length) last = text;
    });
    return [last componentsSeparatedByString:@" • "].lastObject;
}

static SGRRestingCover *albumOn(UIView *card) {
    if (![card.accessibilityIdentifier isEqual:@"Components.UI.HomeCard"]) return nil;
    UIView *element = nil;
    BOOL home = NO;
    for (UIView *v = card; v && !home; v = v.superview) {
        if (!element && SGClassNamed(v.class, @"SimpleCard")) element = v;
        home = [v.nextResponder isKindOfClass:UIViewController.class] && SGClassNamed(v.nextResponder.class, @"FunkisViewController");
    }
    NSArray<NSString *> *album = home && element ? [SGRHomeCardAlbum albumIn:element] : nil;
    if (!album) return nil;
    SGRRestingCover *cover = [SGRRestingCover new];
    cover.link = album[0];
    cover.title = album[1];
    cover.artist = artistOf(card, album[1]);
    return cover;
}

void SGRHomeNoteMovingCard(UIView *card, BOOL entered) {
    SGRRestingCoverNote(card, entered, ^(UIView *view) { return pictureOf(view); }, ^(UIView *view) { return albumOn(view); });
}
