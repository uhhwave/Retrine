#import <UIKit/UIKit.h>

#define SGKeyArtistFollowHeart @"spotifyglass.artistFollowHeart"

static inline NSString *SGArtistFollowSymbol(BOOL heart, BOOL following) {
    return heart ? (following ? @"heart.fill" : @"heart") : (following ? @"star.fill" : @"star");
}

// The first call subscribes for the lifetime of the owner. Returns NO until the collection
// answers; changed runs on the main thread for the first answer and each change.
BOOL SGArtistFollowing(UIView *owner, NSString *identity, BOOL *following, dispatch_block_t changed);
