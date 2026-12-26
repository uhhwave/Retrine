#import "RetrineLook.h"
#import <dlfcn.h>

const SAPRetrine *SAPRetrineLook(void) {
    static SAPRetrine look;
    static BOOL complete;
    static dispatch_once_t once;
    dispatch_once(&once, ^{
#define SAP_FUNCTION(result, name, arguments) if (!(look.name = dlsym(RTLD_DEFAULT, #name))) return;
#define SAP_NUMBER(name) SAP_FUNCTION(,name,)
        SAP_RETRINE_FUNCTIONS(SAP_FUNCTION)
        SAP_RETRINE_NUMBERS(SAP_NUMBER)
#undef SAP_FUNCTION
#undef SAP_NUMBER
        complete=YES;
    });
    return complete?&look:NULL;
}

UIFont *SAPTitleFont(UIFontTextStyle plain) {
    const SAPRetrine *look=SAPRetrineLook();return look?look->SGTitleFont():[UIFont preferredFontForTextStyle:plain];
}
UIFont *SAPSubtitleFont(UIFontTextStyle plain) {
    const SAPRetrine *look=SAPRetrineLook();return look?look->SGSubtitleFont():[UIFont preferredFontForTextStyle:plain];
}
UIColor *SAPSubtitleColor(void) {const SAPRetrine *look=SAPRetrineLook();return look?look->SGGrey():UIColor.secondaryLabelColor;}
UIColor *SAPAccentColor(void) {const SAPRetrine *look=SAPRetrineLook();return look?look->SGAccentFill():UIColor.systemGreenColor;}
UISwitch *SAPNewSwitch(void) {
    UISwitch *toggle=[UISwitch new];
    if(SAPRetrineLook())toggle.onTintColor=SAPAccentColor();
    return toggle;
}
void SAPStyleProgressPanel(UIView *panel,UILabel *title,UILabel *detail,UIProgressView *bar) {
    const SAPRetrine *look=SAPRetrineLook();
    panel.backgroundColor=look?look->SGCardBackground():[UIColor colorWithWhite:1 alpha:0.1008];
    panel.layer.cornerRadius=look?*look->SGCardRadius:24;panel.layer.cornerCurve=kCACornerCurveContinuous;
    title.font=SAPTitleFont(UIFontTextStyleFootnote);title.textColor=UIColor.labelColor;
    detail.font=SAPSubtitleFont(UIFontTextStyleCaption1);detail.textColor=SAPSubtitleColor();
    bar.progressTintColor=SAPAccentColor();
}
void SAPPresentAlert(UIViewController *page,UIAlertController *alert) {
    const SAPRetrine *look=SAPRetrineLook();if(look)look->SGPresentDark(alert);
    [page presentViewController:alert animated:YES completion:nil];
}
