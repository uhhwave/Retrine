#import <AVFoundation/AVFoundation.h>
#import <UIKit/UIKit.h>
#import <CoreBluetooth/CoreBluetooth.h>
#import "../harness-fail.h"
#import "Shared/Navigation/TabIcons.h"
#import "PlayerConnectVolume.h"

@interface FixturePrivateImage : UIImage
@end
@implementation FixturePrivateImage
- (UIImage *)imageByApplyingSymbolConfiguration:(UIImageSymbolConfiguration *)configuration { return nil; }
- (UIImage *)imageWithRenderingMode:(UIImageRenderingMode)mode {
    return [[UIImage systemImageNamed:@"headphones"] imageWithRenderingMode:mode];
}
@end
static UIImage *fixtureImage(NSString *name) {
    return [name isEqual:@"fixture.private.device"] ? [FixturePrivateImage new] : SGSymbolImage(name);
}

static NSMutableArray<void (^)(id)> *replies;
static NSString *port, *outputUID, *outputName = @"Renamed";
static _Atomic NSUInteger sessionQueries, aggregatorQueries;
@interface FixtureSession : NSObject
@property NSString *portType, *UID, *portName;
@end
@implementation FixtureSession
+ (instancetype)sharedInstance {
    ++sessionQueries;
    FixtureSession *device = [self new];
    device.portType = port;
    device.UID = outputUID;
    device.portName = outputName;
    return device;
}
- (instancetype)currentRoute { return self; }
- (NSArray<AVAudioSessionPortDescription *> *)outputs { return @[(id)self]; }
@end
@interface FixtureRoute : NSObject
@property BOOL isSplitRoute, isDeviceSpeakerRoute;
@property NSString *productIdentifier, *modelID;
@property FixtureRoute *outputDevice;
@end
@implementation FixtureRoute @end
static FixtureRoute *systemOutput;
static FixtureRoute *contextOutput;
@interface FixtureOutputContext : NSObject @end
@implementation FixtureOutputContext
+ (id)sharedSystemAudioContext { return self; }
+ (NSArray *)outputDevices { return contextOutput ? @[contextOutput] : @[]; }
@end
@interface FixtureRouting : NSObject
@end
@implementation FixtureRouting
+ (void)getActiveRouteWithCompletion:(void (^)(id))reply { [replies addObject:[reply copy]]; }
+ (id)systemRoute { return systemOutput; }
+ (NSString *)_symbolNameForRoute:(id)route { return [route isKindOfClass:NSString.class] ? route : nil; }
@end
static Class fixtureClass(NSString *name) {
    if ([name isEqual:@"AVOutputContext"]) return FixtureOutputContext.class;
    if ([name isEqual:@"MRAVOutputDeviceSymbolProvider"]) return Nil;
    return [name isEqual:@"MPAVRoutingController"] ? FixtureRouting.class : NSClassFromString(name);
}
static dispatch_block_t heldWorker;
static void fixtureAsync(dispatch_queue_t queue, dispatch_block_t block) {
    if (queue == dispatch_get_main_queue()) dispatch_async(queue, block);
    else {
        HARNESS_CHECK(!heldWorker);
        heldWorker = ^{ dispatch_sync(queue, block); };
    }
}
#define dispatch_async fixtureAsync
static BOOL runningRedesign = YES;
static BOOL fixtureMode(void) { return runningRedesign; }
#define SGRedesignedUI fixtureMode
#define AVAudioSession FixtureSession
#define NSClassFromString fixtureClass
#define SGSymbolImage fixtureImage
#import "PlayerFooter.gen.m"
#undef SGRedesignedUI
#undef dispatch_async
#undef SGSymbolImage
#undef NSClassFromString
#undef AVAudioSession
#define SGR_ROUTE_CHECK 1
#define SGRPlayerVolumeOn discFixtureVolumeOn
#import "footer-disc-check.m"
#undef SGRPlayerVolumeOn
BOOL SGRPlayerVolumeOn(void) { return YES; }

@protocol SPTConnectVolumeObserver
- (void)connectVolumeDidChangeToValue:(double)value;
- (void)remoteMediaSessionVolumeDidChangeToValue:(double)value;
- (void)groupedDeviceVolumeDidChangeToValue:(double)value groupDeviceIdentifier:(NSString *)identifier;
@end
@interface _TtC18Connect_VolumeImpl10VolumeImpl : NSObject
@property double connectVolume;
@end
@implementation _TtC18Connect_VolumeImpl10VolumeImpl
- (void)add:(id)observer {}
- (void)setVolume:(double)value reason:(NSString *)reason {}
@end
@interface _TtC18Connect_VolumeImpl17VolumeServiceImpl : NSObject @end
@implementation _TtC18Connect_VolumeImpl17VolumeServiceImpl
- (id)provideVolumeImpl { return nil; }
@end

@interface FixtureService : NSObject
@property BOOL remote;
@property BOOL missingRemoteEntity;
@property NSUInteger deviceType;
@end
@implementation FixtureService
+ (void)load { (void)NSStringFromProtocol(@protocol(SPTConnectVolumeObserver)); }
- (BOOL)isPlayingRemotely { aggregatorQueries++; return self.remote; }
- (id)activeConnectEntity { return self.remote && self.missingRemoteEntity ? nil : self; }
@end
@interface FixtureLocalService : FixtureService @end
@implementation FixtureLocalService
- (BOOL)isSelf { return YES; }
@end
@interface _TtC22Connect_AggregatorImpl24ConnectAggregatorService : NSObject
@property id service;
@property (copy) dispatch_block_t insideLookup;
@end
@implementation _TtC22Connect_AggregatorImpl24ConnectAggregatorService
- (id)provideConnectAggregatorLegacyAPI {
    id service = self.service;
    if (self.insideLookup) self.insideLookup();
    return service;
}
@end
@interface _TtC18Connect_VolumeImpl21AggregatorEventSource : NSObject
@property (copy) dispatch_block_t insideUpdate;
@end
@implementation _TtC18Connect_VolumeImpl21AggregatorEventSource
- (void)aggregator:(id)aggregator didUpdateActiveConnectEntity:(id)entity { if (self.insideUpdate) self.insideUpdate(); }
@end

static void drain(void) {
    __block BOOL done = NO;
    dispatch_async(dispatch_get_main_queue(), ^{ done = YES; });
    NSDate *end = [NSDate dateWithTimeIntervalSinceNow:2];
    while (!done && end.timeIntervalSinceNow > 0) [NSRunLoop.mainRunLoop runMode:NSDefaultRunLoopMode beforeDate:end];
    HARNESS_CHECK(done);
}
static void changed(NSString *notification) {
    [NSNotificationCenter.defaultCenter postNotificationName:notification object:nil];
    drain();
}

