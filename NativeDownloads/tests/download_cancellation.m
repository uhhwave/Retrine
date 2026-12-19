#define main artistSessionFixtureMain
#import "../tests14/artist_session.m"
#undef main
#import "PlaylistDownloads.h"

void SAPCallPlaylistModificationOnce(BOOL root,NSData *payload,void (^completion)(NSData *,NSString *)){
    assert(0 && "No playlist mutation expected during preparation");
}

static void cancelDuringNativeCompletion(void){
    NSString *artist=@"spotify:artist:0000000000000000000002",*error=nil;
    NSArray *owned=@[@{@"uri":uri(3),@"artist_uri":artist}];
    native[uri(3)]=@2;
    dispatch_block_t detach=SAPObserveArtistDownloadSession(owned,^(NSDictionary *state){snapshot=state;});
    waitForSession(^BOOL{return [snapshot[@"album_states"][uri(3)][@"active"]boolValue];});
    assert(SAPAppendArtistDownloadSessionReleases(owned,&error));
    NSUInteger removes=sentCount(@"RemoveDownload:");
    native[uri(3)]=@3;
    holdNextContextRead=YES;
    SAPCancelArtistDownloadSession(artist);
    assert(heldVerificationRead);
    heldVerificationRead();heldVerificationRead=nil;
    assert(sentCount(@"RemoveDownload:")==removes);
    assert(SAPAppendArtistDownloadSessionReleases(owned,&error));
    detach();
    puts("PASS: completion during stop preflight preserves the album and permits another download");
}

int main(void){@autoreleasepool{
    initFixture();
    NSString *artist=@"spotify:artist:0000000000000000000001",*error=nil;
    NSArray *first=@[release(1)],*second=@[release(2)];
    assert(SAPStartPlaylistReleaseDownloadForArtist(artist,first,nil,@"First",&error));
    assert(SAPStartPlaylistReleaseDownloadForArtist(artist,second,nil,@"Second",&error));
    SAPStopPlaylistReleaseDownloadsForArtist(artist,nil);

    native[uri(2)]=@2;
    dispatch_block_t detach=SAPObserveArtistDownloadSession(second,^(NSDictionary *state){snapshot=state;});
    waitForSession(^BOOL{return [snapshot[@"album_states"][uri(2)][@"active"]boolValue];});
    NSArray *owned=@[@{@"uri":uri(2),@"artist_uri":artist}];
    assert(SAPAppendArtistDownloadSessionReleases(owned,&error));
    SAPCancelArtistDownloadSession(artist);
    waitForSession(^BOOL{return removeReplies[uri(2)]!=nil;});
    assert(!SAPAppendArtistDownloadSessionReleases(owned,&error));

    error=nil;
    assert(!SAPContinuePlaylistReleaseDownloadsForArtist(artist,nil,&error) && error.length);
    waitForSession(^BOOL{return entityReads>0;});
    puts("PASS: a later reservation failure does not strand the first playlist");

    finishRemove(uri(2));
    waitForSession(^BOOL{return ![snapshot[@"album_states"][uri(2)][@"active"]boolValue];});
    assert(SAPAppendArtistDownloadSessionReleases(owned,&error));
    detach();
    puts("PASS: confirmed cancellation of an already active album permits another download");
    cancelDuringNativeCompletion();
    return 0;
}}
