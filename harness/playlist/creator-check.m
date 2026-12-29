// The creator line of the playlist header (creatorIn in Redesigned/Playlist/PlaylistHeader.x): the name beside
// the facepile, whose own initial is a label of its own. This file includes the generated header source to reach
// the static function. Exits nonzero on the first failed check.
#import <UIKit/UIKit.h>
#import "../harness-wait.h"
#include "gen/PlaylistHeader.m"

@interface SGRCreatorFacepileView : UIView @end
@implementation SGRCreatorFacepileView @end

@interface _TtC35ListUXPlatform_FreeTierPlaylistImpl17FTPViewController : UIViewController @end
@implementation _TtC35ListUXPlatform_FreeTierPlaylistImpl17FTPViewController @end

@interface _TtC28EncoreConsumerMobile_BaseKit26HeaderFullbleedCentralView : UIView @end
@implementation _TtC28EncoreConsumerMobile_BaseKit26HeaderFullbleedCentralView @end

static UILabel *label(NSString *text, UIView *parent) {
    UILabel *l = [UILabel new];
    l.text = text;
    [parent addSubview:l];
    return l;
}

// block > row > [facepile > initial, name]; the title label sits above the row, outside it.
static NSString *creatorWith(NSString *initial, NSString *name) {
    UIView *block = [UIView new], *row = [UIView new], *face = [SGRCreatorFacepileView new];
    [block addSubview:row];
    label(@"Title of the playlist", block);
    [row addSubview:face];
    if (initial) label(initial, face);
    if (name) label(name, row);
    return creatorIn(block);
}

static void expect(NSString *what, NSString *got, NSString *want) {
    if (got != want && ![got isEqualToString:want]) HARNESS_FAIL(@"%@: the creator reads %@, expected %@", what, got ?: @"nil", want ?: @"nil");
    NSLog(@"[harness] %@: creator %@", what, got ?: @"nil");
}

__attribute__((constructor(101))) static void sgr_creatorDefaults(void) {
    [NSUserDefaults.standardUserDefaults setBool:YES forKey:@"spotifyglass.redesign"];
}

static UIImage *coverCopy(CGSize size) {
    UIGraphicsImageRendererFormat *format = [UIGraphicsImageRendererFormat defaultFormat];
    format.scale = 3;
    UIGraphicsImageRenderer *renderer = [[UIGraphicsImageRenderer alloc] initWithSize:size format:format];
    return [renderer imageWithActions:^(UIGraphicsImageRendererContext *context) {
        [UIColor.grayColor setFill];
        [context fillRect:(CGRect){CGPointZero, size}];
    }];
}

static NSString *const editURI = @"spotify:playlist:37i9dQZF1DXcBWIGoYBM5M";

static void checkCoverChanges(void) {
    SGRPlaylistHero *hero = [[SGRPlaylistHero alloc] initWithFrame:CGRectMake(0, 0, 390, 362)];
    hero.traitOverrides.displayScale = 3;
    UIView *plane = [[UIView alloc] initWithFrame:hero.bounds];
    [plane addSubview:hero];
    UIImageView *old = [[UIImageView alloc] initWithImage:coverCopy(CGSizeMake(260, 260))];
    UIImageView *current = [[UIImageView alloc] initWithImage:coverCopy(CGSizeMake(230, 230))];
    [hero followCover:old];
    [hero followCover:current];
    HARNESS_CHECK(hero.picture.image == current.image);
    old.image = coverCopy(old.bounds.size);
    HARNESS_CHECK(hero.picture.image == current.image);
    hero.playlistURI = editURI;
    [hero followCover:current];
    current.bounds = CGRectMake(0, 0, 182, 182);
    current.image = coverCopy(current.bounds.size);
    [hero followCover:current];
    HARNESS_CHECK(hero.picture.image == current.image);
    UIImage *drawn = coverCopy(CGSizeMake(200, 200));
    hero.drawn = YES;
    [hero placeDrawn];
    [hero takeImage:drawn];
    current.image = coverCopy(current.bounds.size);
    HARNESS_CHECK(hero.picture.image == drawn);
}

static void checkCollapsingCover(void) {
    SGRPlaylistHero *hero = [[SGRPlaylistHero alloc] initWithFrame:CGRectMake(0, 0, 390, 362)];
    CGRect rest = CGRectMake(0, 0, 238, 238);
    UIImageView *source = [[UIImageView alloc] initWithFrame:rest];
    [hero followCover:source];
    UIImage *original = coverCopy(rest.size);
    source.image = original;
    HARNESS_CHECK(hero.picture.image == original);
    UIViewController *page = [_TtC35ListUXPlatform_FreeTierPlaylistImpl17FTPViewController new];
    page.view = [[UIView alloc] initWithFrame:CGRectMake(0, 0, 390, 844)];
    [page.view addSubview:hero];
    [page viewDidLayoutSubviews];
    [hero followCover:source];
    HARNESS_AWAIT(SGRPlaylistResolvedColor(hero) != nil);
    source.bounds = CGRectMake(0, 0, 204, 204);
    source.image = coverCopy(source.bounds.size);
    HARNESS_CHECK(hero.picture.image == original);
    source.bounds = CGRectMake(0, 0, 198, 593.0 / 3);
    source.image = coverCopy(source.bounds.size);
    [hero followCover:source];
    HARNESS_CHECK(hero.picture.image == original);
    source.bounds = rest;
    UIImage *edited = coverCopy(rest.size);
    source.image = edited;
    HARNESS_CHECK(hero.picture.image == edited);
    page.view.frame = CGRectMake(0, 0, 844, 390);
    source.bounds = CGRectMake(0, 0, 182, 182);
    UIImage *resized = coverCopy(source.bounds.size);
    source.image = resized;
    HARNESS_CHECK(hero.picture.image == resized);
    // A Mix keeps its full-size source, including the printed title, for
    // the viewer. The bottom band stays out of the live title while pulling.
    hero.restHeight = 362;
    UIView *mix = [_TtC28EncoreConsumerMobile_BaseKit26HeaderFullbleedCentralView new];
    [hero bindContainer:mix requestedCard:NO playlistURI:nil];
    for (NSNumber *pull in @[@0, @56, @0]) {
        hero.frame = CGRectMake(0, 0, 390, hero.restHeight + pull.doubleValue);
        [hero layoutIfNeeded];
        HARNESS_CHECK(hero.picture.image == resized && hero.layer.mask &&
            CGRectGetMaxY(hero.layer.mask.frame) == CGRectGetMaxY(hero.bounds) - round(.22 * hero.restHeight));
    }
    [hero bindContainer:source requestedCard:NO playlistURI:nil];
    [hero layoutIfNeeded];
    HARNESS_CHECK(CGRectEqualToRect(hero.layer.mask.frame, hero.bounds));
}

