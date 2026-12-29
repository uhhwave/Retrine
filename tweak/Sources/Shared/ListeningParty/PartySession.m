#import "PartyProtocol.h"
#if SG_WIREGUARD
#import "Shared/WireGuard/SGWGCore.h"
#endif

NSURLSession *SGPartySession(id<NSURLSessionDelegate> delegate) {
    NSURLSessionConfiguration *config = NSURLSessionConfiguration.ephemeralSessionConfiguration;
    config.URLCache = nil;
#if SG_WIREGUARD
    if (SGWGActiveThisLaunch()) return SGWGTunnelSessionWithConfiguration(config, delegate);
#endif
    return [NSURLSession sessionWithConfiguration:config delegate:delegate delegateQueue:NSOperationQueue.mainQueue];
}
