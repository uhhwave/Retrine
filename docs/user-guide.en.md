<p align="right"><a href="user-guide.md">한국어</a> · <b>English</b></p>

# Retrine User Guide

Retrine is an open-source extension for Spotify on iOS that adds a Liquid Glass redesigned interface, multi-source synced lyrics with translation and Karaoke, audio effects, Lock Screen artwork and Live Activities, and privacy controls. For quick answers and troubleshooting, see the [FAQ & Troubleshooting Guide](faq.en.md).

> **Note:** Retrine never distributes prebuilt IPAs or packages. Build and sign your own IPA from a decrypted copy of a supported Spotify version using GitHub Actions or a Mac/Linux machine. See [README.en.md](../README.en.md#build-it-yourself) for build steps.

## Contents

- [1. Getting Started & Compatibility](#1-getting-started--compatibility)
- [2. Look & Navigation](#2-look--navigation)
- [3. Screen Settings](#3-screen-settings)
- [4. Player](#4-player)
- [5. Lyrics, Translation & AI](#5-lyrics-translation--ai)
- [6. Audio & Playback](#6-audio--playback)
- [7. Outside Spotify & Devices](#7-outside-spotify--devices)
- [8. Privacy, Network & Downloads](#8-privacy-network--downloads)
- [9. Advanced & About](#9-advanced--about)

---

## 1. Getting Started & Compatibility

### Supported Versions & Requirements

Retrine officially supports decrypted IPAs of Spotify **9.1.90, 9.2.0, 9.2.2, 9.2.4, 9.2.6 (primary target), and 9.2.10 (experimental compatibility)**. Unlisted versions still launch, but Mod Settings displays a warning banner at the top and some features may not work properly.

- **Spotify’s native look:** iOS 16.1+
- **Live Activity & WireGuard / proxy routing:** iOS 17+
- **Karaoke (vocal reduction) & background Music Haptics:** iOS 18+
- **Redesigned UI, Lock Screen full-screen artwork, Apple Translate & Apple Intelligence:** iOS 26+

### Installation, Bundle ID & Safari Extension

GitHub Actions builds default to `app.retrine.player`, which installs alongside official Spotify. Mac builds default to `com.spotify.client`, which replaces official Spotify if signed with that ID. Because iOS treats different bundle IDs as separate apps, login state, settings, and downloads do not transfer automatically between them.

- Always match the IPA’s Bundle ID to your signing certificate’s App ID. In Feather, enter the App ID under **Identifier** and keep **PPQ protection** off.
- Free Apple ID signatures expire every 7 days and have tight App ID limits, so most free-account users must enable extension removal when building. Removing extensions also removes Live Activity, the Safari extension, and Spotify’s widgets, Siri, and notification extensions.
- **Safari extension (Open in Retrine):** With extensions included, open iOS **Settings › Safari › Extensions**, enable **Open in Retrine**, and allow it on `open.spotify.com`, `spotify.link`, and `spotify.app.link`.

### Welcome Tour & Opening Mod Settings

Shortly after Home appears on first launch, the **Welcome tour** opens. It preselects **Redesigned** on iOS 26+ and **Native** below iOS 26. Turning **No ads** on enables Hide ads, Hide upsells, and Spoof Premium together (SponsorBlock is opted in separately and defaults off).

Open **Mod Settings** (which opens the main **Retrine** settings screen) in any of three ways:

1. **Hold Home** on the tab bar.
2. Open the side drawer (profile icon) and tap the first row, **Mod Settings**.
3. Open Spotify’s own Settings and tap **Mod Settings** at the very bottom.

In Redesigned UI, the settings search field starts hidden above the list; pull down to reveal it. Search supports keywords and Korean initial consonants, and keeps up to 6 **Recently Opened** pages. Settings marked as requiring a restart take effect only after you close Spotify and reopen it yourself.

### Mod Settings Top-Level Menu Map

Any active signing or environment warnings appear above the six top-level sections. Conditional rows appear only when supported by your build or iOS version.

| Section | Pages |
|---|---|
| **Look & navigation** | Redesigned UI · Appearance · Tab bar |
| **Screens** | Home · Search & Library · Player · Lyrics · Clover (Clover builds) · Albums · Artists · Playlists |
| **Audio & playback** | Audio effects · Karaoke · AutoMix · Playback & local files · Listening stats |
| **Outside Spotify & devices** | Lock screen · Live Activity (iOS 17+) · Picture in Picture · AirPods gestures · Vibrations |
| **Privacy, network & downloads** | Premium, ads & privacy · WireGuard & proxy (WireGuard builds) · Pixie downloads (Pixie builds) |
| **Advanced & about** | Labs · DJ · All flags · Mod |

---

## 2. Look & Navigation

### Switching Between Redesigned UI & Native

**Path:** `Mod Settings → Look & navigation → Redesigned UI` (default Off, restart required)

- **Redesigned UI (On):** Uses iOS 26’s Liquid Glass interface with a glass tab bar, mini player, Apple Music–style lyrics, and streamlined Home, Search, Library, Album, Artist, and Playlist views.
- **Native (Off):** Keeps Spotify’s own interface and applies native tweaks such as element hiding, Home gradient, AMOLED background, and custom accent colors.
- **Below iOS 26:** The row shows `Untested on iOS <version>` and requires confirming **Turn On and Restart**. It defaults to a dark blur, with an optional **Appearance → Legacy Liquid Glass** toggle (default Off, restart) on supported devices. If Spotify fails to start normally within 15 seconds, the next launch automatically falls back to Native and turns Redesigned UI off.

### Appearance — Shared Options

**Path:** `Mod Settings → Appearance`

Redesigned and Native keep separate look-specific settings, while the following options work in both looks:

- **Background** (default `Default`, immediate): Set browsing-page backgrounds to `Default`, `Solid Colour` (initial `#283448`), `Custom Photo`, or `Now Playing Artwork`. Separate from the full-screen player background.
- **Song text colors** (immediate): Set `Song title color` and `Artist name color` to `Default` or `Custom`. Individual songs and albums can also be colored from their menus (up to 500 total).
- **Multi-select color** (default `Follow Accent`): Controls multi-select highlight color.
- **Pages & badges → Plan label** (default `Default`, immediate): Set the profile plan badge to `Default`, `Custom` (up to 64 characters with custom background and text colors), or `Hidden`. Cosmetic only; does not change your subscription.
- **Font & app icon → Font** (restart required): Defaults to `San Francisco` in Redesigned and Spotify’s default font in Native. Choose built-in fonts, installed iOS families, 16 downloadable **Free fonts** (9 Korean, 7 Latin), or **Add a font file** (`.ttf`, `.otf`, `.ttc`, `.otc`, up to 32 files / 64 MiB). Select every style file of a single font family together to preserve bold and italic weights.
- **Font & app icon → App icon** (immediate): Search and switch between Default and 48 alternate icons.
- **Cover & Logo Studio:** Search, filter, and bulk-delete custom album covers, album logos, artist logos, and folder covers added by holding an album cover, artist name, or folder menu. Supports 6 image effects (`Original`, `Clean Shadow`, `Soft Glow`, `Glass Tint`, `Soft Vignette`, `Monochrome Contrast`) and 0.5–2× scaling.

### Appearance — Redesigned vs. Native Options

**Path:** `Mod Settings → Appearance`

**Redesigned UI only:**

- **Accent:** `Accent source` (default `Picked` / `Automatic`), `Accent color preset` (default `Custom` `#37F200`, `Spotify`, `Apple Music`), and `Accent color` picker with recents. `Automatic` follows the active page and playing cover.
- **Glass & motion:** `Glass material` (default `Regular` / `Clear`, restart), `Glass tint` (default `None` / `Light` / `Dark` / `Accent`, restart), `Glass touch response` (default On, restart), `Motion` (default `Standard` / `Snappy` / `Reduced`, immediate), and `Haptic feedback` (default `Standard` / `Light` / `Off`, immediate). iOS Reduce Motion and Low Power Mode always scale down animations.
- **Theme → Choose or edit a theme** (default `Default dark`, immediate): Pick `Default dark`, `Light`, `Artwork tint`, or use **Duplicate theme** to create up to 16 custom themes (40-character name limit) editing 6 color roles across All pages, Home, Library, Detail pages, and Player. Swipe a color to inherit.
- **Pages & badges:** `Saved mark` (default `Spotify’s` / `Plain checkmark` / `Dot` / `Heart`, restart), `Explicit badge` (default `Spotify’s` / `E` / `19` / `Hidden`, immediate), `Header action buttons` (default `Glass` / `Flat`, immediate), `Page title when scrolled` (On, immediate), `Play in the page’s color` (On, restart), `Playing track in the page’s color` (On, immediate), and `Cover beside the title` (iPad only, applies in wide windows, On, immediate). `Animate covers in the bar and lists`, `Playing bars in lists`, `Blur covers on scroll`, and `Open pages from their artwork` default Off.

**Native only:** `AMOLED background` (Off, restart), `Accent color preset` (default `Spotify` `#1ED760`, restart), `Accent color` (restart), and `Hide explicit badge` (Off, immediate). The Native Home gradient is under **Screens → Home**.

### Context Menu Customization

**Path:** `Mod Settings → Appearance → Menus` (immediate)

Customize `⋯` menus for Tracks, Albums, Playlists (both looks; Album and Playlist layouts are stored per look), and the Redesigned Player.

- **Discovering Spotify items:** Individual Spotify actions appear in an editor only **after you open that `⋯` menu once**. For Track menu, open `⋯` next to a track inside an album or playlist.
- **Editing:** Redesigned Player, Album, and Playlist menus use three sections (`Main menu`, `More`, `Hidden`; tap to cycle). Other menus use `Main menu` and `Hidden`. Drag items to reorder; the `Spotify options` block cannot be hidden. Tap **Reset to default** in the top right to restore defaults.
- **Additional toggles:** `Show menu icons` (Redesigned only, default On) and `Album in song menus` (both looks, default Off).
- **View Track Releases:** Available in track menus (both looks) and the Redesigned player menu; checks part of the first artist’s Spotify catalog and singles by the other credited artists to find other releases containing the song.

### Tab Bar

**Path:** `Mod Settings → Tab bar` (all changes apply immediately)

Redesigned and Native maintain separate tab lists. **Add a tab** offers 17 presets (Home, Search, Your Library, Liked Songs, Playlists, Albums, Artists, Podcasts, Audiobooks, Downloads, Your Episodes, Browse, New Releases, Made For You, Concerts, Queue, Create) plus Spotify share links and `spotify:` URIs.

- **Redesigned Tab bar:** Includes a live preview plus `Custom tab bar` (default On; turning it off keeps your list while showing Spotify’s tabs), `Icons and names` / `Icons only` (default `Icons and names`), `Apple symbols` (On), `Tabs in the accent` (below iOS 26 only, Off), `Fade under the bar` (On; blur 0%, fade 50%, height 88 pt), `Tab bar shader` (Clover builds, Off), `Vibrate when switching tabs` (On, follows Vibrations › Controls), `Open keyboard on Search` (Off), and `Glass tint` (default `Default`).
- **Organizing Redesigned tabs:** Drag tabs between **Main bar** and **Apart, on the right**. Tap a tab name to edit its label, icon, link, or placement, and tap its checkmark to show or hide it. Hiding all tabs restores Spotify’s stock tabs. Below iOS 26, only the **last visible tab** in the split group sits apart while your full order is preserved.
- **Native Tab bar:** `Custom navbar` (On), drag-to-reorder and tap-to-hide list, `Add a tab…`, `Split tabs` (per-tab switches, all default Off), and `Use Spotify’s order`.

---

## 3. Screen Settings

### Home

**Path:** `Mod Settings → Home` (most changes require a restart)

- **Redesigned Home:** `Home look` (On), `Glass shortcuts` (On), `Top picks` (On), `Cards from` (default `First shelf`), `Color behind Top picks` (On), `Show Top picks heading` (Off), `Playing song’s color` (Off), `Shortcuts` (Shown), `Podcasts and audiobooks` (Shown, immediate), `Following button` (Off, immediate), `Title stays on scroll` (Off), `Song suggestions` (Off), `Video and playlist previews` (Off), and `Flowing background` (Off, immediate; `Motion speed` default `Normal`, `Pulse to the beat` Off).
- **Shelves:** Music shelves seen in the last 30 days populate the **Shelves** list with individual show/hide switches. Long-press any shelf heading on Home to **Use for Top Picks**, **Reset to First shelf**, or **Hide shelf**. On Fridays, Home’s header pill ring automatically picks colors from New Music Friday artwork (or pink/purple as fallback).
- **Native Home:** `Gradient` (`Show` Off; 8 colors, 3 strengths, 4 heights), `Pull to refresh` (Off), and `Hide on Home` (`Filter pills`, `Shortcuts grid`, `Promo cards`, `Preview cards`, all Off). The DJ card setting lives under **Advanced & about → DJ** in both looks.

### Search & Library

**Path:** `Mod Settings → Search & Library` (restart required)

- **Both looks:** `Show Spotify stream counts` for `Search results`, `Liked Songs`, and `Liked Songs by artist` (all Off), plus `Pin search and sort` (Off). In **Liked Songs**, tap **Select** for built-in multi-select actions (Select All/Visible, Deselect All, Add to Playlist, Add to Queue, Remove from Liked Songs).
- **Redesigned only:** `Hide on Search` (`Video carousels` and `Everything else` default hidden; category cards remain), `Tinted glass` (On), `Spotify Codes` (Off, adds a scanner button to the header), `Top result’s color` (On), `Compact library` (Off, replaces filter chips with a sort/view menu), `Playing song’s color` (Off), `Liked Songs artwork` (default `Default`, 4 styles, immediate), `Pull down to search playlists and Liked Songs` (On), and the shared `Flowing background` controls.
- **Native only:** `Hide the video carousel in Search` (Off) and 7 optional Library flag switches (all Off).

### Albums, Artists & Playlists

**Path:** `Mod Settings → Albums` / `Artists` / `Playlists` (restart required)

Albums and Playlists each have a `Header style`: `Classic` (default), `Round` or `Beside`. Cover layout, picture-aware cover and `CD cover` are Classic options. On albums, turn on `CD cover` (off by default) to choose `Disc style` (`Cover art` by default, `Album colour`, `Silver` or `None`), `Slide out on open` and `Shine with tilt` (both on), or `Animated cover on disc` (off). Tap the exposed disc to spin or zoom, or the sleeve to see the cover.

- **Albums (Redesigned):** `Cover layout` (default `Card` / `Full screen`; `Picture-aware cover` Off when Full screen), `Artist picture` (On), `Move Download to the ⋯ menu` (Off), `Countdown to album release` (On), `Compact album metadata` (Off), `Animated covers` (On, ~5 MB each, paused in Low Power Mode), `Album notes` (default `Under tracks` / `Under Play` / `Off`), `Album genre` (Off), `Pull down to search tracks` (On), `Show search button` (Off), `Track numbers` (Off), `Play counts` (default `In the row` / `In menu` / `Off`), and `Count source` (default `Your plays` / `Spotify plays`). Lower-page clutter switches default hidden (non-English Spotify uses `Everything else`).
- **Hold an album cover:** Pick `Automatic`, `Other editions…` (same-artist, same-title Apple Music animated covers), `Choose from Photos…` (photo or up to 30 s video), `Cover & Logo Studio`, or `Remove my choice`. When **Spoof Premium** is enabled, album `⋯` menus also offer **Add to Queue**.
- **Artists (Redesigned):** `Use Apple Music logos` (On; hold name/logo to replace), `Animated artist artwork` (On), `Header style` (default `Classic` / `Portrait` / `Circle`), `Logo effect` (default `Off`; ten Metal effects drawn on the device, applied without a restart), `Reacts to tilt` (On, needs a logo effect; still under Reduce Motion, Low Power Mode or heat), `Round artist Play` / `Cut-out Play` / `Accent Play button` (all Off), `Artist photo` (default Spotify only; Apple Music can be added), `Picture-aware photo` (Off), `Monthly listeners in About` (Off), `Heart icon for Follow` (Off), `Videos` and `Music, Video and Merch tabs` (hidden by default), and `Artist pick` / `Release countdown` / `About` (shown by default). Also includes **Hidden releases**, discography search (`Release, song, artist, year or type` — including tracks and collaborating/featured artists), custom artist header photo/video (hold header, up to 30 s silent loop), and **Popular** top-song count (Spotify default or 1–10) and stream-count hiding.
- **Playlists (Redesigned):** `Cover layout` (default `Full screen`), `Open cover on tap` (On), `Animated covers` (On; hold cover to pick a photo/video), `Creator and length` (On), `Creator picture` (On), `Description` (On), `Show Spotify stream counts` (Off), `Curation pills` (hidden), `Recommended songs` (shown), and `Sort and Mix` (On). Album and playlist `⋯` menus include **Translate Lyrics in Bulk**.
- **Native (Albums, Artists, Playlists):** Offers artwork backgrounds, header/page element hide switches, album track search, and stream count toggles (most default Off).

### Clover (Metal Shaders)

**Path:** `Mod Settings → Clover` (Clover builds only, immediate)

Compiles Metal and WGSL shaders on device for the player, lyrics, tab bar (requires Redesigned UI), and Lock Screen (requires iOS 26+).

- **Controls:** `Enable Clover` (Off), `Performance` (default `Automatic`, `Battery Saver` 20 fps/40%, `Balanced` 30 fps/55%, `Quality` 60 fps/100%), `HDR highlights` (Off, supported displays), `Player shader` / `Lyrics shader` / `Lock Screen shader` (all default `Off`), `Adjust selected shader`, `Import shader from Files` (WGSL draft ZIP, Workshop JSON, or Metal source; up to 8 MB), and `Rescan library`.
- **Lock Screen & power limits:** Lock Screen shaders support 6-second loops or `Synced Lock Screen card`, overriding standard Lock Screen artwork/lyrics while active. Effects pause automatically in Low Power Mode or serious device heat.

---

## 4. Player

### Player Backgrounds (Redesigned UI)

**Path:** `Mod Settings → Player` (live preview at top, immediate) or Player `⋯ → Background`

Choose `Artwork` (default), `Black` (`Pure Black`), or `Your Photo` under **Behind the Player**. With `Artwork`, select from five styles:

| Style | Behavior & Options |
|---|---|
| **Still** | Holds a blurred album cover in place. |
| **Colors** (default) | Slowly drifts colors sampled from the cover. |
| **Fluid** | Flowing blurred artwork that rests on pause. Options: `Style` (default GPU `Smooth` / `Light`), `Speed` (100%), `Warp` (100%), `Blur` (24), `Saturation` (110%), `Brightness` (100%), `Grain` (100%, Smooth only), and `Reset`. |
| **Animated** | Plays Spotify Canvas or Apple Music animated album covers. Set `Song without a clip` fallback (default `Fluid`, plus Still, Colors, Full-screen cover, Visualizer) and `Keep background still` (Off). Configure source priority under **Playback & local files → Artwork sources**. |
| **Visualizer** | Four audio-reactive styles (**Hills** default, **Bars**, **Nebula**, **Halo**) and three synced-lyric styles (**Lyrics**, **Poster**, **Cut**). `Shuffle styles` and `Ignore heat warnings` default Off. |

In the Redesigned player, when `Shrink cover when paused` (default On, immediate) is enabled, pausing shrinks the cover to 80% scale (or keeps full size and dims it under iOS Reduce Motion). Turning this toggle off keeps the cover at 100% without dimming.

### Controls, Buttons, Landscape Mode & Queue

**Path:** `Mod Settings → Player`

- **Redesigned Controls:** `Header glass` (On, AI DJ top controls), `Where it plays from` (default **Off**), `Volume` (On, restart), `Follow the cover` (Off, restart), `Lyrics Line` (Off, restart; default size 19 pt), `Shrink cover when paused` (On, immediate), `With CD` (Off), `Simplify song titles` (Off), `Rolling time digits` (On, restart), `Add button` (default `Off` / Star, Spotify, Heart; restart), `Hide the Dislike button` (Off), `Hide the AI Chat button` (Off), `Music app icons` (On), `Audio output icons` (On), `Color the device button` (On), `Podcast pages and player` (On, restart), and `Music-like player close` (Off, restart).
- **Redesigned Buttons & Elements:** Under `Buttons` (restart), `Shuffle` and `Repeat` are shown by default while `Video` (Switch to video) is hidden by default. Under `Player elements`, set `Queue search bar`, `Lyrics options button`, and `Lyrics scroll timestamp` to `Glass` (default), `No Glass`, or `Hidden`.
- **Landscape Player (Redesigned, iPhone only):** `Landscape player` (default Off) allows landscape rotation even with lyrics closed, with `Button 1` / `Button 2`, `Layout` (`Side by side` default / `Cinema`), `Artwork in side-by-side mode` (`Left` default / `Right`), `Show clock`, `Playback progress`, `Show lyrics when available`, `Keep screen on during playback`, and `Hide controls only on tap` (all default Off).
- **Queue:** Redesigned `Queue` defaults to `Spotify`. Switching to `Apple Music` (restart required) opens the queue inside the player with shuffle, repeat, sleep timer, AutoMix, and drag-to-reorder handles (two-column iPad layouts always place the queue beside the cover). `Show recently played songs in queue` (On, up to 10 tracks) includes a **Clear** button that only hides items on that page without altering your Spotify listening history.
- **“Added to Queue” notification (both looks):** Style (default `Default` / `Compact` / `Off`), `Display duration` (default `Default` / 1–3 s), and `Swipe down to dismiss` (Off).

### Mini Player, Gestures, Speed & Pitch & Audio Quality Badge

**Path:** `Mod Settings → Player`

- **Redesigned Mini Player:** `Minimize while scrolling` (On), `Expand on scroll up` (below iOS 26 only, On), `Device button when minimized` (Off), `Artist under the title when minimized` (Off), `Artists` (default `All` / `Main artist` / `None`), `Next button` (On), `Artwork shape` (default `Circle` / `Rounded square`), `Glass tint` (default `Default` / `Follow the cover` / `Custom`), `Device button` (default **Off**), `Hide the progress bar` (Off), `“Listening on” banner` (On), and `Like button` (Off, restart).
- **Native Player:** Provides `Mini player`, `Queue & devices`, `Player screen` (Artwork background, Glass header buttons, Disable Canvas, etc.), `Hide cards below the player`, and `Hide on the player` (all default Off, restart advised).
- **Gestures (both looks):** `Double tap the player` (default Off) configures `Split` (default `Three columns` / `Two columns` / `Three by three`), `Seek step` (default 10 s), and per-zone actions. `Hold edge for 2×` (default On; 1.5×/2×/3×) temporarily speeds up playback while holding either outer third of the cover.
- **Cover tap & Audio quality (both looks):** `Full screen cover on tap` (default On; suppressed when a configured gesture claims the tap) and `Audio quality` (default Off, immediate; shows a badge below the progress bar—tap for sample rate and source. Still reflects Spotify’s stream even when Lossless files is active).
- **Remember Speed & Pitch (both looks, default On):** Open Player `⋯ → Speed, Pitch & Reverb` to adjust Speed (0.5–2×), Pitch (−12 to +12 semitones), Reverb (0–100%), `Pitch follows speed` (On), and `Keep for This Song` (up to 200 saved tracks).

---

## 5. Lyrics, Translation & AI

### Lyrics Look, Styles & Display Options

**Path:** `Mod Settings → Lyrics` (look, pronunciation, furigana, delay, and auto-translation apply live)

The Redesigned lyrics page opens with a live preview offering five **layout presets**—`Apple Music` (default: 34 pt, 24 pt, 100%, 100%, 100%), `Large`, `Compact`, `Calm`, and `Vivid`—plus **Adjust → Tune look** for Text size (22–40 pt), Line spacing (12–40 pt), Blur/Glow/Wave (0–200%), `Active line position`, `Surrounding lines`, `In the player` / `Landscape and full screen` scaling, and `Word motion`.

- **Lyrics styles** (Redesigned, default `Apple Music`): Choose `Apple Music`, `Aurora`, `Neon`, `Shimmer`, or `Outline` from live sample cards.
- **Lyric colors** (Redesigned, default `Default`): Choose `All white`, `Custom colors` (Solo, Duet lead/second voice, Backing vocals), or `Follow the cover`. Extra switches: `Highlight English rhymes` (Off) and `Word study` (Off; sends individual lines when AI is configured).
- **Text sizes** (Redesigned): Drag to reorder prominence for `Lyrics`, `Pronunciation`, and `Translation`, and tune per-role Size (80–130%), Weight, and Brightness (40–140%).
- **Display toggles (Redesigned):** `Simulate word timing` (Off, estimates word flow for line-timed lyrics), `Pronunciation` (Off), `Pronunciation alphabet` (default `Latin` / `Hangul` — Hangul reads Japanese and Chinese offline and replaces Japanese reading), `Japanese reading` (default `Romaji` / `Hiragana`), `Furigana` (Off, readings above kanji), `Keep screen on` (On), `Smooth lyrics (120 Hz)` (On), `Name the breaks` (Off), `Show backing vocals on cue` (Off), `Highlight on tap` (On), `Hide the controls` (default `Everything` / `Off` / `Keep the title`), `Keep the mic` (On), `Lyrics behind the mic` (Off), and `Landscape lyrics` (On).
- **Native display:** `Glass lyrics` (default Off, restart advised).
- **Tap to seek (Redesigned):** Tap any synced (timed) lyric line to jump straight to that playback position—built in by default with no toggle required (untimed plain lyrics do not seek). `Highlight on tap` (default On) only controls the visual highlight flash behind the tapped line; turning it off does not disable tap-to-seek. Tapping `Single-line lyrics` under the player cover opens the lyrics view rather than seeking.
- **Sharing & Line meanings (Redesigned):** Hold any lyric line to `Copy`, `Share`, or `Share as Card` (up to 6 lines, optional pronunciation). `Line meanings` (default `Off` / `From the artist` / `Artist and editors` / `Everyone`) displays Genius annotations and is separate from AI Explain References.

### Timing & Sync

**Path:** `Mod Settings → Lyrics → Timing → Delay` (both looks, default `0 ms`, immediate)

- **Global delay:** 0–1,000 ms in 25 ms steps; positive values show lyrics later to compensate for Bluetooth audio lag.
- **Per-song & per-device Sync (Redesigned):** Open the lyrics corner menu → **Sync** to adjust `This song` (up to 500 saved tracks) and your connected headphone/speaker by −5,000 to +5,000 ms in 10 ms or 100 ms steps. The effective offset is `Global delay + Song offset + Output device offset`.

### 17 Lyrics Sources, Offline Storage & Import

**Path:** `Mod Settings → Lyrics → Sources` / `Offline & imported lyrics`

Retrine registers 17 sources, with a fresh default active order of **Imported lyrics → BiniLyrics → Open Lyrics → LyricsPlus → Musixmatch → (Spicy Lyrics / Deezer if configured) → LRCLIB → (Genie for Korean / PetitLyrics for Japanese / KuGou for Chinese)**. Unison, NetEase, Bugs, ALSong, QQ Music, and Genius can also be enabled and reordered. Genius is untimed; Bugs, Genie, and ALSong are line-timed only.

- **Request mode & lyric types:** `Request mode` defaults to **Word timing first** (up to 3 sources in parallel respecting priority), with `In order` (`Prefer word-by-word timing` default Off) and `All at once`. Per-source type defaults to `Any` (`Synced only` or `Word synced only` optional). `Lyrics for every track` defaults On; `Show source` (Redesigned) defaults Off.
- **Source accounts:** Enter credentials under `Source accounts` for Spicy Lyrics (publishable key) or Deezer (ARL).
- **Switching & searching for the current track (Redesigned):** Use Player `⋯ → Lyrics Source` or the lyrics `Sync` sheet to switch sources or **Search Lyrics** (LRCLIB / ALSong) and pin a match (pick `Automatic` to reset).
- **Offline & import:** `Keep lyrics for offline listening` (default On, up to 1,000 records / 30 MiB) and `Save lyrics for Pixie downloads` (default Off). Import or paste `.lrc`, `.ttml`, `.xml`, or `.txt` files (up to 1 MB) under `Imported lyrics files`.

### Translation & AI Overview

**Path:** `Mod Settings → Lyrics → Translation & AI` (available in both looks; marked items Redesigned only)

| Section | Options & Defaults |
|---|---|
| **Automatic translation** | `Translation language` (default `Any · iPhone’s language`, 30 languages), `Automatic translation` (Off; turning on enables Show Translation), `Translation order` (reorderable), `Translate any song` (Redesigned, Off), `Clear language rules…` (Redesigned), `Translate song titles` (Redesigned, Off) |
| **Services** | `Translation prompt` (up to 4,000 chars, applies to Gemini/Claude/OpenAI-compatible lyric translation), `Translate on iPhone` (On), `Apple Intelligence` (On), `Gemini`, `Claude`, `OpenAI-compatible`, `DeepL API key`, `Bing Translator` (Off), `Google Translate` (Off) |
| **Options & storage** | `Pronunciation by AI` (Redesigned, default `In my language’s letters` / `Latin letters` / `IPA`), `Cultural notes` (Redesigned, Off), `Saved translations` (JSON/ZIP export, import, restore, delete) |

- **Default automatic translation order:** `Apple Translate → Bing Translator → Google Translate → DeepL → Gemini → Claude → Your AI service (OpenAI-compatible) → Apple Intelligence`. Unconfigured or unsupported services are skipped, and only missing lines fall through to the next provider.
- **Translate song titles:** Sends only the title and artist, trying on-device Apple Translate first and then selecting the first enabled online provider in `Bing → Google → DeepL → Gemini → Claude → OpenAI-compatible` order (does not use Apple Intelligence).
- **Language rules (Redesigned):** In the lyrics corner menu, open `Song Language → Keep for <Language> Songs` to save Translation and Pronunciation display toggles per language.

### Translation Engines & API Key Setup

All API keys are stored only in your iPhone’s Keychain and are never exported in settings backups.

- **Apple Translate (`Translate on iPhone`, default On, no key):** Fully on device on **iOS 26+**. Download both source and target packs in iOS **Settings › Apps › Translate › Languages** so automatic translation works without prompting.
- **Apple Intelligence (default On, no key):** Fully on device on **iOS 26+** when the system language model and target language are available.
- **Google Translate & Bing Translator (default Off, no key):** Toggle on to send lyrics to their public web endpoints.
- **DeepL (`DeepL API key`):** Enter your DeepL API key (separate from a DeepL website subscription). Keys ending in `:fx` automatically use the Free endpoint; all others use Pro.
- **Gemini:** Save a Google AI Studio API key, then pick a `Model` (searchable or manual entry), `Thinking` level (default `Low`), and `Timeout` (default 120 s).
- **Claude:** Save a Claude Console API key and pick a `Model`.
- **OpenAI-compatible:** Choose a `Service` preset (OpenAI, OpenRouter, Groq, Perplexity, Pollinations, or Custom) or enter a Base URL under `Address` (without `/chat/completions`), save a host-specific `API key`, choose a `Model`, and verify with **Check connection** and **Test translation**.
- **AI Pronunciation, Cultural Notes & Bulk Translation (Redesigned):** `Write Pronunciation` and `Explain References` in the lyrics menu use your Gemini, Claude, or OpenAI-compatible key. Album and playlist `⋯ → Translate Lyrics in Bulk` uses the first available service in your translation order and skips already saved songs.

---

## 6. Audio & Playback

### Audio Effects (EQ, AutoEq, Convolver & Liveprog)

**Path:** `Mod Settings → Audio effects` (both looks, all changes apply immediately)

The master **Effects** toggle and all 11 individual module switches default **Off**. **Output control** (`Post gain` `0 dB`, `Limiter threshold` `-0.3 dB`, `Limiter release` `100 ms`, `Balance` `Center`) applies whenever the master switch is on.

- **11 effect modules:** `Multiband compander` (7-band, release `0.2 s`), `Bass boost` (max gain `6 dB`), `Equalizer` (15-band ±12 dB, 12 built-in curves), `Graphic EQ` (text editor), `Convolver` (`.wav`/`.flac`/`.irs` impulse responses, 3 optimization modes), `ViPER DDC` (`.vdc`), `Liveprog` (`.eel` scripts), `Reverb` (9 rooms, default `Plate` at 50%), `Stereo widening` (default 120%), `Crossfeed` (default `700 Hz, 4.5 dB` + 2 presets), and `Analog modeling` (drive `4 dB`).
- **Presets:** 7 built-in presets plus save, share (`.retrine-preset.json`, up to 256 KB), and import. Loading a preset enables the master switch if needed, but external IR/DDC/EEL files are referenced by filename only and must be imported separately.
- **Headphones (AutoEq):** Search in-ear, over-ear, or earbud models to apply Graphic EQ correction and remember a profile per audio output device.

### Karaoke (Vocal Reduction & Spatial Voice)

**Path:** `Mod Settings → Karaoke` (both looks, iOS 18+, immediate)

Runs on-device AI vocal separation supporting 44.1, 48, 88.2, and 96 kHz output. Unavailable over AirPlay or remote Spotify Connect playback.

- **Main controls:** `Karaoke` (default Off), `Toggle from lyrics` (Redesigned only, default On), and `Vocals` slider (default 15% vocals remaining; left removes vocals, center is original mix, right isolates vocals).
- **Voice models:** Download **Best quality** (Mel-Band RoFormer, ~210 MB, default) or **Light** (Mini-BS-RoFormer-18M, ~31 MB) locally. Cellular or Low Data Mode downloads require confirmation.
- **Spatial voice:** For head-tracking headphones (AirPods Pro, AirPods 3+, AirPods Max), configure `Spatial voice` (Off), `Distance` (1.5 m), `Room` (25%), `Back in front` (5 s), and `Instruments width` (110%). Requires Motion & Fitness permission and defers to iOS Spatialize Stereo when active.
- **Advanced:** `Runs on` (default `Automatic` — starts on CPU while preparing Neural Engine / `CPU only`), `Prepare after updates` (On), `Ignore heat warnings` (Off), and `Ignore memory warnings` (Off).

### AutoMix

**Path:** `Mod Settings → AutoMix` (both looks, immediate)

Manages Spotify’s Automix and Crossfade settings from one page (requires Premium or Spoof Premium).

- **Options:** `AutoMix` (default Off), `Style` (default `Beat-matched` / `Crossfade`), `Blend length` (1–12 s; reads Spotify’s current duration or falls back to 5 s), `Transitions in the progress bar` (Off), `Transitions in the queue` (Off), and `Artwork moves with the mix` (Off).
- Turning `AutoMix` off restores Spotify’s previous transition settings. `Beat-matched` works on supported Spotify playlists; personal playlists also require enabling Mix in the queue or playlist `⋯` menu.

### Playback & Local Files, Lossless FLAC & Listening Stats

**Path:** `Mod Settings → Playback & local files` / `Listening stats` (both looks)

- **Playback rules:** `Stay paused on skip` (Off, local device only), `Sleep timer fade-out` (default `30 s` / Off, 10 s, 1 min, 2 min), `Blocked artists` (`Skip blocked artists` Off, `The main artist` or `Main or featured`), and `Blocked songs` (Player `⋯ → Block This Song`; stops skipping after 5 skips in 10 s to prevent loops).
- **Local files:** `Import audio files` copies files into Spotify’s Local Files, with `Imported files` and `Local Library` views. Enable Spotify’s own device-audio setting to see them. **Direct playback and queueing inside Local Library work only on Spotify 9.1.90 and 9.2.0**; on 9.2.6 and other builds it is browse-only, so play imported files from Spotify’s Local Files instead. Use Player `⋯ → Edit info` to adjust metadata or cover art without modifying the file.
- **Lossless files** (default Off, restart required): Place stereo FLAC or ALAC files (`.flac`, `.m4a`, `.caf` — not AAC) in `Files › Spotify › Lossless`. When title, length, and audio match, your local file takes over ~4 s after start or seek while Spotify continues streaming. Karaoke or any speed other than 1× keeps Spotify’s stream.
- **Data & prefetch:** `Load ahead` (On; pauses in Low Power Mode, serious heat, offline, or Low Data Mode), `Download in Low Data Mode` (Off, up to ~7 MB per song for animated artwork), and `Artwork sources` (Album cover default `Spotify Canvas → Apple Music`; Artist photo default `Spotify` only).
- **Listening stats:** `Record plays` (On; counts after 30 s or half of a shorter track) stays on device with Week/Month/Year charts, streaks, By hour of day, Recap, and JSON/ZIP import, export, and erase tools.

---

## 7. Outside Spotify & Devices

### Lock Screen

**Path:** `Mod Settings → Lock screen` (both looks)

- **Widget (all iOS):** `Lock screen lyrics` (Off, restart advised; shows the active lyric line in place of the artist), `Lyrics line` (default `Original` / `Translation`), and `Like and dislike buttons` (unset; locked off when `Switch with the star` is on).
- **Full-screen artwork (iOS 26+):** `Full-screen artwork` (default `Off` / `Moving artwork` / `Lyrics` / `Every song` / `Moving artwork with lyrics`), `Lyrics style` (default `Still` / `Animated`), 6 `Layout` options (default `Left`, `Centered`, `Poster`, `Messages`, `Vinyl`, `Over the artwork`), 5 `Background` choices (default `Blurred album cover`, darken 45%, blur 60), `Text size` (default `Medium`), `Translations` (Off), `Keep original widget cover` (Off; includes Control Center and Dynamic Island), and `Switch with the star` (Off; toggles moving artwork and lyrics from the widget star). An active Clover Lock Screen shader overrides all of these.

### Live Activity

**Path:** `Mod Settings → Live Activity` (both looks, iOS 17+, immediate)

Displays live playback info on the Lock Screen and Dynamic Island (plus Apple Watch Smart Stack on iOS 18+ and CarPlay on iOS 26+).

- **Options:** `Live Activity` (Off), `Shows` (default `Lyrics` / `Queue` / `Control menu`), lyrics-only options `Without lyrics` (default `Note` / `Track`), `Alignment` (default `Center`), `Translations` (Off), and `Text size` (default `Medium`), plus card options `Artwork` (On), `Colors` (default `Spotify` / `Artwork` / `Plain`), `Progress bar` (On), and `Explicit badge` (Off).
- Requires an IPA build that retains extensions. Builds with extensions removed (`NO_PLUGINS=1`), manually injected `.deb` installs, or LiveContainer show `Missing from this install`. Live Activity updates pause while Lyrics PiP is active.

### Picture in Picture (Lyrics PiP & Custom Music Video PiP)

**Path (Lyrics PiP):** `Mod Settings → Picture in Picture` → **Picture in Picture lyrics** (both looks)

- **Options:** `Picture in Picture lyrics` (Off, **restart required**), `Aspect ratio` (default `Square` 640×640 / `Landscape` 800×450 / `Portrait` 480×720), `Cover and song info` (On), `Text alignment` (default `Center`), `Font` (default `App font`), `Text sizes & weights` (Original 40 / Pronunciation 26 / Translation 26), and 5 `Background` choices (default `Clear album cover`, darken 45%). Layout, text, and background changes apply live.
- **Starting:** After enabling and restarting, start PiP from the lyrics corner menu (`Show in Picture in Picture`), Player `⋯ → Open lyrics Picture in Picture`, or the Native lyrics PiP button. PiP displays existing pronunciation and translation and does not trigger new AI translations.
- **Custom Music Video PiP:** Attach a video to a track via Player `⋯ → Music Video → Add Video` (Photos or Files), tap **Watch Full Screen**, and tap **Picture in Picture**. Applies to user-attached videos only (not Spotify’s Switch to video catalog) and cannot run alongside Lyrics PiP.

### AirPods Gestures & Vibrations

**Path:** `Mod Settings → AirPods gestures` / `Vibrations` (both looks, immediate)

- **AirPods gestures:** `Head gestures` (Off), `Nod twice` (default `Like` — adds only, never removes), `Shake your head` (default `Next track`), `Chime on activation` (On), `Sensitivity` (100%, 50–200%), plus `Teach your gestures`, `Try it`, and `Forget what it learned`. Requires AirPods Pro, AirPods 3+, AirPods Max, or supported Beats and Motion & Fitness permission.
- **Vibrations:** `Controls` (On, strength 100%), `Music Haptics` (Off, strength 100%, `Follows` default `Everything` / `Beat` / `Bass` — works while Spotify is foregrounded and playing locally), and `In the Background` (Off, iOS 18+; requires iOS **Settings › Accessibility › Music Haptics**, a full Retrine IPA build, and a song with an Apple haptic track).

---

## 8. Privacy, Network & Downloads

### Premium, Ads & Privacy

**Path:** `Mod Settings → Premium, ads & privacy` (both looks; most switches require a restart, `Clean shared links` applies immediately)

- **Ads & Premium:** `Hide ads` (Off), `Hide upsells` (Off), and `Spoof Premium` (Off). Blocking audio ads between songs requires `Spoof Premium`. `Spoof Premium` enables SongDNA, album `Add to Queue`, on-demand play/shuffle, radio shuffle/repeat, and crossfade/AutoMix, but cannot unlock server-enforced DJ, offline playback, or audio quality on free accounts and carries a forced-logout risk (unnecessary on real Premium accounts).
- **Privacy:** `Block telemetry` (default **On**, restart) and `Clean shared links` (default **On**, immediate; strips `si`, `nd`, `context`, and `utm_*` while preserving collaborator invites `pt`). Includes `Ad and upsell flags` and `Blocked statistics` subpages.
- **SponsorBlock (podcasts only):** `Skip podcast segments` (Off). Sponsors, Self-promotion, and Interaction reminders default to `Auto-skip`; the other 6 categories default `Off`. Configurable minimum duration (default 1 s), respect manual seeks, vibrate on skip, progress-bar markers (all On), and HTTPS server (`https://sponsor.ajay.app`). Sends only the first 5 hex characters of the episode ID’s SHA-256 hash—never the full ID or account info.

### WireGuard & Proxy

**Path:** `Mod Settings → WireGuard & proxy` (WireGuard builds, iOS 17+)

> **Warning:** This is neither a device-wide VPN nor a leak-proof security boundary. It routes and guards inspected Spotify paths only; background sessions, web sign-in, pre-initialization traffic, local networks, and playback on other Connect devices are excluded.

- **Setup:** (1) `Import .conf file` / `Import from clipboard` (WireGuard: single `[Peer]`, `AllowedIPs = 0.0.0.0/0`, `DNS` required, max 64 KB) or configure an `HTTP`, `HTTPS`, or `SOCKS5` proxy → (2) Tap **Save this connection type** when configuring a proxy or switching modes → (3) Enable **Use this connection in the app** (default Off) → (4) Fully close and reopen Spotify.
- **Lyrics requests (immediate):** `Through the tunnel` (default), `Direct for blocked sources only` (Genius), or `All lyrics sources direct`. Direct mode exposes your real IP and song lookup to those providers.
- **Diagnostics & recovery:** Offers `Check country and exit IP`, `Run connection diagnostics (DNS · HTTPS · 206)`, `Scan transport classes of this version`, and `Copy diagnostics` (redacted; disable any system VPN before testing). If traffic is blocked after a failure, choose **Turn off in-app VPN** in the recovery alert and restart Spotify.

### Pixie Downloads (Experimental)

**Path:** `Mod Settings → Pixie downloads` → **Pixie Download Manager** (Pixie builds)

Targets Spotify 9.2.6 primarily, with compatibility on 9.1.90, 9.2.0, 9.2.2, 9.2.4, and experimental support on 9.2.10 (long-term offline license renewal is unverified).

- **Downloading & exporting:** `Download current track`, `Download current track’s album` (saves the album to Your Library and keeps it there even after removing the download), `Add single-track downloads to Liked Songs` (Off), `Offline access` (turning off prompts to delete all downloads), `Hide Offline Backup` (Off), `Downloaded tracks` (browse and export), and `Use Ogg format` (Off = M4A). Track `⋯` menus also add `Download`, and artist downloads support multi-select.
- **Lyrics downloads:** Turn on `Lyrics downloads → Download lyrics` (default Off) to auto-save lyrics for downloaded songs, or run `Download missing lyrics` for earlier downloads.
- **Troubleshooting:** Exposes quotas, Offline devices, and diagnostics logging (Off; logs may include track URIs and device identifiers—review before sharing).

---

## 9. Advanced & About

### Labs, DJ & All Flags

**Path:** `Mod Settings → Labs` / `DJ` / `All flags` (restart required)

- **DJ:** `DJ queue` (On, restart), `Next DJ Set button` (On, immediate), `Next DJ Set action` (default `Skip to next DJ segment` / `Let DJ pick (request)`), `DJ card` (shown; Native adds `DJ button` and `DJ beta badge`), and Labs switches (`Auto mix`, `Auto mix in the context menu`, both Off). *(DJ is enforced server-side by Spotify and requires a real Premium account; it does not work on free accounts even with `Spoof Premium`.)*
- **Labs:** Opt-in switches (all default Off) for experimental Spotify flags such as AI badges, AI Chat (Martini), local files from Files, widget progress bar, sleep-timer flags, Snake, and podcast comments (availability varies by Spotify version).
- **All flags:** Searchable override table for Spotify remote config flags (`Auto` default, `Off`, `On`, or custom value).

### Mod (Updates, Language, Storage, Backup, Diagnostics & Reset)

**Path:** `Mod Settings → Mod`

- **Info & updates:** `Updates` (`Check now`, `All releases`, `Add the app source` for SideStore/AltStore/Feather/RyukSign, `Auto check updates` default On, `Include betas` Off on stable / On on beta; 6-hour cache), `Version`, `Spotify` version, `Signed until`, `GitHub`, `Licenses`, `What’s New`, and `Welcome tour`.
- **Language** (restart required): Defaults to `System`, supporting 8 languages (English, 한국어, Español, Tiếng Việt, Русский, 简体中文, Čeština, Українська).
- **Storage:** `Show cache size limit` (On, restart), `Open Spotify storage settings`, and storage management for cached covers, custom artwork, saved lyrics, saved translations, and listening history.
- **Export & import settings:** Exports `spotifyglass-settings.json` (import limit 5 MB). Importing replaces current eligible settings and restarts (omitted settings reset to default; audio presets merge by name). **API keys/Keychain items, WireGuard/proxy settings, custom AI base URLs, media, fonts, downloaded tracks, saved lyrics/translations, and listening history are excluded.**
- **Support & diagnostics:** `Offer bug reports after captures` (Off), `Share diagnostics` (`retrine-diagnostics.txt`; known secrets are redacted, though song titles may appear), and `Report a problem` (text + silent screen recording).
- **Reset:** **Reset all settings** clears preferences and flag overrides and restarts in an all-off stock state (even default-on switches start off), while **keeping Keychain items**. **Clear Keychain** removes API keys, ARLs, and WireGuard/proxy profiles, credentials, and connection settings, and restarts Spotify if an active WireGuard or proxy connection was cleared (while keeping other Retrine settings).