#ifdef SGR_PLAYLIST_DETAIL
#import "../album/detail-style-check.h"
#import "../album/header-style-check.h"
static void checkShuffle(SGRHeaderInfo *info, BOOL rtl) {
    info.semanticContentAttribute = rtl ? UISemanticContentAttributeForceRightToLeft : UISemanticContentAttributeForceLeftToRight;
    UIButton *button = [UIButton new];
    button.accessibilityIdentifier = @"Components.UI.ShuffleButton";
    button.accessibilityLabel = @"트랙 셔플";
    UIImageView *live = [[UIImageView alloc] initWithImage:[UIImage systemImageNamed:@"shuffle"]];
    [button addSubview:live];
    UIView *dot = [[UIView alloc] initWithFrame:CGRectMake(22,38,4,4)];
    dot.backgroundColor = UIColor.greenColor;
    [button addSubview:dot];
    button.accessibilityValue = @"끔";
    dot.hidden = YES;
    [info showShuffle:button play:nil trailing:nil trailingFallback:nil playColor:nil];
    [info layoutIfNeeded];
    SGRMirrorButton *mirror = (id)SGFirstView(info, ^BOOL(UIView *v) {
        return [v isKindOfClass:SGRMirrorButton.class] && ((SGRMirrorButton *)v).source == button;
    });
    UIImageView *arrows = (id)SGFirstView(mirror, ^BOOL(UIView *v) {
        return [v isKindOfClass:UIImageView.class] && [((UIImageView *)v).image isEqual:[UIImage systemImageNamed:@"shuffle"]];
    });
    HARNESS_CHECK(arrows && [arrows.tintColor isEqual:SGRPrimary()]);
    mirror.onGlyphColor = UIColor.systemPinkColor;
    for (NSString *state in @[@"켬", @"스마트 셔플 켬", @"켬", @"스마트 셔플 켬", @"끔"]) {
        dot.hidden = [state isEqual:@"끔"];
        button.accessibilityValue = state;
        live.image = [UIImage systemImageNamed:dot.hidden ? @"shuffle" : @"shuffle.circle"];
        HARNESS_CHECK([mirror.accessibilityValue isEqual:state]);
        HARNESS_CHECK([arrows.tintColor isEqual:dot.hidden ? SGRPrimary() : UIColor.systemPinkColor]);
        UIImageView *star = (id)SGFirstView(mirror, ^BOOL(UIView *v) {
            return [v isKindOfClass:UIImageView.class] && !v.hidden &&
                [((UIImageView *)v).image isEqual:[UIImage systemImageNamed:@"sparkle"]];
        });
        HARNESS_CHECK((star != nil) == [state isEqual:@"스마트 셔플 켬"]);
        if (star) {
            CGRect mark = [star convertRect:star.bounds toView:mirror];
            HARNESS_CHECK(CGRectContainsRect(mirror.bounds, mark) && CGRectGetMaxX(mark) < 24 && CGRectGetMaxY(mark) < 24);
            HARNESS_CHECK([star.tintColor isEqual:UIColor.systemPinkColor]);
        }
    }
    button.accessibilityValue = nil;
    dot.hidden = NO;
    UIImage *regular = [UIImage systemImageNamed:@"shuffle"];
    UIImage *marked = [UIImage systemImageNamed:@"sparkles"];
    for (UIImage *source in @[regular, marked, regular]) {
        live.image = [source imageWithRenderingMode:UIImageRenderingModeAlwaysOriginal];
        HARNESS_CHECK([arrows.image isEqual:[source imageWithRenderingMode:UIImageRenderingModeAlwaysTemplate]]);
        HARNESS_CHECK([arrows.tintColor isEqual:UIColor.systemPinkColor]);
    }
    live.image = marked;
    button.accessibilityValue = @"스마트 셔플 켬";
    HARNESS_AWAIT([mirror.accessibilityValue isEqual:@"스마트 셔플 켬"]);
    HARNESS_CHECK(!arrows.subviews.firstObject.hidden && arrows.subviews.firstObject != nil);
    live.image = regular;
    dot.hidden = YES;
    button.accessibilityValue = @"끔";
    HARNESS_AWAIT([mirror.accessibilityValue isEqual:@"끔"]);
    HARNESS_CHECK(arrows.subviews.firstObject.hidden && [arrows.tintColor isEqual:SGRPrimary()]);
    NSLog(@"[harness] PASS %@ shuffle: picker/player glyph changes with unchanged dot and late values", rtl ? @"RTL" : @"LTR");
}
static void checkFindPills(void) {
    UIViewController *page = [_TtC35ListUXPlatform_FreeTierPlaylistImpl17FTPViewController new];
    UIView *root = [[UIView alloc] initWithFrame:CGRectMake(0,-72,390,303)];
    root.accessibilityIdentifier = @"PL.Header";
    [page.view addSubview:root];
    UIView *container = [[UIView alloc] initWithFrame:root.frame];
    container.accessibilityIdentifier = @"_headerContentContainer";
    [root addSubview:container];
    UIView *content = [[UIView alloc] initWithFrame:CGRectMake(0,72,390,231)];
    content.accessibilityIdentifier = @"_contentViewContainer";
    [container addSubview:content];
    UIScrollView *list = [[UIScrollView alloc] initWithFrame:CGRectMake(0,0,390,844)];
    list.contentInsetAdjustmentBehavior = UIScrollViewContentInsetAdjustmentNever;
    [page.view addSubview:list];
    list.contentInset = UIEdgeInsetsMake(303,0,0,0);
    HARNESS_CHECK(SGRPlaylistRestingOffset(list) == -231);
    root.frame = container.frame = CGRectMake(0,-127,390,572);
    content.frame = CGRectMake(0,127,390,445);
    list.contentInset = UIEdgeInsetsMake(572,0,0,0);
    HARNESS_CHECK(SGRPlaylistRestingOffset(list) == -445);
    root.traitOverrides.displayScale = 3;
    UIView *toolbar = [[UIView alloc] initWithFrame:CGRectMake(0,0,320,44)];
    toolbar.accessibilityIdentifier = @"Components.Header.UI.Toolbar.Content";
    [root addSubview:toolbar];
    UITextField *field = [[UITextField alloc] initWithFrame:CGRectMake(0,0,200,40)];
    field.accessibilityIdentifier = @"Components.Header.UI.Toolbar.SearchField";
    [toolbar addSubview:field];
    UIView *sortBox = [[UIView alloc] initWithFrame:CGRectMake(210,0,110,40)];
    sortBox.accessibilityIdentifier = @"Components.Header.UI.Toolbar.ButtonContainer";
    [toolbar addSubview:sortBox];
    UIControl *sort = [[UIControl alloc] initWithFrame:sortBox.bounds];
    sort.accessibilityIdentifier = @"Components.Header.UI.Toolbar.Button";
    [sortBox addSubview:sort];
    [field layoutIfNeeded];
    NSUInteger fieldChildren = field.subviews.count;
    NSArray *fieldGestures = field.gestureRecognizers ?: @[];
    BOOL legacy = [NSUserDefaults.standardUserDefaults boolForKey:@"harness.below26"];
    for (UIControl *button in @[field, sort]) {
        __block NSUInteger fired = 0;
        [button addAction:[UIAction actionWithHandler:^(UIAction *action) { fired++; }]
           forControlEvents:UIControlEventTouchUpInside];
        UIView *box = button == field ? field : sortBox;
        applyToolbar(root, nil);
        applyToolbar(root, nil);
        for (NSNumber *flat in @[@NO, @YES, @NO]) {
            setMaterial(flat.boolValue);
            HARNESS_CHECK(box.layer.cornerRadius == 20 && box.subviews.count == (button == sort ? 1 : fieldChildren) + !flat.boolValue);
            UIView *hit = [box hitTest:CGPointMake(20,20) withEvent:nil];
            HARNESS_CHECK(hit == button || (button == field && [hit isDescendantOfView:field]));
            HARNESS_CHECK([(field.gestureRecognizers ?: @[]) isEqual:fieldGestures]);
            if (flat.boolValue) {
                HARNESS_CHECK([box.backgroundColor isEqual:SGRFlatControlFill()] && !sort.gestureRecognizers.count);
            } else {
                UIView *host = button == field ? field.subviews.firstObject : sortBox;
                if (button == field) {
                    HARNESS_CHECK(!host.userInteractionEnabled && CGRectEqualToRect(host.frame, field.bounds));
                    HARNESS_CHECK(host.subviews.count == 1 && ![hit isDescendantOfView:host]);
                }
                UIView *glass = host.subviews.firstObject;
                HARNESS_CHECK(CGRectEqualToRect(glass.frame, box.bounds) && !glass.userInteractionEnabled);
                UIView *expectedOwner = button == field ? host : sort;
                if (legacy) {
                    HARNESS_CHECK([glass isKindOfClass:SGLegacyGlassView.class] && expectedOwner.gestureRecognizers.count == 1);
                    HARNESS_CHECK(!expectedOwner.gestureRecognizers.firstObject.cancelsTouchesInView);
                } else {
                    SEL owner = NSSelectorFromString(@"_flexInteractionGestureView");
                    HARNESS_CHECK([glass respondsToSelector:owner]);
                    HARNESS_CHECK(((UIView *(*)(id, SEL))objc_msgSend)(glass, owner) == expectedOwner);
                }
            }
            NSUInteger before = fired;
            [button sendActionsForControlEvents:UIControlEventTouchUpInside];
            HARNESS_CHECK(fired == before + 1);
        }
    }
    NSLog(@"[harness] PASS %@ Find and Sort glass touch owners, flat toggle and single actions", legacy ? @"Legacy" : @"native");
}

