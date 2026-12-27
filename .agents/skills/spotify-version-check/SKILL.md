---
name: spotify-version-check
description: >
  Check Retrine against a new Spotify version: sweep every class, selector and ivar the tweak hooks or calls
  against the new build's class dump, read a Spotify method's body from the binary when a selector is gone,
  discover or add a NativeDownloads Pixie target profile, and update the supported-version lists and docs.
  Use when Retrine moves to or adds a Spotify version, when a feature works on one version and not another,
  or when a selector or class the tweak needs has disappeared.
---

# Checking a new Spotify version

Spotify renames and removes Objective-C classes and selectors between versions. In Retrine a missing class
is easy to see: `SGRequireClasses` (`tweak/Sources/Core/SGLog.m`) only logs "class … not found, its hooks
are inactive" and the app still launches, so check the log. A selector the tweak *calls* is quieter: the
call sits behind `respondsToSelector:`, so a missing one does nothing and logs nothing. Sweep both.

A new version also needs a `NativeDownloads` target profile (Pixie offline patch sites), a class dump in
`notes/spotify-<ver>/data/`, updated version lists and docs. The version support flow is:

1. Obtain the decrypted IPA as `ipa/Spotify-<ver>.ipa` (the `retrine-spotify-new-version` routine does this
   with `ipatool-rs` download and FairPlay decryption; validate with `scripts/validate-ipa.py` and confirm
   `cryptid` 0).
2. Sweep the tweak's hooks and calls (below).
3. Discover the Pixie profile (below).
4. Run the phone check (below), update the version lists and docs, then commit.

## What 9.2.4 and 9.2.10 broke

| Version | Feature | Cause | How it showed |
|---|---|---|---|
| 9.1.88+ | Tabs of the mod's own (`SGOpenSpotifyURI`) | `-[SPTLinkDispatcherImplementation navigateToURI:options:interactionID:]` gone | A tap did nothing; the sweep missed it, since the selector is called, not hooked |
| 9.2.4 | Player gestures, blocked-artist skip | `SPTNowPlayingPlaybackControllerImplementation` gone (the controller is Swift only) | Nothing happened; the calls sat behind a nil controller. They now go to `SGPlayer()` when there is no controller |
| 9.2.4 | Redesigned playlist | The list class is `FTPPlaylistCollectionView`, was `FTPTouchCancellingCollectionView` | The hook sweep caught it |
| 9.2.4 | Redesigned player on a Free account | Reinvented Free is the now playing mode of every Free account, and no flag turns it off. Only `-[…ReinventFreeNpvService load]` registers it | Spotify's Free player drew over the redesign; `Redesigned/Player/PlayerFree.x` skips that `load` |
| 9.2.10 | Offline manager quota/counter | Fields moved behind pointers (`runtime-1.3.json`, `quota_indirect`) and the wrapper's ivar points at a holder (`manager_holder_offset`) | NativeDownloads profile/discovery failed until the pointer shape was described |

There is no `SGSpotifyUses92Architecture()` / `Core/SGSpotifyBuild.h` in this checkout. The real 9.2 split is
local: `Shared/AdBlock/AdNetwork.x` computes `premiumSplit` from the bundle version, `Shared/AdBlock/AdBlock.h`
documents that 9.2 has no `v1/customize`, and Pixie chooses `runtime-1.3.json` for pointer-indirected quota fields.

- The dump lists an Objective-C `-init` for a Swift class, but Swift code makes the object without calling it: a
  hook there never fires (tried on the Reinvented Free mode). Hook a method that is sent as a message, such as a
  service's `load`.
- A hooked selector that still exists can be off the path. Diff the class's selector list between the two dumps
  (`grep '\[Class ' notes/spotify-<ver>/data/di-objc-<ver>.txt | sort`), and for each new longer variant read
  the old one in the binary. 9.2.4 added
  `-[SPTEsperantoPlayer seekTo:relative:options:creatorTimestampPositionMs:ingestedTimestampPositionMs:]`:
  the older seeks still tail-call into it, so hooks on them fire, but the new `seekToIngested:options:` goes
  straight to it and passes them by.
- A report that a feature works on one version and not the next: run the feature on the simulator with the new
  version (`scripts/sim-build.sh`) before reading the binary.

## The sweep

Class dumps live in `notes/spotify-<ver>/data/` (gitignored): `di-objc-<ver>.txt` holds `-[Class selector]`
lines, `classes-<ver>.txt` every class name. The tool is `notes/spotify-9.2.0/tools/hook-sweep.py`; its
`VERSIONS` tuple names the two versions to compare. Set it to the last admitted build and the new one
(9.2.10 is admitted in `NativeDownloads/targets/spotify-9.2.10.json`). Copy the tools folder to
the new version's notes and change the two version strings, then prepare a scratch directory with
`<version>/Spotify`, `<version>/di.txt` from `xcrun dyld_info -objc`, and `<version>/ov.txt` from
`otool -arch arm64 -ov`:

    python3 -B notes/spotify-<ver>/tools/hook-sweep.py /tmp/<unique-audit-directory>