static void entityHandoff(FixtureService *sender, dispatch_block_t queued) {
    _TtC18Connect_VolumeImpl21AggregatorEventSource *events = [_TtC18Connect_VolumeImpl21AggregatorEventSource new];
    dispatch_semaphore_t entered = dispatch_semaphore_create(0), release = dispatch_semaphore_create(0);
    events.insideUpdate = ^{
        dispatch_semaphore_signal(entered);
        HARNESS_CHECK(!dispatch_semaphore_wait(release, dispatch_time(DISPATCH_TIME_NOW, 2*NSEC_PER_SEC)));
    };
    dispatch_async(dispatch_get_main_queue(), queued);
    dispatch_group_t posting = dispatch_group_create();
    dispatch_group_async(posting, dispatch_get_global_queue(QOS_CLASS_DEFAULT, 0), ^{
        [events aggregator:sender didUpdateActiveConnectEntity:sender];
    });
    HARNESS_CHECK(!dispatch_semaphore_wait(entered, dispatch_time(DISPATCH_TIME_NOW, 2*NSEC_PER_SEC)));
    drain();
    dispatch_semaphore_signal(release);
    HARNESS_CHECK(!dispatch_group_wait(posting, dispatch_time(DISPATCH_TIME_NOW, 2*NSEC_PER_SEC)));
    drain();
}

static void finishWorker(void) {
    HARNESS_CHECK(heldWorker);
    dispatch_group_t group = dispatch_group_create();
    dispatch_group_async(group, dispatch_get_global_queue(QOS_CLASS_DEFAULT, 0), heldWorker);
    heldWorker = nil;
    HARNESS_CHECK(!dispatch_group_wait(group, dispatch_time(DISPATCH_TIME_NOW, 2*NSEC_PER_SEC)));
    drain();
}

static void answer(NSUInteger index, id route) {
    replies[index](route);
    drain();
    finishWorker();
}

extern CBManagerAuthorization fixturePermission;
extern NSUInteger centralInits, cancellations, connections;
extern dispatch_block_t radioTimer;
void installBluetooth(void);
extern uint16_t fixtureVendor;
void useNewPeripherals(void);
void namePeripherals(NSString *a, NSString *b);
BOOL power(CBManagerState state, NSUInteger count);
dispatch_block_t deliverProduct(uint16_t product, BOOL disconnect);
void missingPnP(void);
void failPnPRead(NSError *error);

@interface FixtureImageLayer : CALayer @end
@implementation FixtureImageLayer @end
@interface FixturePlayIndicator : UIView @end
@implementation FixturePlayIndicator @end
@interface _TtC26Connect_DevicePickerUIImpl26DevicePickerViewController : UIViewController @end
@implementation _TtC26Connect_DevicePickerUIImpl26DevicePickerViewController @end

static NSUInteger sheetWalks;
BOOL SGClassNamed(Class cls, NSString *marker) {
    if ([marker isEqual:@"PlayIndicator"] || [marker isEqual:@"ImageLayer"]) sheetWalks++;
    return [NSStringFromClass(cls) containsString:marker];
}
BOOL SGIsVisibleColor(CGColorRef color) { return color && CGColorGetAlpha(color) > 0; }

static CALayer *addCard(UIView *root, CGFloat y) {
    UIView *card = [[UIView alloc] initWithFrame:CGRectMake(0, y, 190, 85)];
    card.backgroundColor = UIColor.blackColor;
    [root addSubview:card];
    CALayer *glyph = [FixtureImageLayer layer];
    glyph.frame = CGRectMake(130, 10, 40, 40);
    glyph.contents = (__bridge id)[[[UIGraphicsImageRenderer alloc] initWithSize:glyph.bounds.size]
        imageWithActions:^(UIGraphicsImageRendererContext *context) { [context fillRect:glyph.bounds]; }].CGImage;
    [card.layer addSublayer:glyph];
    return glyph;
}

static void postConfiguration(FixtureSession *previous) {
    dispatch_group_t posting = dispatch_group_create();
    dispatch_group_async(posting, dispatch_get_global_queue(QOS_CLASS_DEFAULT, 0), ^{
        [NSNotificationCenter.defaultCenter postNotificationName:AVAudioSessionRouteChangeNotification object:nil userInfo:@{
            AVAudioSessionRouteChangeReasonKey: @(AVAudioSessionRouteChangeReasonRouteConfigurationChange),
            AVAudioSessionRouteChangePreviousRouteKey: previous
        }];
    });
    HARNESS_CHECK(!dispatch_group_wait(posting, dispatch_time(DISPATCH_TIME_NOW, 2*NSEC_PER_SEC)));
}

static void checkProduct(SGRGlyphView *button, NSString *symbol) {
    HARNESS_CHECK([button.symbol isEqual:symbol] && [SGRPlayerLocalProductSymbol() isEqual:symbol]);
}

