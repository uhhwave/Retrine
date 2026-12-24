#!/usr/bin/env python3
"""One rule of each AutoMix area broken once, in a copy of the sources: automix-check.sh must fail on the check that
guards it.

    THEOS=$HOME/theos python3 harness/player/automix-mutation-check.py [--only NAME]
"""
import argparse
import os
import shutil
import subprocess
import sys
import tempfile
from pathlib import Path

HERE = Path(__file__).resolve().parent
SOURCES = HERE.parent.parent / "tweak" / "Sources"
MIX = "Redesigned/Player/PlayerMix.x"
COMMANDS = "Shared/AutoMix/SGTransitionCommands.x"
QUEUE = "Redesigned/Player/PlayerQueue.m"
PREVIEW = "Shared/AutoMix/AutoMixPreview.m"

IGNORE_TARGET = ("confirmsTarget(sg_latest, reportPosition, wall, rate) && ", "")

# The sliders' bands shared as one pair again: whichever slider lays out takes the pair into itself and places it anew.
SHARED_BANDS = [
    ("static SGRMixBands *bandsOf(UISlider *slider) {\n    return objc_getAssociatedObject(slider, &kBandsKey);\n}",
     "static SGRMixBands *sg_shared;\nstatic SGRMixBands *bandsOf(UISlider *slider) {\n    return sg_shared;\n}"),
    ("objc_setAssociatedObject(slider, &kBandsKey, bands, OBJC_ASSOCIATION_RETAIN_NONATOMIC);", "sg_shared = bands;"),
    ("    placeBand(bands.outgoing,", "    for (UIView *band in @[bands.outgoing, bands.incoming]) "
     "if (band.superview != slider) [slider insertSubview:band atIndex:0];\n    placeBand(bands.outgoing,"),
    ("    [sg_sliders addObject:slider];",
     "    static __weak UISlider *last;\n    if (last != slider) {\n        last = slider;\n        sg_generation++;\n    }\n"
     "    [sg_sliders addObject:slider];"),
]
HIDDEN_DRAWS = [("if (!sg_progressOn || !slider.window || hiddenUp(slider)) {", "if (!sg_progressOn) {")]

