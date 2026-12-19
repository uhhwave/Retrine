#import "Shared/Account/SGAccountScope.h"

SGAccountScope *SGSpclientRequestScope(NSURLRequest *request);
NSURLSessionDataTask *SGSpclientBindTask(NSURLSessionDataTask *task, SGAccountScope *scope);

// Main queue. Do not start account-specific requests with a previous session's headers.
extern NSNotificationName const SGScopedHeadersDidChange;
SGAccountScope *SGSpclientHeaderAccount(void);
