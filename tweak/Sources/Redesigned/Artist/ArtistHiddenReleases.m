#import "Core/SGCore.h"
#import "Settings/SGPageStyle.h"
#import "ArtistHiddenReleases.h"

NSNotificationName const SGRArtistHiddenReleasesDidChange = @"SGRArtistHiddenReleasesDidChange";

NSDictionary<NSString *, NSArray<NSString *> *> *SGRFollowingHiddenReleases(void) {
    return [NSUserDefaults.standardUserDefaults dictionaryForKey:SGRKeyFollowingHiddenReleases] ?: @{};
}

void SGRFollowingSetReleaseHidden(NSString *album, NSString *title, NSString *artist, BOOL hidden) {
    if (!SGSpotifyValidURI(album, @"album")) return;
    NSMutableDictionary *items = SGRFollowingHiddenReleases().mutableCopy;
    if ((items[album] != nil) == hidden) return;
    items[album] = hidden ? @[title ?: @"", artist ?: @""] : nil;
    NSUserDefaults *defaults = NSUserDefaults.standardUserDefaults;
    if (items.count) [defaults setObject:items forKey:SGRKeyFollowingHiddenReleases];
    else [defaults removeObjectForKey:SGRKeyFollowingHiddenReleases];
    [NSNotificationCenter.defaultCenter postNotificationName:SGRFollowingHiddenReleasesDidChange object:nil];
}

// Only the setter below and a validated import (App/About/Backup.m) write the key, so its shape is taken as given:
// list cells read it on every layout pass.
NSDictionary<NSString *, NSDictionary<NSString *, NSArray<NSString *> *> *> *SGRArtistHiddenReleases(void) {
    return [NSUserDefaults.standardUserDefaults dictionaryForKey:SGRKeyArtistHiddenReleases] ?: @{};
}

BOOL SGRArtistReleaseHidden(NSString *artistURI, NSString *albumURI) {
    return artistURI && albumURI && SGRArtistHiddenReleases()[artistURI][albumURI] != nil;
}

void SGRArtistSetReleaseHidden(NSString *artistURI, NSString *albumURI, NSString *title, NSString *artistName, BOOL hidden) {
    if (albumURI) SGRArtistSetReleasesHidden(artistURI, @{albumURI:title ?: @""}, artistName, hidden);
}

void SGRArtistSetReleasesHidden(NSString *artistURI, NSDictionary<NSString *, NSString *> *titles, NSString *artistName, BOOL hidden) {
    if (!SGSpotifyValidURI(artistURI, @"artist")) return;
    if (!NSThread.isMainThread) {
        NSDictionary *snapshot = [titles copy];
        dispatch_async(dispatch_get_main_queue(), ^{ SGRArtistSetReleasesHidden(artistURI, snapshot, artistName, hidden); });
        return;
    }
    NSMutableDictionary *all = [SGRArtistHiddenReleases() mutableCopy];
    NSMutableDictionary *releases = [all[artistURI] mutableCopy] ?: [NSMutableDictionary dictionary];
    for (NSString *album in titles) {
        if (!SGSpotifyValidURI(album, @"album")) continue;
        if (hidden) releases[album] = @[titles[album], artistName ?: @""];
        else [releases removeObjectForKey:album];
    }
    if ([releases isEqual:all[artistURI] ?: @{}]) return;
    all[artistURI] = releases.count ? releases : nil;
    NSUserDefaults *defaults = NSUserDefaults.standardUserDefaults;
    if (all.count) [defaults setObject:all forKey:SGRKeyArtistHiddenReleases];
    else [defaults removeObjectForKey:SGRKeyArtistHiddenReleases];
    [NSNotificationCenter.defaultCenter postNotificationName:SGRArtistHiddenReleasesDidChange object:nil];
}

@interface SGRReleaseHold : NSObject <UIGestureRecognizerDelegate>
@property (nonatomic, copy) SGRHeldRelease held;
@property (nonatomic, copy) void (^selectRelease)(NSString *);
@property (nonatomic, copy) void (^editRelease)(NSString *, NSString *);
@end

@implementation SGRReleaseHold
- (BOOL)gestureRecognizer:(UIGestureRecognizer *)hold shouldReceiveTouch:(UITouch *)touch {
    NSString *artist;
    return self.held((UICollectionViewCell *)hold.view, &artist, NULL, NULL) != nil;
}

- (BOOL)gestureRecognizer:(UIGestureRecognizer *)hold shouldBeRequiredToFailByGestureRecognizer:(UIGestureRecognizer *)other {
    NSString *artist;
    return [other isKindOfClass:UILongPressGestureRecognizer.class] && [other.view isDescendantOfView:hold.view] &&
           self.held((UICollectionViewCell *)hold.view, &artist, NULL, NULL);
}

- (void)held:(UILongPressGestureRecognizer *)hold {
    if (hold.state != UIGestureRecognizerStateBegan) return;
    UICollectionViewCell *cell = (UICollectionViewCell *)hold.view;
    NSString *artist, *title, *name;
    NSString *album = self.held(cell, &artist, &title, &name);
    UIViewController *top = SGTopController();
    if (!album || !top) return;
    if (self.editRelease && !SGSpotifyValidURI(album, @"album")) {
        self.editRelease(artist, album);
        return;
    }
    UIAlertController *sheet = [UIAlertController alertControllerWithTitle:title
        message:SGL(@"settings.artist.hidden_releases.hide.message", @"Only on this artist’s page and its Show all list. Bring it back in Screens › Artists › Hidden releases.")
        preferredStyle:UIAlertControllerStyleActionSheet];
    [sheet addAction:[UIAlertAction actionWithTitle:SGL(@"settings.artist.hidden_releases.hide.action", @"Hide release")
                                              style:UIAlertActionStyleDestructive handler:^(UIAlertAction *action) {
        SGRArtistSetReleaseHidden(artist, album, title, name, YES);
    }]];
    if (self.editRelease) {
        [sheet addAction:[UIAlertAction actionWithTitle:SGL(@"settings.artist.disc.edit", @"Edit release")
                                                  style:UIAlertActionStyleDefault handler:^(UIAlertAction *action) {
            self.editRelease(artist, album);
        }]];
    }
    if (self.selectRelease) {
        [sheet addAction:[UIAlertAction actionWithTitle:SGL(@"settings.pixie.library.select", @"Select")
                                                  style:UIAlertActionStyleDefault handler:^(UIAlertAction *action) {
            self.selectRelease(album);
        }]];
    }
    [sheet addAction:[UIAlertAction actionWithTitle:SGL(@"common.cancel", @"Cancel") style:UIAlertActionStyleCancel handler:nil]];
    sheet.popoverPresentationController.sourceView = cell;
    sheet.popoverPresentationController.sourceRect = cell.bounds;
    SGPresentDark(sheet);
    [top presentViewController:sheet animated:YES completion:nil];
}
@end

void SGRArtistAddReleaseHold(UICollectionViewCell *cell, SGRHeldRelease held, void (^selectRelease)(NSString *),
                             void (^editRelease)(NSString *, NSString *)) {
    SGRReleaseHold *handler = [SGRReleaseHold new];
    handler.held = held;
    handler.selectRelease = selectRelease;
    handler.editRelease = editRelease;
    UILongPressGestureRecognizer *hold = [[UILongPressGestureRecognizer alloc] initWithTarget:handler action:@selector(held:)];
    hold.delegate = handler;
    hold.delaysTouchesEnded = NO;
    [cell addGestureRecognizer:hold];
    // The recognizer keeps its target weakly.
    static char handlerKey;
    objc_setAssociatedObject(hold, &handlerKey, handler, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
}
