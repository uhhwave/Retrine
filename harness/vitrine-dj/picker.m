#import <UIKit/UIKit.h>
#import "../harness-fail.h"

// UIKit exposes the system item only at construction.
@interface PickerButton : UIBarButtonItem
@property(nonatomic) UIBarButtonSystemItem kind;
@end
@implementation PickerButton
- (instancetype)initWithBarButtonSystemItem:(UIBarButtonSystemItem)kind target:(id)target action:(SEL)action {
    if ((self = [super initWithBarButtonSystemItem:kind target:target action:action])) _kind = kind;
    return self;
}
@end

#define UIBarButtonItem PickerButton
#import "Shared/VitrineDJ/SGDJVoicePicker.m"
#undef UIBarButtonItem

NSString *SGLanguage(void) { return @"ko"; }
BOOL SGDJElevenHasKey(void) { return NO; }
BOOL SGDJElevenStore(NSString *value) { HARNESS_FAIL(@"Unexpected key write"); }
BOOL SGDJElevenForget(void) { HARNESS_FAIL(@"Unexpected key removal"); }
NSString *SGDJElevenCredits(void) { HARNESS_FAIL(@"Unexpected credit lookup"); }
void SGDJElevenLoad(void (^done)(NSArray<NSDictionary *> *)) { HARNESS_FAIL(@"Unexpected cloud load"); }
void SGDJElevenSpeak(NSString *text, NSString *voice, void (^done)(SGDJClip *)) { HARNESS_FAIL(@"Unexpected preview"); }
void SGPresentInformation(UIViewController *presenter, NSString *title, NSString *message) { HARNESS_FAIL(@"Unexpected alert"); }
void SGPresentDark(UIViewController *controller) { HARNESS_FAIL(@"Unexpected modal"); }
UIViewController *SGTopController(void) { HARNESS_FAIL(@"Unexpected presenter lookup"); }

@interface PickerFixture : SGDJVoices
@property(nonatomic) BOOL dismissed;
@end
@implementation PickerFixture
- (void)dismissViewControllerAnimated:(BOOL)animated completion:(void (^)(void))completion {
    self.dismissed = YES;
}
@end

void DJPickerChecks(void) {
    PickerFixture *picker = [[PickerFixture alloc] initWithStyle:UITableViewStyleInsetGrouped];
    [picker loadViewIfNeeded];
    PickerButton *close = (id)picker.navigationItem.leftBarButtonItem;
    PickerButton *refresh = (id)picker.navigationItem.rightBarButtonItem;
    HARNESS_CHECK(close.kind == UIBarButtonSystemItemClose && close.target == picker && close.action == @selector(close));
    HARNESS_CHECK(refresh.kind == UIBarButtonSystemItemRefresh && refresh.target == picker && refresh.action == @selector(loadCloud));
    [picker close];
    HARNESS_CHECK(picker.dismissed);
}
