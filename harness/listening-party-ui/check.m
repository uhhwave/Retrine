#import "Core/SGLocalize.h"
#import "Shared/ListeningParty/ListeningParty.h"
#import "Shared/ListeningParty/PartyClient.h"
#import "Shared/ListeningParty/PartyProtocol.h"
#import "Shared/Player/SpeedPitch.h"
#import "../harness-wait.h"

static double speed = 1.5;
NSNotificationName const SGPlayerSpeedDidChangeNotification = @"harness.party.speed";
double SGPlayerSpeed(void) { return speed; }
void SGPlayerEditSpeed(double value) {
    speed = value;
    [NSNotificationCenter.defaultCenter postNotificationName:SGPlayerSpeedDidChangeNotification object:nil];
}
id SGPlayerInstance(void) { return nil; }
double SGSingSourcePosition(SPTPlayerState *state) { return 0; }
double SGSingHeldLead(void) { return 0; }
double SGSingLeadOf(SPTPlayerState *state) { return 0; }

@interface Relay : NSObject
@property (nonatomic, weak) id<NSURLSessionWebSocketDelegate> delegate;
@property (nonatomic) NSUInteger maximumMessageSize;
@property (nonatomic, copy) void (^receive)(NSURLSessionWebSocketMessage *, NSError *);
@property (nonatomic, copy) NSArray *members;
@property (nonatomic) BOOL left;
@end
static Relay *relay;
NSURLSession *SGPartySession(id<NSURLSessionDelegate> delegate) {
    relay = [Relay new];
    relay.delegate = (id)delegate;
    return (id)relay;
}

@implementation Relay
- (id)webSocketTaskWithURL:(NSURL *)url { return self; }
- (void)resume { [_delegate URLSession:(id)self webSocketTask:(id)self didOpenWithProtocol:nil]; }
- (void)invalidateAndCancel { _receive = nil; }
- (void)finishTasksAndInvalidate { _receive = nil; }
- (void)cancelWithCloseCode:(NSURLSessionWebSocketCloseCode)code reason:(NSData *)reason {}
- (void)receiveMessageWithCompletionHandler:(void (^)(NSURLSessionWebSocketMessage *, NSError *))handler { _receive = handler; }
- (void)deliver:(NSDictionary *)message {
    HARNESS_CHECK(_receive);
    NSData *data = [NSJSONSerialization dataWithJSONObject:message options:0 error:nil];
    _receive([[NSURLSessionWebSocketMessage alloc] initWithData:data], nil);
    _receive = nil;
}
- (void)sendMessage:(NSURLSessionWebSocketMessage *)message completionHandler:(void (^)(NSError *))done {
    NSDictionary *request = [NSJSONSerialization JSONObjectWithData:[message.string dataUsingEncoding:NSUTF8StringEncoding]
                                                           options:0 error:nil];
    NSString *type = request[@"type"];
    if ([type isEqual:@"create"] || [type isEqual:@"join"]) {
        BOOL host = [type isEqual:@"create"];
        if (host) HARNESS_CHECK([request[@"maxMembers"] isEqual:@24]);
        else HARNESS_CHECK([request[@"code"] isEqual:@"ABCD-2345"]);
        HARNESS_CHECK([request[@"nickname"] isEqual:@"Avery"]);
        _members = @[@{@"id":@"1", @"nickname":@"Avery", @"role":@"host"},
                     @{@"id":@"2", @"nickname":@"Длинное имя участника", @"role":@"guest"}];
        NSString *token = [NSUUID.UUID.UUIDString stringByReplacingOccurrencesOfString:@"-" withString:@""];
        [self deliver:@{@"type":@"welcome", @"roomCode":@"ABCD-2345", @"memberId":host ? @"1" : @"2",
                        @"role":host ? @"host" : @"guest", @"roomToken":token, @"memberToken":token,
                        @"maxMembers":@24, @"members":_members, @"playback":NSNull.null, @"serverTimeMs":@0}];
    } else if ([type isEqual:@"ping"]) {
        [self deliver:@{@"type":@"pong", @"clientTimeMs":request[@"clientTimeMs"], @"seq":request[@"seq"],
                        @"serverTimeMs":request[@"clientTimeMs"]}];
    } else if ([type isEqual:@"leave"]) _left = YES;
    else HARNESS_CHECK([type isEqual:@"sync"]);
    done(nil);
}
- (void)state:(NSString *)kind {
    BOOL playable = [kind isEqual:@"playable"];
    NSDictionary *frame = @{@"trackUri":playable ? @"spotify:track:0123456789012345678901" : @"",
                            @"trackTitle":playable ? @"One long song title that needs multiple lines" : @"",
                            @"artistName":playable ? @"길이가 긴 아티스트 이름" : @"",
                            @"trackState":kind, @"seq":@12, @"isPlaying":@NO, @"playbackRate":@1,
                            @"sentAtMs":@2000, @"positionMs":@1000, @"durationMs":@120000};
    [self deliver:@{@"type":@"state", @"roomCode":@"ABCD-2345", @"playback":frame,
                    @"members":_members, @"serverTimeMs":@2000}];
}
@end