static void stableLocalChecks(FixtureService *service, SGRGlyphView *button, CALayer *glyph) {
    _TtC18Connect_VolumeImpl21AggregatorEventSource *events = [_TtC18Connect_VolumeImpl21AggregatorEventSource new];
    [events aggregator:service didUpdateActiveConnectEntity:service];
    outputName = @"AirPods";
    namePeripherals(outputName, outputName);
    changed(AVAudioSessionRouteChangeNotification);
    checkProduct(button, @"airpods");
    power(CBManagerStatePoweredOn, 1);
    deliverProduct(0x201B, NO)();
    checkProduct(button, @"airpods.gen4");
    drain();
    __block NSUInteger volumeEvents = 0, sheetChanges = 0;
    NSNotificationCenter *nc = NSNotificationCenter.defaultCenter;
    id volume = [nc addObserverForName:SGRConnectVolumeChangedNotification object:nil queue:nil
                            usingBlock:^(NSNotification *note) { volumeEvents++; }];
    id sheet = [nc addObserverForName:SGRLocalProductChanged object:nil queue:nil
                          usingBlock:^(NSNotification *note) { sheetChanges++; }];
    NSUInteger epoch = SGRAppleProductsEpoch(), starts = centralInits, queries = replies.count;
    [events aggregator:service didUpdateActiveConnectEntity:service];
    HARNESS_CHECK(SGRAppleProductsEpoch() == epoch && volumeEvents == 1 && queries == replies.count);
    postConfiguration(FixtureSession.sharedInstance);
    HARNESS_CHECK(SGRAppleProductsEpoch() == epoch);
    drain();
    checkProduct(button, @"airpods.gen4");
    HARNESS_CHECK(glyph.mask && !sheetChanges && centralInits == starts);
    [nc removeObserver:volume];
    [nc removeObserver:sheet];

    answer(replies.count - 1, @"airpods");
    changed(UIApplicationWillEnterForegroundNotification);
    checkProduct(button, @"airpods");
    answer(replies.count - 1, [FixtureRoute new]);
    checkProduct(button, @"airpods");
    for (NSNumber *split in @[@YES, @NO]) {
        changed(UIApplicationWillEnterForegroundNotification);
        answer(replies.count - 1, @"airpods");
        changed(UIApplicationWillEnterForegroundNotification);
        FixtureRoute *route = [FixtureRoute new];
        route.isSplitRoute = split.boolValue;
        route.isDeviceSpeakerRoute = !split.boolValue;
        answer(replies.count - 1, route);
        NSString *explicitSymbol = split.boolValue ? @"person.2.fill" : @"hifispeaker.fill";
        HARNESS_CHECK([button.symbol isEqual:explicitSymbol] && !SGRPlayerLocalProductSymbol());
        postConfiguration(FixtureSession.sharedInstance);
        drain();
        HARNESS_CHECK([button.symbol isEqual:explicitSymbol] && !SGRPlayerLocalProductSymbol() && !glyph.mask);
        answer(replies.count - 1, nil);
        HARNESS_CHECK([button.symbol isEqual:explicitSymbol] && !SGRPlayerLocalProductSymbol() && !glyph.mask);
        postConfiguration(FixtureSession.sharedInstance);
        drain();
        answer(replies.count - 1, @"airpods");
        checkProduct(button, @"airpods");
        HARNESS_CHECK(glyph.mask);
    }

    entityHandoff(service, ^{
        service.remote = YES;
        events.insideUpdate = ^{ HARNESS_CHECK(SGRAppleProductsEpoch() > epoch); };
        [events aggregator:service didUpdateActiveConnectEntity:service];
        events.insideUpdate = nil;
        service.remote = NO;
    });
    epoch = SGRAppleProductsEpoch();
    [events aggregator:service didUpdateActiveConnectEntity:service];
    HARNESS_CHECK(SGRAppleProductsEpoch() > epoch);
    outputName = @"Renamed";
    useNewPeripherals();
    changed(AVAudioSessionRouteChangeNotification);
    HARNESS_CHECK(power(CBManagerStatePoweredOn, 1));
    dispatch_block_t lateBLE = deliverProduct(0x201B, NO);
    replies.lastObject(@"airpods");
    epoch = SGRAppleProductsEpoch();
    events.insideUpdate = ^{
        HARNESS_CHECK(SGRAppleProductsEpoch() == epoch);
        service.remote = YES;
        service.missingRemoteEntity = YES;
        finishWorker();
        HARNESS_CHECK([button.symbol isEqual:@"hifispeaker.fill"] && !SGRPlayerLocalProductSymbol());
        __block NSUInteger publications = 0;
        id observer = [nc addObserverForName:SGRAppleProductChangedNotification object:nil queue:nil
                                 usingBlock:^(NSNotification *note) { if (note.object) publications++; }];
        lateBLE();
        [nc removeObserver:observer];
        HARNESS_CHECK(publications == 0);
        HARNESS_CHECK([button.symbol isEqual:@"hifispeaker.fill"] && !SGRPlayerLocalProductSymbol() &&
                      !SGRAppleProductSymbolForUID(outputUID));
        outputName = @"AirPods";
        NSUInteger starts = centralInits, pending = replies.count;
        postConfiguration(FixtureSession.sharedInstance);
        drain();
        HARNESS_CHECK(centralInits == starts && replies.count == pending && !SGRPlayerLocalProductSymbol() &&
                      [button.symbol isEqual:@"hifispeaker.fill"]);
        outputName = @"Renamed";
    };
    [events aggregator:service didUpdateActiveConnectEntity:service];
    HARNESS_CHECK(SGRAppleProductsEpoch() > epoch);
    events.insideUpdate = nil;
    service.missingRemoteEntity = NO;
    service.remote = NO;
    for (id uncertain in @[[FixtureService new], NSNull.null]) {
        [events aggregator:service didUpdateActiveConnectEntity:service];
        epoch = SGRAppleProductsEpoch();
        events.insideUpdate = ^{ HARNESS_CHECK(SGRAppleProductsEpoch() > epoch); };
        [events aggregator:service didUpdateActiveConnectEntity:uncertain == NSNull.null ? nil : uncertain];
        events.insideUpdate = nil;
    }
}

static void configurationHandoffChecks(SGRGlyphView *button) {
    for (id successor in @[@"B", @"", NSNull.null]) {
        outputUID = @"A";
        changed(AVAudioSessionRouteChangeNotification);
        answer(replies.count - 1, @"airpods");
        checkProduct(button, @"airpods");
        changed(UIApplicationWillEnterForegroundNotification);
        answer(replies.count - 1, @"speaker.fill");
        checkProduct(button, @"airpods");
        changed(UIApplicationWillEnterForegroundNotification);
        replies.lastObject(@"airpods");
        power(CBManagerStatePoweredOn, 1);
        dispatch_block_t late = deliverProduct(0x201B, NO);
        FixtureSession *previous = FixtureSession.sharedInstance;
        outputUID = successor == NSNull.null ? nil : successor;
        NSUInteger epoch = SGRAppleProductsEpoch();
        postConfiguration(previous);
        HARNESS_CHECK(SGRAppleProductsEpoch() > epoch && !SGRPlayerLocalProductSymbol());
        late();
        HARNESS_CHECK(!SGRAppleProductSymbolForUID(@"A"));
        finishWorker();
        HARNESS_CHECK([button.symbol isEqual:@"hifispeaker.fill"] && !SGRPlayerLocalProductSymbol());
        if (!outputUID.length) {
            answer(replies.count - 1, @"airpods");
            changed(UIApplicationWillEnterForegroundNotification);
            HARNESS_CHECK([button.symbol isEqual:@"hifispeaker.fill"] && !SGRPlayerLocalProductSymbol());
        }
    }
}

static void radioStateChecks(SGRGlyphView *button) {
    outputUID = @"reset";
    for (NSNumber *state in @[@(CBManagerStateResetting), @(CBManagerStateUnknown)]) {
        for (NSNumber *published in @[@NO, @YES]) {
            changed(AVAudioSessionRouteChangeNotification);
            NSUInteger epoch = SGRAppleProductsEpoch(), starts = centralInits;
            power(CBManagerStateUnknown, 0);
            power(CBManagerStateResetting, 0);
            HARNESS_CHECK(power(CBManagerStatePoweredOn, 1) && starts == centralInits && epoch == SGRAppleProductsEpoch());
            dispatch_block_t old = deliverProduct(0x201B, YES), deadline = radioTimer;
            if (published.boolValue) { old(); checkProduct(button, @"airpods.gen4"); }
            power(state.integerValue, 0);
            HARNESS_CHECK(SGRAppleProductsEpoch() > epoch && starts + 1 == centralInits);
            HARNESS_CHECK([button.symbol isEqual:@"hifispeaker.fill"] && !SGRPlayerLocalProductSymbol());
            HARNESS_CHECK(power(CBManagerStatePoweredOn, 1));
            old();
            deadline();
            HARNESS_CHECK(!SGRPlayerLocalProductSymbol());
            deliverProduct(0x2002, NO)();
            checkProduct(button, @"airpods");
        }
    }
    outputName = @"AirPods";
    namePeripherals(outputName, outputName);
    for (NSNumber *terminal in @[@(CBManagerStateUnauthorized), @(CBManagerStateUnsupported)]) {
        changed(AVAudioSessionRouteChangeNotification);
        power(CBManagerStatePoweredOn, 1);
        deliverProduct(0x2002, NO)();
        NSUInteger starts = centralInits;
        power(terminal.integerValue, 0);
        drain();
        HARNESS_CHECK(centralInits == starts && [button.symbol isEqual:@"hifispeaker.fill"] && !SGRPlayerLocalProductSymbol());
        NSUInteger terminalEpoch = SGRAppleProductsEpoch();
        postConfiguration(FixtureSession.sharedInstance);
        drain();
        HARNESS_CHECK(SGRAppleProductsEpoch() == terminalEpoch && centralInits == starts &&
                      [button.symbol isEqual:@"hifispeaker.fill"] && !SGRPlayerLocalProductSymbol());
        changed(AVAudioSessionRouteChangeNotification);
        HARNESS_CHECK(centralInits == starts + 1 && power(CBManagerStatePoweredOn, 1));
        deliverProduct(0x201B, NO)();
        checkProduct(button, @"airpods.gen4");
    }
    outputName = @"Renamed";
    useNewPeripherals();
}

