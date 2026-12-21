#import <objc/runtime.h>
#import "Shared/SpotifyMetadata/SGSpotifyCounts.h"
#import "Shared/SpotifyMetadata/SGStreamNumber.h"

@interface SGStreamBinding : NSObject
@property (nonatomic, weak) UIView *row;
@property (nonatomic, copy) NSString *uri, *number;
@end
@implementation SGStreamBinding @end

static char bindingKey;

static void unbind(UIView *cell) {
    SGStreamBinding *binding = objc_getAssociatedObject(cell, &bindingKey);
    if (!binding) return;
    SGShowStreams(binding.row, nil);
    objc_setAssociatedObject(cell, &bindingKey, nil, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
}

static void bindTrack(UIView *cell, UIView *row, NSString *uri, SGSpotifyTrackCounts *store) {
    SGStreamBinding *binding = objc_getAssociatedObject(cell, &bindingKey);
    if (row && binding.row == row && [binding.uri isEqual:uri]) {
        if (binding.number) SGShowStreams(row, binding.number);
        return;
    }
    unbind(cell);
    if (!cell.window || !row || !SGSpotifyValidURI(uri, @"track")) return;
    binding = [SGStreamBinding new];
    binding.row = row;
    binding.uri = uri;
    objc_setAssociatedObject(cell, &bindingKey, binding, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    __weak UIView *weakCell = cell;
    [store loadTrack:uri current:^BOOL {
        UIView *live = weakCell;
        return live.window && objc_getAssociatedObject(live, &bindingKey) == binding &&
            [binding.row isDescendantOfView:live];
    } completion:^(NSNumber *count) {
        binding.number = SGStreamNumber(count);
        if (binding.number) SGShowStreams(binding.row, binding.number);
    }];
}