@interface MockHeaderForegroundView : UIView @end
@implementation MockHeaderForegroundView
- (UIView *)hitTest:(CGPoint)point withEvent:(UIEvent *)event {
    UIView *hit = [super hitTest:point withEvent:event];
    return hit == self ? nil : hit;
}
@end

static void checkDescriptionHit(SGRPlaylistHeaderInfo *info, UIView *button) {
    UIView *header = [[UIView alloc] initWithFrame:CGRectMake(0, 0, 390, 492.33)];
    [header addSubview:info];
    info.frame = CGRectMake(0, 440 - button.frame.origin.y, 390, info.bounds.size.height);
    UIView *foreground = [[MockHeaderForegroundView alloc] initWithFrame:header.bounds];
    [header addSubview:foreground];
    UIButton *navigation = [[UIButton alloc] initWithFrame:CGRectMake(326, 52, 48, 48)];
    [foreground addSubview:navigation];
    UIView *slot = [[UIView alloc] initWithFrame:CGRectMake(326, 444.33, 64, 48)];
    [foreground addSubview:slot];
    UIView *element = [[UIView alloc] initWithFrame:CGRectMake(0, 0, 48, 48)];
    [slot addSubview:element];
    UIView *host = [[UIView alloc] initWithFrame:element.bounds];
    [element addSubview:host];
    UIView *play = [[UIView alloc] initWithFrame:host.bounds];
    [host addSubview:play];
    UIButton *primary = [[UIButton alloc] initWithFrame:host.bounds];
    primary.accessibilityIdentifier = @"Encore.Button.Primary";
    primary.hidden = YES;
    [host addSubview:primary];
    concealHeaderPlay(play);
    HARNESS_CHECK([header hitTest:CGPointMake(345, 470) withEvent:nil] == button);
    HARNESS_CHECK([header hitTest:CGPointMake(350, 76) withEvent:nil] == navigation);
}

