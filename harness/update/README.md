# Updates harness

`SGUpdatePage()` and the launch notice on the simulator, running the real check against the repo's
GitHub Releases: the state rows, the changelog of every release newer than the build, the page
rebuilding itself when a check lands, and the sheet `SGWatchForUpdates()` brings up over a plain
screen. `page-check.sh` also drives the install controls with cached releases and stand-ins for
the Keychain, staging, signing and delivery; it never downloads or signs an app. Nothing of
Spotify's is needed, so the page looks as it does on the phone apart from the fonts, which Mod
Settings takes off Spotify's own list at runtime.

    ./build.sh [version]        # what the page believes it is running, 0.18.0 by default
    xcrun simctl install booted build/UpdateHarness.app
    xcrun simctl launch --console-pty booted com.vojta.updateharness [wipe] [notice] [recheck]

`wipe` clears what an earlier run stored, so it starts as a phone that has never checked does;
`notice` puts a plain screen up and watches for updates over it, the way the settings %ctor does
inside Spotify, and the sheet follows about seven seconds in -- a second run without `wipe` stays
quiet, because a release is told about once; `recheck` taps Check now five seconds in. A version behind the newest release (`0.18.0`)
shows the update and everything since; the newest one (`0.19.0`) shows "Up to date" and what went
into this build; an old one (`0.17.0`) shows several releases, newest first.

`releases` checks, without the network, what a reply and a stored list leave for the build: run it
built as `1.0.0` and as `1.0.0-beta.1`. A release build keeps no beta, neither from GitHub's reply
nor from a list a beta stored, and a reply of betas only reads "Up to date"; a beta keeps them. With
Include betas switched the other way, each keeps what the other would. A table of stored lists then
names the version offered with the switch on and off: beta to beta to release, a beta after a
release only with the switch on, never a version below the build's.

`versions` checks the ordering itself, including the chain 1.0.0-beta.1, 1.0.0-beta.2, 1.0.0,
1.0.1-beta.1, 1.0.1 and that no step back counts as newer.

`footers` uses cached releases without a network request and exits after checking that the Updates
page's action, notice, community and changelog sections all have no footer view and minimal footer height.

`community` uses the same cached releases on screen: the Community section sits over the changelog with its
Discord and Telegram rows, icons and subtitles, each row opens its link, and a check that lands keeps them.
It reads the English or Korean page, by `-spotifyglass.language 1` or `2`.

`cache-check` (build as `1.0.0-beta.35`) opens the real page over a recent beta.34 cache and answers
the build-change check with a local GitHub fixture that still lists only beta.34. It checks the intro
and notes for older, semantically equal and newer releases, and that a second check stays cached.
Run again with `cache-check legacy` for a cache with no recorded build.

`sh harness/update/page-check.sh` builds into a temporary directory and runs `footers`, `community` in both
languages and both `cache-check`s on its own simulator.
