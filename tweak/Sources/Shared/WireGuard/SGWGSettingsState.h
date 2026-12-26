#import "SGWGCore.h"

dispatch_block_t SGWGRecoveryPresentationCompletion(BOOL *restartRequired);
BOOL SGWGExternalRoutePending(NSString *kind);
NSData *SGWGConnectionIdentity(void);
SGWGFailureReason SGWGReadSettingsSnapshot(NSString *kind, OSStatus *credentialStatus,
                                          BOOL *hasStoredCredential, NSDictionary **profileSummary);
