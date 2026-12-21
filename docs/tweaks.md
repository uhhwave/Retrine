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
Debug-only instrumentation compiled into FLEX/driver builds (`SG_DRIVER=1`): screen/view-tree dumps (`Diagnostics.x`), HTTP phone driver & auth (`Driver.m`, `SGDriverAuth`, `SGDriverCommand`), player-state inspection (`PlayerState.x`), and main-thread hang sampling (`SGHangSampler`).

### `Settings/`
Retrine Settings UI framework shared across layers: `SGPage` (page hosted on Spotify's navigation stack), `SGModPage` (declarative sections, switches, choices, sliders, links, conditional visibility), `SGPageStyle` (system Settings styling), `SGSettingsSearch` / `SGSettingsIndex`, `SGGlowSwitch`, `SGMarquee`, `SGEffectiveAccent`, `SGLikedColor`.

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
| `ArtistBlock/` | Blocked-artist storage, settings, and automatic track skipping (`ArtistSkip.x`). |
| `ArtistProfile/` | Custom artist profile headers/avatars/animated clips, identity resolution, storage (`SGArtistProfileStore`), and profile menu hooks. |
| `ArtworkManager/` | Local custom cover inventory, library/folder artwork binding (`SGArtworkItems`, `SGFolderCovers`), rendering, and studio backend. |
| `AudioEffects/` | Real-time audio DSP engine (`SGDSPEngine`): graphic EQ, AutoEq, Convolver (IR), reverb, crossfeed (`libbs2b`), Liveprog (EEL2), and presets. |
| `AutoMix/` | Unified settings and bridge for Spotify Automix and crossfade controls. |
| `Connect/` | Local-network Spotify Connect device discovery workaround for re-signed IPAs. |
| `ContextMenu/` | Parsing, hiding, and reordering Spotify `⋯` context menu rows. |
| `CustomVideo/` | User-selected photo/video custom artwork storage (`CustomVideoStore`) and muted `AVPlayer` playback (`CustomVideoPlayback`). |
| `Flags/` | Spotify remote-config flag overrides (`Flags.x`) and IPA-extracted flag catalog (`SGFlagList.m`, gitignored). |
| `Fonts/` | Downloadable SIL OFL font library and font registration for lyrics/UI styling. |
| `Gestures/` | Hold-to-speed-up player cover gestures and double-tap zone configuration. |
| `GlassNotice/` | Main-thread translucent status notices for Retrine-owned actions. |
| `Haptics/` | Control haptics and background-capable iOS Music Haptics integration. |
| `HeadGestures/` | AirPods head-motion (nod/shake) playback controls. |
| `Keyboard/` | Hardware keyboard shortcuts and stepped volume controls. |
| `LikedSongs/` | Liked Songs multi-selection, search, artist track listing, and saved-state markers. |
| `ListeningStats/` | On-device listening play counter, history aggregation, and statistics UI. |
| `LiveActivity/` | Live Activity and Dynamic Island state publisher for current lyrics, queue, and controls. |
| `LocalFiles/` | Local audio file import, folder/artist/album browsing, and local `.lrc`/`.ttml`/`.xml`/`.txt` lyrics import (`LocalLyrics`). |
| `LockScreenLyrics/` | Lock Screen / Now Playing single-line lyric display and metadata integration. |
| `Lossless/` | Streaming quality controls and local FLAC/ALAC lossless stream replacement matching. |
| `Lyrics/` | Core karaoke data model (`SGKaraokeLine`, `SGKaraokeWord`), timing clock (`KaraokeTiming`), offline store (`LyricsStore`), language detection, offline romanization (`Romanise`), and `KaraokeSource.x`. |
| `LyricsBackground/` | Shared CPU fallback background renderer used by Lock Screen artwork and Lyrics PiP. |
| `LyricsMeanings/` | Song line annotations and cultural/meaning lookup (`Meanings.m`). |
| `LyricsPiP/` | Opt-in Picture-in-Picture synced lyrics overlay (with pronunciation and translation). |
| `LyricsSources/` | Multi-provider synced lyrics orchestration: walk lifecycle/scheduling/recovery (`LyricsSources.m`), shared models (`LyricsModels`), invocation/timeout management (`LyricsInvocation`), result ranking/merging (`LyricsRanking`), track metadata & availability cache (`LyricsTrackMetadata`), credit registry (`LyricsCreditRegistry`), LRCLIB/ALSong pins (`LyricsPins`), host health/rate-limiting (`LyricsHosts`), bounded HTTP transport (`LyricsRequest`, `SGBoundedRequest`), manual source picker (`LyricsPick`), TTML/LRC/YAML parsers (`SGTTML`, `TTMLResult`, `Lyricsfile`, `SongMatch`), Spotify request hook (`LyricsHook.x`), and 17 provider adapters. |
| `LyricsTranslation/` | On-device and API-backed lyric translation (Apple Translation, Apple Intelligence, Google, Bing, DeepL, Gemini, Claude, OpenAI-compatible), memoization, and request builders. |
| `Navigation/` | Custom tab-bar "Add a Tab" configuration shared across UI modes. |
| `Pixie/` | Bridge between Pixie native offline downloads and automatic offline lyrics persistence. |
| `PlanLabel/` | Cosmetic customization of the Account settings plan label. |
| `Player/` | Shared player state observer (`PlayerState`), playback speed/pitch engine (`SpeedPitch`), audio quality badge, DJ queue controls, sleep timer, and track metadata hooks. |
| `Privacy/` | Telemetry endpoint blocking (`Privacy.x`) and share-link tracking parameter stripping. |
| `ShaderPort/` | Metal/WGSL shader runtime (`SGShaderPortEngine`), WGSL draft compiler bridge (`Draft.m`), store/import, native Core Graphics/Core Text Lock Screen lyric cards (480×640, bundled designs and basic CSS hints for imports), 6-second shader clips, and thermal/low-power throttling. |
| `Sing/` | On-device karaoke vocal reduction (`SGSingEngine`, CoreML Mel-Band RoFormer separator, model loader, playback command queue). |
| `SongDNA/` | Shared SongDNA feature enablement hook. |
| `SponsorBlock/` | Podcast SponsorBlock hash-prefix API lookup, skip/Ask/Undo state machine, and progress-slider marker renderer. |
| `SpotifyMetadata/` | Account-scoped Spotify metadata/album/track fetch helpers (`SGScopedHeaders`). |
| `SpotifyPrefs/` | Capture and read/write bridge for Spotify's internal playback preferences object. |
| `WireGuard/` | Optional app-local WireGuard/proxy C ABI bridge, admission/loader policy, credentials/Keychain, transport hooks, and settings UI. |

The ad blocker is adapted from EeveeSpotify Reincarnated (GPL-3.0) and layers four independent checks: `AdNetwork.x` cancels ad requests before send and synthesizes empty responses; `AdHubs.x` and `Feeds.m` strip ad components from Hub JSON and protobuf feeds; `AdServices.x` stubs Swift ad/upsell services only when class, selector and ABI match; and `Premium.m` rewrites account attributes and remote configuration under Spoof Premium. `AdPopups.x` drops Encore upsell dialogs. `Hide ads`, `Hide upsells` and `Spoof Premium` are separate switches. The historical ESR parity notes recorded deliberate non-ported hooks with no Objective-C `-load` in the verified build; new service hooks need a fresh decrypted IPA and `scripts/audit-ad-services.py`. Harnesses: `harness/adblock/build.sh` (Hub, services, network, DJ, offline, settings) and `harness/audit-faults/build.py` (feed classifier boundaries).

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
| `Album/` | Redesigned album header, tracklist layout, glass actions, and field styling. |
| `Artist/` | Redesigned artist page layout, decluttering, and header controls. |
| `ArtworkStudio/` | Redesigned artwork manager UI and cover-binding flows (`SGRArtworkManager`, `SGRArtworkBinding`). |
| `BulkTranslation/` | Batch album/playlist lyric translation session manager and progress UI. |
| `ContextMenu/` | System-style `UIMenu` replacement for Spotify's `⋯` sheets. |
| `CoverArt/` | Redesigned cover-art presentation hook (`CoverArt.x`). |
| `Home/` | Redesigned decluttered Home sections, Friday accent border, and glass header. |
| `Kit/` | Shared Liquid Glass design system (`SGRTokens`, `SGRGlass`, `SGRGlassDesign`, `SGRAccent`, `SGRHeroVeil`, `SGRPress`, `SGRRollingDigits`, `SGRRestyle`, and reusable layout/control primitives). |
| `Library/` | Redesigned Your Library header, compact mode, and create-menu integration. |
| `Lyrics/` | Apple Music-style redesigned karaoke lyrics view and tooling: core view lifecycle/chrome (`SGRKaraokeView.m`, `SGRKaraokeViewPrivate.h`) decomposed into cohesive categories (`+Actions`, `+Browsing`, `+Layout`, `+Menu`, `+Playback`, `+Translations`, `+Viewport`), shared layout/row primitives (`SGRKaraokeLayout`, `SGRKaraokeRows`, `SGRKaraokeFade.inc`), appearance/style settings (`LyricsLook`, `LyricsStyle`, `LyricsText`), Sing mic button (`SGRSingButton`), lyric card sharing (`LyricCardPicker`), word study (`WordStudy`), meaning sheet (`MeaningSheet`), auto-translation status (`AutoTranslation`, `TranslationStatusView`), and page hooks (`KaraokePage.x`, `LyricsPage.x`). |
| `Navbar/` | Redesigned Liquid Glass tab bar, split-tab geometry, and settings preview. |
| `Navigation/` | Redesigned tab selection and navigation stack coordination. |
| `NowPlaying/` | Redesigned Next DJ Set button and Now Playing chrome helpers. |
| `NowPlayingBar/` | Redesigned glass mini-player card and iPad regular-width capsule bar. |
| `Pages/` | Glass styling and header/bar adaptations for secondary Spotify pages (chat, pickers, equalizer, web browser, create/save sheets). |
| `Player/` | Redesigned full-screen player: cover/lyrics/queue stage (`PlayerLyrics.x`, `PlayerLandscape.x`), background modes & audio/lyric visualizers, Apple Music-style queue, controls, progress bar, and settings. |
| `Playlist/` | Redesigned playlist header, list styling, and saved-indicator alignment. |
| `Podcast/` | Redesigned podcast episode pages, chapter sheets, and podcast view styling. |
| `Profile/` | Redesigned user profile header and playlists styling. |
| `Search/` | Redesigned Browse/Search glass categories, search bar, and Spotify Code header button. |
| `ShaderPort/` | Redesigned player Metal shader canvas integration, lyric atlas/line uniforms, and audio reactivity (`SGRShaderPlayer`, `SGRShaderSound`). |
| `SongDNA/` | Redesigned SongDNA popup and report styling. |
| `Theme/` | Redesigned theme palette selection, persistence (`SGRThemeStore`), and settings. |

### `App/`
Top-level composition layer wiring all lower layers together:
- `ModSettings.x`, `Pages.h`, `Pages.m`: Retrine Settings root entrypoints (long-press Home tab, side menu, Spotify Settings) and composed settings pages.
- `About/`: Version/release update checker (`Update.m`), settings backup/export/import (`Backup.m`), diagnostic report capture & redaction (`Report.m`, `CaptureReport.m`, `SGDiagnosticRedaction`), signing expiry display, and licenses.
- `Onboarding/`: First-launch welcome tour, Spotify version compatibility list (`Onboarding.h`), and release changelog sheet (`WhatsNew.m`).
