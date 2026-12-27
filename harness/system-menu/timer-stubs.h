#import "Shared/Player/PodcastChapters.h"
#import "Shared/Player/PlayerState.h"
#import "Shared/Player/SleepTimer.h"
#import "Shared/SpotifyMetadata/SGSpotifyMetadata.h"
#import "song-reply.h"

static SGSpotifyMetadataReply chapterReply;
static dispatch_block_t giveSong;
static SGSleepTimerMode timerMode;

id SGPlayer(void) { return nil; }
id SGKaraokePlayer(void) { return nil; }
void SGAddPlayerStateObserver(id<SGPlayerStateObserver> observer) {}
UIColor *SGGreen(void) { return UIColor.systemGreenColor; }
SGSleepTimerMode SGSleepTimerCurrentMode(void) { return timerMode; }
void SGSetSleepTimer(SGSleepTimerMode mode, NSTimeInterval seconds) { timerMode = mode; }
void SGSleepTimerNoteNativeCleared(void) {}

dispatch_block_t SGSpotifyMetadataRequest(NSString *path, NSData *body, SGSpotifyMetadataReply done) {
    NSArray *entity = SGPBParse(SGPBFirst(SGPBParse(body), 2).payload);
    NSString *uri = SGPBText(SGPBFirst(entity, 1));
    if ([uri hasPrefix:@"spotify:track:"]) {
        giveSong = ^{ done(songReply(uri, [uri isEqual:SGPlayerState().track.URI] ? @"Leader" : @"A"), 200, nil); };
        return ^{ giveSong = nil; };
    }
    check([path isEqual:SGSpotifyExtendedMetadataPath] && [SGPBText(SGPBFirst(entity, 1)) isEqual:SGPlayerState().track.URI],
          @"sheet requested chapters for the playing episode");
    chapterReply = [done copy];
    return ^{ chapterReply = nil; };
}

static void deliverChapters(NSString *uri, BOOL found) {
    SGSpotifyMetadataReply reply = chapterReply;
    chapterReply = nil;
    if (!found) {
        reply(nil, 0, [NSError errorWithDomain:NSURLErrorDomain code:NSURLErrorNotConnectedToInternet userInfo:nil]);
        return;
    }
    NSData *episode = SGPBSerialize(@[SGPBString(64, @"00:00 Intro\n03:00 Interview\n12:00 Outro")]);
    NSData *any = SGPBSerialize(@[SGPBString(1, @"spotify.metadata.Episode"), SGPBBytes(2, episode)]);
    NSData *data = SGPBSerialize(@[SGPBString(2, uri), SGPBBytes(3, any)]);
    NSData *extension = SGPBSerialize(@[SGPBVarint(2, 12), SGPBBytes(3, data)]);
    reply(SGPBSerialize(@[SGPBBytes(2, extension)]), 200, nil);
}

@interface _TtC30PlaybackControl_SleepTimerImpl21OptionsViewController : UIViewController <UICollectionViewDataSource>
@property (nonatomic, strong) UICollectionView *options;
@property (nonatomic, copy) NSString *picked;
@end

@implementation _TtC30PlaybackControl_SleepTimerImpl21OptionsViewController
- (void)viewDidLoad {
    [super viewDidLoad];
    self.view.backgroundColor = UIColor.systemBackgroundColor;
    UICollectionViewFlowLayout *layout = [UICollectionViewFlowLayout new];
    layout.itemSize = CGSizeMake(280, 52);
    layout.minimumLineSpacing = 0;
    _options = [[UICollectionView alloc] initWithFrame:CGRectZero collectionViewLayout:layout];
    _options.translatesAutoresizingMaskIntoConstraints = NO;
    _options.contentInsetAdjustmentBehavior = UIScrollViewContentInsetAdjustmentNever;
    [_options registerClass:UICollectionViewCell.class forCellWithReuseIdentifier:@"option"];
    _options.dataSource = self;
    [self.view addSubview:_options];
    [NSLayoutConstraint activateConstraints:@[
        [_options.widthAnchor constraintEqualToConstant:layout.itemSize.width],
        [_options.heightAnchor constraintEqualToConstant:2 * layout.itemSize.height],
        [_options.centerXAnchor constraintEqualToAnchor:self.view.centerXAnchor],
        [_options.topAnchor constraintEqualToAnchor:self.view.safeAreaLayoutGuide.topAnchor constant:24]
    ]];
}
- (NSInteger)collectionView:(UICollectionView *)collection numberOfItemsInSection:(NSInteger)section { return 2; }
- (UICollectionViewCell *)collectionView:(UICollectionView *)collection cellForItemAtIndexPath:(NSIndexPath *)path {
    UICollectionViewCell *cell = [collection dequeueReusableCellWithReuseIdentifier:@"option" forIndexPath:path];
    UIButton *button = (id)cell.contentView.subviews.firstObject;
    if (!button) {
        button = [UIButton buttonWithType:UIButtonTypeSystem];
        button.frame = cell.contentView.bounds;
        button.autoresizingMask = UIViewAutoresizingFlexibleWidth | UIViewAutoresizingFlexibleHeight;
        button.contentHorizontalAlignment = UIControlContentHorizontalAlignmentLeading;
        [button addTarget:self action:@selector(selectOption:) forControlEvents:UIControlEventTouchUpInside];
        [cell.contentView addSubview:button];
    }
    [button setTitle:path.item ? @"End of Episode" : @"5 Minutes" forState:UIControlStateNormal];
    return cell;
}
- (void)selectOption:(UIButton *)button { self.picked = button.currentTitle; }
@end

static UIButton *timerButton(UIView *root, NSString *title) {
    return (id)SGFirstView(root, ^BOOL(UIView *view) {
        if (![view isKindOfClass:UIButton.class] || view.hidden || !view.window) return NO;
        UIButton *button = (UIButton *)view;
        return [button.currentTitle isEqual:title] || [button.configuration.attributedTitle.string isEqual:title];
    });
}
