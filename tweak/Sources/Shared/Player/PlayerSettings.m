// The player's settings that do not depend on the look: the lock screen widget's flags.
#import "Core/SGCore.h"
#import "Settings/SGModPage.h"
#import "PlayerSettings.h"
#import "DJQueue.h"
#import "SleepTimer.h"
#import "EpisodeStep.h"
#import "Shared/AnimatedArtwork/AnimatedArtwork.h"
#import "Shared/AnimatedArtwork/SGLockScreenPreview.h"
#import "Shared/LockScreenLyrics/LockScreenLyrics.h"
#import "Shared/Lyrics/Lyrics.h"

SGModSection *SGDJSettingsSection(void) {
    SGModRow *queue = SGSwitchRow(SGL(@"settings.dj.queue", @"DJ queue"),
        SGL(@"settings.dj.queue_detail", @"Show the DJ's upcoming tracks in the queue"), SGKeyDJQueue);
    SGModRow *button = SGSwitchRow(SGL(@"settings.dj.button", @"Next DJ Set button"),
        SGL(@"settings.dj.button_detail", @"Show Next DJ Set beside Edit in the DJ queue"), SGKeyDJQueuePickButton);
    button.waitsOn = SGKeyDJQueue;
    button.appliesAtOnce = YES;
    button.visible = ^BOOL { return SGEnabled(SGKeyDJQueue); };
    NSArray *modes = @[SGL(@"settings.dj.skip", @"Skip to next DJ segment"), SGL(@"settings.dj.request", @"Let DJ pick (request)")];
    SGModRow *action = SGPickRow(SGL(@"settings.dj.action", @"Next DJ Set action"),
        SGL(@"settings.dj.action_detail", @"Choose what the queue button does"), SGKeyDJQueueSetMode,
        modes, SGDJQueueSetModeSkip);
    SGSearchKeywords(action, [modes componentsJoinedByString:@" "]);
    action.appliesAtOnce = YES;
    action.visible = ^BOOL { return SGEnabled(SGKeyDJQueue) && SGEnabled(SGKeyDJQueuePickButton); };
    action.choiceNotes = @[SGL(@"settings.dj.skip_note", @"Start the next segment without sending a request."),
        SGL(@"settings.dj.request_note", @"Ask DJ for a new mix based on your taste. The request is sent in English.")];
    SGSearchKeywords(queue, SGL(@"settings.dj.keywords", @"AI DJ reorder remove upcoming tracks"));
    return SGNotedSection(SGL(@"settings.dj.section", @"DJ"), @[queue, button, action],
        SGL(@"settings.dj.footer", @"Reorder or remove tracks on Spotify's DJ queue page. Restart after changing DJ queue. The button and its action update immediately."));
}

SGModRow *SGEpisodeStepRow(void) {
    SGModRow *row = SGSwitchRow(SGL(@"settings.episode_step.title", @"Rewind after a pause"),
        SGL(@"settings.episode_step.subtitle", @"Podcasts and audiobooks rewind 5 seconds after 5 minutes, 10 after an hour and 15 after six hours. If a sleep timer stops an episode, Retrine offers to return to where you set it even with this off."), SGKeyEpisodeStep);
    return SGWithSymbol(SGAppliesAtOnce(row), @"gobackward");
}

// The sleep timer's fade, under either look and on every iOS: the Live Activity's Timer tab, the Sleep Timer
// shortcut and its control fade by it, and so does Spotify's own timer (Shared/Player/SpotifySleepTimer.m).
SGModSection *SGPlaybackRulesSection(SGModRow *blockedArtists, SGModRow *blockedSongs) {
    NSArray<NSString *> *fades = SGSleepTimerFadeNames();
    SGModRow *fade = SGMenuRow(SGL(@"settings.playback.timer_fade", @"Sleep timer fade-out"), fades,
                              ^NSString *{ return fades[(NSUInteger)SGSleepTimerFadeChoice()]; },
                              ^(NSInteger index) { SGSetInt(SGKeySleepTimerFade, index); });
    fade.subtitle = SGL(@"settings.player.sleep_fade.note", @"When Spotify’s own fade out is on in Labs, Spotify controls its own timer.");
    SGSearchIdentified(fade, SGKeySleepTimerFade);
    SGModRow *keepPaused = SGOptionRow(SGL(@"settings.player.keep_paused.title", @"Stay paused on skip"),
                                       SGL(@"settings.player.keep_paused.subtitle", @"Keep playback paused when skipping on this device"),
                                       SGKeyKeepPausedOnSkip);
    keepPaused.storeSwitch = ^(BOOL on) { SGSetKeepPausedOnSkip(on); };
    return SGNotedSection(SGL(@"settings.playback.rules", @"Playback"), @[keepPaused, fade, blockedArtists, blockedSongs],
                          SGL(@"settings.liveactivity.sleeptimer.footer", @"How long the sound fades before a sleep timer pauses Spotify: the one set from the Timer tab, the Sleep Timer shortcut or Control Center, and Spotify's own from the player's ⋯ menu."));
}

// Widget first: the line in place of the artist (on the Lyrics page too, the same switch) and Like and dislike,
// the one lock screen control a song gets, which the Artwork section's star takes the place of
// (Shared/AnimatedArtwork/LockScreenStar.x locks the flag off). Spotify's flags for podcasts, audiobooks and its
// own lock screen artwork stay on the All flags page: the Artwork section is the mod's.
UIViewController *SGLockScreenWidgetPage(void) {
    NSString *likeDislikeFlag = @"ios-feature-lockscreen.like_dislike_enabled";
    SGModRow *likes = SGFlagRow(SGL(@"settings.player.like_dislike.title", @"Like and dislike buttons"), likeDislikeFlag);
    likes.subtitle = SGL(@"settings.player.like_dislike.note", @"Off and locked while the star button switches artwork and lyrics");
    SGModRow *line = SGChoiceRow(SGL(@"settings.player.lyrics_line.title", @"Lyrics line"), SGL(@"settings.player.lyrics_line.subtitle", @"A line without a translation shows the original"),
                                 SGKeyLockScreenLyricsLine, @[SGL(@"settings.player.lyrics_line.choice.original", @"Original"), SGL(@"settings.player.lyrics_line.choice.translation", @"Translation")], SGLockScreenLyricsLineOriginal);
    line.visible = ^BOOL { return SGFlag(SGKeyLockScreenLyrics, NO); };
    line.appliesAtOnce = YES;
    return SGLockScreenPreviewPage(SGL(@"settings.player.lockscreen.title", @"Lock screen"), SGRestartNote, @[
        SGSection(SGL(@"settings.player.widget.header", @"Widget"), @[SGLockScreenLyricsRow(), line, likes]),
        SGSection(SGL(@"settings.player.artwork.header", @"Artwork"), SGLockScreenMotionRows()),
    ], likeDislikeFlag);
}
