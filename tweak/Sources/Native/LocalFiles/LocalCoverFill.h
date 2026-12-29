// Native cover ownership: metadata may upgrade our provisional system artwork, but never Spotify's.
// Kept here so the resolver harness exercises the same image-view publication as the native hooks.
#import <objc/runtime.h>
#import "Shared/LocalFiles/LocalFiles.h"
#import "Shared/Player/PlayerState.h"

static char imageKey, trackKey, metadataKey;

static inline void SGLocalCoverClear(UIImageView *view) {
    UIImage *fallback = objc_getAssociatedObject(view, &imageKey);
    if (!fallback) return;
    if (view.image == fallback) view.image = nil;
    objc_setAssociatedObject(view, &imageKey, nil, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    objc_setAssociatedObject(view, &trackKey, nil, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    objc_setAssociatedObject(view, &metadataKey, nil, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
}

static inline void SGLocalCoverFill(UIImageView *view) {
    if (!view) return;
    BOOL ours = view.image && view.image == objc_getAssociatedObject(view, &imageKey);
    if (view.image && !ours) {
        SGLocalCoverClear(view);
        return;
    }
    SPTPlayerTrack *track = SGPlayerState().track;
    NSString *uri = SGURIString(track.URI);
    BOOL sameTrack = ours && [uri isEqualToString:objc_getAssociatedObject(view, &trackKey)];
    if (sameTrack && [objc_getAssociatedObject(view, &metadataKey) boolValue]) return;
    BOOL isMetadata = NO;
    UIImage *cover = SGLocalFileFallbackCover(track, &isMetadata);
    if (!cover) {
        if (!sameTrack) SGLocalCoverClear(view);
        return;
    }
    view.image = cover;
    objc_setAssociatedObject(view, &imageKey, cover, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    objc_setAssociatedObject(view, &trackKey, uri, OBJC_ASSOCIATION_COPY_NONATOMIC);
    objc_setAssociatedObject(view, &metadataKey, @(isMetadata), OBJC_ASSOCIATION_RETAIN_NONATOMIC);
}
