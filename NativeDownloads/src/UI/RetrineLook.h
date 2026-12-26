#pragma once
#import <UIKit/UIKit.h>

// Pixie loads separately. The simulator harness checks these signatures against Retrine's headers.
#define SAP_RETRINE_FUNCTIONS(X) \
    X(void, SGPageLoads, (UITableViewController *page)) \
    X(void, SGPageAppears, (UITableViewController *page)) \
    X(void, SGPageGoes, (UITableViewController *page)) \
    X(void, SGFitPageColumn, (UITableViewController *page)) \
    X(void, SGInsetForBars, (UITableView *table)) \
    X(void, SGDressTable, (UITableView *table)) \
    X(UIFont *, SGTitleFont, (void)) \
    X(UIFont *, SGSubtitleFont, (void)) \
    X(BOOL, SGAccessibilityTextSize, (void)) \
    X(UIColor *, SGGrey, (void)) \
    X(UIColor *, SGRed, (void)) \
    X(UIColor *, SGAccentMark, (void)) \
    X(UIColor *, SGAccentFill, (void)) \
    X(UIColor *, SGCardBackground, (void)) \
    X(UITableViewCell *, SGDequeueCell, (UITableView *table, NSString *identifier)) \
    X(void, SGFillCell, (UITableViewCell *cell, NSString *title, NSString *subtitle, UIColor *color, NSString *symbol)) \
    X(void, SGSeparatorFrom, (UITableViewCell *cell, CGFloat start)) \
    X(UIImage *, SGTileImageTinted, (NSString *symbol, UIColor *color)) \
    X(UIImageView *, SGChevronView, (void)) \
    X(UIImageView *, SGOutsideArrow, (void)) \
    X(UILabel *, SGValueLabel, (NSString *value)) \
    X(CGFloat, SGSectionHeaderHeight, (void)) \
    X(UIView *, SGSectionHeader, (UITableView *table, NSString *title)) \
    X(CGFloat, SGSectionFooterHeight, (UITableView *table, NSString *text)) \
    X(UIView *, SGSectionFooter, (UITableView *table, NSString *text)) \
    X(void, SGAskToErase, (NSString *title, NSString *message, NSString *button, void (^then)(void))) \
    X(void, SGPresentDark, (UIViewController *controller))
#define SAP_RETRINE_NUMBERS(N) \
    N(SGTileRowInset) \
    N(SGSectionGap) \
    N(SGCardRadius)

typedef struct {
#define SAP_FUNCTION(result, name, arguments) result (*name) arguments;
#define SAP_NUMBER(name) const CGFloat *name;
    SAP_RETRINE_FUNCTIONS(SAP_FUNCTION)
    SAP_RETRINE_NUMBERS(SAP_NUMBER)
#undef SAP_FUNCTION
#undef SAP_NUMBER
} SAPRetrine;

const SAPRetrine *SAPRetrineLook(void);
UIFont *SAPTitleFont(UIFontTextStyle plain);
UIFont *SAPSubtitleFont(UIFontTextStyle plain);
UIColor *SAPSubtitleColor(void);
UIColor *SAPAccentColor(void);
UISwitch *SAPNewSwitch(void);
void SAPStyleProgressPanel(UIView *panel, UILabel *title, UILabel *detail, UIProgressView *bar);
void SAPPresentAlert(UIViewController *page, UIAlertController *alert);