@interface PhonePlaylistBlock : UIView @end
@implementation PhonePlaylistBlock
- (UITraitCollection *)traitCollection {
    return [UITraitCollection traitCollectionWithTraitsFromCollections:@[super.traitCollection,
        [UITraitCollection traitCollectionWithUserInterfaceIdiom:UIUserInterfaceIdiomPhone]]];
}
@end

static void checkStackedFit(void) {
    UIView *phone = [[PhonePlaylistBlock alloc] initWithFrame:CGRectMake(0, 0, 390, 540)];
    phone.traitOverrides.displayScale = 3;
    SGRHeaderInfo *info = [[SGRHeaderInfo alloc] initWithFrame:phone.bounds];
    [phone addSubview:info];
    [info showTitle:@"A long playlist title" creator:nil length:nil about:nil];
    UIView *title = info.titleView;
    Method fit = class_getInstanceMethod(UILabel.class, @selector(sizeThatFits:));
    IMP original = method_getImplementation(fit);
    IMP measure = imp_implementationWithBlock(^CGSize(UILabel *label, CGSize room) {
        if (label == title && room.width < 350) HARNESS_FAIL(@"measuring a second column on a phone: %@", NSStringFromCGSize(room));
        return ((CGSize (*)(id, SEL, CGSize))original)(label, @selector(sizeThatFits:), room);
    });
    method_setImplementation(fit, measure);
    CGRect cover = [info sgr_coverBesideIn:phone available:phone.bounds fitHeight:YES direction:UIUserInterfaceLayoutDirectionLeftToRight
                             stackedParent:phone stackedFrame:phone.bounds more:nil download:nil refresh:^{}];
    method_setImplementation(fit, original);
    imp_removeBlock(measure);
    HARNESS_CHECK(CGRectIsEmpty(cover) && [info titleHeightForWidth:390] > 0);
}

@interface FreeTierPlaylistFixtureFTPViewController : _TtC35ListUXPlatform_FreeTierPlaylistImpl17FTPViewController
@property(nonatomic, copy) NSString *playlistURI;
@property(nonatomic, copy) NSString *playlistName;
@property(nonatomic, strong) NSString *playlistDescription;
@property(nonatomic) double fullHeaderHeight, topAccessoryViewHeight;
@property(nonatomic, strong) NSLayoutConstraint *layoutGuideHeightConstraint;
@end
@implementation FreeTierPlaylistFixtureFTPViewController
- (BOOL)isOwnedBySelf { return NO; }
- (id)headerController { return self; }
- (id)defaultHeaderViewModel { return self; }
@end

@interface FixtureGradientView : UIView
@property(nonatomic) NSUInteger visits;
@end
@implementation FixtureGradientView
- (NSArray<UIView *> *)subviews {
    _visits++;
    return super.subviews;
}
@end

@interface FixtureHeaderContentLayout : UIView
@property(nonatomic) NSUInteger passes;
- (void)settle;
@end
@implementation FixtureHeaderContentLayout
- (void)layoutSubviews {
    if (++_passes > 2) HARNESS_FAIL(@"HeaderContentLayout did not settle after native and follow-up passes");
    [super layoutSubviews];
    applyHeader(self);
}
- (void)settle {
    _passes = 0;
    [self setNeedsLayout];
    [self layoutIfNeeded];
    FreeTierPlaylistFixtureFTPViewController *header = (id)SGRPlaylistHeaderOf(self);
    if (header.layoutGuideHeightConstraint && squareMisfits(header)) {
        header.fullHeaderHeight = 454;
        header.layoutGuideHeightConstraint.constant = 454;
        fitSquare((id)header);
        [self setNeedsLayout];
    }
    [self layoutIfNeeded];
    HARNESS_CHECK(_passes && !self.layer.needsLayout);
}
@end

static void checkPlaylistEdits(void) {
    NSUserDefaults *defaults = NSUserDefaults.standardUserDefaults;
    id previous = [defaults objectForKey:SGRKeyPlaylistEdits];
    NSString *full = [@"" stringByPaddingToLength:2000 withString:@"x" startingAtIndex:0];
    NSString *over = [full stringByAppendingString:@"x"];
    NSDictionary *mixed = @{editURI: @{@"name": full}, @"bad": @{@"name": @"bad"},
        @"spotify:playlist:0000000000000000000000": @42,
        @"spotify:playlist:0000000000000000000001": @{@"name": @42},
        @"spotify:playlist:0000000000000000000002": @{@"description": over},
        @"spotify:playlist:0000000000000000000003": @{@"unknown": @"bad"}};
    [defaults setObject:mixed forKey:SGRKeyPlaylistEdits];
    NSDictionary *valid = SGRPlaylistStoredEdits();
    HARNESS_CHECK(valid.count == 1 && [valid[editURI][@"name"] isEqual:full]);
    HARNESS_CHECK(SGRPlaylistStoredEdits() == valid);
    [NSNotificationCenter.defaultCenter postNotificationName:SGRPlaylistEditsDidChange object:editURI];
    HARNESS_CHECK(SGRPlaylistStoredEdits() != valid);
    HARNESS_CHECK(!SGRPlaylistSaveEdit(editURI, over, nil) && !SGRPlaylistSaveEdit(editURI, nil, over));
    HARNESS_CHECK([[defaults objectForKey:SGRKeyPlaylistEdits] isEqual:mixed]);
    NSMutableDictionary *many = [NSMutableDictionary dictionary];
    for (int i = 0; i < 500; i++) many[[NSString stringWithFormat:@"spotify:playlist:%022d", i]] = @{@"name": @"old"};
    [defaults setObject:many forKey:SGRKeyPlaylistEdits];
    HARNESS_CHECK(!SGRPlaylistSaveEdit(editURI, @"extra", nil));
    HARNESS_CHECK([[defaults objectForKey:SGRKeyPlaylistEdits] isEqual:many]);
    NSString *first = @"spotify:playlist:0000000000000000000000";
    HARNESS_CHECK(SGRPlaylistSaveEdit(first, full, nil));
    HARNESS_CHECK([SGRPlaylistEditForURI(first)[@"name"] isEqual:full]);
    many[editURI] = @{@"name": @"extra"};
    [defaults setObject:many forKey:SGRKeyPlaylistEdits];
    HARNESS_CHECK(!SGRPlaylistEditsValid(many));
    HARNESS_CHECK([SGRPlaylistStoredEdits() isEqual:many]);
    HARNESS_CHECK(!SGRPlaylistSaveEdit(@"spotify:playlist:0000000000000000000500", @"new", nil));
    HARNESS_CHECK([[defaults objectForKey:SGRKeyPlaylistEdits] isEqual:many]);
    HARNESS_CHECK(SGRPlaylistSaveEdit(first, @"updated", nil));
    many[first] = @{@"name": @"updated"};
    HARNESS_CHECK([[defaults objectForKey:SGRKeyPlaylistEdits] isEqual:many]);
    SGRPlaylistClearEdit(editURI);
    [many removeObjectForKey:editURI];
    HARNESS_CHECK([[defaults objectForKey:SGRKeyPlaylistEdits] isEqual:many]);
    [defaults removeObjectForKey:SGRKeyPlaylistEdits];
    HARNESS_CHECK(SGRPlaylistSaveChanges(editURI, @" New ", @" Body ", @"Old", @"Body"));
    HARNESS_CHECK([SGRPlaylistEditForURI(editURI) isEqual:@{@"name": @"New"}]);
    HARNESS_CHECK(SGRPlaylistSaveChanges(editURI, @"Old", @"", @" Old ", @"Body"));
    HARNESS_CHECK([SGRPlaylistEditForURI(editURI) isEqual:@{@"description": @""}]);
    HARNESS_CHECK(SGRPlaylistSaveChanges(editURI, @"Old", @"Body", @"Old", @"Body"));
    HARNESS_CHECK(!SGRPlaylistEditForURI(editURI));
    if (previous) [defaults setObject:previous forKey:SGRKeyPlaylistEdits];
}

