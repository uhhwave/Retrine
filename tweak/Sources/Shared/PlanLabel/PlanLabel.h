// Account plan label and side drawer plan row in both Redesigned and Native looks.
#import <UIKit/UIKit.h>

@class SGModRow;

#define SGKeyPlanLabelMode @"spotifyglass.planLabel.mode"
#define SGKeyPlanLabelText @"spotifyglass.planLabel.text"
#define SGKeyPlanLabelColor @"spotifyglass.planLabel.color"
#define SGKeyPlanLabelBackgroundColor @"spotifyglass.planLabel.backgroundColor"
#define SGKeyPlanLabelDisableTap @"spotifyglass.planLabel.disableTap"
static NSString *const kSideDrawerBadgeID = @"Components.UI.SideDrawer.BadgeLabel";

typedef NS_ENUM(NSInteger, SGPlanLabelMode) {
    SGPlanLabelModeDefault = 0,
    SGPlanLabelModeCustom = 1,
    SGPlanLabelModeHidden = 2,
};

extern const NSUInteger SGPlanLabelMaxLength;
extern const NSInteger SGPlanLabelNoColor;

SGPlanLabelMode SGPlanLabelModeNow(void);
void SGPlanLabelSetMode(SGPlanLabelMode mode);

NSString *SGPlanLabelSanitizedText(id raw);
NSString *SGPlanLabelCustomText(void);
void SGPlanLabelSetCustomText(NSString *text);

NSInteger SGPlanLabelCustomColorRGB(void);
void SGPlanLabelSetCustomColorRGB(NSInteger rgb);
NSInteger SGPlanLabelBackgroundColorRGB(void);
void SGPlanLabelSetBackgroundColorRGB(NSInteger rgb);

BOOL SGPlanLabelIsActive(void);
NSString *SGPlanLabelSummary(void);
// One-time default so a fresh install shows "Retrine" in violet instead of "Spotify Free".
void SGPlanLabelBootstrapRetrine(void);

SGModRow *SGPlanLabelRow(void);
UIViewController *SGPlanLabelSettingsPage(void);

// Live UIKit refresh and view-tree entry points (main thread).
void SGRefreshPlanLabels(void);
BOOL SGPlanLabelIsTargetLabel(UILabel *label);
void SGPlanLabelApplyToViewHierarchy(UIView *root);
