#pragma once
#import "Localization.h"

static inline NSDictionary *SAPArtistActiveReleaseState(NSString *uri,NSDictionary *native,NSDictionary *items,NSArray *jobs) {
    // Reservations precede item ownership, which only appears after submission.
    NSDictionary *owner=nil;
    for(NSDictionary *job in jobs.reverseObjectEnumerator) {
        if([job[@"active"]boolValue] && [job[@"release_uris"]containsObject:uri]){owner=job;break;}
    }
    BOOL nativeActive=[native[@"active"]boolValue];
    if(!nativeActive && !owner)return nil;
    if(!owner && !items)return native;
    NSMutableDictionary *live=[(nativeActive?native:items?:native)mutableCopy];
    if(nativeActive && items){
        for(NSString *key in @[@"progress",@"downloaded_tracks",@"total_tracks",@"known_tracks"])if(items[key])live[key]=items[key];
    }
    if([items[@"stopping"]boolValue])live[@"stopping"]=@YES;
    if(!owner){
        if([items[@"active"]boolValue] && [items[@"playlist_download"]boolValue])
            for(NSString *key in @[@"playlist_download",@"playlist_uri",@"playlist_name"])if(items[key])live[key]=items[key];
        return live;
    }
    live[@"active"]=@YES;live[@"state"]=@"partial";live[@"can_continue"]=@NO;
    live[@"playlist_download"]=@YES;live[@"download_source"]=@"playlist";
    live[@"playlist_name"]=owner[@"playlist_name"]?:SAPCategoryTitle(@"Playlist");
    live[@"playlist_uri"]=owner[@"playlist_uri"]?:@"";
    if([live[@"stopping"]boolValue])live[@"phase"]=@"stopping";
    else if([owner[@"queued"]boolValue])live[@"phase"]=@"queued";
    else if(![owner[@"submitted"]boolValue])live[@"phase"]=@"preparing";
    else if(!nativeActive && ![items[@"active"]boolValue])live[@"phase"]=[items[@"state"]isEqual:@"downloaded"]?@"registering":@"waiting";
    return live;
}

static inline BOOL SAPArtistReleaseDownloading(NSDictionary *state) {
    NSString *phase=state[@"phase"];
    return [phase isEqual:@"downloading"] || (!phase.length && [state[@"active"]boolValue]);
}

static inline NSString *SAPArtistReleaseStatus(NSDictionary *state) {
    NSString *phase=state[@"phase"];
    if([state[@"state"]isEqual:@"downloaded"])return SAPL(@"settings.pixie.ui.downloaded",@"Downloaded");
    if([state[@"can_continue"]boolValue])return SAPL(@"settings.pixie.progress.stopped_short",@"Stopped");
    if([phase isEqual:@"stopping"] || [state[@"stopping"]boolValue])return SAPL(@"settings.pixie.playlist.stopping",@"Stopping…");
    if([phase isEqual:@"queued"])return SAPL(@"settings.pixie.progress.queued",@"Queued");
    if([phase isEqual:@"preparing"])return SAPL(@"settings.pixie.progress.preparing",@"Preparing…");
    if(SAPArtistReleaseDownloading(state))return SAPL(@"settings.pixie.progress.downloading",@"Downloading…");
    return nil;
}
