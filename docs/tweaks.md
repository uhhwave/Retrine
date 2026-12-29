# Retrine Architecture & Module Map

Retrine is an Objective-C, Swift, and Logos Theos tweak injected into the decrypted Spotify iOS app, paired with optional app extensions (`LiveActivity`, `AppGroups`, Safari `Open in Retrine`), native download integration (`NativeDownloads`), and an optional app-local WireGuard/proxy engine (`WireGuard`).

## Repository Layout

| Path | Responsibility |
|---|---|
| `tweak/` | Theos tweak project (`Makefile`, `control`, `Retrine.bundle` localizations/assets, `CloverShaders/`, `Sources/`). |
| `tweak/Sources/` | Layered tweak implementation compiled automatically by `tweak/Makefile`. |
| `extension/` | iOS app extensions (`LiveActivity/` WidgetKit extension, `AppGroups/` shared container dylib, Safari extension). |
| `NativeDownloads/` | Optional native offline download integration and Spotify binary profile/patch tooling. |
| `WireGuard/` | Optional Go/C app-local WireGuard & proxy transport bridge (`libsgwg.dylib`), enabled when `WIREGUARD=1`. |
| `vendor/` | Vendored third-party libraries: `audio/` (`libbs2b`, EEL2 DSP static library), `clover-wgsl/` (WGSL-to-Metal compiler static library), and debug inspection tooling. |
| `harness/` | Host, Mac Catalyst, and iOS Simulator verification harnesses selected by `scripts/harness-plan.py`. |
| `scripts/` | Build/signing pipeline (`pipeline.sh`, `install.sh`), repo checks (`check-layers.sh`, `check-strings.py`, `check-repo-rules.py`), and harness planner (`harness-plan.py`). |
| `plist/` | `Info.plist` overrides merged during IPA packaging. |
| `icons/` | Alternate app icons bundled into the IPA and generator assets. |
| `docs/` | Developer documentation (`tweaks.md`, `wireguard.md`, `pixie.md`) and screenshots. |

## Layer Rules

`scripts/check-layers.sh` and `scripts/check-repo-rules.py` enforce strict one-way imports across `tweak/Sources/`:

```text
Headers (-1)
Core (0), Diagnostics (0)
  └── Settings (1)
        └── Shared (2)
              ├── Native (3)       [active only when Redesigned UI is OFF]
              └── Redesigned (3)   [active only when Redesigned UI is ON]
                    └── App (4)    [composes all layers]
```

- `Native/` and `Redesigned/` never import each other.
- Every `.x` hook in `Native/` and `Redesigned/` must guard its `%ctor` with `SGNativeUI()` or `SGRedesignedUI()`.
- `Settings/` may import only `Core/`, `Headers/`, and the two `NativeDownloads` page contract headers (`SGPage.m` only).
- Only `App/` may import across all layers.

---

## `tweak/Sources/` Module Map

### `Headers/`
Minimal reverse-engineered Spotify class/protocol headers declaring only the selectors Retrine calls (`SPTPlayer.h`, `SPTNowPlayingPlaybackController.h`, `SPTEncoreIconView.h`, `SPTLinkDispatcherImplementation.h`, `SPTLocalAVAssetImageLoaderRequest.h`).

### `Core/`
Foundational infrastructure shared by every layer:
- **Preferences, mode & flags:** `SGPrefs`, `SGUIMode`, `SGFlagForce`, `SGOptionalWork`, `SGDataRoot`, `SGCounterStore`, `SGFileHash`, `SGLocalize`, `SGLog`.
- **UI & rendering primitives:** `SGGlass`, `SGLegacyGlass`, `SGGlassTouch`, `SGBackdrop`, `SGViewTree`, `SGTopController`.
- **Runtime hooking:** `SGRebind` (Mach-O symbol rebinding helpers).
- **Translation archives (`Core/TranslationStore/`):** Bounded ZIP32 reader/writer for translation backup import/export without extracting archive paths.

### `Diagnostics/`
Debug-only instrumentation compiled into FLEX/driver builds (`SG_DRIVER=1`): screen/view-tree dumps (`Diagnostics.x`), HTTP phone driver & auth (`Driver.m`, `SGDriverAuth`, `SGDriverCommand`), player-state inspection (`PlayerState.x`), scene-connection diagnostics (`SceneConnect.x`), and main-thread hang sampling (`SGHangSampler`).