static void retryChecks(SGRGlyphView *button, UIView *footer, UIViewController *sheet) {
    UIWindow *window = footer.window;
    changed(AVAudioSessionRouteChangeNotification);
    NSUInteger starts = centralInits;
    radioTimer = nil;
    power(CBManagerStatePoweredOn, 0);
    HARNESS_CHECK(radioTimer);
    dispatch_block_t retry = radioTimer;
    changed(UIApplicationWillEnterForegroundNotification);
    changed(UIApplicationWillEnterForegroundNotification);
    HARNESS_CHECK(centralInits == starts);
    retry();
    HARNESS_CHECK(centralInits == starts + 1 && power(CBManagerStatePoweredOn, 1));
    dispatch_block_t deadline = radioTimer;
    radioTimer = nil;
    deadline();
    retry();
    changed(UIApplicationWillEnterForegroundNotification);
    HARNESS_CHECK(!radioTimer && centralInits == starts + 1 && !SGRPlayerLocalProductSymbol());
    NSUInteger epoch = SGRAppleProductsEpoch();
    [footer removeFromSuperview];
    [sheet viewDidDisappear:NO];
    [sheet viewWillAppear:NO];
    [window addSubview:footer];
    drain();
    HARNESS_CHECK(epoch == SGRAppleProductsEpoch() && centralInits == starts + 2);
    power(CBManagerStatePoweredOn, 0);
    HARNESS_CHECK(!radioTimer);

    changed(AVAudioSessionRouteChangeNotification);
    HARNESS_CHECK(power(CBManagerStatePoweredOn, 1));
    radioTimer = nil;
    failPnPRead([NSError errorWithDomain:CBErrorDomain code:CBErrorConnectionTimeout userInfo:nil]);
    HARNESS_CHECK(radioTimer);
    starts = centralInits;
    radioTimer();
    HARNESS_CHECK(centralInits == starts + 1 && power(CBManagerStatePoweredOn, 1));
    deliverProduct(0x2002, NO)();
    checkProduct(button, @"airpods");

    changed(AVAudioSessionRouteChangeNotification);
    HARNESS_CHECK(power(CBManagerStatePoweredOn, 1));
    radioTimer = nil;
    failPnPRead([NSError errorWithDomain:CBATTErrorDomain code:CBATTErrorReadNotPermitted userInfo:nil]);
    HARNESS_CHECK(!radioTimer && !SGRPlayerLocalProductSymbol());

    changed(AVAudioSessionRouteChangeNotification);
    HARNESS_CHECK(power(CBManagerStatePoweredOn, 1));
    radioTimer = nil;
    missingPnP();
    starts = centralInits;
    postConfiguration(FixtureSession.sharedInstance);
    drain();
    HARNESS_CHECK(centralInits == starts && !radioTimer && !SGRPlayerLocalProductSymbol());

    outputName = @"  Café’s Buds\n";
    namePeripherals(@"Cafe\u0301's Buds", @"Café‘s Buds ");
    for (NSNumber *last in @[@0x201C, @0x2002, @0xFFFF]) {
        changed(AVAudioSessionRouteChangeNotification);
        power(CBManagerStatePoweredOn, 2);
        deliverProduct(0x201B, NO)();
        HARNESS_CHECK(!SGRPlayerLocalProductSymbol());
        radioTimer = nil;
        deliverProduct(last.unsignedShortValue, NO)();
        starts = centralInits;
        changed(UIApplicationWillEnterForegroundNotification);
        HARNESS_CHECK(centralInits == starts && !radioTimer);
        if (last.unsignedShortValue == 0x201C) checkProduct(button, @"airpods.gen4");
        else HARNESS_CHECK(!SGRPlayerLocalProductSymbol() && [button.symbol isEqual:@"hifispeaker.fill"]);
    }
    outputName = @"Renamed";
    useNewPeripherals();
    changed(AVAudioSessionRouteChangeNotification);
    HARNESS_CHECK(power(CBManagerStatePoweredOn, 1));
    deliverProduct(0x201B, NO)();
    checkProduct(button, @"airpods.gen4");
    epoch = SGRAppleProductsEpoch();
    [sheet viewDidDisappear:NO];
    [footer removeFromSuperview];
    HARNESS_CHECK(!SGRPlayerLocalProductSymbol());
    [window addSubview:footer];
    [sheet viewWillAppear:NO];
    drain();
    HARNESS_CHECK(epoch == SGRAppleProductsEpoch() && power(CBManagerStatePoweredOn, 2));
    deliverProduct(0x201B, NO)();
    deliverProduct(0x2002, NO)();
    answer(replies.count - 1, @"speaker.fill");
    HARNESS_CHECK([button.symbol isEqual:@"speaker.fill"] && !SGRPlayerLocalProductSymbol());
}

