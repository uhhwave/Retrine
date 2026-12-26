#import "Core/SGPrefs.h"

#define SGKeySponsorBlockContribute @"spotifyglass.sponsorblock.contribute"

typedef NS_ENUM(NSInteger, SGSponsorBlockVote) {
    SGSponsorBlockVoteWrong = 0,
    SGSponsorBlockVoteRight = 1,
    SGSponsorBlockVoteUndo = 20,
};

@interface SGSponsorBlockDraft : NSObject
@property (nonatomic, copy) NSString *identifier;
@property (nonatomic) double start, end;
@property (nonatomic, copy) NSString *category, *action;
@end

NSArray<NSString *> *SGSponsorBlockActions(NSString *category);
NSString *SGSponsorBlockServerName(NSString *server);
NSString *SGSponsorBlockUserID(NSString *server);
NSString *SGSponsorBlockOtherUserIDServer(NSString *server);
NSString *SGSponsorBlockMakeUserID(NSString *server);
void SGSponsorBlockUseOtherUserID(NSString *server);
BOOL SGSponsorBlockUserIDIsValid(NSString *text);
BOOL SGSponsorBlockSetUserID(NSString *text, NSString *server);
BOOL SGSponsorBlockResetUserID(NSString *server);
BOOL SGSponsorBlockForgetUserIDs(void);

NSArray<SGSponsorBlockDraft *> *SGSponsorBlockDrafts(NSString *episodeID);
void SGSponsorBlockSaveDraft(SGSponsorBlockDraft *draft, NSString *episodeID);
void SGSponsorBlockDeleteDraft(SGSponsorBlockDraft *draft, NSString *episodeID);
NSString *SGSponsorBlockDraftProblem(SGSponsorBlockDraft *draft, double duration);

NSURLRequest *SGSponsorBlockSubmitRequest(NSString *server, NSString *episodeID, SGSponsorBlockDraft *draft,
                                          double duration, NSString *userAgent);
NSURLRequest *SGSponsorBlockVoteRequest(NSString *server, NSString *uuid, SGSponsorBlockVote type, NSString *category,
                                        NSString *userAgent);
void SGSponsorBlockSend(NSURLRequest *request, void (^completion)(NSString *problem, BOOL answered));