### `Settings/`
Retrine Settings UI framework shared across layers: `SGPage` (page hosted on Spotify's navigation stack), `SGModPage` (declarative sections, switches, choices, sliders, links, conditional visibility), `SGPageStyle` (system Settings styling), `SGSettingsSearch` / `SGSettingsIndex`, `SGGlowSwitch`, `SGMarquee`, `SGEffectiveAccent`, `SGLikedColor`.

Mod Settings groups pages under headings. A page row can show a current `value` beside its chevron. `SGSettingsSearch` floats over the player and follows it into the minimized tab bar. `SGSettingsIndex` reads the actual pages incrementally, including picture choices, keywords and Korean initials. An empty field shows recent destinations, not saved queries. Results show the path to each setting; tapping opens its page or highlights its row.

`SGPictureRow` shows choices as cards (`SGPictureCell`), scrolling sideways when necessary. Album and playlist covers, app icons and player backgrounds use these rows. `SGRMiniatures` also draws thumbnails and pairs of Off/On pictures for switches with an ⓘ. `SGRAccentSwatches` keeps the redesign's automatic accent, saved custom color and recent colors. A slider's `neutral` marks the standard value and catches the thumb near it. `leadWithPreview:below:` pins the preview unless space or accessibility navigation requires it to scroll.

`SGRestartNote` marks a page or section, not visible text. `SGNeedsRestart` and `SGAppliesAtOnce` mark individual exceptions. A custom writer calls `SGRestartWillChange` before storing; a row's `willChange` can limit the comparison to the part read at launch. `SGRestartBar` counts distinct changed settings, drops reverted changes and offers a restart above the player. Editing a setting does not prompt for a restart.

Mod Settings → API keys groups Gemini, Claude, OpenAI-compatible services, DeepL, Spicy Lyrics and Deezer with their existing credential editors. Model, thinking, connection tests and timeout live there too. Keys stay in the Keychain and out of settings backups. Lyrics → Translation & AI keeps automatic translation, prompts, on-device translators, Bing, Google Translate and saved translations.

### `Shared/`
Features that work identically under both Native and Redesigned UI (plus top-level `SGMediaClock.h`, `SGPrivateMediaFile.h`, and `SGSwiftBridge.h`):

| Module | Responsibility |
|---|---|
| `Account/` | Per-account scoping (`SGAccountScope`) isolating account-bound caches and metadata across logins. |
| `AdBlock/` | Ad hiding, upsell filtering, Premium capability flags, and protobuf message patching. |
| `AlbumQueue/` | Album header `⋯` actions, tracklist queue additions, and album metadata helpers. |
| `AlbumSearch/` | In-album track filtering and search bar integration. |
| `AnimatedArtwork/` | Spotify Canvas and Apple Music animated album cover fetching, caching, playback, and list-cover hooks. |
| `AppIcon/` | Alternate home-screen app icon selection and UI. |
| `ArtistBlock/` | Blocked artists and individual songs. Track sheets and the player toggle a song by track URI, independent of the artist switch. Playback settings list both with swipe-to-unblock. `ArtistSkip.x` checks each playback occurrence, including manual picks, and limits skips to five in ten seconds. |
| `ArtistProfile/` | Custom artist profile headers/avatars/animated clips, identity resolution, storage (`SGArtistProfileStore`), and profile menu hooks. |
| `ArtworkManager/` | Local custom cover inventory, library/folder artwork binding (`SGArtworkItems`, `SGFolderCovers`), rendering, and studio backend. |
| `AudioEffects/` | Real-time audio DSP engine (`SGDSPEngine`): graphic EQ, AutoEq, Convolver (IR), reverb, crossfeed (`libbs2b`), Liveprog (EEL2), and presets. The Ambient sound card mixes generated rain, waves, wind or white/pink/brown noise at its own level after the music-only haptics tap and before balance, limiting and the sleep fade. |
| `AutoMix/` | Unified settings and bridge for Spotify Automix and crossfade controls. |
| `Connect/` | Local-network Spotify Connect device discovery workaround for re-signed IPAs, plus `CastScan.x` to skip background Google Cast polling when no Cast session is active. |
| `ContextMenu/` | Parsing, hiding, and reordering Spotify `⋯` context menu rows. |
| `CustomVideo/` | User-selected photo/video custom artwork storage (`CustomVideoStore`) and muted `AVPlayer` playback (`CustomVideoPlayback`). |
| `Flags/` | Spotify remote-config flag overrides (`Flags.x`) and IPA-extracted flag catalog (`SGFlagList.m`, gitignored). |
| `Fonts/` | Downloadable SIL OFL font library and font registration for lyrics/UI styling. |
| `Gestures/` | Hold-to-speed-up player cover gestures and double-tap zone configuration (Like adds to Liked Songs, never removes). Double tap and hold on the tabs and the now playing bar (`TapActions.x`, `TapActionStore.m`): none by default, stored by tab identity; a single tap waits 0.3 s only where a double tap is set, and holding Home stays Mod Settings. Each look wires its own tabs; the now playing bar is hooked here. |
| `GlassNotice/` | Main-thread translucent status notices for Retrine-owned actions. |
| `Haptics/` | Control haptics, background-capable iOS Music Haptics integration, and `SpotifyISRC.m` (coalesced shared Spotify track ISRC metadata lookup). |
| `HeadGestures/` | AirPods head-motion (nod/shake) playback controls. |
| `Keyboard/` | Hardware keyboard shortcuts and stepped volume controls. |
| `LikedSongs/` | Liked Songs multi-selection, search, artist track listing, and saved-state markers. |
| `ListeningStats/` | On-device listening play counter, history aggregation, and statistics UI. |
| `LiveActivity/` | Live Activity and Dynamic Island state publisher for current lyrics, queue, and controls. |
| `LocalFiles/` | Local audio file import, folder/artist/album browsing, and local `.lrc`/`.ttml`/`.xml`/`.txt` lyrics import (`LocalLyrics`). |
| `LockScreenLyrics/` | Lock Screen / Now Playing single-line lyrics and metadata. On iOS 26 and later, Lock screen → Lyrics style previews five ways to show a line when there’s no moving artwork. Still (default) and Animated use the selected layout and background. Poster uses bold type on the cover’s dominant color, Record puts the cover on a record above serif lettering, and Chat shows sent and received bubbles. In these three styles, a translation replaces the next line when available. |
| `Lossless/` | Streaming quality controls and local FLAC/ALAC lossless stream replacement matching. |
| `Lyrics/` | Core karaoke data model (`SGKaraokeLine`, `SGKaraokeWord`), timing clock (`KaraokeTiming`), offline store (`LyricsStore`), language detection, offline romanization and furigana (`Romanise`), and `KaraokeSource.x`. Words fold CJK radicals to ordinary kanji without shifting timed ranges. Furigana follow a matching source pronunciation or use the Japanese tokenizer, leaving kana between kanji runs unmarked. |
| `LyricsBackground/` | Shared CPU fallback background renderer used by Lock Screen artwork and Lyrics PiP. |
| `LyricsMeanings/` | Song line annotations and cultural/meaning lookup (`Meanings.m`). |
| `LyricsPiP/` | Opt-in Picture-in-Picture synced lyrics overlay (with pronunciation and translation). |
| `LyricsSources/` | Multi-provider synced lyrics orchestration: walk lifecycle/scheduling/recovery (`LyricsSources.m`), shared models (`LyricsModels`), invocation/timeout management (`LyricsInvocation`), result ranking/merging (`LyricsRanking`), track metadata & availability cache (`LyricsTrackMetadata`), credit registry (`LyricsCreditRegistry`), LRCLIB/ALSong pins (`LyricsPins`), host health/rate-limiting (`LyricsHosts`), bounded HTTP transport (`LyricsRequest`, `SGBoundedRequest`), manual source picker (`LyricsPick`), TTML/LRC/YAML parsers (`SGTTML`, `TTMLResult`, `Lyricsfile`, `SongMatch`), Spotify request hook (`LyricsHook.x`), and 18 provider adapters. AMLL TTML DB (CC0) follows BiniLyrics by default, sends only the Spotify id, remembers misses for an hour and rejects sheets over four seconds longer than the recording. Retrine views receive the first timed lines immediately and crossfade to better word-timed results when the search completes, showing "Looking for lyrics" while a lookup is in flight. |
| `LyricsSources/LyricsWords.m` | Fill in censored words (on by default) reuses walk and picker answers and asks other enabled sources one at a time. `LyricsWordMatch.m` aligns text and clock snapshots off main within eight seconds, checking visible letters, length (except the four-star placeholder) and neighbours. Main applies the substitutions to current lines, preserving timing, credit and annotations. Imported lyrics are excluded. Retrine's v1 store keeps both versions; Pixie's Spotify projection always keeps source words. Corrections retain their original keys. Translations, AI pronunciations and notes distinguish filled variants while retaining the original text as a fallback. Only Spotify's page can wait, at most two seconds after its response; later changes appear there on its next request. |
| `LyricsTranslation/` | On-device and API-backed lyric translation (Apple Translation, Apple Intelligence, Google, Bing, DeepL, Gemini, Claude, OpenAI-compatible), memoization, and request builders. |
| `MusicRecognition/` | User-started ambient song identification, Spotify links, live lyrics with a separate clock, and 30 recent matches on this device. The microphone stops before matching. ShazamKit receives a signature; only saving a device-only AudD key enables sending an audio clip to AudD, directly or on ShazamKit service failure. |
| `Navigation/` | Custom tab-bar "Add a Tab" configuration shared across UI modes, the bar's tabs by identity (`BarTabs.m`), taps passed on to Spotify's items (`TabRoute.m`), and the Start page (`StartPage.x`): the picked tab is tapped once the bar has it, first page of a launch only. A link, notification, activity or shortcut drops it, so does the first touch or page opened, and a tab that is not on the bar within 5 s or opens no page. |
| `Pixie/` | Bridge between Pixie native offline downloads and automatic offline lyrics persistence. |
| `PlanLabel/` | Cosmetic customization of the Account settings plan label. |
| `Player/` | Shared player state observer (`PlayerState`), playback speed/pitch engine (`SpeedPitch`), audio quality badge, DJ queue controls, sleep timer, progress-bar/display-link step throttling (`ProgressBarSteps.x`), under-player infinite-animation pausing (`UnderPlayer.x`), and track metadata hooks. Premium, ads & privacy → Podcasts → Trim silence (off by default) shortens long pauses in local podcast and audiobook playback. `SGTrimSilence` reads ahead only in quiet passages, backs off on short pulls, and reports delivered plus cut frames to the playback clock, not buffered frames. Listening time saved stays on the device. Picture in Picture (`VideoPiP.x`, `spotifyglass.pictureInPicture`) enables Spotify’s own player videos by default from the next video, yielding to custom video and lyrics PiP. After reset Spotify decides. |
| `Privacy/` | Telemetry endpoint blocking (`Privacy.x`) and share-link tracking parameter stripping. |
| `SceneSession/` | Startup guard (`SceneSession.x`) clearing corrupted saved SwiftUI scene sessions to prevent launch crashes. |
| `ShaderPort/` | Metal/WGSL shader runtime (`SGShaderPortEngine`), WGSL draft compiler bridge (`Draft.m`), store/import, native Core Graphics/Core Text Lock Screen lyric cards (480×640, bundled designs and basic CSS hints for imports), 6-second shader clips, and thermal/low-power throttling. |
| `Sing/` | Karaoke and Stage share the on-device model loader and `SGSingEngine`. `SGSingSeparator` runs Best quality (Mel-Band RoFormer), Light, Instruments (SCNet) or Combined (Best quality, then SCNet lazily on the residual only while an instrument level or stage/page needs it). Saved songs with cached separation skip loading a model while resting. `SingParts` follows timed lyrics for duets, backing vocals and long breaks. `SGSingStage` places and reverberates each part and limits peaks unless the player's output limiter is active. |
| `SongDNA/` | Shared SongDNA feature enablement hook. |
| `SponsorBlock/` | Podcast hash-prefix lookup, per-category skip/Ask/Undo state machine and progress markers. Optional **Submit and vote** opens a segment editor from both player menus and adds voting to skip banners. |
| `SpotifyMetadata/` | Account-scoped Spotify metadata/album/track fetch helpers (`SGScopedHeaders`). |
| `SpotifyPrefs/` | Capture and read/write bridge for Spotify's internal playback preferences object. |
| `WebRemote/` | Opt-in foreground HTTP remote (port 8492). Binds only to private Wi-Fi/Ethernet IPv4; use only on a trusted LAN because HTTP is unencrypted. A device-only Keychain passcode is required by default. The serial socket server serves `Retrine.bundle/WebRemote` and sends state, upcoming tracks and timed lyrics over SSE; player reads and controls run on main. |
| `WireGuard/` | Optional app-local WireGuard/proxy C ABI bridge, admission/loader policy, credentials/Keychain, transport hooks, and settings UI. |

The ad blocker is adapted from EeveeSpotify Reincarnated (GPL-3.0) and layers four independent checks: `AdNetwork.x` cancels ad requests before send and synthesizes empty responses; `AdHubs.x` and `Feeds.m` strip ad components from Hub JSON and protobuf feeds; `AdServices.x` stubs Swift ad/upsell services only when class, selector and ABI match; and `Premium.m` rewrites account attributes and remote configuration under Spoof Premium. `AdPopups.x` drops Encore upsell dialogs. `Hide ads`, `Hide upsells` and `Spoof Premium` are separate switches. The historical ESR parity notes recorded deliberate non-ported hooks with no Objective-C `-load` in the verified build; new service hooks need a fresh decrypted IPA and `scripts/audit-ad-services.py`. Harnesses: `harness/adblock/build.sh` (Hub, services, network, DJ, offline, settings) and `harness/audit-faults/build.py` (feed classifier boundaries).

SponsorBlock submissions and votes are off by default. With both switches on, the episode’s ⋯ menu opens the editor beside the speed controls in Native and as a menu item in Redesigned. Mark or adjust either edge, preview it, and choose a category and Skip, Mute or Whole episode. Only Skip segments affect playback. Drafts stay on the device until deleted or accepted. Review shows what becomes public; only **Submit publicly** or an explicit vote posts to the server. A missing answer leaves the draft in place without retrying.

The first send or vote creates a private ID for that server’s origin in the device Keychain (`Core/SGKeychain`). Reuse on another server requires an explicit choice. Redirects are refused. Settings backups and diagnostics exclude IDs, server addresses and drafts. Reset all settings leaves the Keychain intact; About → Clear Keychain removes all SponsorBlock IDs. Test against `harness/sponsorblock/mock.py` only.

Live shaders prepare off-main only for a visible, active host. `SGPortCompilation()` reports cumulative preparation, library and pipeline times, skips, cancellations and program-cache hits (also logged by driver builds). Only validated pipelines and binding layouts are shared; textures and uniforms stay local to each surface or Lock Screen movie.

After a successful frame, a shader holds the underlying Fluid renderer. Unless it samples `cloverClipTexture`, it also stops current and next motion requests when the square cover is replaced, hidden by the Lyrics or Queue thumbnail, or shown full-screen in the field. Full-screen mode keeps the native square cover hidden. Static artwork still comes from the normal cover feed. The Lock Screen independently suspends motion and crop work while its shader owns the artwork offer. Releasing either surface restarts its follower on the current track.

### `Native/`
Tweaks for Spotify's native UI (iOS 16.1+), active only when Redesigned UI is OFF:

| Module | Responsibility |
|---|---|
| `Album/` | Native album header artwork backdrop and per-element declutter switches. |
| `AlbumQueue/` | Native album header menu action tracking. |
| `Appearance/` | AMOLED dark theme, accent color replacement, explicit badge, and global native styling. |
| `Artist/` | Native artist page declutter switches. |
| `Declutter/` | Shared native page classification helpers for decluttering hooks. |
| `Home/` | Native Home top gradient and section decluttering. |
| `LocalFiles/` | Native local-file artwork ownership guards. |
| `Lyrics/` | Glass styling for Spotify's native full-screen lyrics page (`LyricsPage.x`). |
| `Navbar/` | Native tab-bar composition and glass styling (`Navbar.x`, `TabBarHooks.x`). |
| `NowPlaying/` | Native Next DJ Set button rendering. |
| `NowPlayingBar/` | Native mini-player device-button hiding and bar refinements. |
| `Player/` | Native player artwork backdrop, glass header, and SponsorBlock progress-bar scrub hook. |
| `Playlist/` | Native playlist page declutter switches. |

### `Redesigned/`
Liquid Glass UI redesign (iOS 26+), active only when Redesigned UI is ON:

| Module | Responsibility |
|---|---|
| `Album/` | Redesigned album header, tracklist layout, glass actions, and field styling. Albums and Playlists independently choose Classic, Round or Beside. Classic → CD cover (off by default) shows a square sleeve and a tappable disc. Animated artwork can play on the disc instead of filling the header. Local Files on the same template uses a drawn cover and playlist-style rows. Podcast shows get a square cover, publisher, segmented tabs and episode play buttons with duration. The header asks Spotify for the largest show cover (metadata kind 11, then `i.scdn.co`), keeping the thumbnail until it arrives. |
| `Album/AlbumNotes.m`, `ArtworkStudio/` | Album notes use the edition-matched Apple Music summary or the start of the full note when there is no summary. The genre switch remains independent. Hold an album title or its logo to open Cover & Logo Studio. A new album logo is isolated when possible, trimmed and previewed before saving; the White effect keeps its transparency. |
| `Artist/` | Redesigned artist page layout, decluttering, and header controls. |
| `ArtworkStudio/` | Redesigned artwork manager UI and cover-binding flows (`SGRArtworkManager`, `SGRArtworkBinding`). |
| `BulkTranslation/` | Batch album/playlist lyric translation session manager and progress UI. |
| `ContextMenu/` | System-style `UIMenu` replacement for Spotify's `⋯` sheets. |
| `CoverArt/` | Redesigned cover-art presentation hook (`CoverArt.x`). |
| `Home/` | Redesigned decluttered Home sections, Friday accent border, and glass header. |
| `Kit/` | Shared Liquid Glass design system (`SGRTokens`, `SGRGlass`, `SGRGlassDesign`, `SGRAccent`, `SGRHeroVeil`, `SGRPress`, `SGRRollingDigits`, `SGRRestyle`, and reusable layout/control primitives). |
| `Library/` | Redesigned Your Library header, compact mode, and create-menu integration. Liked Songs artwork keeps Default, Light Blue, Cobalt and Navy, and adds Sunset, Ocean, Forest, Berry, Graphite and the chosen accent. The selection applies immediately. `LibraryPinnedRow.x` optionally lays out Spotify's Pins section as a horizontal row of large covers (9.1.90+, off by default). |
| `Lyrics/` | Apple Music-style redesigned karaoke lyrics view and tooling: core view lifecycle/chrome (`SGRKaraokeView.m`, `SGRKaraokeViewPrivate.h`) decomposed into cohesive categories (`+Actions`, `+Browsing`, `+Layout`, `+Menu`, `+Playback`, `+Translations`, `+Viewport`), shared layout/row primitives (`SGRKaraokeLayout`, `SGRKaraokeRows`, `SGRKaraokeFade.inc`), appearance/style settings (`LyricsLook`, `LyricsStyle`, `LyricsText`), Sing mic button (`SGRSingButton`), lyric card sharing (`LyricCardPicker`), word study (`WordStudy`), meaning sheet (`MeaningSheet`), auto-translation status (`AutoTranslation`, `TranslationStatusView`), and page hooks (`KaraokePage.x`, `LyricsPage.x`). |
| `Navbar/` | Redesigned Liquid Glass tab bar, split-tab geometry, and settings preview. In landscape on iPhone, the bar minimizes to share a row with the now playing card. Tap its circle to expand it; scrolling down minimizes it again. |
| `Navigation/` | Redesigned tab selection and navigation stack coordination. |
| `NowPlaying/` | Redesigned Next DJ Set button and Now Playing chrome helpers. |
| `NowPlayingBar/` | Redesigned glass mini-player card and iPad regular-width capsule bar. |
| `Pages/` | Glass styling and header/bar adaptations for secondary Spotify pages (chat, pickers, equalizer, web browser, create/save sheets). The three quick settings tiles use the selected glass and touch response (`SettingsTiles.x`); row switches take taps and drags directly (`Kit/SGRSettingsSwitches.x`). `AppLandscape.x` handles app rotation on iPhone. |
| `Player/` | Redesigned full-screen player: cover/lyrics/queue stage (`PlayerLyrics.x`), background modes & audio/lyric visualizers, full-width cover shape, optional device name under the output button (`PlayerDeviceName.m`), Apple Music-style queue with safe reordering, swipe-to-remove, Clear queue, song actions and Autoplay toggle (`SGQueueEdit`, `Autoplay`), streaming quality menu with immediate higher-quality replay (`PlayerQualityMenu.x`, `PlayerReplay.m`, `SGReplay`), controls, progress bar, and settings. `PlayerLyricsTap.x` gives the bar's taps their Lyrics action. `PlayerLandscape.x` puts artwork or its clip (`PlayerLandscapeCover.m`) beside the controls, scrubber (`PlayerScrubber.m`) and volume or the open lyrics. The portrait field, clip, visualizer and lyrics pause under the opaque window. The exit button, ⋯ menu and VoiceOver escape return to portrait. Landscape lyrics (`spotifyglass.redesign.lyrics.landscape`) and the optional landscape player keep their separate switches. |
| `Playlist/` | Redesigned playlist header, list styling, and saved-indicator alignment. `PlaylistLiked.x` gives Liked Songs, Local Files and an artist’s liked songs a cover and colors the page from it. The artist photo comes from Spotify’s public oEmbed and is cached for a week. `LikedCovers.x` updates loaded covers and newly delivered artwork without changing Spotify’s cache. Glass playlist chips (iOS 26+, off by default) styles genres and visible curation controls; hiding curation pills still takes precedence. |
| `Podcast/` | Redesigned podcast episode pages, chapter sheets, and podcast view styling. |
| `Profile/` | Redesigned user profile header and playlists styling. |
| `Search/` | Redesigned Browse/Search glass categories, search bar and Spotify Code header button. Search completion adds a gray suffix and arrow while typing and puts the other suggestions in one row. Suggestions and filter chips use Liquid Glass from iOS 26. Top result card enlarges the first result while typing and after submitting. Both switches default on, apply at launch and are independent of the artwork wash. |
| `ShaderPort/` | Redesigned player Metal shader canvas integration, lyric atlas/line uniforms, and audio reactivity (`SGRShaderPlayer`, `SGRShaderSound`). |
| `SongDNA/` | Redesigned SongDNA popup and report styling. |
| `Theme/` | Redesigned theme palette selection, persistence (`SGRThemeStore`), and settings. App look (`AppLook.h`) draws Home, Library, the tab bar and mini player in Glossy day, Glossy night, Pixel night or Bubbles. Player style (`PlayerSkin.h`) offers Print, Record, Handheld, Deep water, Classic Amp (`SkinAmp.m`), Media 9 (`SkinMedia9.m`) and Media 11 (`SkinMedia11.m`) for songs and local files on an upright iPhone, with retro audio visualizers (`SkinVis.m`). Podcasts, ads, DJ, video, landscape and iPad keep the Standard player. Lyrics fade in and out in place. Both choices apply at launch and default to Standard, which installs neither set of hooks. |

**Landscape app** (Appearance → Pages & badges, `spotifyglass.redesign.landscape`) is off by default and read at launch. iPad uses Spotify's own rotation and has no switch.

- `Kit/SGROrientation.m` installs one app delegate answer. With Landscape app off, `PlayerLandscape.x` requests a turn only for its own window. With it on, `Pages/AppLandscape.x` handles both windows and hooks Spotify’s root controller. Sign-in, the open player and unrecognized presentations keep the underlying app upright. Full-screen custom video turns its canvas, not the phone’s window.
- `Kit/SGRSideways.h` lays out album, artist, playlist and Liked Songs covers beside the title and controls (`SGRHeaderInfo.leading`), clear of the camera and rounded corners. The sideways header follows michaelmelita1's design in upstream pull request 199.
- `placeOfLists()` preserves the top inset or the middle track through a turn, including turns underneath the player. The chosen App look follows the Library header and the shared row for the tab bar and now playing card.

### `App/`
Top-level composition layer wiring all lower layers together:
- `ModSettings.x`, `Pages.h`, `Pages.m`: Retrine Settings root entrypoints (long-press Home tab, side menu, Spotify Settings) and composed settings pages.
- `About/`: Version/release update checker (`Update.m`), settings backup/export/import (`Backup.m`), diagnostic report capture & redaction (`Report.m`, `CaptureReport.m`, `SGDiagnosticRedaction`), signing expiry display, and licenses.
- `Onboarding/`: First-launch welcome tour, Spotify version compatibility list (`Onboarding.h`), and release changelog sheet (`WhatsNew.m`).

## API keys

Mod Settings › Retrine DJ › API keys opens the same provider settings as Lyrics › Translation & AI.
A provider has one key and one model, shared by the translator and the DJ's song requests.
Keys stay in the Keychain and out of the settings backup. `SGAIAskForList` in `Shared/LyricsTranslation/AIServices.m`
uses the existing providers and their request timeout; a song list may be shorter than requested, unlike a translation.

## Karaoke and Stage

Mod Settings › Audio & playback has independent Karaoke and Stage switches. The Voice model card uses `Shared/ModelDownload/` like Retrine DJ.
Combined reuses both downloads in `Application Support/Retrine/Sing` and asks only for missing files. Instruments and Combined give drums, bass and other their own levels and positions; with either of the other models Stage places voice and band.
The worker converts client audio (44.1, 48, 88.2 or 96 kHz) to the model's 44.1 kHz for two-second windows every 1.75 s. `Sing.x` reads the timed lyrics on main; the audio thread receives only gains. Stage uses the client's rate for head shadow, distance, width and venue echoes.

Stage reuses `spotifyglass.sing.spatial` and its distance, room, front and width keys. On first launch with Spatial voice enabled and no `sing.stage.venue`, it keeps the sound (defaults 1.5 m, 25% voice echo, 5 s recenter and 110% width), enables head tracking and leaves Stage on only if Karaoke was on. A saved venue, even Off, prevents a second migration. Restoring a pre-Stage backup removes the venue, so the same migration runs at restart.

## Retrine DJ

The measurements and Spotify versions below are from upstream, not verification on Retrine.

Spotify has a DJ that picks songs and talks between them, but its server refuses it to Free accounts (status 404, checked on
2026-12-21). Retrine DJ takes its place. It picks songs on the phone, a short set at a time, from the account's own mixes and from
Spotify's lists, and takes requests such as "music for work". It works in both looks. While it is on, a Premium account does not
get Spotify's DJ either.

To use it, switch it on in Mod Settings › Retrine DJ, restart Spotify, and tap Retrine DJ, a row the mod adds to Your Library. On a Free account it was tried only with Spoof Premium on, the
mod's setting that makes the app act as if the account had Premium. The player then looks as it
does for Spotify's DJ, with a DJ button that opens a sheet. There the listener types a request or asks for other songs. The DJ goes on until something
else is played.

| Setting | Key | What it does |
|---|---|---|
| Retrine DJ | `spotifyglass.vitrineDJ` | off until switched on; read at launch |
| Song requests | `spotifyglass.vitrineDJ.requests` | who picks the songs for a request: Automatic (the default; the row says that it uses Apple Intelligence where the iPhone has it), or an AI service whose key is on Mod Settings › Retrine DJ › API keys |
| DJ voice | `spotifyglass.vitrineDJ.voice` | a spoken sentence at the start of a set, which says what the set is and names its first song; off until switched on |
| DJ talks | `spotifyglass.vitrineDJ.talks` | how much it says with DJ voice on: 0 every set (the default), 1 now and then, 2 only on requests |
| Not me tonight | in `spotifyglass.vitrineDJ.memory` | off; once on, it ends at 6:00. See [More, less, back, and not me](#more-less-back-and-not-me) |
| Song match | `spotifyglass.vitrineDJ.match` | picks songs that go together better, with a file to download; off until switched on, and it works without a restart. See [Song match](#song-match) |
| Match file | `spotifyglass.vitrineDJ.match.file` | which of the two files: 0 for 500,000 songs (the default), 1 for 1 million |

A **source** is a list the DJ picks from, such as a playlist. A **set** is the songs it picks at
once. A **session** is everything from the DJ's start until something else plays, and holds many sets. To Spotify it is
something that songs play from, like an album.

The code is in `Shared/VitrineDJ/`:

| File | What it does |
|---|---|
| `VitrineDJ.x` | finds the sources, makes sets, plays them, answers Spotify's messages, and builds the settings section |
| `SGDJSets.m` | picks the next source and its songs, and orders the queue |
| `SGDJKeeper.m` | keeps the listener's own queue through a session. It uses no class of Spotify's or of iOS, so the harness can run it on a Mac |
| `PlayerQueue.x` | gives `SGDJKeeper.m` Spotify's queue, and checks at launch that this Spotify has the methods the DJ calls; if not, the DJ stays off, and a banner says so when it is started |
| `SGDJRequest.m` | works out what a request means and what fits it |
| `SGDJReading.swift` | has Apple's on-device model read a request |
| `SGDJLines.m`, `SGDJVoice.m` | pick the spoken lines, and make their sound |
| `SGDJShow.m` | decides when a set is made, when it plays, and when its introduction is said |
| `SGDJMemory.m` | keeps the lines that were said, the last sets, what the listener wants more or less of, and the nights that were not theirs. Property lists and Foundation only |
| `SGDJTalk.m` | tells whether an introduction fits over the start of a song, and when it ends |
| `SGDJMessages.m` | reads and writes Spotify's messages for starting its DJ and listing Your Library |
| `SGDJMatch.m` | reads a match file and puts songs in order, the ones that go together best first. Foundation and zlib only, so the harness can run it on a Mac |
| `SGDJMatches.m` | the two match files, their download and the settings |
| `DJLabels.x` | writes the player's heading with its menu, and the greeting on the DJ button's sheet |
| `../AdBlock/DJ.x` | closes Spotify's "DJ is not available in your country" and handles eligibility, shared with Spoof Premium |

`harness/vitrine-dj/` checks picking, the queue's order, requests, sentences, what is remembered, when the voice starts and stops, match files and messages on the Mac.

### Which songs play

- **Kinds:** each source has a kind. Sets go through the kinds in a fixed order: Now, Familiar, Radio, New, Mix, Familiar, Radio, New, Mix,
  Popular.
  - Now: daylist, a playlist Spotify makes anew several times a day.
  - Familiar: On Repeat, Repeat Rewind, Your Top Songs of each year Spotify lists, Your All-Time Top Songs, and the 50 most
    played songs of Listening stats, the mod's play count. Songs that the DJ chose do not count there (see below).
  - Radio: the endless list Spotify makes from one song or one artist. It has songs the listener knows and new ones.
  - New: Discover Weekly and Release Radar.
  - Mix: the Daily Mixes, and the mood, genre, artist, decade and activity mixes ("Cooking Mix") of Made For You, Spotify's page of
    playlists made for the account. Each of these six groups starts as likely as another, however many mixes it has, and gets less likely with each mix that is left out (see below).
  - Popular: Today's Top Hits, Mega Hit Mix, and the Top Tracks and Top Artists playlists of 2026. That year's section id is
    in `findSources` (`VitrineDJ.x`) and has to be changed by hand.
- **Within a kind**, chance picks the source, but not evenly, and never the one of the set before if there is another. A song that is skipped before it
  counts as a play (30 s, or half of a shorter song) makes its source less likely. A song that counts makes it more likely.
- **Which mixes fit:** Made For You has a mix for every decade, and for many genres, moods, artists and activities, whether or not the listener likes them. So a mix plays only when
  40 of 100 of its songs are by an artist of the listener's Familiar sources. The Daily Mixes are made from what the listener plays and need no check. Requests are not checked either.
  - Only the main artist of a song counts, by its address and not by its name.
  - The limit is `SGDJKnownPercent` (`SGDJSets.h`). At 40, two songs of a set are by a known artist on average, and 8 sets in 100 have none. It was reasoned and not measured.
    The device log has a line for each mix looked at: `vitrine dj: mix <address> has 12 of 50 songs by known artists, left out`.
  - A mix is looked at when chance picks it. One with too few songs is left out until the next launch, and chance picks again. After three left out for one set, the
    mixes not looked at yet stay out of that set. It then comes from a Daily Mix or a mix that passed before, and without one from the next kind.
  - When no artist is known, as for a new account or when Spotify does not answer, only the Daily Mixes and the mixes that passed before play. The others are looked at again for a later set. The same goes when a mix has too few
    known songs but some Familiar sources could not be read.
  - The first look in a launch asks for the songs and artists of all Familiar sources that did not play yet, two requests for each source, at once. Then each mix takes two: its songs, as before, and their artists.
- **The DJ's own plays** say nothing about the listener's taste. Listening stats counts and shows them like all others. The DJ writes down which ones it chose, with the address, the start and the end of each, in `Retrine/Chosen.tsv`
  next to the log of Listening stats, and leaves them out of the most played songs and of "I see you've been listening to". An artist, an album or a song that the listener asked for by name counts, and so does a song from the listener's queue. Plays from before
  2026-12-23 cannot be told apart and count. The file is written only while plays are recorded, and is erased with them.
- **Repeats:** the last 300 songs are not picked again. They and the sources' scores are in `spotifyglass.vitrineDJ.memory`,
  which the mod's settings export leaves out.
- **How long a set is:** chance draws a length from 14 to 20 minutes for each set, and the set gets the number of songs, 4 to 7, that comes nearest. A set of a request is 30 to 40 minutes with 8 to 12 songs, and has fewer when fewer are left.
  The lengths come from Spotify's metadata, asked once for each set together with the names the voice says. Without the voice they are not asked, and every song counts as 3.5 minutes. So does a song whose length did not come, and a set waits 2 s at most for them.
  The device log says how long each set is.
- **The radio** is made anew from each Familiar set and plays in the set after it. Chance decides whether it is an artist's or a song's.
  - An artist's radio is of someone who has two or more songs in the Familiar sources that played since launch. More songs make an artist more likely. No artist gets it twice in a row.
    An artist the listener asked to leave out gets none. The artists come from Spotify's metadata of those songs, asked once for each source.
  - A song's radio is of the last song that played to its end since launch, or of a familiar
    one that was not played lately; when there are both, chance picks. When it is a familiar one, it is also the first song of the radio's first set. A skipped song
    never makes a radio.
- **Where the lists come from:** a source's songs are at `context-resolve/v1/<uri>` on Spotify's server. On Repeat, Repeat Rewind,
  Discover Weekly, Release Radar, all of Mix and the 2026 playlists are found through section ids
  (`playlist/v2/section/<id>`), which were read on one account. On an account where these ids do not work, daylist,
  Today's Top Hits, Mega Hit Mix, Your Top Songs, the most played songs and the radios remain. Your Top Songs is found by searching
  for that name, and so is Your All-Time Top Songs. Other people share copies of theirs, so only ids that start with `37i9dQZEVX` count.
- **When a source fails:** the set comes from another one. A source that the server says does not exist, or that has under
  three songs, is left out until the next launch. When no source loads, as when offline, a banner says that no songs were found, and
  what plays goes on.

### Requests

A request is typed on the sheet of the DJ button. A banner says "Finding songs" at once, with the first 28 characters of the request and moving bars, and stays until the songs start. Then it says what was understood ("Playing songs like Radiohead") with a check mark. It goes away when something else is played meanwhile. For a set without a request the banner shows, without words, when no set was made ahead and it takes longer than half a second. When nothing is found, a banner says so and the current song goes
on. Later sets use the songs left over from the request, and after them the kinds take turns again. An album plays in its order, 12 songs at a time, and the DJ says nothing between them. It is split because a queue with
more of the DJ's songs in front of the listener's was not tried in Spotify. When the listener skips two songs
of a request in a row, something else that fits the same words plays, such as another playlist; after two more skips a banner asks for other words. The songs of a
request change no source's score. The words are never logged.

- **Automatic** removes filler such as "can you play", works out what kind of request the rest is, and asks Spotify's
  search twice: for the words, and for the words with "mix" after them, which finds playlists made for this listener ("Work Mix").
  It picks from the answers (`SGDJRead` and `SGDJBest` in `SGDJRequest.m`).
  - An artist's name plays the artist's top songs, and "songs like" an artist the artist's radio. A song's name plays that song and
    then its artist's radio. An album plays in its order.
  - A mood, genre, activity, decade or language plays up to three playlists that have the words in their name or in the tags Spotify gives them, at most one of them
    made for the listener. Their songs alternate, each playlist from its top, where Spotify puts what fits best.
  - A song or album called exactly what was typed comes first, so "Let's Dance" plays the song.
  - "Something new", "songs I love" and "what's popular" play the kinds New, Familiar and Popular.
  - "More upbeat" is added to the request before it, or used alone when nothing fits both. "More like this" plays the radio of
    the current song.
  - "No Drake" leaves an artist out until the next request. Only artists can be left out.
  - On iOS 26 and an iPhone with Apple Intelligence, Apple's on-device model reads the request while the search runs. It gives the artists and songs
    asked for, those to leave out, and up to three searches. This is used when the words alone fit nothing well ("I got promoted
    today", "reggaeton sin Bad Bunny", where "sin" is Spanish for "without"). The model makes up names, so a name counts only when the listener wrote it.
  - The filler, and words such as "without", are known in English only. In other languages all the words go to the search.
- **An AI service** gets the words of the request and nothing about the listener. It names 15 songs, and Spotify's search finds
  them; a song that does not exist is left out. When the service does not answer, a banner says why and nothing changes.

In a test of 101 requests (2026-12-22), a language model judged that on average 4.0 of the five songs Automatic picked fit the request.

### Playing, and the listener's queue

A session runs from the start of the DJ until something else is started, such as an album. A pause does not end it, and
neither does a song from the listener's queue. The DJ's songs come in sets, mostly of 4 to 7 songs, and of 8 to 12 for a request.

- **The next set is made ahead** (`SGDJShow.m`): 10 s after a set begins, the DJ picks the songs of the next one and records its introduction, or at once when under three songs are left. Never more than one set is
  ahead, and none is made while the music is paused or something else plays. So a set can have been made in vain; its songs can then play later.
- **It is used** by what comes first. When under three songs are left it goes in the queue. When the listener asks for another set with the DJ button it plays at once. When
  the session has run out it starts by itself.
- **It is thrown away** after a request, with another account or other Song match settings, when one of its songs was played meanwhile, and when something else plays. With another language only the introduction is recorded again.
- **When a session runs out,** as after many quick skips, Spotify goes back to the first song of the session and pauses it. The other songs then count as still to come, so the queue does not look empty.
  Just before that Spotify reports the session without a song. The mod sees this, waits 0.3 s, and starts the next set. After three such starts with no song heard for 5 s, as with songs that do not load, or when no set is
  found, a banner says so and the DJ stops. A finished session that Spotify brings back after a launch stays stopped.

Songs the listener queued before the DJ started wait until the session is over. Songs queued during the session play next. For
example, A and B are queued, the DJ starts with songs 1 to 5, and then the listener queues C:

| When | Spotify's queue |
|---|---|
| during the session | C, 1, 2, 3, 4, 5, A, B |
| C has played, then an album is started | A, B, the rest of the album |

The mod writes the queue in this order when the session starts, for each new set, and after Spotify was closed. Songs that Spotify
adds by itself when a queue runs out (autoplay) come last. When the listener drags one of their songs above the DJ's, it counts as queued during the session.

The mod also stores the listener's songs, because Spotify can drop them. Once the mod has written the queue, Spotify treats A and B as part of the session and not as songs queued by hand.
When Spotify is closed, it drops them. When the session ends, 9.1.90 drops them too, and 9.2.10 keeps them as songs of the album that was started. So the mod stores
the songs queued before the start and those queued since, and puts them back as songs queued by hand. This stored list is called the **saved queue** below. `SGDJKeeper.m` decides
what to store and what to change, and keeps the list in the app's preferences (`spotifyglass.vitrineDJ.queues`, which no settings page shows). `PlayerQueue.x` sends the changes to Spotify's player, the class `SPTEsperantoPlayer`.

- **A session starts** with `playContext:options:` on Spotify's player. This takes the address (URI) of what to play, such as an
  album's. The mod makes one up, `spotify:internal:vitrine-dj:<id>`. No server knows it, so Spotify plays the songs the mod gives it and
  cannot load more for that address.
- **More sets:** when under three of the DJ's songs are left, the mod adds the next set to the queue with the player's `setQueue:`.
- **Whose song it is:** each song in Spotify's queue has an id, the uid, by which the mod tells the DJ's songs from the listener's. The mod makes the uids of the DJ's songs, and each begins with the
  session's address. Songs that it puts back during a session get a uid that begins with `vitrine-`, by which it knows them later. All other uids come from Spotify.
- **After the session** the mod adds the songs of the saved queue that were not played, in their order, with the player's `addToQueue:`. Before that it takes
  the DJ's songs out, because Spotify can keep those when something else starts. The listener's songs that Spotify kept are taken out in the same write, so that
  each is there once. Only `addToQueue:` makes a song count as queued by hand. With `setQueue:`, Spotify 9.2.10 ignores a change of `provider`,
  the field that says who queued a song.
- **The mod waits until the queue is complete.** When something else starts, Spotify first reports three songs of the queue at most, and the rest up to about 1 s
  later (9.2.10, 2026-12-23). So the mod reads the queue 1 s after its last change, and if there are exactly three songs then, the list may be cut short, and it waits until 4 s after the other thing started. A change made from the short list would leave the DJ's songs behind those three in the queue, and add the listener's songs behind them a second time.
- **A tap on a song in the queue** plays it and drops the songs before it. The listener's songs from before the start wait behind the DJ's, so a tap on one of them drops the
  rest of the set, and the mod adds the next set at once.
- **When Spotify is closed and opened during a session,** Spotify brings the session back,
  paused, but the songs queued before it are gone. The mod then puts them back behind the DJ's songs, and they stay in the
  saved queue. Spotify keeps the songs queued during the session (seen in 9.1.90). If they are gone, the mod puts them back too.

Special cases:

- **A song leaves the saved queue** when it was seen playing, when the listener took it out of Spotify's queue, or once it is back in
  Spotify's queue after the session. A song can also be missing from Spotify's queue because the mod has not put it back yet. So when the
  listener edits the queue during a session, a missing song counts as taken out only if it was there just before the edit. It then leaves
  the saved queue at once, since Spotify can be closed the next moment.
- **Accounts:** each account has its own saved queue, so songs of one are never put in the queue of another. In the preferences, each
  saved queue is stored under a part of a hash of the user name, not under the name. After a log-out the mod leaves the queue alone until Spotify says who is signed in.
  What the DJ learned about the playlists it picks from, and the list of the last 300 songs (see "Which songs play"), are shared by all accounts on the phone.
- **When the DJ does not start:** the saved queue has to be stored before the DJ plays, so the mod first needs the account and Spotify's complete queue. While the
  queue keeps changing, it waits up to 10 s and then takes what it has. If it
  does not get both within 15 s, the DJ does not start, and a banner says "Spotify did not answer". The device log (`make log`) says which of the two was missing.
- **Retries:** Spotify puts a new session's songs in its queue in parts, within about a second, the later parts behind the listener's songs. The mod puts the queue in order when all of
  them are there. Spotify also refuses a write when the queue changed after the mod read it (its error is "Conflict"). When the songs are not all there or the write was refused, the mod reads the queue
  and tries again every second, five times at most. At the next song or pause it starts over with five more. Until
  it succeeds the listener's songs can play before the DJ's, and they stay in the saved queue. A command that Spotify does not
  answer counts as failed after 15 s.
- **When Retrine DJ is switched off** during a session, the songs of the saved queue are put back at the next launch, and the DJ's songs are taken out once
  something else plays. When Retrine DJ is off and no session was left open, no code of the DJ's queue runs.
- **Other devices:** the phone picks the sets, so its Spotify has to keep running; the background is enough while iOS lets it run. The DJ can be started while another Spotify Connect device
  plays: the songs play there, and new sets are written into that device's queue. The listener can then move playback to the phone.
  Moving a session from the phone to another device may not work, see "What was tested, and what was not".
- **Two phones with Retrine DJ on one account:** each phone has a saved queue. Both see what the account plays, and recognise a DJ session by
  its address. The second phone fills its saved queue with the listener's songs that it sees in Spotify's queue during that session. The phone that started the session puts the songs back when it is over. Spotify may be
  closed on that phone by then. So the second phone waits 20 s after the end of the session, and then puts back the songs that are neither in Spotify's queue nor were played in the meantime. If
  that fails, it tries again 5 s after each change of what plays. The waits make it unlikely that both phones add the same song at once.
- **Repeat:** with repeat on, Spotify puts songs that the session has already played in the queue again, with the same uids. The mod removes them.
- **Known limits.** "Suspended" means that Spotify is in the background and iOS does not let it run:
  - A song that was played or taken out on another device, while Spotify was closed or suspended on this phone, comes back.
  - A song that was taken out just after Spotify's queue had changed for another reason, before the mod had read it, comes back too. So does one that
    was taken out while the mod was still putting songs back.
  - A song that was queued while Spotify was suspended on this phone is lost if Spotify drops it when it is closed.
  - When the same song was queued more than once, some of its copies can be lost, and rarely all of them.
  - When Spotify is closed on both phones and the session ends on a third device, the songs come back when Spotify is opened on one of the phones.
  - When Spotify takes more than 15 s to add a song that the mod puts back, the mod tries again and the song can come twice.
  - Two phones that put the same songs back at the same time put them in twice.

### More, less, back, and not me

The heading "DJ" at the top of the player is a button. Under it is one line that says why the set was picked, and a tap opens a menu.

- **The reason** follows from the source of the set (`SGDJReason` in `SGDJLines.m`), such as "More like Queen", "New picks for you, from Discover Weekly" or
  "You asked for rainy day jazz". It never says "Mix". A long one is cut off on the player and stands in full at the top of the menu. It is there with DJ voice off
  too, but not while a song from the listener's own queue plays.
- **More like this:** the next 3 sets that begin within 2 hours lean towards the set. They come from the same source while it has songs, then from the radio made from it, then from another source of its kind. A banner says so, and what plays goes on.
  Of a request for songs like another one, the sets lean towards the radio of that song or artist. Of any other request the menu does not offer it, since no source is like it.
- **Less like this:** another set starts at once. For 2 hours the kind of that set is held back, and so is the radio made from it. It plays only when no other source has songs. Of a request, the DJ goes back to its own sets, and no kind is held back.
- The newest tap on a kind counts. A tap changes no score of a source, a song or an artist. The last 100 are kept under `taps` in the DJ's memory: `at` (Unix seconds), `more`, `source`, and when known `kind` (`SGDJKind`), `seed`, and `guest` for one made during "Not me tonight".
- **Go back to the last set** plays the set before from its start, without an introduction. Each further tap goes back one more, up to the last 10 sets, also after a relaunch, but not to a set of another account.
  It is a new session, as after a press of the DJ button, so the listener's queue is kept in the same way. The set that was ready plays after it.
- **Not me tonight** is for when someone else picks the music. Until 6:00 the songs that play do not count for the DJ: not for the most played songs, "I see you've been listening to", the radios or the scores of the sources. It is in the menu, with a check mark, and on the
  settings page, which says until when it is on. A second tap ends it. The time is that of the phone's clock: in another time zone it ends when it is 6:00 there, and after 24 hours at the latest. It also ends when the clock is set back to before it was turned on.
  It covers only Retrine DJ. Listening stats and Spotify itself count the songs as always, so Spotify's own playlists can still change by them.

### Song match

Song match is a switch on the DJ's settings page, off by default. With it, the DJ picks songs that go together. It looks them up in a file on the phone, which the
listener downloads there in one of two sizes. The lookup sends nothing. With the switch off, the DJ plays the first songs of the playlists found for a request, and any songs of a radio.

- **The file** holds 64 numbers for each song. Songs that people put in the same playlists have similar numbers. They come from
  [Embeat's Track2Vec](https://huggingface.co/GD-Studio/embeat-track2vec) (MIT). `harness/vitrine-dj/song_match.py` makes two files of it: the
  500,000 songs that are in the most playlists (14.1 MB), and all 1,093,603 (30.8 MB). Songs released later are not in them.
- **Picking:** the DJ takes the average of the 64 numbers of the songs it could play, leaves out the quarter farthest from it, and takes the average again. A request then plays
  the songs nearest to that first. A radio plays songs at random from its nearest third. A song that is not in the file goes in the middle
  of the order, so a radio plays it only when the nearer ones are used up. When the file has fewer than 8 of the songs, the DJ picks as it does without it.
- **Where it is used:** requests that are answered with playlists, requests for songs like another one, and radios. It is not used for an artist's songs, an album or one named
  song, because the request already says what to play.
- **Cost:** nothing stays in memory. A match reads the file once: 7 ms with the small file and 14 ms with the large one on a Mac, with about 3 MB of memory while it
  runs. In the simulator two matches took 31 and 46 ms with the large one. It was not measured on an iPhone.
- **What it improves:** in a blind test on 2026-12-23, two language models counted how many of five songs fit. 145 sets were compared:

  | Fitting songs of five, on average | Without Song match | 500,000 songs | 1 million songs |
  |---|---|---|---|
  | 123 requests | 4.19 | 4.56 | 4.56 |
  | 22 radios of artists | 3.09 | 3.59 | 3.34 |

  The large file is no better than the small one: for radios the difference between them is within chance. It only knows more songs. The settings recommend the small one.
- **The download** comes from the Hugging Face repository [My-Name-Is-Jeff/vitrine-dj](https://huggingface.co/My-Name-Is-Jeff/vitrine-dj), as
  `song-match-500k/songs.vsm` or `song-match-1m/songs.vsm`. The app keeps a file only when its SHA-256 is the one in
  `SGDJMatches.m`. A new run of the script can give other bytes, so a new file needs a new SHA-256 there. On a debug build (one with FLEX), a file put at
  `Library/Application Support/Retrine/DJ/dev/song-match-500k/songs.vsm` (or `song-match-1m`) is used without a download and without the SHA-256 check.

### The voice

With DJ voice on, the DJ introduces each set: it says what the set is, then which song starts it, such as "Here are a few you already know.
First up, {song} by {artist}." The other songs are not introduced. DJ voice is a switch on the DJ's settings page, off by default.

- **When it is said:** at the change of songs, never in the middle of one. A set that the listener asked for starts with the voice, and the song comes after it. A set that follows by itself has its
  introduction over the first bars of its song or before the song, as the next point says. It is not said over the end of the song before.
- **Over the song or before it:** when the sentence ends before the singing starts, by the times in Spotify's lyrics, it is said over the first bars, with
  the music 13 dB lower. Else it is said before the song: Spotify plays the song without sound, and when the sentence is over the mod moves the song back to
  its start and gives it its sound. Many songs need this: of 39 with timed lyrics, 17 sang within 5 s. Without timed lyrics, only a sentence under 5 s is
  said over the song. While the song has no sound, its position on the lock screen and in the lyrics runs on, then goes back to 0.
- **Waiting for the sentence:** mostly it was recorded with the set, ahead of time. Only the first set of a session, a request, and a second press of the DJ button within 10 s have to wait for it: what plays goes on for 2 s
  at most after the songs were picked. Then the set starts without a sentence, and none is said later. A set that follows by itself can still get its sentence in the first 3 s of its song.
- **What is said first:** a few words recorded before, so that the voice comes at once and not after the songs are found. While they are said, the songs are picked and the first one loads without sound. The introduction follows them. If it is
  not ready 1.5 s after them, the song starts without it.
  - A greeting, one of 6: when the DJ starts and has not played for 15 minutes, or for the first time in a launch.
  - That something else comes, one of 6 ("Okay, switching it up."): when the listener presses the DJ button while the DJ plays, or when a set follows by itself and more than half of the songs of the set before were skipped, before they counted as a
    play. In the second case it is joined to the introduction. It is left out when it would not be true, that is when the next set is from the same playlist or is the radio made from the one that was skipped. It is also left out for two sets in a row, for songs of
    a request, after something else was played, and after a launch, when the skips are not known.
  - That the DJ looks, one of 6 ("Let me see what I can find."): for a request, over what plays, which goes on.
  - The mod keeps one recording of each in memory, about 1 MB together, and makes a new one after it was used. The greeting is recorded when Your Library is opened, the others after the first introduction. If one is not ready, the set starts without it.
  - When nothing plays on the phone, there is no sound to mix the voice into. The words are then said when the first song plays.
- **What the log says:** "a lead of 1.8 s is said" for the first words. For each sentence, how long it took to get the song's name and its lyrics, and for each part of it the language, the quality of the voice (1 basic, 2 enhanced, 3 premium), and the seconds until the voice was
  found, until its first sound and until its end. A title in another script is a part of its own.
- **Starting the speech engine:** a sentence takes 0.2 s when Apple's speech engine runs, and 0.6 to 1.9 s when it has to start first, once over 3 s (2026-12-23). So the mod starts the engine once a launch, by recording the greeting, when Your Library is opened (the DJ's row is there) or when the DJ is started, whichever comes first.
- **What ends it:** a pause stops the voice, and the song starts from 0 when it is played again. A skip, another start or a jump in the song stops the voice and gives the
  music its sound. In the first 0.5 s of a sentence a change of song does not stop it, because Spotify sometimes reports another song for a moment at a start (about once in 40). If none of these ends the sentence, the code that mixes the voice into the music (`SpeedPitchRender.inc`) brings the music back 2 s after the last word.
- **When it is silent:** with VoiceOver, in the sleep timer's fade, and while the mod's Karaoke or Stage is on or its Lossless is switched on, since the voice was
  not tested with those three. Also when the sentence could not be made, or the song plays on another device. The log then has the line
  "a set is not announced" with the reason, or "the sentence ends" when the voice was stopped.
- **How much it says:** "Now and then" introduces requests, and of the other sets one after two without a word. "Only on requests" leaves out the greeting and the introduction of all others. More sets of the same request are not requests in this sense.
- **When a request goes on:** later sets of the same request, or of a kind that was asked for, get a short line of their own, one of 13, such as "A few more like that." or "Still going with {request}." About half of them name the first song too. An album that goes on gets none.
- **The lines:** there are 63 that say what a set is, 13 for a request that goes on, and 12 that bring in its first song, such as "Kicking off with {song} by {artist}." The DJ says one that fits the set and one for the song, put together by chance. A line of
  the last 10 sets that were introduced is not said again, also after a relaunch, and that goes for the words said first too. When all lines that fit a set were said, one that is true of any set takes their place, and after those only the first song is named. When all greetings were said, there is none. They are translated into each language of the mod. A line is used only when it is true (`SGDJFactsOf` in `SGDJLines.m`):
  - "some of your most played songs" only for a set from Listening stats, and "Here's more like {seed}" only for the radio of that artist or song, for an artist's mix, or for a request for songs like it.
  - "I see you've been listening to {seed}" only when Listening stats has three plays of it, not chosen by the DJ, in the last 7 days before the DJ was first used in this launch. An artist is looked up there by name, since no address is stored.
  - "Got a fresh set for you" and seven more are for a set of which nothing is known, or whose own lines were all said lately.
  - The DJ never says the word "Mix". Of "60s Mix" it says "the 60s", of "Rock Mix" "some Rock", and an artist's mix is announced like the artist's radio. "Let's go back to" is not said of the present decade. A mix whose name does
    not end in " Mix", as in some languages, and a Daily Mix are "close to what you usually play".
  - `scripts/check-strings.py` fails when a translation lacks a name or its full stop. The harness checks that the words said first and the line after them do not begin alike.
- **The sound:** Apple's speech synthesis speaks with the best installed voice of the language: premium, then enhanced, then the
  language's default. Of two equally good ones the male voice is used. A title or an artist in
  another script gets a voice of that language. `SGPlayerSpeak` (`SpeedPitchRender.inc`) mixes the voice into Spotify's output, so the mod's mute
  covers it and nothing of it reaches Spotify.

### Spotify's screens and messages

- **The DJ screen** shows when `-[SPTPlayerState isEndless]` answers yes. Its DJ button works when two more classes of Spotify's agree:
  `AIDJPredicatesImpl` has to say that the DJ plays, and `CompositeJumpable` that there is another set to go to. The mod makes these
  answer yes while Retrine DJ plays.
- **The labels:** the player's heading reads "DJ", as with Spotify's DJ. For the mod's songs Spotify leaves it empty or writes "Queue",
  so the mod hides it and draws a heading in the same place, with the reason and the menu (above). That button was not seen in Spotify yet (2026-12-23): its place comes from the ordinary player, whose row is 48 pt high. The sheet's greeting is replaced too, because Spotify's names a voice of its
  own ("DJ X").
- **Starting:** the row in Your Library and the sheet both make Spotify send a message to play the DJ's playlist
  (`PlaylistPlayService` `Play`, through `SPTEsperantoCosmosTransport`). The mod answers that message itself and starts a set. Spotify
  then shows "DJ is not available in your country", because its server has no such playlist for the account, and the mod closes that.
- **The library row** is added to the items Spotify loads for the library (`YourLibraryService` `StreamAll`). Nothing is written to the
  account. When the library already holds Spotify's DJ, that row gets the name Retrine DJ. A tap on it while the DJ plays opens the
  player and leaves the session as it is; otherwise it starts one. Its second line is Spotify's and always reads "Tap to start".

### What was tested, and what was not

Retrine DJ was run in the iOS Simulator on 2026-12-22 and 2026-12-23, on a Free account with the mod's Spoof Premium switch on. "Works" means that it was seen in the app, its log or Spotify's queue. The simulator was muted.

On an iPhone (15 Pro, Spotify 9.2.10, 2026-12-22) the listener's queue worked, also after Spotify was closed, with the code of commit 7c89cb56. A build
of 2026-12-23 introduced its sets there, but too late. The voice's timing was changed after that, and the new timing was not run on an iPhone.

| In the simulator | Spotify 9.1.90 | Spotify 9.2.10, the version Retrine is made for |
|---|---|---|
| The DJ screen, its labels, the row in Your Library, Your Top Songs | works | works |
| The DJ adds its next songs when few are left | works | works |
| Requests, with Song requests on Automatic | works | "songs like Radiohead" and "more like this" work; no others were tried |
| Radios of artists and songs come after Familiar sets, with a sentence that names the artist or song | not run | works |
| Song match: both files download from Hugging Face, are checked, and can be removed | not run | works |
| Song match: pause and resume of a download, and a request and a radio picked with the file of 1 million songs | not run | works, with the files on a test server on the Mac |
| The voice introduces a set, over the first bars or before the song | works before the song | works |
| 14 quick skips, to the end of the session: the next set starts by itself | works | works |
| Songs of a blocked artist stay out of the sets, also when a request names the artist | not run | works |
| A tap on the row in Your Library while the DJ plays opens the player | not run | works |
| A pause, a skip, a new start or a jump in the song ends the voice, and the music is back | not run | works |
| The listener's queue comes back, in order and with no song twice, when an album is played after the DJ | works | works |
| The listener's queue comes back when Spotify was closed and opened while the DJ played | works | works |
| After a tap on a queued song and then another song from Search, none of the DJ's songs is left in the queue, also when Spotify is closed right after | not run | works |
| A song removed from the queue stays out | works | works, during the DJ and after it |
| A song moved up or dragged in the queue stays where it was put | works | not run |
| The DJ is started on one device while another device is the player | works | not run |

Not run, or only in part:

- **Keeping the listener's queue** (`SGDJKeeper.m`) with two phones, and when Spotify refuses a change of the queue: only in
  [`harness/vitrine-dj`](../harness/vitrine-dj/README.md#queuem), against a stand-in for Spotify's player.
- **Clearing the whole queue** in Spotify's queue page during a session: not tried.
- **Moving the DJ to another device while it plays** (Spotify 9.1.90, two simulators, once each way): a move to the device on which the DJ was started
  worked. A move away from it failed: Spotify's device list showed the other device as "Unavailable". The cause is not known.
- **Accounts:** a Premium one, and a Free one without Spoof Premium, were not tried. Neither was signing in to another account.
- **Your All-Time Top Songs,** a playlist beside the yearly ones: the account did not have it.
- **An AI service:** tried with a stand-in server, never with a real key.
- **Apple's on-device model,** which reads requests that Spotify's search does not understand, never ran inside the app, because the simulators have it
  switched off. `harness/vitrine-dj` replays answers that it gave on a Mac.
- **Playing a playlist from its top for a mood or genre request:** in `harness/vitrine-dj` only.
- **The voice** is meant to stay silent with VoiceOver and in the sleep timer's fade, and to stop at a phone call. None of these was tried. Nor was a set that
  plays on another device, where the voice stays silent; only the harness has that case.
- **The length of sets, and queues with 8 to 12 songs of the DJ** (2026-12-23): in `harness/vitrine-dj` only.
- **Sets made ahead, a session that starts again when it has run out, and what is said first** (2026-12-23): in `harness/vitrine-dj` only.
- **AutoMix,** Spotify's blending of one song into the next: whether it works between the DJ's songs is not known, because it blends nothing in the simulator.