__attribute__((objc_runtime_name("Reprise_ActionsBarKit.ActionsBarChipCollectionView")))
@interface FixtureSortChips : UICollectionView @end
@implementation FixtureSortChips @end

static void checkPlaylistSort(void) {
    UIView *page = [UIView new], *toolbar = [UIView new], *first = [UIButton new], *second = [UIButton new];
    toolbar.accessibilityIdentifier = SGRPlaylistCurationIdentifier;
    [page addSubview:toolbar];
    [page addSubview:first];
    [page addSubview:second];
    UICollectionView *chips = [[FixtureSortChips alloc] initWithFrame:CGRectMake(0, 0, 320, 32)
                                               collectionViewLayout:[UICollectionViewFlowLayout new]];
    [toolbar addSubview:chips];
    [chips layoutIfNeeded];
    HARNESS_CHECK(!SGRPlaylistHeaderHasSort(page) && !chips.layer.needsLayout);
    SGRPlaylistTakeSort(page, first);
    HARNESS_CHECK(SGRPlaylistHeaderHasSort(page) && chips.layer.needsLayout);
    [chips layoutIfNeeded];
    SGRPlaylistTakeSort(page, second);
    [first removeFromSuperview];
    HARNESS_CHECK(SGRPlaylistHeaderHasSort(page) && chips.layer.needsLayout);
    [chips layoutIfNeeded];
    [second removeFromSuperview];
    HARNESS_CHECK(!SGRPlaylistHeaderHasSort(page) && chips.layer.needsLayout);
    [page addSubview:second];
    HARNESS_CHECK(!SGRPlaylistHeaderHasSort(page));
    SGRPlaylistTakeSort(page, second);
    SGRPlaylistTakeSort(page, nil);
    HARNESS_CHECK(!SGRPlaylistHeaderHasSort(page));
}