# (file, what is broken, each text replaced with its replacement, the check that must say WRONG)
MUTATIONS = [
    (MIX, "a completed close retains the waiting anchor",
     [("if (closed) {\n        _anchor = nil;\n        _renderCandidate = nil;\n"
       "        BOOL pastStart = _phase == MixWatching && _watchOccurrence == _occurrence &&\n"
       "            positionOf(sg_acceptedState) >= acquisitionStart(_plan);\n        if (_interrupted || pastStart) {",
       "if (closed) {\n        if (_interrupted) {")],
     "artwork a finished close cannot lend its B anchor to late C"),
    ("Redesigned/Player/PlayerArtwork.x", "prefetched cells must write again on-window",
     [("    clearReceipt(cell);\n    NSURL *writtenURL", "    clearReceipt(cell);\n    if (!bitmap.window) return nil;\n    NSURL *writtenURL")],
     "artwork a fresh off-window cell supplies its first outgoing snapshot"),
    ("Redesigned/Player/PlayerArtwork.x", "window removal discards even an intact rendered sleeve",
     [("%hook UIImageView\n- (void)setImage:", """%hook UIImageView
- (void)willMoveToWindow:(UIWindow *)window {
    if (self.window && self.window != window) {
        SGRMixPage *page = objc_getAssociatedObject(self, &kReceipt);
        if (page && objc_getAssociatedObject(page.cell, &kReceipt) == page) clearReceipt(page.cell);
    }
    %orig;
}
- (void)setImage:""")],
     "artwork intact B supplies its first cut after a completed drag"),
    ("Redesigned/Player/PlayerArtwork.x", "detached content is checked only on return",
     [("if (page && ![page.writtenURL isEqual:[SGStoredField contentURLOn:self]])",
       "if (page.bitmap.window && ![page.writtenURL isEqual:[SGStoredField contentURLOn:self]])")],
     "artwork round-trip content cannot snapshot after reopen"),
    ("Redesigned/Player/PlayerArtwork.x", "only stage-sized artwork proves a cell write",
     [("![config.coverURLs containsObject:writtenURL]", "![config.coverURLs.firstObject isEqual:writtenURL]")],
     "artwork 300px cell write proves A despite distinct xlarge artwork"),
    ("Redesigned/Player/PlayerArtwork.x", "close pending keeps the native sleeve hidden",
     [("for (UIView *view in lease.concealed) view.hidden = NO;",
       "if (!SGRPlayerClosePending()) for (UIView *view in lease.concealed) view.hidden = NO;")],
     "artwork native half drag displays the released sleeve"),
    ("Redesigned/Player/PlayerArtwork.x", "only the sleeves present at takeover are concealed",
     [("if (sg_coverKeptHidden) [UIView performWithoutAnimation:^{ concealMorphTilt(tilt); }];", "")],
     "artwork flying cover alone survives a half-page neighbor replacement"),
    ("Redesigned/Player/PlayerArtwork.x", "nonanimated updates have no outer fence",
     [("    pagerWillChange(self);\n    NSUInteger count", """    if (![UIView areAnimationsEnabled]) {
        %orig;
        return;
    }
    pagerWillChange(self);
    NSUInteger count""")],
     "artwork nonanimated outer batch holds B after its inner reload returns"),
    ("Redesigned/Player/PlayerArtwork.x", "content returning to B revives its stale receipt",
     [("if (page && ![page.writtenURL isEqual:[SGStoredField contentURLOn:self]]) clearReceipt(page.cell);", "(void)page;")],
     "artwork B to C to B without a bitmap write cannot hand back"),
    ("Redesigned/Player/PlayerArtwork.x", "model center ends the animated reload",
     [("    if ([objc_getAssociatedObject(pager, &kBatches) unsignedIntegerValue]) return nil;", ""),
      ("if ([view isKindOfClass:UICollectionViewCell.class] && view.layer.animationKeys.count) return nil;", "(void)view;"),
      ("CALayer *presented = cell.layer.presentationLayer;", "CALayer *presented = cell.layer;")],
     "artwork animated replacement cannot hand back over departing A"),
    ("Redesigned/Player/PlayerArtwork.x", "morph unhides the other half page",
     [("if (!sg_coverKeptHidden || ![tilt isDescendantOfView:sg_morphPager]) return;",
       "if (!sg_coverKeptHidden || tilt != showingTilt()) return;")],
     "artwork mid-page morph keeps each leased sleeve and shadow concealed"),
    ("Redesigned/Player/PlayerArtwork.x", "equal setter keeps the prior render generation",
     [("    clearReceipt(self);\n    SGRCoverConfiguration *config", """    SGRCoverConfiguration *prior = objc_getAssociatedObject(self, &kConfiguration);
    if (matchesTrack(prior, SGURIString(track.URI), SGTrackUID(track)) && [prior.coverURLs isEqual:SGRPlayerNativeCoverURLs(track)]) {
        %orig;
        return;
    }
    clearReceipt(self);
    SGRCoverConfiguration *config""")],
     "artwork equal A setter inside snapshot invalidates old pixels"),
    ("Redesigned/Player/PlayerArtwork.x", "proof needs an installed processing task",
     [("return bitmap && page.image && bitmap.image == page.image &&",
       "return [SGStoredField field:@\"imageProcessingTask\" on:bitmap.superview ofClass:NSOperation.class] && bitmap && page.image && bitmap.image == page.image &&")],
     "artwork B at item two hands back after its image task is cleared"),
    (MIX, "visibility first forgets the interrupted occurrence",
     [("if (!visible) [self interruptArtwork];",
       "if (!visible && (_lease || _phase == MixAcquiring)) [self endInto:_phase == MixOwningA || _phase == MixAcquiring ? MixWatching : MixReleased];")],
     "artwork reversed close rearms from the rebuilt sleeve"),
    ("Redesigned/Player/PlayerArtwork.x", "morph waits for evaluation to remove the stand-ins",
     [("        SGRPlayerMixMorphChanged(YES);\n        SGRPlayerReleaseArtwork(sg_lease);", "        SGRPlayerMixCoverLaidOut();")],
     "artwork morph removes an attaching plate and disc synchronously"),
    ("Redesigned/Player/PlayerArtwork.x", "native unhide waits one main turn",
     [("for (UIView *view in lease.concealed) view.hidden = NO;",
       "dispatch_async(dispatch_get_main_queue(), ^{ for (UIView *view in lease.concealed) view.hidden = NO; });")],
     "artwork a new next song hands the cover back"),
    ("Redesigned/Player/PlayerArtwork.x", "the reloading pager can hand back inside UIKit",
     [("objc_getAssociatedObject(pager, &kEditing) || SGRPlayerPagerMoving(pager)", "SGRPlayerPagerMoving(pager)")],
     "artwork reloading B cannot hand back inside the reload"),
    ("Redesigned/Player/PlayerArtwork.x", "accept any live URL at image assignment",
     [("!image || ![config.coverURLs containsObject:writtenURL]", "!image || !writtenURL")],
     "artwork A delivered under its old URL is not B"),
    ("Redesigned/Player/PlayerArtwork.x", "reuse preserves the previous configuration",
     [("- (void)prepareForReuse {\n    clearReceipt(self);\n    objc_setAssociatedObject(self, &kConfiguration, nil, OBJC_ASSOCIATION_RETAIN_NONATOMIC);",
       "- (void)prepareForReuse {")],
     "artwork old completion after reuse cannot restore proof"),
    (MIX, "unhide discards the interrupted outgoing plan",
     [("        _interrupted = _plan;", "        _interrupted = nil;")],
     "artwork unhide rearms once from the replacement pixels without a report"),
    (MIX, "the progress bar draws a window whose times are unknown",
     [("BOOL outgoing = facts.timesKnown && SGRMixTrackIs(", "BOOL outgoing = SGRMixTrackIs(")],
     "progress unknown times draw nothing"),
    (MIX, "the bands as they hung the phone: one pair for every slider, hidden ones included",
     SHARED_BANDS + HIDDEN_DRAWS,
     "progress three sliders, one shown: layout settles"),
    (MIX, "the shown sliders share one pair of bands",
     SHARED_BANDS,
     "progress two sliders shown: each its own bands, layout settles"),
    (MIX, "a hidden slider makes and places bands",
     HIDDEN_DRAWS,
     "progress hidden sliders do nothing"),
    (QUEUE, "the queue names a blend into a song that is not the first row",
     [("\n        || !SGRMixTrackIs(next, facts.toURI, facts.toUID)) return nil;", ") return nil;")],
     "queue facts for another pair"),
    (MIX, "a seek back leaves the cover hidden under a stage that stopped moving",
     [("if (position < acquisitionStart(_plan)) {\n            [self endInto:MixWatching];",
       "if (position < acquisitionStart(_plan)) {\n            [_link invalidate]; _link = nil;")],
     "artwork a seek back hands the cover back"),
    (MIX, "a stage keeps the cover hidden while the player is not seen, as long as it is in a window",
     [("|| !seen(pager)", "|| !pager.window")],
     "artwork a hidden player hands the cover back"),
    (MIX, "a stage keeps its plan after the facts named another next song",
     [("from && _phase == MixOwningA && sameTransitionFacts(_plan, sg_facts)", "from && _phase == MixOwningA")],
     "artwork a new next song hands the cover back"),
    ("Redesigned/Player/PlayerArtwork.x", "the mix follows the outgoing cell during paging",
     [("[pager.superview insertSubview:lease.plate aboveSubview:pager];", "[page.cover.superview insertSubview:lease.plate aboveSubview:page.cover];"),
      ("UIView *host = pager.superview;", "UIView *host = lease.plate.superview;"),
      ("rect.origin.x += CGRectGetMidX([pager convertRect:pager.bounds toView:host]) - CGRectGetMidX([cell convertRect:cell.bounds toView:host]);", "")],
     "artwork stationary during native paging"),
    (MIX, "a missed stage replays outgoing artwork after B lands",
     [("    UIImage *_toImage;", "    UIImage *_toImage, *_fromImage;"),
      ("\n    _toImage = nil;", "\n    _toImage = _fromImage = nil;"),
      ("    [self resumeIfReported];\n    [self readTracks:sg_acceptedState];",
       "    [self resumeIfReported];\n"
       "    SPTPlayerTrack *track = sg_acceptedState.track;\n"
       "    if (SGRMixTrackIs(track, facts.fromURI, facts.fromUID)) SGRLoadTrackCover(SGRPlayerTrackCoverURL(track, SGTrackAlbumURI(track), NO), ^(UIImage *image) {\n"
       "        if (sameTransitionFacts(self->_plan, facts)) self->_fromImage = image;\n    });\n"
       "    [self readTracks:sg_acceptedState];"),
      ("    if (!sameTransitionFacts(_plan, sg_facts) || (from && _watchOccurrence != _occurrence)) [self adopt:sg_facts];",
       "    if (to && _anchor && _phase == MixReleased && sameTransitionFacts(_plan, sg_arrived) && _fromImage && _toImage && "
       "positionOf(state) < _plan.inEnd && !stateHolds(state)) { [self acquire]; return; }\n"
       "    if (!sameTransitionFacts(_plan, sg_facts) || (from && _watchOccurrence != _occurrence)) [self adopt:sg_facts];"),
      ("    return [self eligibleState:state] &&", "    if (_plan && sameTransitionFacts(_plan, sg_arrived) && SGRMixTrackIs(state.track, _plan.toURI, _plan.toUID)) "
       "return !heldBack(page.cover) && SGRPlayerPageMatches(page, sg_playURI, sg_playUID);\n    return [self eligibleState:state] &&"),
      ("eligible ? [page.cover snapshotViewAfterScreenUpdates:NO] : nil",
       "eligible ? (_plan == sg_arrived ? [[UIImageView alloc] initWithImage:_fromImage] : [page.cover snapshotViewAfterScreenUpdates:NO]) : nil"),
      ("if (eligible && (page != _renderCandidate || !page.cover.layer.presentationLayer))",
       "if (eligible && _plan != sg_arrived && (page != _renderCandidate || !page.cover.layer.presentationLayer))"),
      ("_occurrence != _watchOccurrence || !playing(_plan.fromURI, _plan.fromUID) || !sameTransitionFacts(_plan, sg_facts) || stateHolds(sg_acceptedState)",
       "(!sameTransitionFacts(_plan, sg_arrived) && (_occurrence != _watchOccurrence || !playing(_plan.fromURI, _plan.fromUID) || !sameTransitionFacts(_plan, sg_facts))) || stateHolds(sg_acceptedState)"),
      ("    _phase = MixOwningA;", "    if (_plan == sg_arrived) _blendOccurrence = _occurrence;\n    _phase = _plan == sg_arrived ? MixBlendingB : MixOwningA;")],
     "artwork missed acquisition never replays A"),
    (MIX, "acquisition waits for the shortened clock to end",
     [("return MAX(0, plan.outStart - kAcquisitionLeadSeconds);", "return plan.outStart;")],
     "artwork acquires before outStart"),
    (MIX, "the acquisition lead starts the fade early",
     [("MIN(position, state.duration) - _plan.outStart", "MIN(position, state.duration) - acquisitionStart(_plan)")],
     "artwork pre-cut still matches A"),
    (MIX, "completion exposes A before the pager lands on B",
     [("if (now >= _settleDeadline)", "if (_phase == MixHoldingB)")],
     "artwork holds opaque B over a late pager"),
    (MIX, "layout eagerly snapshots before claiming acquisition",
     [("    [sg_mixStage wake];", "    [sg_mixStage evaluate];"),
      ("    if (_installing && _phase != MixAcquiring) { [self wake]; return; }", ""),
      ("    _phase = MixAcquiring;\n    uint64_t token = ++_session;", "    uint64_t token = _session;"),
      ("    if (_phase != MixAcquiring || token != _session) return;\n    if (eligible", "    if (eligible"),
      ("    if (_phase != MixAcquiring || token != _session) return;\n    SGRMixPage *current",
       "    if (_phase != MixWatching || token != _session) return;\n    _phase = MixAcquiring; token = ++_session;\n    SGRMixPage *current")],
     "artwork one acquisition survives synchronous cover layouts"),
    ("Redesigned/Player/PlayerArtwork.x", "a rendered cell alone identifies the track",
     [("return matchesTrack(page.configuration, uri, uid);", "return page != nil;")],
     "artwork shared artwork URL cannot identify another track"),
    (MIX, "a replacement cell proves B landed",
     [("SGRPlayerPageMatches(settled, sg_playURI, sg_playUID ?: _plan.toUID)", "(settled.cover && settled.cover != _anchor.cover)")],
     "artwork reloaded A at item zero never flashes red"),
    (COMMANDS, "a delayed command ignores the change of playing occurrence",
     [("BOOL deliverArtwork = current && issued.epoch == sg_clock.epoch && sg_artwork;",
       "uint64_t deliveryEpoch = sg_clock.epoch;\n        BOOL deliverArtwork = current && sg_artwork;"),
      ("sg_artwork(issued.epoch, issued.serial);", "sg_artwork(deliveryEpoch, issued.serial);")],
     "artwork stale A command leaves B advancing over native A"),
    ("Redesigned/Player/PlayerArtwork.x", "geometry waits for settlement",
     [("    CGRect rect = [cell convertRect:geometry.localRect toView:host];",
       "    if (SGRPlayerObservePage(pager) != page) return;\n    CGRect rect = [cell convertRect:geometry.localRect toView:host];")],
     "artwork B geometry stays stationary before settlement"),
    ("Redesigned/Player/PlayerArtwork.x", "B geometry takes the moving cell's horizontal position",
     [("rect.origin.x += CGRectGetMidX([pager convertRect:pager.bounds toView:host]) - CGRectGetMidX([cell convertRect:cell.bounds toView:host]);", "")],
     "artwork B geometry stays stationary before settlement"),
    (MIX, "mapping invalidation immediately releases the blend",
     [("if (manual || held ||", "if (!SGRPlayerObservePage(pager) || manual || held ||")],
     "artwork reloadData during the blend never uncovers A"),
    ("Redesigned/Player/PlayerArtwork.x", "a tail append revokes the lease",
     [("- (void)insertItemsAtIndexPaths:(NSArray *)paths {\n    duringEdit", "- (void)insertItemsAtIndexPaths:(NSArray *)paths {\n    SGRPlayerMixStageLostCover();\n    duringEdit")],
     "artwork tail edit leaves the owned pixels in place"),
    (MIX, "the synchronous visibility notification starts acquisition from layout",
     [("selector:@selector(visibilityChanged) name:SGRPlayerVisibilityDidChangeNotification",
       "selector:@selector(evaluate) name:SGRPlayerVisibilityDidChangeNotification")],
     "artwork visibility layout never takes a snapshot"),
    (MIX, "a replacement in A's slot is assumed to have rendered",
     [("if (eligible && (page != _renderCandidate || !page.cover.layer.presentationLayer))", "if (NO)")],
     "artwork replacement A is not snapshotted in its first frame"),
    (COMMANDS, "forward seeks enable restart from an in-flight report",
     [("issued.restartable = isfinite(issued.target) && issued.target < issued.restartBefore;",
       "issued.restartable = isfinite(issued.target);"),
      IGNORE_TARGET,
      ("sg_latest.target < outStart;", "YES;")],
     "artwork forward seek ignores the in-flight pre-cut report"),
    (MIX, "both UIDs must be present for the incoming occurrence",
     [("&& compatibleUID(uid, sg_playUID);", "&& (uid == sg_playUID || [uid isEqual:sg_playUID]);")],
     "artwork incoming UID supplied at playback keeps the blend"),
    (MIX, "a different known queue UID can complete the blend",
     [("&& compatibleUID(uid, sg_playUID);", ";")],
     "artwork same URI with a different known UID is not B"),
    (MIX, "an unanchored watcher sleeps until the acquisition window",
     [("[self waitSeconds:_anchor ? wait : MIN(wait, kHeldRetry)];", "[self waitSeconds:wait];")],
     "artwork silently settled A anchors before the lead"),
    (COMMANDS, "acknowledging a restart changes the command epoch",
     # Acknowledging a delivered seek drops the newer intent still waiting on main.
     [("static SGCommandIntent sg_latest;", "static SGCommandIntent sg_latest, delivered;"),
      ("if (deliverArtwork) sg_latest.delivered = YES;",
       "if (deliverArtwork) { sg_latest.delivered = YES; delivered = sg_latest; }"),
      ("    if (*distinct) ++sg_clock.sequence;",
       "    if (*distinct) ++sg_clock.sequence;\n"
       "    if (currentIntent && !sg_latest.delivered && delivered.epoch == epoch && delivered.restartable && "
       "fresh && wall > delivered.issueWallTime && confirmsTarget(delivered, reportPosition, wall, rate)) sg_latest = delivered;")],
     "artwork intervening restart report cannot drop the subsequent forward command"),
    (COMMANDS, "adopting facts changes the command epoch",
     [("static SGCommandIntent sg_latest;", "static SGCommandIntent sg_latest;\nstatic uint64_t revision;"),
      ("sg_clock.restartBefore = position;", "++revision; sg_clock.restartBefore = position;"),
      ("    sg_latest = issued;", "    uint64_t captured = revision;\n    sg_latest = issued;"),
      ("BOOL current = issued.serial", "BOOL current = captured == revision && issued.serial")],
     "artwork cancellation survives same-occurrence fact loss and revision"),
    (COMMANDS, "the last delivered intent overrides the latest issued intent",
     [("        BOOL current = issued.serial", "        if (issued.epoch == sg_clock.epoch && issued.serial != sg_latest.serial) sg_latest = issued;\n        BOOL current = issued.serial")],
     "artwork older queued block cannot revive its superseded restart"),
    (COMMANDS, "delivery sequence alone establishes source freshness",
     [("sg_clock.sequence > sg_latest.watermark && fresh && wall > sg_latest.issueWallTime",
       "sg_clock.sequence > sg_latest.watermark && *distinct")],
     "artwork late delivery of a pre-command target sample cannot restart"),
    (COMMANDS, "any fresh early sample can acknowledge the seek",
     [IGNORE_TARGET],
     "artwork fresh but incompatible pre-seek trajectory cannot restart"),
    (COMMANDS, "relative target is recomputed from the delivery-time player state",
     [("dispatch_block_t apply = ^{", "dispatch_block_t apply = ^{\n"
       "        extern SPTPlayerState *SGPlayerState(void);\n        SPTPlayerState *state = SGPlayerState();\n"
       "        double late = position + (relative == 1 ? state.duration : state.isPaused ? state.positionAsOfTimestamp : state.position);"),
      ("if (deliverArtwork) sg_latest.delivered = YES;",
       "if (current && (relative == 1 || relative == 2)) {\n"
       "            sg_latest.target = late; sg_latest.restartable = late < sg_latest.restartBefore;\n"
       "        }\n        if (deliverArtwork) sg_latest.delivered = YES;")],
     "artwork relative target is not counted twice after its report"),
    (COMMANDS, "project the seek base at unit speed",
     [("sg_clock.position + issued.rate * MAX(", "sg_clock.position + MAX(")],
     "artwork relative projection uses the sampled double speed"),
    (MIX, "a paused clock advances at the transport speed",
     [("rate = !state || stateHolds(state) || speed <= 0 ? 0 : speed", "rate = speed")],
     "artwork elapsed media time does not advance a paused seek base"),
    ("Shared/Player/PlayerState.x", "ticket alone settles conflicting reports",
     [("if (conflict && [player respondsToSelector:@selector(state)])", "if (NO)")],
     "reports conflict publishes the snapshot not the winning callback"),
    ("Shared/Player/PlayerState.x", "global wall maximum vetoes playback",
     [("    BOOL newer = ticket > sg_publishedTicket;", "    if (wall < sg_publishedWall) return;\n    BOOL newer = ticket > sg_publishedTicket;")],
     "reports unavailable player falls back to newer ingress on rollback"),
    ("Shared/Player/PlayerState.x", "later stamp overrides a clock reset",
     [("    if (conflict && [player respondsToSelector:@selector(state)]) {",
       "    if (conflict && !newer) { sg_publishedWall = wall; publish(state); return; }\n    if (conflict && [player respondsToSelector:@selector(state)]) {")],
     "reports pre-reset high stamp cannot undo the authoritative clock"),
    (COMMANDS, "mix rejects reports after clock rollback",
     [("    return epoch;", "    if (rollback && sg_artwork) sg_artwork(epoch, 0);\n    return epoch;")],
     "artwork clock rollback advances the active mix"),
    (MIX, "a recreated equivalent transition tears down the owned stage",
     [("if (a == b) return YES;", "return a == b;")],
     "artwork equivalent B-to-C facts keep the acquired stage"),
    (COMMANDS, "use the last positive duration after invalidation",
     [("        sg_clock.durationValid = validDuration;", "        if (validDuration) sg_clock.durationValid = YES;")],
     "artwork invalidated duration cannot supply an end-relative target"),
    (COMMANDS, "reuse the old position for another relative command",
     [("    sg_latest = issued;\n    sg_clock.positionValid = NO;", "    sg_latest = issued;")],
     "artwork a second relative seek has no base before a report"),
    (COMMANDS, "off-main relative seeks cannot restart",
     [("command(position, relative);", "if (relative && !NSThread.isMainThread) command(INFINITY, 0);\n    else command(position, relative);")],
     "artwork off-main relative seek-back rearms A"),
    (MIX, "the outgoing URI wins after the second occurrence arrives",
     [("        from = from && _occurrence == _watchOccurrence;\n"
       "        to = to && _occurrence != _watchOccurrence && (_phase == MixOwningA || _occurrence == _blendOccurrence);",
       "        to = to && !from;")],
     "artwork second occurrence of the same URI advances the dissolve"),
    (PREVIEW, "the preview's overlap ignores Blend length",
     [("length = off ? 0 : _shown.seconds;", "length = off ? 0 : 5;")],
     "preview crossfade 1 s, changed in Spotify's settings"),
]


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--only", choices=[mutation[1] for mutation in MUTATIONS], action="append",
                        help="rerun a failed mutation without repeating valid passes")
    only = parser.parse_args().only
    failed = False
    for source, name, edits, guard in MUTATIONS:
        if only and name not in only:
            continue
        with tempfile.TemporaryDirectory(prefix="player-automix-mutation.") as work:
            sources = Path(work) / "tweak" / "Sources"
            shutil.copytree(SOURCES, sources)
            (Path(work) / "NativeDownloads").symlink_to(HERE.parents[1] / "NativeDownloads", target_is_directory=True)
            target = sources / source
            text = target.read_text()
            missing = [original for original, _ in edits if text.count(original) != 1]
            if missing:
                print("mutation %r: the text to break is not in %s once: %r" % (name, source, missing))
                failed = True
                continue
            for original, broken in edits:
                text = text.replace(original, broken)
            target.write_text(text)
            env = dict(os.environ, SRC=str(sources), SIMCTL_CHILD_HARNESS_MUTATION_GUARD=guard)
            run = subprocess.run(["sh", str(HERE / "automix-check.sh")], env=env,
                                 stdout=subprocess.PIPE, stderr=subprocess.STDOUT, text=True)
            caught = run.returncode != 0 and "mutation detected" in run.stdout and any(
                guard in line and line.endswith("-- WRONG") for line in run.stdout.splitlines())
            print("mutation %r: %s" % (name, "caught by \"%s\"" % guard if caught else "NOT CAUGHT"), flush=True)
            if not caught:
                print(run.stdout, flush=True)
                failed = True
    print("automix mutations: %s" % ("FAIL" if failed else "PASS"))
    return 1 if failed else 0


if __name__ == "__main__":
    sys.exit(main())
