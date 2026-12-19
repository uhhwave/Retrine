#import "SGArtistProfileClip.h"

%hook UIViewController
- (void)viewWillDisappear:(BOOL)animated {
    [SGArtistProfileClip controller:self visible:NO];
    %orig;
}
- (void)viewDidAppear:(BOOL)animated {
    %orig;
    [SGArtistProfileClip controller:self visible:YES];
}
%end