static UIView *find(UIView *view, Class cls, NSString *text) {
    if (view.hidden) return nil;
    NSString *value = [view isKindOfClass:UILabel.class] ? ((UILabel *)view).text : view.accessibilityLabel;
    if ([view isKindOfClass:cls] && (!text || [value isEqual:text])) return view;
    for (UIView *child in view.subviews) {
        UIView *result = find(child, cls, text);
        if (result) return result;
    }
    return nil;
}

static void checkStack(UIStackView *stack) {
    HARNESS_CHECK(stack && !CGRectIsEmpty(stack.bounds));
    CGRect previous = CGRectNull;
    for (UIView *view in stack.arrangedSubviews) {
        if (view.hidden) continue;
        HARNESS_CHECK(!CGRectIsEmpty(view.frame) && CGRectContainsRect(CGRectInset(stack.bounds, -1, -1), view.frame));
        HARNESS_CHECK(!CGRectIntersectsRect(previous, view.frame));
        previous = view.frame;
        if ([view isKindOfClass:UIVisualEffectView.class]) {
            UIView *content = ((UIVisualEffectView *)view).contentView;
            UIStackView *inner = (id)find(content, UIStackView.class, nil);
            HARNESS_CHECK(inner && CGRectContainsRect(content.bounds, inner.frame));
            checkStack(inner);
        }
        UILabel *label = [view isKindOfClass:UILabel.class] ? (id)view : nil;
        if ([view isKindOfClass:UIButton.class]) {
            HARNESS_CHECK(view.accessibilityLabel.length && view.bounds.size.height >= 44);
            label = ((UIButton *)view).titleLabel;
            HARNESS_CHECK(label && CGRectContainsRect(CGRectInset(view.bounds, -1, -1), [label convertRect:label.bounds toView:view]));
        }
        if ([view isKindOfClass:UITextField.class]) {
            UITextField *field = (id)view;
            HARNESS_CHECK(field.accessibilityLabel.length);
            NSString *text = field.text.length ? field.text : field.placeholder;
            CGRect available = [field textRectForBounds:field.bounds];
            HARNESS_CHECK([text sizeWithAttributes:@{NSFontAttributeName:field.font}].width <= available.size.width + 1);
        }
        if (label) {
            CGSize fit = [label sizeThatFits:CGSizeMake(label.bounds.size.width, CGFLOAT_MAX)];
            HARNESS_CHECK(label.bounds.size.width > 0 && fit.width <= label.bounds.size.width + 1 &&
                          fit.height <= label.bounds.size.height + 1);
        }
    }
}

static void layout(UIViewController *sheet) {
    [sheet.view layoutIfNeeded];
    HARNESS_CHECK(sheet.traitCollection.displayScale == 2 && sheet.traitCollection.userInterfaceStyle == UIUserInterfaceStyleDark);
    UIStackView *stack = (id)find(sheet.view, UIStackView.class, nil);
    checkStack(stack);
    UIScrollView *scroll = (id)stack.superview;
    HARNESS_CHECK([scroll isKindOfClass:UIScrollView.class] && !CGRectIsEmpty(scroll.bounds));
    HARNESS_CHECK(CGRectGetMaxY(stack.frame) <= scroll.contentSize.height + 1 && scroll.contentSize.width <= scroll.bounds.size.width + 1);
}

static void tap(UIViewController *sheet, NSString *title) {
    UIButton *button = (id)find(sheet.view, UIButton.class, title);
    HARNESS_CHECK(button && button.enabled);
    [button sendActionsForControlEvents:UIControlEventTouchUpInside];
}

static SGModRow *row(SGModPage *page, NSString *title) {
    for (SGModSection *section in page.sections)
        for (SGModRow *row in section.rows)
            if ([row.title isEqual:title] && (!row.visible || row.visible())) return row;
    HARNESS_FAIL(@"row not found: %@", title);
}

static void show(SGModPage *page, NSString *title, void (^ready)(UIViewController *)) {
    SGModRow *action = row(page, title);
    HARNESS_CHECK(action.action);
    action.action();
    HarnessWhen(title, ^BOOL {
        UIViewController *sheet = page.navigationController.presentedViewController;
        return sheet.viewIfLoaded.window && !sheet.transitionCoordinator;
    }, ^{
        UIViewController *sheet = page.navigationController.presentedViewController;
        sheet.traitOverrides.displayScale = 2;
        layout(sheet);
        HARNESS_CHECK(find(sheet.view, UILabel.class, title));
        ready(sheet);
    });
}