static void checkPlaylistCard(void) {
    NSUserDefaults *defaults = NSUserDefaults.standardUserDefaults;
    NSDictionary *arguments = [defaults volatileDomainForName:NSArgumentDomain];
    void (^style)(NSInteger) = ^(NSInteger value) {
        NSMutableDictionary *domain = [arguments mutableCopy];
        domain[SGRKeyPlaylistHeaderStyle] = @(value);
        [defaults setVolatileDomain:domain forName:NSArgumentDomain];
        SGPrefsChanged();
    };
    style(0);
    NSArray<NSString *> *keys = @[SGRKeyPlaylistFullCover, SGRKeyAlbumFullCover, SGRKeyFullCoverMigrated, SGRKeyPlaylistDisc, SGRKeyPlaylistEdits];
    NSMutableDictionary *previous = [NSMutableDictionary dictionary];
    for (NSString *key in keys) previous[key] = [defaults objectForKey:key];
    BOOL creator = sg_creatorLine, description = sg_description;
    SGSetInt(SGRKeyPlaylistDisc, 0);
    FreeTierPlaylistFixtureFTPViewController *page = [FreeTierPlaylistFixtureFTPViewController new];
    page.view = [[UIView alloc] initWithFrame:CGRectMake(0, 0, 390, 844)];
    page.view.traitOverrides.displayScale = 3;
    UIView *background = [[UIView alloc] initWithFrame:page.view.bounds];
    background.accessibilityIdentifier = @"_backgroundViewContainer";
    [page.view addSubview:background];
    UIView *plane = [[UIView alloc] initWithFrame:background.bounds];
    [background addSubview:plane];
    FixtureHeaderContentLayout *layout = [[FixtureHeaderContentLayout alloc] initWithFrame:page.view.bounds];
    [page.view addSubview:layout];
    HARNESS_CHECK(SGRPlaylistPageOf(layout) == page.view);
    CGRect native = CGRectMake(76, 188, 238, 238);
    UIView *cover = [[UIView alloc] initWithFrame:native];
    cover.accessibilityIdentifier = @"Components.Header.UI.ArtworkImage";
    [layout addSubview:cover];
    cover.translatesAutoresizingMaskIntoConstraints = NO;
    NSLayoutConstraint *side = [cover.widthAnchor constraintEqualToConstant:238];
    NSLayoutConstraint *top = [cover.topAnchor constraintEqualToAnchor:layout.topAnchor constant:188];
    [NSLayoutConstraint activateConstraints:@[side, top,
        [cover.heightAnchor constraintEqualToAnchor:cover.widthAnchor],
        [cover.centerXAnchor constraintEqualToAnchor:layout.centerXAnchor]]];
    UIImageView *image = [[UIImageView alloc] initWithImage:coverCopy(native.size)];
    image.frame = cover.bounds;
    image.autoresizingMask = UIViewAutoresizingFlexibleWidth | UIViewAutoresizingFlexibleHeight;
    image.layer.cornerRadius = 12;
    image.clipsToBounds = YES;
    [cover addSubview:image];
    UIBezierPath *shadow = [UIBezierPath bezierPathWithRoundedRect:cover.bounds cornerRadius:12];
    cover.layer.shadowOpacity = 0.3;
    cover.layer.shadowPath = shadow.CGPath;
    UIView *block = [[PhonePlaylistBlock alloc] initWithFrame:CGRectMake(0, 442, 374, 140)];
    [layout addSubview:block];
    UIView *row = [UIView new];
    [block addSubview:row];
    [row addSubview:[SGRCreatorFacepileView new]];
    label(@"Spotify", row);
    label(@"50 songs", block).accessibilityIdentifier = @"Components.Header.UI.Metadata";
    page.playlistName = @"Top 50 - 대한민국";
    NSString *original = @"Daily chart\nUpdated today";
    page.playlistDescription = original;
    sg_creatorLine = sg_description = YES;
    SGSetEnabled(SGRKeyPlaylistFullCover, YES);
    [layout settle];
    SGRPlaylistHeaderInfo *info = (id)block.subviews.lastObject;
    HARNESS_CHECK([info isKindOfClass:SGRPlaylistHeaderInfo.class]);
    [info layoutIfNeeded];
    UILabel *title = [info valueForKey:@"title"];
    SGRPlaylistHero *hero = (id)plane.subviews.firstObject;
    CGFloat y = [title convertPoint:CGPointZero toView:layout].y;
    HARNESS_CHECK(!hero.squareOnly && y < 426 && cover.layer.hidden && CGRectGetMaxY(hero.frame) == y + 56);
    [hero layoutIfNeeded];
    [layout settle];
    HARNESS_CHECK(!hero.layer.needsLayout && hero.picture.image == image.image);
    SGSetInt(SGRKeyPlaylistDisc, 2);
    [layout settle];
    [hero layoutIfNeeded];
    SGRDiscView *record = (id)SGFirstView(hero, ^BOOL(UIView *view) { return [view isKindOfClass:SGRDiscView.class]; });
    CGRect sleeve = [hero.picture convertRect:hero.picture.bounds toView:hero];
    HARNESS_CHECK(record && !record.hidden && record.print == SGRDiscVinyl && record.artwork == image.image);
    HARNESS_CHECK(CGRectIntersectsRect(sleeve, record.frame) && CGRectGetMaxX(record.frame) > CGRectGetMaxX(sleeve) &&
                  CGRectGetMaxY(sleeve) <= y - 8);
    SGSetInt(SGRKeyPlaylistDisc, 0);
    [layout settle];
    HARNESS_CHECK(record.hidden && !hero.squareOnly);

    FixtureGradientView *sentinel = [FixtureGradientView new];
    [hero addSubview:sentinel];
    FixtureGradientView *gradient = [FixtureGradientView new];
    [plane addSubview:gradient];
    UIView *paint = [UIView new];
    [gradient addSubview:paint];
    paint.backgroundColor = background.backgroundColor = UIColor.blackColor;
    sentinel.visits = 0;
    HARNESS_CHECK(applyBackground(layout) == plane);
    HARNESS_CHECK(!sentinel.visits && !sentinel.layer.hidden);
    HARNESS_CHECK(gradient.layer.hidden && [paint.backgroundColor isEqual:UIColor.clearColor] &&
                  [background.backgroundColor isEqual:UIColor.clearColor]);
    gradient.layer.hidden = NO;
    paint.backgroundColor = UIColor.blackColor;
    UIButton *save = [UIButton new];
    save.accessibilityIdentifier = @"Components.UI.AddToButton";
    [block addSubview:save];
    [layout settle];
    HARNESS_CHECK(gradient.layer.hidden && [paint.backgroundColor isEqual:UIColor.clearColor]);
    HARNESS_CHECK(SGFirstView(info, ^BOOL(UIView *v) {
        return [v isKindOfClass:SGRMirrorButton.class] && ((SGRMirrorButton *)v).source == save && !v.hidden;
    }));
    [save removeFromSuperview];
    [sentinel removeFromSuperview];
    [gradient removeFromSuperview];

    HARNESS_CHECK([info.descriptionTarget.body isEqual:original]);
    page.playlistURI = editURI;
    [defaults setObject:@{editURI: @{@"description": @"Local"}} forKey:SGRKeyPlaylistEdits];
    sg_description = NO;
    [layout settle];
    NSString *body = nil;
    HARNESS_CHECK(SGRPlaylistPageEditInfo(page.view, NULL, NULL, &body, NULL) && [body isEqual:original]);
    HARNESS_CHECK(info.descriptionTarget.hidden && !info.descriptionTarget.body);
    sg_description = YES;
    [layout settle];
    HARNESS_CHECK([info.descriptionTarget.body isEqual:@"Local"]);
    HARNESS_CHECK(SGRPlaylistSaveChanges(editURI, @"Name only", original, page.playlistName, original));
    NSMutableString *html = [@"<a>Today</a> &amp; &quot;tomorrow&quot;" mutableCopy];
    page.playlistDescription = html;
    [layout settle];
    HARNESS_CHECK([info.descriptionLabel.text isEqual:@"Today & \"tomorrow\""]);
    SGRPlaylistClearEdit(editURI);
    page.playlistURI = nil;
    [html setString:@"<b>Rock</b>&nbsp;&#39;n&#x27; &lt;Roll&gt;"];
    [layout settle];
    HARNESS_CHECK([info.descriptionLabel.text isEqual:@"Rock 'n' <Roll>"]);
    [html setString:@"&#X1F3B5; &#54620; &apos;&amp;lt;"];
    [layout settle];
    HARNESS_CHECK([info.descriptionLabel.text isEqual:@"🎵 한 '&lt;"]);
    page.playlistDescription = nil;
    [layout settle];
    HARNESS_CHECK(!info.descriptionTarget.body && info.descriptionTarget.hidden);
    page.playlistDescription = @" <b></b>&nbsp;\n";
    [layout settle];
    HARNESS_CHECK(!info.descriptionTarget.body && info.descriptionTarget.hidden);
    NSString *longBody = [@"Live " stringByPaddingToLength:300 withString:@"music " startingAtIndex:0];
    page.playlistDescription = longBody;
    [layout settle];
    NSString *wide = info.descriptionLabel.text;
    page.playlistDescription = [longBody mutableCopy];
    [layout settle];
    HARNESS_CHECK([info.descriptionLabel.text isEqual:wide] && [wide containsString:@"…"]);
    page.view.frame = CGRectMake(0, 0, 240, 844);
    [layout settle];
    HARNESS_CHECK(info.descriptionLabel.text.length < wide.length && [info.descriptionTarget.body isEqual:longBody]);
    page.view.frame = CGRectMake(0, 0, 390, 844);
    page.playlistDescription = original;
    [layout settle];
    HARNESS_CHECK([info.descriptionTarget.body isEqual:original]);

    [NSLayoutConstraint deactivateConstraints:@[side, top]];
    block.translatesAutoresizingMaskIntoConstraints = NO;
    page.layoutGuideHeightConstraint = [block.bottomAnchor constraintEqualToAnchor:layout.topAnchor constant:454];
    NSLayoutConstraint *prefer = [cover.widthAnchor constraintEqualToConstant:287];
    prefer.priority = UILayoutPriorityDefaultHigh;
    [NSLayoutConstraint activateConstraints:@[
        [block.leadingAnchor constraintEqualToAnchor:layout.leadingAnchor],
        [block.widthAnchor constraintEqualToConstant:374], [block.heightAnchor constraintEqualToConstant:140],
        page.layoutGuideHeightConstraint, prefer,
        [cover.widthAnchor constraintLessThanOrEqualToAnchor:layout.widthAnchor constant:-160],
        [cover.topAnchor constraintGreaterThanOrEqualToAnchor:layout.topAnchor constant:68],
        [cover.bottomAnchor constraintEqualToAnchor:block.topAnchor constant:-16]]];
    UIScrollView *list = [[UIScrollView alloc] initWithFrame:page.view.bounds];
    list.accessibilityIdentifier = SGRPlaylistListIdentifier;
    list.contentSize = CGSizeMake(390, 2000);
    [page.view addSubview:list];
    SGSetEnabled(SGRKeyPlaylistFullCover, NO);
    [layout settle];
    [info layoutIfNeeded];
    CGRect fitted = [image.layer convertRect:image.bounds toLayer:layout.layer];
    if (!hero.squareOnly || cover.layer.hidden || !CGRectEqualToRect(fitted, CGRectMake(68, 114, 254, 254)))
        HARNESS_FAIL(@"Playlist square card=%d hidden=%d art=%@ cover=%@ block=%@ height=%.1f guide=%.1f",
                     hero.squareOnly, cover.layer.hidden, NSStringFromCGRect(fitted), NSStringFromCGRect(cover.frame),
                     NSStringFromCGRect(block.frame), page.fullHeaderHeight, page.layoutGuideHeightConstraint.constant);
    HARNESS_CHECK([title convertPoint:CGPointZero toView:layout].y == 384 && page.fullHeaderHeight > 524);
    CGFloat described = page.fullHeaderHeight;
    page.playlistDescription = nil;
    [layout settle];
    HARNESS_CHECK(page.fullHeaderHeight < described && CGRectEqualToRect(cover.frame, fitted));
    page.playlistDescription = original;
    [layout settle];
    HARNESS_CHECK(page.fullHeaderHeight == described && page.layoutGuideHeightConstraint.constant == described);
    HARNESS_CHECK(CGRectEqualToRect(cover.frame, fitted) && CATransform3DIsIdentity(cover.layer.sublayerTransform));
    SGRHeaderClip *clip = [[SGRHeaderClip alloc] initWithFile:nil appearance:^(BOOL shown, BOOL entrance) {
        [hero sgr_updatePresentation];
    }];
    [hero setValue:clip forKey:@"clip"];
    [clip showOpeningFrame:coverCopy(native.size)];
    HARNESS_CHECK(!hero.squareOnly && cover.layer.hidden && CGRectEqualToRect(cover.frame, fitted));
    HARNESS_CHECK(CGRectEqualToRect([image.layer convertRect:image.bounds toLayer:layout.layer], fitted));
    HARNESS_CHECK(!cover.layer.shadowPath);
    NSString *shortName = page.playlistName;
    page.playlistName = [@"A long playlist" stringByPaddingToLength:180 withString:@" with many words" startingAtIndex:0];
    info.traitOverrides.preferredContentSizeCategory = UIContentSizeCategoryAccessibilityExtraExtraExtraLarge;
    [info updateTraitsIfNeeded];
    layout.frame = CGRectMake(0, 0, 390, 340);
    style(1);
    [layout settle];
    HARNESS_CHECK(CGPathEqualToPath(cover.layer.shadowPath, shadow.CGPath));
    [hero layoutIfNeeded];
    checkStyledHeader(info, hero);
    UIView *surface = [hero valueForKey:@"surface"];
    HARNESS_CHECK(!hero.layer.mask && surface.clipsToBounds && hero.layer.shadowOpacity > 0 &&
                  surface.layer.cornerRadius == hero.bounds.size.width / 2 && CGRectGetMidX(hero.frame) == 195);
    HARNESS_CHECK(CGRectGetMaxY(hero.frame) < CGRectGetMinY(title.frame));
    style(2);
    for (NSNumber *rtl in @[@NO, @YES]) {
        page.view.semanticContentAttribute = rtl.boolValue ? UISemanticContentAttributeForceRightToLeft : UISemanticContentAttributeForceLeftToRight;
        [layout settle];
        checkStyledHeader(info, hero);
        CGRect art = [hero convertRect:hero.bounds toView:info];
        if (!(rtl.boolValue ? CGRectGetMaxX(title.frame) < CGRectGetMinX(art) : CGRectGetMinX(title.frame) > CGRectGetMaxX(art)))
            HARNESS_FAIL(@"Beside RTL %@: artwork %@, title %@", rtl, NSStringFromCGRect(art), NSStringFromCGRect(title.frame));
    }
    page.view.semanticContentAttribute = UISemanticContentAttributeUnspecified;
    [info.traitOverrides removeTrait:UITraitPreferredContentSizeCategory.class];
    [info updateTraitsIfNeeded];
    layout.frame = page.view.bounds;
    page.playlistName = shortName;
    style(0);
    [layout settle];
    [hero sgr_loadClip];
    HARNESS_CHECK(!cover.layer.hidden && CGRectEqualToRect([image.layer convertRect:image.bounds toLayer:layout.layer], fitted));

    for (NSNumber *offset in @[@0, @48, @(-127)]) {
        layout.frame = CGRectOffset(page.view.bounds, 0, offset.doubleValue);
        list.contentOffset = CGPointMake(0, -offset.doubleValue);
        for (unsigned flags = 0; flags < 4; flags++) {
            sg_creatorLine = flags & 1;
            sg_description = (flags & 2) != 0;
            page.playlistName = flags == 1 ? @"Top 50\n대한민국" : @"Top 50 - 대한민국";
            [layout settle];
            [info layoutIfNeeded];
            HARNESS_CHECK(CGRectEqualToRect(cover.frame, fitted) && CGRectEqualToRect(image.frame, cover.bounds));
            CGRect square = [image.layer convertRect:image.bounds toLayer:page.view.layer];
            CGFloat gap = [title convertPoint:CGPointZero toView:page.view].y - CGRectGetMaxY(square);
            HARNESS_CHECK(round(gap) >= 16 && square.size.width == 254 && square.size.height == 254);
            HARNESS_CHECK(round(CGRectGetMidX(square)) == 195 && round(CGRectGetMinY(square)) == 114 + offset.doubleValue);
            HARNESS_CHECK(image.alpha == 1);
            HARNESS_CHECK(CGRectGetMaxY(info.frame) <= block.bounds.size.height);
            for (UIView *v in info.subviews) if (!v.hidden)
                HARNESS_CHECK(CGRectGetMaxY(v.frame) <= block.bounds.size.height);
            if (!flags && (!CGRectEqualToRect(cover.frame, fitted) || gap != 16))
                HARNESS_FAIL(@"Compact Card: square %@, gap %.2f, stack %@", NSStringFromCGRect(cover.frame),
                             gap, NSStringFromCGRect(info.frame));
        }
    }
    CGFloat over = described - 524;
    page.layoutGuideHeightConstraint.constant = 68 + over + 104 + 16 + 140;
    [layout settle];
    [info layoutIfNeeded];
    HARNESS_CHECK(CGRectEqualToRect(cover.frame, CGRectMake(143, 68, 104, 104)));
    HARNESS_CHECK(image.alpha == 1 && CGRectGetMaxY(info.frame) <= 140);
    sg_creatorLine = creator;
    sg_description = description;
    [defaults setVolatileDomain:arguments forName:NSArgumentDomain];
    for (NSString *key in keys) {
        if (previous[key]) [defaults setObject:previous[key] forKey:key];
        else [defaults removeObjectForKey:key];
    }
    SGPrefsChanged();
    NSLog(@"[harness] PASS playlist Card: static, motion, Full Cover, Find and collapse");
}

