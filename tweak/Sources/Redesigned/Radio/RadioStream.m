#import "RadioStream.h"
#import <AVFoundation/AVFoundation.h>
#import <MediaPlayer/MediaPlayer.h>

@interface SGRRadioStream () <AVPlayerItemMetadataOutputPushDelegate>
@end

@implementation SGRRadioStream {
    AVPlayer *_player;
    AVPlayerItem *_item;
    MPNowPlayingSession *_session;
    NSString *_name;
    AVAudioSessionCategory _oldCategory;
    AVAudioSessionMode _oldMode;
    AVAudioSessionCategoryOptions _oldOptions;
}

- (void)publish:(NSString *)track {
    _item.nowPlayingInfo = @{
        MPMediaItemPropertyTitle: track.length ? track : _name,
        MPMediaItemPropertyArtist: track.length ? _name : @"",
        MPNowPlayingInfoPropertyIsLiveStream: @YES,
    };
}

- (void)metadataOutput:(AVPlayerItemMetadataOutput *)output didOutputTimedMetadataGroups:(NSArray<AVTimedMetadataGroup *> *)groups
   fromPlayerItemTrack:(AVPlayerItemTrack *)track {
    for (AVTimedMetadataGroup *group in groups) {
        for (AVMetadataItem *item in group.items) {
            if (![item.commonKey isEqual:AVMetadataCommonKeyTitle] && ![item.identifier isEqual:AVMetadataIdentifierIcyMetadataStreamTitle]) continue;
            NSString *title = [item.stringValue stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceAndNewlineCharacterSet];
            [self publish:title];
            [SGRRadioPlayer.shared stream:self metadata:title];
        }
    }
}

- (MPRemoteCommandHandlerStatus)remote:(MPRemoteCommandEvent *)event {
    dispatch_async(dispatch_get_main_queue(), ^{
        MPRemoteCommandCenter *remote = self->_session.remoteCommandCenter;
        if (!remote) return;
        SGRRadioPlayer *radio = SGRRadioPlayer.shared;
        BOOL pause = event.command == remote.pauseCommand || (event.command == remote.togglePlayPauseCommand && radio.active);
        [radio stream:self request:event.command == remote.stopCommand ? SGRRadioStopped : pause ? SGRRadioPaused : SGRRadioPlaying];
    });
    return MPRemoteCommandHandlerStatusSuccess;
}

- (void)interrupted:(NSNotification *)note {
    if ([note.name isEqual:AVAudioSessionInterruptionNotification]) {
        if ([note.userInfo[AVAudioSessionInterruptionTypeKey] unsignedIntegerValue] != AVAudioSessionInterruptionTypeBegan) return;
    } else if ([note.userInfo[AVAudioSessionRouteChangeReasonKey] unsignedIntegerValue] != AVAudioSessionRouteChangeReasonOldDeviceUnavailable) return;
    dispatch_async(dispatch_get_main_queue(), ^{
        [SGRRadioPlayer.shared stream:self request:SGRRadioPaused];
    });
}

- (void)ended:(NSNotification *)note {
    dispatch_async(dispatch_get_main_queue(), ^{
        [SGRRadioPlayer.shared stream:self changed:SGRRadioFailed];
    });
}

- (void)observeValueForKeyPath:(NSString *)keyPath ofObject:(id)object change:(NSDictionary *)change context:(void *)context {
    dispatch_async(dispatch_get_main_queue(), ^{
        if (!self->_player) return;
        if (self->_item.status == AVPlayerItemStatusFailed || self->_player.status == AVPlayerStatusFailed)
            [SGRRadioPlayer.shared stream:self changed:SGRRadioFailed];
        else [SGRRadioPlayer.shared stream:self changed:self->_player.timeControlStatus == AVPlayerTimeControlStatusPlaying
                                                      ? SGRRadioPlaying : SGRRadioBuffering];
    });
}