static void checkPlayback(UIViewController *sheet, NSUInteger index) {
    NSArray *states = @[@"playable", @"local_excluded", @"ad", @"unavailable"];
    NSArray *labels = @[@"One long song title that needs multiple lines\n길이가 긴 아티스트 이름",
                        SGL(@"party.local", @"Local file excluded"), SGL(@"party.ad", @"Ad playing"),
                        SGL(@"party.unavailable", @"Track unavailable")];
    [relay state:states[index]];
    HarnessWhen(labels[index], ^BOOL { return find(sheet.view, UILabel.class, labels[index]) != nil; }, ^{
        layout(sheet);
        if (index + 1 < states.count) { checkPlayback(sheet, index + 1); return; }
        tap(sheet, SGL(@"party.leave", @"Leave Party"));
        HarnessWhen(@"guest left", ^BOOL { return !sheet.presentingViewController && relay.left; }, ^{
            [NSUserDefaults.standardUserDefaults removeObjectForKey:SGKeyPartyNickname];
            printf("Listening party UI: %s ok\n", SGLanguage().UTF8String);
            exit(0);
        });
    });
}

static void join(SGModPage *page) {
    show(page, SGL(@"party.join", @"Join by Code"), ^(UIViewController *sheet) {
        UITextField *code = (id)find(sheet.view, UITextField.class, SGL(@"party.code", @"Room code"));
        HARNESS_CHECK(code);
        tap(sheet, SGL(@"party.join_action", @"Join Room"));
        HARNESS_CHECK(find(sheet.view, UILabel.class, SGL(@"party.code_error", @"Enter the eight letters or digits of your room code.")));
        layout(sheet);
        code.text = @"abcd2345";
        [code sendActionsForControlEvents:UIControlEventEditingChanged];
        HARNESS_CHECK([code.text isEqual:@"ABCD-2345"]);
        tap(sheet, SGL(@"party.join_action", @"Join Room"));
        HarnessWhen(@"guest joined and measured RTT", ^BOOL {
            return SGPartyClient.shared.rttMs && find(sheet.view, UILabel.class, SGL(@"party.guest", @"Guest"));
        }, ^{
            layout(sheet);
            checkPlayback(sheet, 0);
        });
    });
}

void SGPartySheetCheck(UINavigationController *nav) {
    HARNESS_CHECK([SGLanguage() isEqual:NSProcessInfo.processInfo.arguments.lastObject]);
    [NSUserDefaults.standardUserDefaults removeObjectForKey:SGKeyPartyNickname];
    SGModRow *entry = row((id)nav.topViewController, SGL(@"party.title", @"Listening Party"));
    HARNESS_CHECK(entry.page);
    SGModPage *page = (id)entry.page();
    [nav pushViewController:page animated:NO];
    HarnessWhen(@"party settings", ^BOOL { return page.viewIfLoaded.window && !nav.transitionCoordinator; }, ^{
        show(page, SGL(@"party.create", @"Create Room"), ^(UIViewController *sheet) {
            UITextField *name = (id)find(sheet.view, UITextField.class, SGL(@"party.nickname", @"Nickname"));
            UISegmentedControl *limit = (id)find(sheet.view, UISegmentedControl.class, nil);
            HARNESS_CHECK(name && limit.numberOfSegments == 3);
            name.text = @"Avery";
            limit.selectedSegmentIndex = 1;
            tap(sheet, SGL(@"party.create", @"Create Room"));
            HarnessWhen(@"host connected", ^BOOL { return find(sheet.view, UILabel.class, @"ABCD-2345") != nil; }, ^{
                HARNESS_CHECK(find(sheet.view, UILabel.class, SGL(@"party.host", @"Host")));
                layout(sheet);
                tap(sheet, SGL(@"party.copy", @"Copy Code"));
                HARNESS_CHECK([UIPasteboard.generalPasteboard.string isEqual:@"ABCD-2345"]);
                tap(sheet, SGL(@"party.reset_speed", @"Set to 1.0×"));
                HARNESS_CHECK(speed == 1 && !find(sheet.view, UIButton.class, SGL(@"party.reset_speed", @"Set to 1.0×")));
                tap(sheet, SGL(@"party.close", @"Close"));
                HarnessWhen(@"host minimized", ^BOOL { return !nav.presentedViewController; }, ^{
                    show(page, SGL(@"party.live", @"Live Sync Status"), ^(UIViewController *live) {
                        tap(live, SGL(@"party.end", @"End Party"));
                        HarnessWhen(@"host left", ^BOOL { return !nav.presentedViewController && relay.left; }, ^{ join(page); });
                    });
                });
            });
        });
    });
}
