<p align="right"><a href="faq.md">한국어</a> · <b>English</b></p>

# Retrine FAQ & Troubleshooting

Answers to common questions and symptom-based troubleshooting for Retrine. For the full feature list and every setting’s default, see the [User Guide](user-guide.en.md).

## Contents

- [1. Installation, Signing & Compatibility](#1-installation-signing--compatibility)
- [2. Themes, Colors, Fonts & Appearance](#2-themes-colors-fonts--appearance)
- [3. Lyrics, Sync, Translation & API Keys](#3-lyrics-sync-translation--api-keys)
- [4. Karaoke, Picture in Picture, Motion Artwork & Audio](#4-karaoke-picture-in-picture-motion-artwork--audio)
- [5. Tab Bar, Home, Artist, Search, Queue & Menus](#5-tab-bar-home-artist-search-queue--menus)
- [6. WireGuard / Proxy & Pixie Downloads](#6-wireguard--proxy--pixie-downloads)
- [7. Backup, Restore, Diagnostics & Bug Reports](#7-backup-restore-diagnostics--bug-reports)

---

## 1. Installation, Signing & Compatibility

### Which Spotify and iOS versions are supported?

Retrine officially supports decrypted IPAs of Spotify **9.1.90, 9.2.0, 9.2.2, 9.2.4, 9.2.6 (primary target), and 9.2.10 (experimental compatibility)**. Unlisted versions still launch, but **Mod Settings** displays a warning banner at the top and some features may break.

- **Spotify’s native look:** iOS 16.1+
- **Live Activity & WireGuard / proxy routing:** iOS 17+
- **Karaoke & background Music Haptics:** iOS 18+
- **Redesigned UI, Lock Screen full-screen artwork, Apple Translate & Apple Intelligence:** iOS 26+

### Tapping the Lock Screen player does not open Spotify

If **Mod Settings** shows **The lock screen cannot open Spotify** at the top, your IPA’s Bundle ID does not match the App ID in your signing certificate. Tap **Copy the bundle id** on that warning row and re-sign with an App ID matching the IPA’s Bundle ID.

In Feather, enter your App ID in **Identifier** and keep **PPQ protection** turned off (PPQ appends a random string that breaks Lock Screen handoff). AltStore, SideStore, and Sideloadly configure this automatically.

### My free Apple ID hits the App ID limit or the app stops opening after 7 days

Free Apple ID signatures last **7 days**. Check your expiration date under **Mod Settings → Mod → Signed until** (also shown at the top of Mod Settings for 7-day profiles) and re-sign before it expires.

Because free accounts have a strict App ID cap and each app extension needs its own ID, enable **Remove every app extension** (`NO_PLUGINS=1`) when building. Removing extensions also removes Live Activity, the **Open in Retrine** Safari extension and share action, and Spotify’s widget, Siri, and notification extensions.

### Why are features missing when I inject a `.deb` manually?

If **Mod Settings** shows **Installed without the app changes**, the tweak was injected by hand instead of building a Retrine IPA. The glass tab bar, Live Activity, background Music Haptics, and Connect local device discovery rely on IPA-level patches, so always build and install a full Retrine IPA.

Also avoid injecting another Spotify tweak into the same IPA—doing so can cause startup freezes or lyric conflicts. If you see a duplicate-tweak warning, rebuild and sign with Retrine alone.

### Redesigned UI turned itself off below iOS 26

Below iOS 26, Retrine monitors whether Spotify starts normally within the first 15 seconds. If startup stalls—or if you force-quit Spotify from the app switcher during those first 15 seconds—the next launch reverts to Native and shows **The redesign did not start**.

To turn it back on, go to **Mod Settings → Look & navigation → Redesigned UI**, confirm **Turn On and Restart**, and avoid force-quitting during the first 15 seconds. On supported devices you can try **Appearance → Legacy Liquid Glass**; unsupported devices use a dark blur instead.

### Spotify links in Safari do not open in Retrine automatically

With app extensions included in your build, enable **Open in Retrine** in iOS **Settings › Safari › Extensions** and allow it on `open.spotify.com`, `spotify.link`, and `spotify.app.link`.

Opening a direct track, album, artist, playlist, show, or episode page triggers one automatic handoff attempt. If Safari stays on the page—or on `spotify.link` / `spotify.app.link` short links, profile (`user`), `embed`, or Jam invitation (`socialsession`) pages—tap the **Open in Retrine** button at the bottom right.

---

## 2. Themes, Colors, Fonts & Appearance

### I changed a setting, but nothing happened

Many settings—including switching Redesigned UI, Saved mark, Font, Home/Search/Album/Artist/Playlist layout changes, Queue style, enabling Picture in Picture lyrics, Lossless files, Ad/Spoof Premium/Telemetry toggles, and enabling WireGuard—require **restarting Spotify**. Restarting closes Spotify; reopen it from your Home Screen.

By contrast, Tab bar edits, Background, most Accent/Theme colors, Explicit badge, Clean shared links, Lyrics look/delay/auto-translation, Audio effects, Karaoke, Live Activity, Vibrations, and AirPods gestures apply immediately.

### After “Reset all settings”, even default-on switches are turned off

That is expected. **Mod Settings → Mod → Reset all settings** clears all Retrine preferences and flag overrides and restarts in an all-off stock state so nothing runs until you opt back in. Re-enable the features you want or reopen **Mod Settings → Mod → Welcome tour**. Your API keys and Keychain entries are not erased by this reset.

### Some settings mentioned in the guide are missing on my device

Several rows only appear when supported by your device, iOS version, active look, or build options:

- **Legacy Liquid Glass & Tabs in the accent:** Shown only in Redesigned UI below iOS 26.
- **Cover beside the title:** Shown only on iPad, and takes effect in wide iPad windows.
- **Live Activity:** Shown only on iOS 17+, and reads `Missing from this install` if extensions were stripped.
- **Clover, WireGuard & proxy, Pixie downloads:** Shown only in builds that include those components.
- **Look-specific options:** Mod Settings displays pages matching the look currently selected under `Mod Settings → Redesigned UI`.

### My imported font failed to load or bold text looks regular

**Mod Settings → Appearance → Font → Add a font file** accepts `.ttf`, `.otf`, `.ttc`, and `.otc` files (up to 32 files / 64 MiB). Mixing files from multiple font families or choosing an invalid file triggers **Font not imported**.

If bold or italic text renders as regular weight, only one style file was imported. Select every weight and style file of a single font family together when importing, then restart Spotify. Text drawn directly by Spotify may still keep its original font.

### How do I set a custom album cover, and why is my video trimmed to 30 seconds?

Long-press any album cover to choose **Automatic**, **Other editions…** (same-artist, same-title animated Apple Music editions), **Choose from Photos…**, **Cover & Logo Studio**, or **Remove my choice**.

Videos picked from Photos are trimmed to the first **30 seconds** at 30 fps, and still photos become 3-second clips. Artist headers can also be customized by long-pressing the header (up to 30 s silent loop, stored per account on this device). Manage or bulk-delete custom artwork under **Appearance → Cover & Logo Studio**.

### Clover shaders suddenly paused

To protect battery life and thermals, Clover automatically pauses rendering during **Low Power Mode** or serious device heat. Effects resume once the device cools down and Low Power Mode is off. Lowering **Mod Settings → Clover → Performance** to `Battery Saver` or `Balanced` helps reduce heat. Clover’s Lock Screen shader requires iOS 26+ and replaces standard Lock Screen artwork and lyrics while enabled.

---

## 3. Lyrics, Sync, Translation & API Keys

### Lyrics do not load or are out of sync

First check **Mod Settings → Lyrics → Sources** to ensure sources are enabled. Fresh installs enable a prioritized subset (`Imported lyrics → BiniLyrics → Open Lyrics → LyricsPlus → Musixmatch → LRCLIB`, plus a language-matched regional source), not all 17 sources at once. In the Redesigned player, open `⋯ → Lyrics Source` or **Search Lyrics** (LRCLIB / ALSong) to pick and pin another match for the current track.

If Bluetooth headphones consistently lag behind lyrics, increase **Mod Settings → Lyrics → Timing → Delay** (0–1,000 ms). For one song or a specific Bluetooth device, open the Redesigned lyrics corner menu → **Sync** and adjust `This song` or the connected output offset (±5,000 ms). Global delay, song offset, and output offset are added together.

### Word-by-word timing does not work on some songs

True word-by-word sync requires a source that supplies word timing for that track. **Genius** is untimed text only, while **Bugs, Genie, and ALSong** provide line-level timing only.

Make sure **Mod Settings → Lyrics → Request mode & lyric types → Request mode** is set to `Word timing first` (default). For line-timed songs, you can enable **Mod Settings → Lyrics → Simulate word timing** to estimate word progression—note that it cannot synchronize untimed Genius lyrics.

### Apple Translate or Apple Intelligence is not translating

Both `Translate on iPhone` and `Apple Intelligence` under **Mod Settings → Lyrics → Translation & AI** default to On, but both require **iOS 26+**.

- **Apple Translate:** Download **both** the source and target language packs in iOS **Settings › Apps › Translate › Languages**. Manual translation can prompt a download sheet, but automatic translation cannot download packs silently.
- **Apple Intelligence:** Requires iOS 26+ plus a device and target language where Apple’s on-device language model is available. Otherwise, automatic translation skips to the next enabled service.

### How do I set up API keys, and where are they stored?

Configure engines under **Mod Settings → Lyrics → Translation & AI → Services**. Google Translate and Bing Translator need no key (just toggle them on), whereas DeepL, Gemini, Claude, and OpenAI-compatible services require your own key.

- **DeepL:** Requires a DeepL API key (separate from a website subscription). Keys ending in `:fx` automatically route to the Free API; all others use Pro.
- **Gemini / Claude:** Save your API key on the provider’s page, then select a **Model** (use **Enter a model** if fetching the model list fails).
- **OpenAI-compatible:** Choose a preset or enter a Base URL under **Address** without `/chat/completions`. Save a host-specific key—the `· no key` label means credentials are missing, not that the service works without a key. Run **Check connection** and **Test translation** to verify.

All API keys are stored strictly in your iPhone’s **Keychain** (available after first unlock following a reboot) and are never included in settings exports.

### Bulk translation stopped partway or returned an error

In Redesigned UI, album and playlist `⋯ → Translate Lyrics in Bulk` picks the **first available service** in your translation order and skips songs already saved. Common errors:

- **Quota or credit used up:** Check your DeepL (456) or AI provider account balance/quota.
- **Translator refused access:** Verify your API key and account permissions (401/403).
- **Service still busy:** Rate-limited (429); wait and retry later.
- **Spotify access unavailable:** Play a song online first, then retry.
- **Could not check or save translations:** Unlock your iPhone, check free storage, and use retry in **Mod Settings → Lyrics → Translation & AI → Saved translations**.

Canceling or hitting an error keeps every translation already saved.

### What is the difference between offline Pronunciation, AI Pronunciation, Cultural notes, and Line meanings?

- **Offline Pronunciation (`Mod Settings → Lyrics → Pronunciation`):** Runs offline with no API key. Setting `Pronunciation alphabet` to `Hangul` reads Japanese and Chinese offline (replacing the separate Japanese reading selector). Enable `Furigana` separately to show readings above Japanese kanji.
- **AI Pronunciation & Cultural notes (`Translation & AI`):** `Write Pronunciation` and `Explain References` in the lyrics menu use your Gemini, Claude, or OpenAI-compatible key and save results per song. This is separate from **Line meanings**, which displays Genius community annotations.

---

## 4. Karaoke, Picture in Picture, Motion Artwork & Audio

### Karaoke does not change the audio or is unavailable

**Mod Settings → Karaoke** requires **iOS 18+** and a downloaded **Voice model** (`Best quality` ~210 MB or `Light` ~31 MB). Audio stays unchanged while the model is downloading or loading.

- On cellular or Low Data Mode, downloads wait until you confirm cellular download.
- Karaoke only processes local device playback—it is unavailable over AirPlay, remote Spotify Connect, or non-song content.
- Because separation buffers a few seconds ahead, vocal-level adjustments can lag slightly right after starting or seeking.

### Lyrics Picture in Picture will not open or pauses

First enable **Mod Settings → Picture in Picture → Picture in Picture lyrics** and **restart Spotify**. The toggle alone does not launch PiP; after restarting, open it via the lyrics corner menu (`Show in Picture in Picture`), Player `⋯ → Open lyrics Picture in Picture`, or the Native lyrics PiP button.

- Keep Spotify in the foreground while PiP starts (up to an 8-second readiness window).
- If you see `Couldn’t load lyrics · Retry` and **Open Spotify to retry**, return to Spotify to retry the lyric lookup. `No lyrics available` and `These lyrics are not synced` indicate missing or untimed lyrics.
- PiP shows existing translation and pronunciation and does not start new AI translations. Live Activity updates pause while Lyrics PiP is active, and closing PiP does not stop playback.

### Can I use Picture in Picture for Music Videos?

Yes, for videos you attach yourself. Open Player `⋯ → Music Video → Add Video` (from Photos or Files), tap **Watch Full Screen**, and tap **Picture in Picture**. This applies to user-attached videos rather than Spotify’s native Switch to video catalog, and cannot run at the same time as Lyrics PiP.

### Animated artwork is not playing

1. In **Mod Settings → Player**, confirm the background is set to **Animated** (default is `Colors`).
2. Under **Mod Settings → Playback & local files**, **Download in Low Data Mode** defaults to Off. Turn it on or disable Low Data Mode (up to ~7 MB per song).
3. Check **Artwork sources** on the same page to ensure `Spotify Canvas` and `Apple Music` are enabled.
4. Animated backgrounds pause under iOS **Reduce Motion**, **Low Power Mode**, serious heat, or while Spotify’s own music video is playing. Square animated covers play inside the album cover by default.

### Audio effects make no difference or an imported preset is missing sound

Under **Mod Settings → Audio effects**, turn on **both** the top **Effects** master toggle and each individual module you want (all default Off).

When importing a shared preset (`.retrine-preset.json`), external **Convolver** (IR), **ViPER DDC**, and **Liveprog** files are referenced by filename only rather than embedded. Import the matching `.wav`/`.flac`/`.irs`/`.vdc`/`.eel` files into each effect’s library separately.

### Local files or Lossless FLAC playback is not working

These are two separate features:

- **Local files (`Mod Settings → Playback & local files → Local files`):** Use `Import audio files` (copies files) and enable Spotify’s own setting to show audio files from this device. **Direct playback and queueing inside Local Library work only on Spotify 9.1.90 and 9.2.0**; on 9.2.6 and other builds it is browse-only, so play imported tracks from Spotify’s **Local Files** playlist.
- **Lossless files (enable and restart):** Place stereo FLAC or ALAC files (`.flac`, `.m4a`, `.caf`—plain AAC is not supported) in `Files › Spotify › Lossless`. When title, length, and audio match, substitution starts ~4 s after playback starts or seeks. **Karaoke or any speed other than 1×** keeps Spotify’s stream, and the `Audio quality` badge always reports Spotify’s stream rather than your local file.

### iOS Music Haptics stops in the background

**Mod Settings → Vibrations → Music Haptics** works only while Spotify is in the foreground playing locally (not over Connect). For background haptics, enable **Vibrations → In the Background** and verify all four requirements:

1. **iOS 18+**
2. A **full Retrine IPA build** (not a manually injected `.deb`)
3. iOS **Settings › Accessibility › Music Haptics** turned on
4. A song with an available Apple haptic track

---

## 5. Tab Bar, Home, Artist, Search, Queue & Menus

### Only one tab stays separated on the Tab bar, or my custom link is rejected

- **Single separated tab:** Below iOS 26 in Redesigned UI, only the **last visible tab** in **Apart, on the right** is displayed apart (your full saved order is preserved).
- **Can’t Use That Link:** Appears when a link entered under **Add a tab** is not a valid Spotify share link or `spotify:` URI, or points to a page your Spotify version cannot open.
- **All tabs hidden:** If every tab is hidden, Retrine automatically restores Spotify’s stock tabs.

### Home shelves list says “None seen yet” or Top picks disappeared

**Mod Settings → Home → Shelves** records music shelves encountered on Home over the past 30 days. `None seen yet` is normal before visiting Home; browse Home once to populate it. Changing Spotify’s language changes shelf headings, so they re-populate under the new language.

If **Top picks** is missing, the shelf chosen under **Cards from** is not on Home today. Long-press any shelf heading on Home to pick `Use for Top Picks` or `Reset to First shelf`.

### Individual Spotify actions are missing from the Menu customization editor

**Mod Settings → Appearance → Menus** learns Spotify’s own items only **after you open that `⋯` menu once** in Spotify.

For **Track menu**, open `⋯` next to a track inside an album or playlist (not just the Now Playing menu). The `Spotify options` block cannot be hidden, and hiding every row in a sheet falls back to Spotify’s stock menu.

### Does tapping “Clear” in Queue History delete my Spotify listening history?

No. Tapping **Clear** in the Redesigned Apple Music–style queue only hides the displayed entries (up to 10 tracks) on that page. Your Spotify account’s listening history and upcoming queue remain untouched.

Changing **Queue** style (`Spotify` / `Apple Music`) or **Mod Settings → DJ → DJ queue** requires restarting Spotify. Two-column iPad layouts always display the queue in the side column.

### Tapping the cover does not open full-screen art, or the cover shrinks when paused

- **Full-screen cover tap:** Even with **Mod Settings → Player → Full screen cover on tap** enabled, configured gestures under **Player → Gestures** can claim the tap. Turn Gestures off to confirm.
- **Cover shrinks on pause:** In the Redesigned player, **Mod Settings → Player → Shrink cover when paused** (default On, immediate) shrinks the cover to 80% scale when paused (or keeps full size and dims it under iOS **Reduce Motion**). Turn this switch off to keep the cover at full size without dimming.

### “View Track Releases” did not find every album containing a song

**View Track Releases** (in track menus and the Redesigned player `⋯` menu) checks part of the **first artist’s Spotify catalog** and singles by the other credited artists rather than performing an exhaustive global search. When a recording code is unavailable, it matches by title and artist, so some compilations may not appear.

---

## 6. WireGuard / Proxy & Pixie Downloads

### Traffic is blocked after turning on WireGuard or a proxy

When the tunnel or proxy fails, Retrine blocks guarded Spotify traffic to prevent silent fallback. Tap **Turn off in-app VPN** in the **In-app VPN unavailable** recovery alert and restart Spotify to restore normal access.

To troubleshoot, disable any system VPN and use **Check country and exit IP**, **Run connection diagnostics (DNS · HTTPS · 206)**, and **Scan transport classes of this version** under **Mod Settings → WireGuard & proxy**.

### Is WireGuard / proxy a leak-proof or device-wide VPN?

No. It routes only inspected Spotify paths and should not be treated as a security boundary. Background sessions, web sign-in, pre-initialization traffic, local networks, and playback on other Connect devices bypass it.

Lyrics requests follow **Lyrics requests** (default `Through the tunnel`, immediate). Choosing `Direct for blocked sources only` (Genius) or `All lyrics sources direct` exposes your real IP and song lookup to those providers.

### What are the current limitations of Pixie downloads?

Pixie is experimental and targets Spotify **9.2.6** primarily. On **9.2.10**, downloading and Airplane Mode playback have been checked, while cold-start offline playback, exporting, and long-term offline license renewal remain unverified.

- **Download current track’s album** saves the album to Your Library first, and it stays in your library even after you remove the download.
- With **Add single-track downloads to Liked Songs** (default Off) enabled, canceling or removing a download does not undo the like.
- Automatic lyrics saving defaults Off; enable **Pixie downloads → Lyrics downloads → Download lyrics** if you want downloaded songs’ lyrics saved automatically.
- Turning **Offline access** off deletes all downloads (after confirmation), and setting a very small Spotify cache limit may cause Pixie to re-download tracks before exporting.

---

## 7. Backup, Restore, Diagnostics & Bug Reports

### What is included in “Export settings”, and what is excluded?

**Mod Settings → Mod → Export settings** writes `spotifyglass-settings.json` containing general switches, numeric values, layouts, menu arrangements, themes, source orders, translation prompts, blocklists, and compatible audio presets. For security and size reasons, the following are **excluded**:

- **Keychain credentials:** Gemini, Claude, OpenAI-compatible, DeepL, and Spicy Lyrics keys, Deezer ARL, and WireGuard/proxy profiles and passwords.
- **Sensitive or install-local items:** Custom OpenAI base URLs, custom SponsorBlock servers, per-headphone lyric offsets, signing/update/onboarding state.
- **Media & data stores:** Background photos, custom covers/logos, imported font files, local audio, Pixie downloads, saved lyrics, saved translations, and listening history.

Export saved translations separately under **Lyrics → Translation & AI → Saved translations**, and listening history under **Listening stats**. Because settings exports can include blocklists or custom prompts, review the file before posting it publicly.

### Does “Import settings” merge with or overwrite my current settings?

**Mod Settings → Mod → Import settings** (JSON up to 5 MB) **replaces** your current eligible settings and restarts Spotify, returning omitted eligible settings to defaults. Exceptions: audio presets merge by name (incoming names overwrite same-name presets), and older files missing artwork designs, LRCLIB/ALSong pins, per-song speed/pitch, or artist release edits keep your existing ones. Unreadable or oversized files show **Not a settings file**.

### What should I include when reporting a bug?

Open a **Bug report** on [GitHub Issues](https://github.com/oneulddu/Retrine/issues/new/choose) with reproduction steps and:

1. **Retrine and Spotify versions:** Found under **Mod Settings → Mod** (`Version` and `Spotify`).
2. **iOS version, device model, and active UI mode (Redesigned or Native).**
3. **Diagnostics or settings export:** Use **Mod Settings → Mod → Support & diagnostics → Share diagnostics** (`retrine-diagnostics.txt`) or **Report a problem** (supports silent screen recording), and attach **Export settings** (`spotifyglass-settings.json`) for setting-specific bugs.

> **Privacy check before posting:** Diagnostics automatically redact known API keys and secrets, but **song titles** may still appear, and Pixie logs may include **track URIs and device identifiers**. Review files before uploading them to a public issue.