- (BOOL)activateAudio {
    AVAudioSession *audio = AVAudioSession.sharedInstance;
    if (![audio.category isEqual:AVAudioSessionCategoryPlayback] && ![audio.category isEqual:AVAudioSessionCategoryPlayAndRecord]) {
        AVAudioSessionCategory category = audio.category;
        _oldMode = audio.mode;
        _oldOptions = audio.categoryOptions;
        if (![audio setCategory:AVAudioSessionCategoryPlayback error:nil]) return NO;
        _oldCategory = category;
    }
    return [audio setActive:YES error:nil];
}

- (void)start:(NSURL *)url station:(NSString *)name {
    if (![self activateAudio]) {
        [SGRRadioPlayer.shared stream:self changed:SGRRadioFailed];
        return;
    }
    _name = name;
    _item = [AVPlayerItem playerItemWithURL:url];
    AVPlayerItemMetadataOutput *output = [[AVPlayerItemMetadataOutput alloc] initWithIdentifiers:nil];
    [output setDelegate:self queue:dispatch_get_main_queue()];
    [_item addOutput:output];
    [_item addObserver:self forKeyPath:@"status" options:NSKeyValueObservingOptionInitial context:NULL];
    _player = [AVPlayer playerWithPlayerItem:_item];
    [_player addObserver:self forKeyPath:@"timeControlStatus" options:0 context:NULL];
    [_player addObserver:self forKeyPath:@"status" options:NSKeyValueObservingOptionInitial context:NULL];
    NSNotificationCenter *notes = NSNotificationCenter.defaultCenter;
    for (NSString *event in @[AVPlayerItemFailedToPlayToEndTimeNotification, AVPlayerItemDidPlayToEndTimeNotification])
        [notes addObserver:self selector:@selector(ended:) name:event object:_item];
    for (NSString *event in @[AVAudioSessionInterruptionNotification, AVAudioSessionRouteChangeNotification])
        [notes addObserver:self selector:@selector(interrupted:) name:event object:AVAudioSession.sharedInstance];

    // Spotify owns the default info and command centers.
    _session = [[MPNowPlayingSession alloc] initWithPlayers:@[_player]];
    _session.automaticallyPublishesNowPlayingInfo = YES;
    [self publish:nil];
    MPRemoteCommandCenter *remote = _session.remoteCommandCenter;
    for (MPRemoteCommand *command in @[remote.playCommand, remote.pauseCommand, remote.togglePlayPauseCommand, remote.stopCommand]) {
        command.enabled = YES;
        [command addTarget:self action:@selector(remote:)];
    }
    [_player play];
    [_session becomeActiveIfPossibleWithCompletion:nil];
}

- (void)pause {
    [_player pause];
}

- (void)closeRestoringAudioCategory:(BOOL)restore {
    [NSNotificationCenter.defaultCenter removeObserver:self];
    [_item removeObserver:self forKeyPath:@"status"];
    [_player removeObserver:self forKeyPath:@"timeControlStatus"];
    [_player removeObserver:self forKeyPath:@"status"];
    if (_session) {
        _session.automaticallyPublishesNowPlayingInfo = NO;
        MPRemoteCommandCenter *remote = _session.remoteCommandCenter;
        for (MPRemoteCommand *command in @[remote.playCommand, remote.pauseCommand, remote.togglePlayPauseCommand, remote.stopCommand])
            [command removeTarget:self];
        _session = nil;
    }
    [_player pause];
    [_player replaceCurrentItemWithPlayerItem:nil];
    _player = nil;
    _item = nil;
    // Spotify may have adopted the same Playback category without changing its options.
    if (!restore || !_oldCategory) return;
    AVAudioSession *audio = AVAudioSession.sharedInstance;
    if ([audio.category isEqual:AVAudioSessionCategoryPlayback] && !audio.categoryOptions &&
        [audio.mode isEqual:AVAudioSessionModeDefault])
        [audio setCategory:_oldCategory mode:_oldMode options:_oldOptions error:nil];
}
@end