static void productChecks(UIWindow *window, UIView *footer, FixtureService *service, FixtureService *retiredService,
                          _TtC22Connect_AggregatorImpl24ConnectAggregatorService *provider, SGRGlyphView *button) {
    installBluetooth();
    port = AVAudioSessionPortBluetoothA2DP;
    outputUID = @"A";
    UIViewController *sheet = [_TtC26Connect_DevicePickerUIImpl26DevicePickerViewController new];
    [window addSubview:sheet.view];
    CALayer *glyph = addCard(sheet.view, 0);
    UIView *playing = sheet.view.subviews.lastObject;
    const float nativeOpacity = 0.625f;
    glyph.opacity = nativeOpacity;
    CALayer *original = [FixtureImageLayer layer];
    original.frame = glyph.frame;
    original.contents = glyph.contents;
    original.hidden = YES;
    [playing.layer addSublayer:original];
    FixturePlayIndicator *indicator = [[FixturePlayIndicator alloc] initWithFrame:CGRectMake(10,10,10,10)];
    CAShapeLayer *ink = [CAShapeLayer layer];
    ink.fillColor = UIColor.greenColor.CGColor;
    [indicator.layer addSublayer:ink];
    [playing addSubview:indicator];
    for (NSNumber *permission in @[@(CBManagerAuthorizationNotDetermined), @(CBManagerAuthorizationDenied),
                                   @(CBManagerAuthorizationRestricted)]) {
        fixturePermission = permission.integerValue;
        changed(AVAudioSessionRouteChangeNotification);
        [sheet viewWillAppear:NO];
        HARNESS_CHECK(centralInits == 0 && !glyph.hidden && [button.symbol isEqual:@"hifispeaker.fill"]);
        [sheet viewDidDisappear:NO];
    }
    fixturePermission = CBManagerAuthorizationAllowedAlways;
    runningRedesign = NO;
    NSUInteger beforeNative = sessionQueries;
    SGRPlayerMusicIconsChanged();
    HARNESS_CHECK(sessionQueries == beforeNative && centralInits == 0);
    runningRedesign = YES;
    fixturePermission = CBManagerAuthorizationRestricted;
    [sheet viewWillAppear:NO];
    answer(replies.count - 1, @"speaker.fill");
    HARNESS_CHECK([button.symbol isEqual:@"speaker.fill"] && !SGRPlayerLocalProductSymbol() && glyph.opacity == nativeOpacity);
    systemOutput = [FixtureRoute new];
    systemOutput.outputDevice = [FixtureRoute new];
    systemOutput.outputDevice.modelID = @"76,8194";
    changed(AVAudioSessionRouteChangeNotification);
    answer(replies.count - 1, [FixtureRoute new]);
    HARNESS_CHECK([button.symbol isEqual:@"airpods"]);
    FixtureRoute *active = [FixtureRoute new];
    active.productIdentifier = @"76,8212";
    changed(AVAudioSessionRouteChangeNotification);
    answer(replies.count - 1, active);
    HARNESS_CHECK(([@[@"airpods.pro", @"airpodspro"] containsObject:button.symbol]));
    fixturePermission = CBManagerAuthorizationDenied;
    changed(AVAudioSessionRouteChangeNotification);
    answer(replies.count - 1, [FixtureRoute new]);
    checkProduct(button, @"airpods");
    HARNESS_CHECK(centralInits == 0);
    NSUInteger deniedEpoch = SGRAppleProductsEpoch();
    fixturePermission = CBManagerAuthorizationAllowedAlways;
    useNewPeripherals();
    postConfiguration(FixtureSession.sharedInstance);
    drain();
    HARNESS_CHECK(SGRAppleProductsEpoch() == deniedEpoch && centralInits == 1 && power(CBManagerStatePoweredOn, 1));
    deliverProduct(0x2014, NO)();
    HARNESS_CHECK(([@[@"airpods.pro", @"airpodspro"] containsObject:button.symbol]));
    answer(replies.count - 1, [FixtureRoute new]);
    HARNESS_CHECK(([@[@"airpods.pro", @"airpodspro"] containsObject:button.symbol] &&
                   [SGRPlayerLocalProductSymbol() isEqual:button.symbol]));
    systemOutput = nil;
    [sheet viewDidDisappear:NO];
    outputUID = @"headset-tacl";
    changed(AVAudioSessionRouteChangeNotification);
    [sheet viewWillAppear:NO];
    contextOutput = [FixtureRoute new];
    contextOutput.modelID = @"76,8194";
    answer(replies.count - 1, [FixtureRoute new]);
    HARNESS_CHECK([button.symbol isEqual:@"airpods"]);
    power(CBManagerStatePoweredOn, 2);
    deliverProduct(0x201B, NO)();
    HARNESS_CHECK(!SGRAppleProductSymbolForUID(outputUID));
    deliverProduct(0x201C, NO)();
    checkProduct(button, @"airpods.gen4");
    drain();
    HARNESS_CHECK([SGRAppleProductSymbolForUID(outputUID) isEqual:@"airpods.gen4"]);
    answer(replies.count - 1, [FixtureRoute new]);
    HARNESS_CHECK([button.symbol isEqual:@"airpods.gen4"] && [SGRPlayerLocalProductSymbol() isEqual:@"airpods.gen4"] && glyph.mask);
    contextOutput = nil;
    stableLocalChecks(service, button, glyph);
    configurationHandoffChecks(button);
    radioStateChecks(button);
    retryChecks(button, footer, sheet);
    outputUID = @"headset-tsco";
    port = AVAudioSessionPortBluetoothHFP;
    changed(AVAudioSessionRouteChangeNotification);
    HARNESS_CHECK(!SGRAppleProductSymbolForUID(@"headset-tacl") && !SGRAppleProductSymbolForUID(outputUID));
    power(CBManagerStatePoweredOn, 1);
    deliverProduct(0x201B, NO)();
    drain();
    HARNESS_CHECK([SGRAppleProductSymbolForUID(outputUID) isEqual:@"airpods.gen4"]);
    NSUInteger cachedEpoch = SGRAppleProductsEpoch(), starts = centralInits;
    power(CBManagerStatePoweredOff, 1);
    drain();
    HARNESS_CHECK(SGRAppleProductsEpoch() > cachedEpoch && !SGRAppleProductSymbolForUID(outputUID) && !SGRPlayerLocalProductSymbol());
    HARNESS_CHECK([button.symbol isEqual:@"hifispeaker.fill"] && !glyph.mask && centralInits == starts);
    [sheet viewDidDisappear:NO];
    outputUID = @"same-name successor";
    changed(AVAudioSessionRouteChangeNotification);
    power(CBManagerStatePoweredOn, 1);
    deliverProduct(0x2002, NO)();
    drain();
    HARNESS_CHECK([button.symbol isEqual:@"airpods"]);
    useNewPeripherals();
    changed(AVAudioSessionRouteChangeNotification);
    HARNESS_CHECK(!SGRAppleProductSymbolForUID(outputUID) && [button.symbol isEqual:@"hifispeaker.fill"]);
    power(CBManagerStatePoweredOn, 1);
    deliverProduct(0x2014, NO)();
    drain();
    HARNESS_CHECK(([@[@"airpods.pro", @"airpodspro"] containsObject:SGRAppleProductSymbolForUID(outputUID)]));
    outputUID = @"third-party";
    useNewPeripherals();
    changed(AVAudioSessionRouteChangeNotification);
    power(CBManagerStatePoweredOn, 1);
    fixtureVendor = 0x1234;
    radioTimer = nil;
    deliverProduct(0x2002, NO)();
    HARNESS_CHECK(!radioTimer);
    fixtureVendor = 0x004c;
    NSUInteger completed = centralInits;
    changed(UIApplicationWillEnterForegroundNotification);
    HARNESS_CHECK(centralInits == completed && !SGRAppleProductSymbolForUID(outputUID));
    changed(AVAudioSessionRouteChangeNotification);
    HARNESS_CHECK(centralInits == completed + 1);
    useNewPeripherals();
    __block NSUInteger publications = 0;
    id observer = [NSNotificationCenter.defaultCenter addObserverForName:SGRAppleProductChangedNotification object:nil
        queue:nil usingBlock:^(NSNotification *note) { if (note.object) ++publications; }];

    for (NSString *transition in @[@"ingress", @"connect ingress", @"speaker", @"remote", @"other UID", @"off", @"power"]) {
        service.remote = NO;
        sg_musicIcons = YES;
        outputUID = @"A";
        port = AVAudioSessionPortBluetoothA2DP;
        [window addSubview:footer];
        changed(AVAudioSessionRouteChangeNotification);
        power(CBManagerStatePoweredOn, 2);
        deliverProduct(0x2002, NO)();
        dispatch_block_t late = deliverProduct(0x2002, YES);
        replies.lastObject([transition isEqual:@"power"] ? @"airpods" : @"headphones");
        if ([transition isEqual:@"ingress"]) {
            port = AVAudioSessionPortBuiltInSpeaker;
            dispatch_async(dispatch_get_main_queue(), late);
            dispatch_group_t posting = dispatch_group_create();
            dispatch_group_async(posting, dispatch_get_global_queue(QOS_CLASS_DEFAULT, 0), ^{
                [NSNotificationCenter.defaultCenter postNotificationName:AVAudioSessionRouteChangeNotification object:nil];
            });
            HARNESS_CHECK(!dispatch_group_wait(posting, dispatch_time(DISPATCH_TIME_NOW, 2*NSEC_PER_SEC)));
            drain();
        } else if ([transition isEqual:@"connect ingress"]) {
            service.remote = YES;
            entityHandoff(service, late);
        } else if ([transition isEqual:@"off"]) { sg_musicIcons = NO; SGRPlayerMusicIconsChanged(); }
        else if ([transition isEqual:@"power"]) power(CBManagerStatePoweredOff, 2);
        else {
            if ([transition isEqual:@"speaker"]) port = AVAudioSessionPortBuiltInSpeaker;
            if ([transition isEqual:@"remote"]) service.remote = YES;
            if ([transition isEqual:@"other UID"]) outputUID = @"B";
            changed([transition isEqual:@"remote"] ? SGRConnectEntityChanged : AVAudioSessionRouteChangeNotification);
        }
        NSUInteger retired = centralInits, ended = cancellations;
        if (![transition hasSuffix:@"ingress"]) late();
        finishWorker();
        if ([transition isEqual:@"power"])
            HARNESS_CHECK(!SGRPlayerLocalProductSymbol() && [button.symbol isEqual:@"hifispeaker.fill"]);
        HARNESS_CHECK(centralInits == retired && cancellations == ended && !SGRAppleProductSymbolForUID(@"A") &&
                      publications == 0 && !SGRAppleProductSymbolForUID(@"B"));
        [footer removeFromSuperview];
    }
    [sheet viewWillAppear:NO];
    NSUInteger idleConnections = connections;
    power(CBManagerStatePoweredOff, 1);
    power(CBManagerStatePoweredOn, 1);
    HARNESS_CHECK(connections == idleConnections);
    changed(AVAudioSessionRouteChangeNotification);
    power(CBManagerStatePoweredOn, 1);
    entityHandoff(retiredService, deliverProduct(0x2002, NO));
    HARNESS_CHECK(!SGRRemoteConnectEntity() && [SGRAppleProductSymbolForUID(outputUID) isEqual:@"airpods"] && publications == 1);
    provider.service = nil;
    [provider provideConnectAggregatorLegacyAPI];
    power(CBManagerStatePoweredOn, 1);
    NSUInteger localEpoch = SGRAppleProductsEpoch();
    entityHandoff(service, deliverProduct(0x2002, NO));
    HARNESS_CHECK(SGRAppleProductsEpoch() == localEpoch && [SGRAppleProductSymbolForUID(outputUID) isEqual:@"airpods"] && publications == 2);
    provider.service = service;
    [provider provideConnectAggregatorLegacyAPI];
    changed(AVAudioSessionRouteChangeNotification);
    publications = 0;
    power(CBManagerStatePoweredOn, 1);
    dispatch_block_t old = deliverProduct(0x2014, YES);
    radioTimer();
    changed(AVAudioSessionRouteChangeNotification);
    power(CBManagerStatePoweredOn, 1);
    dispatch_block_t current = deliverProduct(0x2002, NO);
    NSUInteger ended = cancellations;
    old();
    HARNESS_CHECK(cancellations == ended && publications == 0 && !glyph.hidden);
    current();
    drain();
    UIImageView *overlay = (id)sheet.view.subviews.lastObject;
    HARNESS_CHECK(publications == 1 && [SGRAppleProductSymbolForUID(@"A") isEqual:@"airpods"] &&
                  [overlay isKindOfClass:UIImageView.class] && overlay.image && glyph.mask &&
                  !glyph.hidden && glyph.opacity == nativeOpacity && original.hidden && !original.mask);
    [sheet.view layoutIfNeeded];
    [CATransaction flush];
    drain();
    NSUInteger sessions = sessionQueries, lookups = aggregatorQueries, walks = sheetWalks;
    for (int i = 0; i < 5; ++i) drain();
    if (sessionQueries != sessions || aggregatorQueries != lookups || sheetWalks != walks)
        HARNESS_FAIL(@"idle commits: %lu session, %lu aggregator, %lu layer/view visits",
                     sessionQueries - sessions, aggregatorQueries - lookups, sheetWalks - walks);
    ink.fillColor = UIColor.redColor.CGColor;
    drain();
    HARNESS_CHECK(CGColorEqualToColor(overlay.tintColor.CGColor, UIColor.redColor.CGColor));
    glyph.contents = nil;
    drain();
    HARNESS_CHECK(!overlay.superview && !glyph.mask && glyph.opacity == nativeOpacity && !glyph.hidden && original.hidden);
    glyph.contents = original.contents;
    drain();
    HARNESS_CHECK(overlay.superview && glyph.mask);

    CALayer *competing = [FixtureImageLayer layer];
    competing.frame = CGRectOffset(glyph.frame, -20, 0);
    competing.contents = glyph.contents;
    CALayer *wrapper = [CALayer layer];
    wrapper.frame = playing.bounds;
    [playing.layer addSublayer:wrapper];
    [wrapper addSublayer:competing];
    drain();
    HARNESS_CHECK(!overlay.superview && !glyph.mask && !competing.mask && glyph.opacity == nativeOpacity && competing.opacity == 1 &&
                  !glyph.hidden && !competing.hidden);
    competing.frame = glyph.frame;
    drain();
    HARNESS_CHECK(overlay.superview && glyph.mask && competing.mask && glyph.mask != competing.mask);
    CALayer *foreign = [CALayer layer];
    competing.mask = foreign;
    drain();
    HARNESS_CHECK(!overlay.superview && !glyph.mask && competing.mask == foreign);
    [competing removeFromSuperlayer];
    drain();
    HARNESS_CHECK(overlay.superview && glyph.mask && competing.mask == foreign);
    glyph.opacity = 0;
    drain();
    HARNESS_CHECK(!overlay.superview && !glyph.mask && glyph.opacity == 0);
    [sheet viewDidDisappear:NO];
    HARNESS_CHECK(glyph.opacity == 0 && competing.mask == foreign);
    glyph.opacity = nativeOpacity;
    [sheet viewWillAppear:NO];
    power(CBManagerStatePoweredOn, 1);
    deliverProduct(0x2002, NO)();
    drain();
    overlay = (id)sheet.view.subviews.lastObject;
    HARNESS_CHECK([overlay isKindOfClass:UIImageView.class] && glyph.mask);
    glyph.hidden = YES;
    drain();
    HARNESS_CHECK(!overlay.superview && !glyph.mask && glyph.hidden && glyph.opacity == nativeOpacity);
    [sheet viewDidDisappear:NO];
    HARNESS_CHECK(glyph.hidden && original.hidden);
    glyph.hidden = NO;
    [sheet viewWillAppear:NO];
    power(CBManagerStatePoweredOn, 1);
    deliverProduct(0x2002, NO)();
    drain();
    overlay = (id)sheet.view.subviews.lastObject;
    HARNESS_CHECK([overlay isKindOfClass:UIImageView.class] && glyph.mask);
    CALayer *other = addCard(sheet.view, 90);
    drain();
    HARNESS_CHECK(overlay.superview && glyph.mask && !other.mask && original.hidden && !other.hidden);
    playing.backgroundColor = nil;
    CALayer *siblingCard = [CALayer layer];
    siblingCard.frame = playing.bounds;
    siblingCard.backgroundColor = UIColor.blackColor.CGColor;
    [playing.layer insertSublayer:siblingCard atIndex:0];
    drain();
    HARNESS_CHECK(overlay.superview && glyph.mask && !other.mask);
    CALayer *rootWrapper = [CALayer layer];
    rootWrapper.frame = playing.frame;
    CALayer *crossBranchGlyph = [FixtureImageLayer layer];
    crossBranchGlyph.contents = glyph.contents;
    crossBranchGlyph.frame = CGRectOffset(glyph.frame, -20, 0);
    [rootWrapper addSublayer:crossBranchGlyph];
    [sheet.view.layer addSublayer:rootWrapper];
    drain();
    HARNESS_CHECK(!overlay.superview && !glyph.mask && !crossBranchGlyph.mask);
    [rootWrapper removeFromSuperlayer];
    drain();
    HARNESS_CHECK(overlay.superview && glyph.mask);
    CALayer *overlapping = [CALayer layer];
    overlapping.frame = siblingCard.frame;
    overlapping.backgroundColor = UIColor.blackColor.CGColor;
    [playing.layer insertSublayer:overlapping atIndex:0];
    drain();
    HARNESS_CHECK(!overlay.superview && !glyph.mask && !other.mask);
    [overlapping removeFromSuperlayer];
    drain();
    HARNESS_CHECK(overlay.superview && glyph.mask);
    [indicator removeFromSuperview];
    drain();
    HARNESS_CHECK(!overlay.superview && !glyph.mask && original.hidden);
    [playing addSubview:indicator];
    drain();
    HARNESS_CHECK(overlay.superview && glyph.mask);
    service.remote = YES;
    HARNESS_CHECK([SGRPlayerLocalProductSymbol() isEqual:@"airpods"]);
    entityHandoff(service, ^{
        HARNESS_CHECK(!SGRPlayerLocalProductSymbol());
    });
    HARNESS_CHECK(!overlay.superview && !glyph.mask && glyph.opacity == nativeOpacity && original.hidden);
    [sheet viewDidDisappear:NO];
    [window addSubview:footer];
    UIImageView *source = (id)button.superview;
    source.tintColor = UIColor.whiteColor;
    HARNESS_CHECK([button.symbol isEqual:@"hifispeaker.fill"]);
    port = AVAudioSessionPortBuiltInSpeaker;
    outputUID = @"phone";
    changed(AVAudioSessionRouteChangeNotification);
    HARNESS_CHECK([button.symbol isEqual:@"airplayaudio"]);
    [footer removeFromSuperview];
    service.remote = NO;
    port = AVAudioSessionPortBluetoothA2DP;
    outputUID = @"offscreen";
    NSUInteger closed = centralInits;
    changed(AVAudioSessionRouteChangeNotification);
    HARNESS_CHECK(centralInits == closed);
    [sheet viewWillAppear:NO];
    HARNESS_CHECK(centralInits == closed + 1);
    power(CBManagerStatePoweredOn, 1);
    dispatch_block_t late = deliverProduct(0x2002, NO);
    NSUInteger priorCancels = cancellations, priorConnections = connections;
    changed(UIApplicationDidEnterBackgroundNotification);
    HARNESS_CHECK(cancellations == priorCancels + 1);
    late();
    changed(AVAudioSessionRouteChangeNotification);
    power(CBManagerStatePoweredOn, 1);
    HARNESS_CHECK(connections == priorConnections && centralInits == closed + 1 && !SGRAppleProductSymbolForUID(outputUID));
    changed(UIApplicationWillEnterForegroundNotification);
    HARNESS_CHECK(centralInits == closed + 2);
    [sheet viewDidDisappear:NO];
    NSUInteger stopped = connections;
    power(CBManagerStatePoweredOn, 1);
    HARNESS_CHECK(connections == stopped);
    for (NSNumber *background in @[@NO, @YES]) {
        changed(AVAudioSessionRouteChangeNotification);
        [sheet viewWillAppear:NO];
        power(CBManagerStatePoweredOn, 1);
        dispatch_block_t completion = deliverProduct(0x2002, NO), deadline = radioTimer;
        radioTimer = nil;
        deadline();
        dispatch_block_t retry = radioTimer;
        HARNESS_CHECK(retry);
        NSUInteger starts = centralInits, connected = connections;
        if (background.boolValue) changed(UIApplicationDidEnterBackgroundNotification);
        else [sheet viewDidDisappear:NO];
        retry();
        deadline();
        completion();
        if (background.boolValue) [sheet viewDidDisappear:NO];
        changed(UIApplicationWillEnterForegroundNotification);
        HARNESS_CHECK(centralInits == starts && connections == connected && !SGRPlayerLocalProductSymbol());
    }
    [sheet.view removeFromSuperview];
    [NSNotificationCenter.defaultCenter removeObserver:observer];
}

