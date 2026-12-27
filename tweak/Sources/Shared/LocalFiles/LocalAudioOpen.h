#import <Foundation/Foundation.h>

BOOL SGLocalAudioCanOpenURL(NSURL *url);
BOOL SGLocalAudioIsInboxURL(NSURL *url, NSURL *documentsFolder);
NSArray<NSString *> *SGLocalAudioImportExternalURLs(NSArray<NSURL *> *urls, NSURL *folder, NSUserDefaults *store, NSArray<NSString *> **failed);
void SGLocalAudioAcceptIncomingURLs(NSArray<NSURL *> *urls);
void SGLocalAudioSetReady(BOOL ready);
