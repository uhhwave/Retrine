static NSString *sgr_harnessSaveLook(void) { return NSProcessInfo.processInfo.environment[@"HARNESS_SAVE"]; }
BOOL SGRPlainCheckOn(void) { return sgr_harnessSaveLook() != nil; }
NSString *SGRSaveSymbol(BOOL saved) {
    if ([sgr_harnessSaveLook() isEqualToString:@"star"]) return saved ? @"star.fill" : @"star";
    return saved ? @"checkmark" : @"plus";
}
void SGRBounceCheck(UIImageView *check) {}