static void runChecks(UIWindow *window) {
    @autoreleasepool {
        replies = [NSMutableArray array];
        FixtureService *service = [FixtureService new];
        service.deviceType = 1;
        _TtC22Connect_AggregatorImpl24ConnectAggregatorService *provider = [_TtC22Connect_AggregatorImpl24ConnectAggregatorService new];
        provider.service = service;
        [provider provideConnectAggregatorLegacyAPI];
        _TtC18Connect_VolumeImpl21AggregatorEventSource *events = [_TtC18Connect_VolumeImpl21AggregatorEventSource new];
        UIView *routeHost = [UIView new];
        SGRPlayerLyricsGlyphIn(routeHost);
        port = AVAudioSessionPortAirPlay;
        [window addSubview:routeHost];
        drain();
        HARNESS_CHECK(replies.count == 1);
        UIImageView *source = [[UIImageView alloc] initWithFrame:CGRectMake(0,0,19,19)];
        source.tintColor = UIColor.greenColor;
        source.image = [[UIImage systemImageNamed:@"speaker.fill"] imageWithRenderingMode:UIImageRenderingModeAlwaysTemplate];
        UIView *host = [UIView new];
        [window addSubview:host];
        [host addSubview:source];
        for (int i = 0; i < 4; ++i) SGRPlayerConnectGlyphIn(host, host);
        drain();
        HARNESS_CHECK(replies.count == 1);
        SGRGlyphView *glyph = shownStandIn(source);
        HARNESS_CHECK([glyph.symbol isEqual:@"airplayaudio"] && glyph.image);
        CGRect bounds = source.bounds, frame = source.frame;
        UIImage *placeholder = source.image;
        void (^checkGeometry)(void) = ^{
            HARNESS_CHECK(CGRectEqualToRect(source.bounds, bounds) && CGRectEqualToRect(source.frame, frame) && source.image == placeholder);
            HARNESS_CHECK(CGSizeEqualToSize(glyph.bounds.size, glyph.image.size));
            HARNESS_CHECK(CGPointEqualToPoint(glyph.center, CGPointMake(CGRectGetMidX(bounds), CGRectGetMidY(bounds))));
        };
        checkGeometry();
        CGSize airplaySize = glyph.bounds.size;
        changed(UIApplicationWillEnterForegroundNotification);
        HARNESS_CHECK(replies.count == 2);
        answer(1, @"homepod.fill");
        HARNESS_CHECK([glyph.symbol isEqual:@"homepod.fill"]);
        answer(0, @"headphones");
        HARNESS_CHECK([glyph.symbol isEqual:@"homepod.fill"]);
        [routeHost removeFromSuperview];
        [window addSubview:routeHost];
        drain();
        HARNESS_CHECK([glyph.symbol isEqual:@"homepod.fill"]);
        service.remote = YES;
        changed(SGPlayerPlaybackLocationDidChangeNotification);
        HARNESS_CHECK([glyph.symbol isEqual:@"laptopcomputer"] && glyph.image.renderingMode == UIImageRenderingModeAlwaysOriginal);
        service.deviceType = 6;
        [events aggregator:service didUpdateActiveConnectEntity:service];
        HARNESS_CHECK([glyph.symbol isEqual:@"tv.and.hifispeaker.fill"]);
        checkGeometry();
        HARNESS_CHECK(glyph.bounds.size.width > airplaySize.width);
        service.deviceType = 5;
        [events aggregator:service didUpdateActiveConnectEntity:service];
        HARNESS_CHECK([glyph.symbol isEqual:@"tv"]);
        source.tintColor = UIColor.whiteColor;
        HARNESS_CHECK([glyph.symbol isEqual:@"airplayaudio"] && glyph.image.renderingMode == UIImageRenderingModeAlwaysTemplate);
        source.tintColor = UIColor.greenColor;
        HARNESS_CHECK([glyph.symbol isEqual:@"tv"] && glyph.image.renderingMode == UIImageRenderingModeAlwaysOriginal);
        sg_litDevice = NO;
        SGRPlayerRefreshConnect();
        HARNESS_CHECK([glyph.symbol isEqual:@"tv"] && glyph.image.renderingMode == UIImageRenderingModeAlwaysTemplate &&
                      [glyph.tintColor isEqual:footerRest(glyph)]);
        sg_litDevice = YES;
        SGRPlayerRefreshConnect();
        HARNESS_CHECK([glyph.symbol isEqual:@"tv"] && glyph.image.renderingMode == UIImageRenderingModeAlwaysOriginal);
        dispatch_group_t posted = dispatch_group_create();
        dispatch_semaphore_t entered = dispatch_semaphore_create(0), release = dispatch_semaphore_create(0);
        provider.insideLookup = ^{
            if (NSThread.isMainThread) return;
            dispatch_semaphore_signal(entered);
            HARNESS_CHECK(!dispatch_semaphore_wait(release, dispatch_time(DISPATCH_TIME_NOW, 2*NSEC_PER_SEC)));
        };
        dispatch_group_async(posted, dispatch_get_global_queue(QOS_CLASS_DEFAULT, 0), ^{
            [provider provideConnectAggregatorLegacyAPI];
            [events aggregator:service didUpdateActiveConnectEntity:service];
        });
        HARNESS_CHECK(!dispatch_semaphore_wait(entered, dispatch_time(DISPATCH_TIME_NOW, 2*NSEC_PER_SEC)));
        FixtureService *replacement = [FixtureLocalService new];
        replacement.remote = YES;
        replacement.deviceType = 2;
        provider.service = replacement;
        [provider provideConnectAggregatorLegacyAPI];
        dispatch_semaphore_signal(release);
        HARNESS_CHECK(!dispatch_group_wait(posted, dispatch_time(DISPATCH_TIME_NOW, 2*NSEC_PER_SEC)));
        drain();
        HARNESS_CHECK(SGRRemoteConnectEntity() == replacement && [glyph.symbol isEqual:@"ipad"]);
        [routeHost removeFromSuperview];
        NSUInteger closedQueries = sessionQueries, pending = replies.count;
        changed(UIApplicationWillEnterForegroundNotification);
        HARNESS_CHECK(sessionQueries == closedQueries && replies.count == pending);
        replacement.remote = NO;
        port = AVAudioSessionPortBuiltInSpeaker;
        [window addSubview:routeHost];
        drain();
        HARNESS_CHECK([glyph.symbol isEqual:@"airplayaudio"] && glyph.image);
        checkGeometry();
        port = AVAudioSessionPortHeadphones;
        changed(UIApplicationWillEnterForegroundNotification);
        HARNESS_CHECK(replies.count == pending + 1);
        answer(replies.count - 1, @"airplay.audio");
        HARNESS_CHECK([glyph.symbol isEqual:@"headphones"] && glyph.image);
        changed(AVAudioSessionRouteChangeNotification);
        answer(replies.count - 1, @"no.such.route.symbol");
        HARNESS_CHECK([glyph.symbol isEqual:@"headphones"] && glyph.image);
        changed(AVAudioSessionRouteChangeNotification);
        answer(replies.count - 1, @"fixture.private.device");
        HARNESS_CHECK([glyph.symbol isEqual:@"fixture.private.device"] && glyph.image);
        productChecks(window, routeHost, replacement, service, provider, glyph);

        sg_musicIcons = NO;
        SGRGlyphButton *lyrics = SGRPlayerLyricsGlyphIn(host);
        SGRPlayerLyricsChanged();
        SPTEncoreIconView *encore = (id)lyrics.subviews.lastObject;
        HARNESS_CHECK([[encore valueForKey:@"icon"] isEqual:@"quote"]);
        sg_lyricsOpen = YES;
        SGRPlayerLyricsChanged();
        HARNESS_CHECK([[encore valueForKey:@"icon"] isEqual:@"quoteActive"]);
        UIView *djHost = [UIView new];
        [window addSubview:djHost];
        SGRGlyphButton *dj = SGRPlayerLyricsGlyphIn(djHost);
        SGRPlayerLyricsChanged();
        HARNESS_CHECK([[dj.subviews.lastObject valueForKey:@"icon"] isEqual:@"quoteActive"]);
        [djHost removeFromSuperview];
        sg_lyricsOpen = NO;
        SGRPlayerLyricsChanged();
        HARNESS_CHECK([[encore valueForKey:@"icon"] isEqual:@"quote"]);
        HARNESS_CHECK(lyrics.subviews.firstObject.alpha == 0);
        sg_quoteAvailable = NO;
        UIView *missingHost = [UIView new];
        [window addSubview:missingHost];
        SGRGlyphButton *missing = SGRPlayerLyricsGlyphIn(missingHost);
        HARNESS_CHECK(!missing.glyph.hidden && [missing.glyph.symbol isEqual:@"quote.bubble"]);
        sg_lyricsOpen = YES;
        SGRPlayerLyricsChanged();
        HARNESS_CHECK(!lyrics.glyph.hidden && [lyrics.glyph.symbol isEqual:@"quote.bubble.fill"] && !encore.superview);
        sg_lyricsOpen = NO;
        SGRPlayerLyricsChanged();
        HARNESS_CHECK(!lyrics.glyph.hidden && [lyrics.glyph.symbol isEqual:@"quote.bubble"]);
        puts("PASS route ordering, footer glyphs, Bluetooth authorization, batch invalidation, retry isolation and Connect sheet redraws");
        exit(0);
    }
}

@interface RouteApp : UIResponder <UIApplicationDelegate>
@property (nonatomic, strong) UIWindow *window;
@end
@implementation RouteApp
- (BOOL)application:(UIApplication *)app didFinishLaunchingWithOptions:(NSDictionary *)options {
    self.window = [[UIWindow alloc] initWithFrame:CGRectMake(0,0,200,200)];
    self.window.rootViewController = [UIViewController new];
    [self.window makeKeyAndVisible];
    [NSTimer scheduledTimerWithTimeInterval:0 repeats:NO block:^(NSTimer *timer) { runChecks(self.window); }];
    return YES;
}
@end
int main(int argc, char **argv) {
    @autoreleasepool { return UIApplicationMain(argc, argv, nil, NSStringFromClass(RouteApp.class)); }
}
