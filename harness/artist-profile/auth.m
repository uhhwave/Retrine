#import <Foundation/Foundation.h>
#import <objc/runtime.h>

@interface SPTAuthSessionImplementation : NSObject
@end
static NSString *fixtureUser;
@implementation SPTAuthSessionImplementation
+ (void)setFixtureUser:(NSString *)name { fixtureUser = name; }
+ (void)load {
    // Recorded Objective-C metadata for the opaque nontrivial C++ arguments.
    #define SESSION "{unique_ptr<spotify::connectivity::auth::Session, std::default_delete<spotify::connectivity::auth::Session>>={?=^{Session}}}"
    #define STORAGE "{unique_ptr<spotify::connectivity::auth::CredentialsStorage, std::default_delete<spotify::connectivity::auth::CredentialsStorage>>={?=^{CredentialsStorage}}}"
    #define AUTH "{unique_ptr<spotify::authenticated_sessions::AuthenticatedSession, std::default_delete<spotify::authenticated_sessions::AuthenticatedSession>>={?=^{AuthenticatedSession}}}"
    #define MINIMAL "{unique_ptr<spotify::connectivity::auth::MinimalSession, std::default_delete<spotify::connectivity::auth::MinimalSession>>={?=^{MinimalSession}}}"
    #define SETUP "{unique_ptr<spotify::connectivity::ProductStateSetup, std::default_delete<spotify::connectivity::ProductStateSetup>>={?=^{ProductStateSetup}}}"
    IMP init = class_getMethodImplementation(NSObject.class, @selector(init));
    class_addMethod(self, @selector(initWithSession:productState:accesspointHandler:credentialsStorage:coreThreadScheduler:), init,
                    "@56@0:8" SESSION "16@24^{ApHandler=^^?}32" STORAGE "40@48");
    class_addMethod(self, @selector(initWithSession:accesspointHandler:credentialsStorage:coreThreadScheduler:), init,
                    "@48@0:8" SESSION "16^{ApHandler=^^?}24" STORAGE "32@40");
    class_addMethod(self, @selector(initWithAuthenticatedSession:minimalSession:productState:productStateSetup:credentialsStorage:coreThreadScheduler:), init,
                    "@64@0:8" AUTH "16" MINIMAL "24@32" SETUP "40" STORAGE "48@56");
}
- (NSString *)canonicalUsername { return fixtureUser; }
- (void)logout {}
- (void)logoutWithReason:(NSInteger)reason {}
- (void)callSessionDidLogoutOnDelegateWithReason:(NSInteger)reason {}
- (void)destroy {}
@end

@interface SPTUserDirectoryManager : NSObject
@end
@implementation SPTUserDirectoryManager
- (id)initWithCanonicalUsername:(id)name cachePath:(id)cache settingsPath:(id)settings { return [super init]; }
- (void)invalidate {}
@end