Extract the binaries into a fresh `mktemp -d /tmp/retrine-<ver>-audit.XXXXXX`, never into the repository. The
tool writes only the ignored research datasets under `notes/spotify-<ver>/data/` (`source-inventory.json`,
`sweep.json`, `di-objc-<ver>.txt`, `classes-<ver>.txt`, `runtime-metadata.json`).

The hook sweep does not check every call. Check these by hand, or extend the script:

    grep -rhoE 'respondsToSelector:@selector\(([^)]+)\)|NSSelectorFromString\(@"[^"]+"\)|@selector\([^)]+\)' tweak/Sources | sort -u
    grep -rhoE 'class_getInstanceVariable\([^,]+, "[^"]+"\)' tweak/Sources | sort -u

For each selector, find which class it is sent to in the code, then grep the new dump:

    grep -c '\[SPTLinkDispatcherImplementation navigateToURI:options:interactionID:\]' notes/spotify-<ver>/data/di-objc-<ver>.txt

A count of 0 on a selector that the old version had is a silent break. A Swift ivar (`class_getInstanceVariable`)
is not in the dump. Check it on the phone, or read the class's ivar list with `otool -ov` (below).

## Reading a method in the binary

When a selector is gone, read what the old version's method did. It is often a thin wrapper around one the new
version still has. Use Retrine's own decrypted base IPAs in `ipa/` only.

1. Unzip the binary outside the repo (`$TMPDIR`), then run the later steps there:

       repo=$PWD; mkdir -p "$TMPDIR/s<ver>" && cd "$TMPDIR/s<ver>"
       unzip -o -q "$repo/ipa/Spotify-<ver>.ipa" 'Payload/Spotify.app/Spotify'

2. Dump the Objective-C metadata once (about 170 MB, a minute) and find the class's method list:

       otool -arch arm64 -ov Payload/Spotify.app/Spotify > ov.txt
       grep -n 'name .* SPTLinkDispatcherImplementation$' ov.txt

   Under `baseMethods`, each entry has `name` (a selector reference), `types` and `imp`, and the address in
   parentheses is the absolute one. The list is relative, so the names are not printed. Match by `types`: a
   method of `v40@0:8@16q24@32` takes an object, a long and an object. A wrapper's `imp` is a few
   instructions before the next one's.

3. Disassemble the range with Xcode's `llvm-objdump` (`/usr/bin/objdump` ignores `--start-address` on this
   binary and prints from the top):

       xcrun llvm-objdump -d --arch=arm64 --start-address=0x109776338 --stop-address=0x109776350 Payload/Spotify.app/Spotify

4. Read the arguments: `x0` self, `x1` the selector, `x2` onward the arguments in order. A class reference
   loaded before an `init…` stub gives the class. Search `ov.txt` for the reference's address to name it.

## Discover the Pixie profile

`NativeDownloads/tools/discover_target.py` finds the native patch sites from the new IPA and prints a JSON
profile (or raises when a site cannot be proven):

    python3 -B NativeDownloads/tools/discover_target.py ipa/Spotify-<ver>.ipa > /tmp/spotify-<ver>.json

Compare it with the primary profile `NativeDownloads/targets/spotify-9.2.10.json` (and `runtime-1.3.json`), then add
`NativeDownloads/targets/spotify-<ver>.json`, update `NativeDownloads/tools/pixie_target.py` (the `V<ver>`
constant and `TARGETS`), and check that `NativeDownloads/tools/generate_target.py --target <ver> --check`
and the tests under `NativeDownloads/tests/` pass. Discovered profiles are marked non-primary.

## Phone check

Run the feature on an available physical iPhone after a clean sweep, using `scripts/with-phone 13pro ...`
and `scripts/phone.py` (13 Pro is the active test device; keep it silent with `gain 0`). If no device is
available, say so and leave the check open.

## After the sweep

- A fix for a new Spotify version leaves the code path of every version Retrine has code for unchanged where
  that path exists (the supported and likely-working versions in `App/Onboarding/Onboarding.h`).
- Update `SGSpotifyMadeFor`, `SGSpotifySupportedVersions` and `SGSpotifyLikelyWorksVersions` in
  `tweak/Sources/App/Onboarding/Onboarding.h`. When promoting a release base, align both `Makefile`
  defaults and the single `primary` flag in `NativeDownloads/targets/`, keeping the previous base supported.
  Update `README.md`, `README.en.md`, `README.cs.md`, the FAQs and user guides, `docs/pixie.md`,
  `docs/wireguard.md`, `NativeDownloads/README.md`, `.github/workflows/build-ipa.yml`, and the relevant tests
  and `scripts/test_workflows.py`.
- Check each fix on the phone and say which versions were run and which were not.