void checkPlaylistDetails(void) {
    checkPlaylistEdits();
    checkPlaylistSort();
    checkCoverChanges();
    checkFindPills();
    if ([NSUserDefaults.standardUserDefaults boolForKey:@"harness.below26"]) return;
    checkStackedFit();
    checkPlaylistCard();
    SGRPlaylistHeaderInfo *info = [[SGRPlaylistHeaderInfo alloc] initWithFrame:CGRectZero];
    info.traitOverrides.displayScale = 3;
    NSString *body = [@"한글 👨‍👩‍👧‍👦 en español " stringByPaddingToLength:300 withString:@"editorial " startingAtIndex:0];
    showDetails(info, @"Playlist", nil, nil, body, 350);
    info.frame = CGRectMake(0, 0, 390, 177.33);
    [info layoutIfNeeded];
    UIView *button = SGFirstView(info, ^BOOL(UIView *view) {
        return [view isKindOfClass:UIControl.class] && [view.accessibilityLabel containsString:@"…"];
    });
    HARNESS_CHECK(button && button.isAccessibilityElement && (button.accessibilityTraits & UIAccessibilityTraitButton));
    UILabel *preview = (id)SGFirstView(info, ^BOOL(UIView *view) {
        return [view isKindOfClass:UILabel.class] && [((UILabel *)view).text isEqual:button.accessibilityLabel];
    });
    checkEditorial(preview);
    HARNESS_CHECK(button.superview == info && preview.superview == info && !preview.userInteractionEnabled);
    HARNESS_CHECK(button.frame.size.height >= 44 && CGRectContainsRect(button.frame, preview.frame) &&
                  CGRectContainsRect(info.bounds, button.frame));
    checkDescriptionHit(info, button);
    showDetails(info, @"Playlist", nil, nil, @"Short", 350);
    HARNESS_CHECK(button.hidden && preview.isAccessibilityElement && [preview.text isEqual:@"Short"]);
    checkActions(info);
    checkShuffle(info, NO);
    setMaterial(YES);
    checkShuffle(info, YES);
    setMaterial(NO);
}
#else
int main(int argc, char *argv[]) {
    @autoreleasepool {
        checkCollapsingCover();
        expect(@"name with facepile initial", creatorWith(@"D", @"Darkk"), @"Darkk");
        expect(@"one letter name", creatorWith(@"X", @"X"), @"X");
        expect(@"one character name", creatorWith(@"林", @"林"), @"林");
        expect(@"facepile initial alone", creatorWith(@"D", nil), nil);
        expect(@"blank name", creatorWith(@"D", @"  "), nil);
        NSLog(@"[harness] PASS creator");
        fprintf(stderr, "[harness] PASS creator\n");
    }
    return 0;
}
#endif
