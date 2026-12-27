#pragma once
#import "Settings/SGModPage.h"

@interface SGLaunchAnimationSettings : NSObject
+ (SGModRow *)settingsRow;
+ (UIViewController *)settingsPage;
@end

SGModRow *SGLaunchAnimationSettingsRow(void);
UIViewController *SGLaunchAnimationSettingsPage(void);
