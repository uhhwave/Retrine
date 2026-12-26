#import "SGPlayLog.h"

void SGOtherDeviceLeft(int64_t now);
void SGOtherDeviceRecording(BOOL recording, int64_t now);
void SGOtherDeviceErase(int64_t now);
void SGListeningAskOthers(void);
void SGListeningRead(void (^done)(NSArray<SGPlay *> *snapshot));
NSUInteger SGOtherRevision(void);
extern NSNotificationName const SGOtherPlaysChanged;
