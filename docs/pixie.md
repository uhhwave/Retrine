# Pixie native downloads

Retrine IPA builds include Pixie's native download manager by default and require a
[checked-in or discovered target](#supported-targets). Use `PIXIE=0` to build without it.

**Working terms:** `offline download`, `key request mode`, `license`, `offline access`,
`offline backup`, `export` and `unseal` are names of client features and code paths. This
guide describes binary layout and patch points as ordinary maintenance; they are not
claims about rights or policy.

## Building

```sh
make release                                # primary Spotify 9.2.6
make release IPA=ipa/Spotify-9.2.10.ipa     # experimental compatibility lane
make release IPA=ipa/Spotify-9.2.0.ipa      # compatibility lane
```

These produce `out/retrine-<version>-pixie.ipa`,
`out/retrine-<version>-pixie-spotify-9.1.90.ipa` and `out/retrine-<version>-pixie-spotify-9.2.0.ipa`, separately from the input and ordinary
Retrine output. An explicit `IPA=` overrides the Pixie primary target.
`make build` and `make install` use the same overlay (the latter also signs and installs).
The direct pipeline includes Pixie unless given `--no-pixie` or `PIXIE=0`.
`make quick` reuses the last full IPA; rebuild it with the desired setting to change variants.

## Supported targets

Packaging accepts the exact decrypted Spotify **9.2.6** (`920602785`), **9.2.0**
(`920002054`), **9.2.2** (`920202587`), **9.2.4** (`920402656`), **9.2.10**
(`921003040`) and **9.1.90** (`919002269`) profiles. Main and SpotifyShared UUIDs are
recorded in `NativeDownloads/targets/spotify-<version>.json`.
Version, build, both UUIDs, instruction windows, import bindings and unused executable
padding are checked before the base build; requested Pixie mismatches fail closed.

**Any other build is discovered at build time.** When no checked-in profile names the
executable's UUID, `NativeDownloads/tools/discover_target.py` builds one from the IPA the
same way the 9.2.4 and 9.2.6 profiles were made, and the patchers check it like a checked-in
one. A site the discovery cannot prove stops the build with its reason; nothing is guessed.
Discovery on the clean 9.2.4, 9.2.6 and 9.2.10 IPAs reproduces their checked-in profiles (discovered profiles are always marked non-primary).

**Downloads work on the supported 9.2.0 IPA.** Its profile admits the runtime
using the verified Eevee `0d9feaa` manager layout, including the eight-byte
quota-field shift. The host also routes nebula account attributes through Pixie's
conversion. Downloading, keeping a download across an app restart, and deleting
it were verified on a real device. Jailbreak packaging remains 9.1.90-only.

**Downloads also work on 9.2.2,** admitted on Eevee `8c08046`'s layout. Its manager
fields sit 0x80 further than 9.2.0's (shift 136, proven by the setter's loads), and every
patch site is beyond branch range of the header padding, so all trampolines live in the
zero padding after the last `__TEXT` section. On a real device (iOS 27.2.1) a single track
and a 16-track album downloaded, stayed across a restart, played in Spotify's offline mode,
exported as M4A and Ogg, and deleted cleanly.

**9.2.4 and 9.2.6 profiles come from upstream Vitrine's target discovery** (`f4cb858`, #372),
run on the clean executables, with Retrine's own caves. Their manager fields sit 0x8 and
0x10 further than 9.2.2's (shift 144 and 152, again proven by the setter's loads). Spotify
9.2.6 moves the offline success callback's descriptor load into an outlined helper, so its
profile adds `layout_entry` and `layout_helper` windows: the header generator reads the
descriptor offset through the helper, and the key observer checks both windows at runtime.
On a phone, a single track downloaded on both builds; on 9.2.6 (iOS 27.2.1), download persistence across cold restart, offline playback in both Spotify's offline mode and 100% packet loss, export, and sustained foreground/background CPU and thermal checks all passed.

**9.2.10 is an experimental compatibility target.** It restructured the offline manager so the setter
and reservation compares load each limit/counter through a pointer field and dereference
it, instead of reading inline integers. Its profile uses `runtime-1.3.json` with
`quota_indirect`, moving the quota block to the pointer-array base `0x200`; the runtime
adapter dereferences each quota/counter field accordingly, while the layout-independent
setter clamp and key-request-mode patches are unchanged. The `SPTOfflineManagerImplementation`
ivar at `+8` now points at a holder object that keeps the offline manager at `+0xf38`;
`manager_holder_offset` makes the adapter follow it before checking the manager's vtable. `discover_target` proves the
setter (`0x109f5f9bc`), the reservation track block and the provider by data flow, and the
owner descriptor is `0x120` as on 9.2.6. On a phone (iOS 27.2.1), 9.2.10 passed
admission, read the quota through the holder and pointer fields (1/1000000 after the
setter clamp), downloaded a single track and played it offline in Airplane Mode. Offline
playback after a cold start and export are not yet verified on 9.2.10.

The queue flags (online, sync level and the like) keep the unshifted base `0x220` on the
inline-layout targets (9.1.90 through 9.2.6). They read `online=0` or invalid on the phone
under 9.1.90, 9.2.0 and 9.2.2 alike. Static reading of 9.2.6 shows why: its sync-level
updater logs online and connection_allows_offlining from `0x239`/`0x23a` and keeps sync level,
allow Spotify tracks and the device-token flag at `0x2d0`/`0x2d4`/`0x2e0`, not at the
adapter's `0x220` layout. That base is left unchanged on those targets.

On 9.2.10 each queue flag sits behind its own pointer, like the quota fields, so
`runtime-1.3.json` sets `queue_flags_offset` `0xc0` with `queue_flags_indirect`. The adapter
dereferences online `+0x08`, connection_allows_offlining `+0x10`, track/episode license
expired `+0x20`/`+0x28`, disk full `+0x48`, sync level `+0x80` (32-bit), allow Spotify tracks
`+0x88` and the device-token flag `+0xa0`; a null or unreadable pointer or an out-of-range
value leaves the flags unavailable. The slots come from the sync-level updater's log
arguments, wantToSyncTrack's token-expired checks and the disk-full and allow-tracks
setters (`NativeDownloads/tests/profiles.py:StaticProfile9210`). Downloads do not depend on
them, but the compatibility check behind restoring key request mode 0
(`SAPModeChangeBlockReason`) requires `online` and `connection_allows_offlining`. On 9.2.10
that check can now pass; on the older targets the restore stays refused while the flags read
this way. The 9.2.10 flag read is not yet checked on a phone.

All builds reject existing Pixie
payloads, partial overlays, malformed inputs and encrypted executables.
The finished Retrine IPA is checked again and overlaid after App Intents merging, before
any installation. The companion build needs Xcode's iPhoneOS SDK and `ldid`; application
entitlements are preserved and the complete ZIP is verified before atomic publication.

## In the app

Settings → Retrine reuses Pixie's existing runtime attachment for **Pixie Download Manager**
and **Send log**. Downloads stay in Spotify's offline storage; Pixie also offers
separate, explicit audio-export actions.

The manager follows Pixie 1.5's layout: **Download and Offline Backup** (current track,
its album, Cancel while a download runs, the auto-like switch and, in builds that took
both Offline Backup patches, Offline access and Hide Offline Backup), **Export** (hidden while
Spotify reports Offline access off), **Lyrics** (only when Retrine's lyrics bridge is
in the app), **Troubleshooting** and **About**. Troubleshooting holds the request
mode, quota and licence refresh, **Offline devices** (only there) and Pixie's own
diagnostics, audio diagnostics, Send log and Reset log.

Music-track context menus gain **Download**, bound to the selected track rather than
the currently playing one. The manager's **Add single-track downloads to Liked Songs**
switch defaults off and applies to subsequent individual downloads, including the
current-track action. When enabled, an accepted or already-present download also
requests an add to Liked Songs; album downloads do not. The manager's **Download
current track's album** saves that album to Your Library first when it is not there,
and sends the download only once Spotify confirms the save (within 30 seconds):
Spotify accepts a download for an album outside the library and then never starts
it. A save that fails or is not confirmed sends no download, and removing the
download later does not remove the album from the library. Canceling or removing a
download never removes a like. Library-add errors are reported separately from
download status. Menu routing and library changes still need real-device acceptance;
the host regressions check captured track identity and the verified 9.1.90 API.

## Diagnostics and privacy

Release builds enforce `SAP_ENABLE_WAV_CAPTURE=0`. Diagnostics default off; enabling them
persists across launches. Action recording also respects this switch. Reports can contain
track URIs, device identifiers and listening/download history: **inspect before sharing.**
Unstructured Eevee debug logs are excluded because their credential safety is unknown.
Existing About diagnostics remain available and are included through `SGWriteDiagnosticsFile`.

Pixie's `SAPL` uses Retrine's localization keys and Korean/English resources, following the
app's language with the same checked English fallback. `scripts/check-strings.py` also checks
Pixie's keys and placeholders. Long-term offline licence renewal remains unverified.

## Provenance and credits

`NativeDownloads/` imports the sources, tests, patch tools and assets from
[Glongq/Vitrine-Pixie](https://github.com/Glongq/Vitrine-Pixie) at exact commit
[`2632bdf9081665b9fd78e71cea2878edc6aae73c`](https://github.com/Glongq/Vitrine-Pixie/tree/2632bdf9081665b9fd78e71cea2878edc6aae73c/NativeDownloads),
under GPL-3.0 with existing notices retained. Pixie 1.5 parts are ported selectively from
[`6b36e591a62be10a360a0a9570c2f25a109c7a0c`](https://github.com/Glongq/Vitrine-Pixie/tree/6b36e591a62be10a360a0a9570c2f25a109c7a0c/NativeDownloads)
(see [Pixie 1.5](#pixie-15)). Upstream credits Pixie development/integration
to OpenAI Codex under Glongq's direction, and device testing/feedback to Glongq; earlier
work comes from Glongq/EeveeSpotifyReincarnated. Selected companion fixes are pinned to
Eevee [`0d9feaa9008e53b06382c61fffcb5cfcfceb2981`](https://github.com/Glongq/EeveeSpotifyReincarnated/tree/0d9feaa9008e53b06382c61fffcb5cfcfceb2981).
Its Vitrine host overlay patch was **not** applied as a whole; the host parts Retrine
needs are written into Retrine's own sources.

### Pixie 1.5

Ported from 1.5 (and the upstream Vitrine-vendored Pixie code those features need):

- **Offline Backup.** `NativeDownloads/tools/patch_offline_access_default.py` and
  `patch_offline_backup_default.py` change Spotify's Offline access and Offline Backup
  defaults by code shape. The builder applies both or neither (`offline_backup` in the
  build's JSON report) and sets the companion’s backup byte only when both applied; a default
  that matched without the other is reported as withheld, never as applied. On 9.2.10 the
  Offline Backup default helper is shared with `always_allow_key_cache` and has no default-true
  twin, so its two fragments are redirected to 16-byte default-true caves in the last bytes of
  the `__TEXT` tail padding; this is not yet checked on a phone. Only when both apply does
  `NativeDownloads/src/Spotify/OfflineBackup.m` run: it follows Offline access, remembers
  it across launches so the manager shows it at once, reads the backup's track count, adds
  the backup row to Your Library once per Spotify version and switches Offline access as
  Spotify's own switch does (turning it off asks first). Hide Offline Backup hides the
  entry points locally and removes the row from Your Library across devices on 9.2.4+.
  Showing it again adds the row back. Neither operation changes Offline access. The account attribute and remote
  config that enable the backup are written by Retrine's existing offline account and
  network paths (`OfflineConfig.m`, `AdNetwork.x`).
- **The reorganized manager** described [above](#in-the-app), with Retrine's own rows kept.
- **Lyrics page.** `tweak/Sources/Shared/Lyrics/PixieLyricsQueue.m` drives both Retrine's
  and Pixie's lyrics settings: the saving switch, lyrics for verified downloads, progress and
  cancel, and deleting every saved row. When the lyrics sources change, saved songs are
  asked for again (resumed across launches); the old lines stay until new ones are saved.
- **The player's lyrics offline.** On a Retrine disk miss, `KaraokeSource.x` reads the
  lines saved for a downloaded song back from Spotify's offline lyrics table
  (`SGPixieSavedLines`) before starting a network lookup. `patch_lyrics_offline_cache.py` also knows
  the 9.2.8 layout ("hoisted").
- **Fixes:** the offline-launch hang (the lyrics settings observer no longer waits on the
  main queue), export waiting for a cancelled export's cleanup, and a zero-callback guard in
  the converter graph.

Not ported, by decision: builds for Spotify versions with no target profile at all.
Retrine keeps one mechanism, build-time [discovery](#supported-targets), which makes a full
profile or stops the build; upstream's no-profile fallback (runtime setter search,
`patch_restriction_guard.py`, `patch_key_request_shape.py`, export turned off) is not
included. Retrine also keeps its key request mode controls and its 1,000,000-track quota
(never lowered), where 1.5 removed the controls and uses Spotify's 10k quota.

The earlier port passed a Mac 9.2.6 release build and the settings fixture. Neither
verified the revised lyrics queue: the fixture substitutes the lyrics and backup bridges.
The revised implementation is checked with the focused host catalog and lyrics harnesses;
its app build and device checks are pending: the new menu, Offline Backup (switch, count, the
library row), offline cold launch, the initial Offline access state and the player's
lyrics offline. Upstream reported a 9.2.8 Offline Backup hang; no 9.2.8 IPA was tested here.

Local adaptations add preflight/atomic build integration, entitlement preservation,
init-family ownership safety, nonblocking diagnostic notifications and diagnostics privacy guards.
Jailbreak packaging supports only the exact 9.1.90 profile (rootful and rootless);
9.2.0 DEBs are rejected. Both Pixie package formats include the root GPL license
and `NativeDownloads/vendor/M4A-NOTICES.md`. Jailbroken-device execution remains unverified.

## Checks

Focused checks on an Apple Silicon Mac (no installation):

```sh
python3 -B NativeDownloads/tests/build_guard.py ipa/Spotify-9.1.90.ipa
python3 -B NativeDownloads/tests/track_api_binary.py
python3 -B NativeDownloads/tools/test_single_track.py
python3 -B NativeDownloads/tools/test.py
SPOTIFY_TEST_IPA="$PWD/ipa/Spotify-9.1.90.ipa" python3 -B NativeDownloads/tools/test_native_restrictions.py
python3 -B -m unittest discover -s scripts -p test_prebuilt_kit.py
python3 -B scripts/check-strings.py
```

`tools/test.py` includes `tests/target_foundation.py`, which checks that both Offline Backup patches apply on
9.2.6 and neither on 9.2.0, and the `offline_config_backup` fixture for the backup account attribute.

`tools/test.py` and `tools/test14.py` share one current runner, including the
exact-target admission and frozen-golden checks. These use the clean target IPAs.

### Offline lyrics

Spotify keeps lyrics for offline use in `lyrics_offline.sqlite3` in the app's Application Support folder, one row a
track in the table `lyrics_entities` (columns `track_uri` and `entity_data`). A build with this feature fills that
table with the lines of Retrine's lyrics sources, so a downloaded song shows them on Spotify's lyrics page without a
connection. Retrine's row takes the place of any row Spotify had for that track. Online, Spotify fetches lyrics from
its server; whether that fetch replaces Retrine's row has not been checked. It runs in every `PIXIE=1` build whose
executable took the patch below, while at least one lyrics source is on and offline saving for Pixie downloads
is enabled and not paused. The two lyrics pages use the same opt-in.

- `NativeDownloads/tools/patch_lyrics_offline_cache.py` changes two instructions in Spotify's lyrics loader, on the
  path it takes when offline. The loader then skips its in-memory cache and reads the SQLite row, so the lyrics page
  shows a row written while the app runs. It also treats Spotify's offline-lyrics flag as on at that one place; the
  flag itself stays as the server sends it. The patch finds the code by instruction shape and knows the shapes of
  Spotify 9.1.90 to 9.2.6 (and upstream's 9.2.8 layout). If it finds no match or more than one, it changes nothing. `NativeDownloads/tests/target_foundation.py`
  checks that the patch applies once on 9.1.90, 9.2.0 and 9.2.2. The builder,
  `NativeDownloads/tools/build_retrine_9190.py`, passes whether the patch applied into `NativeDownloads/tools/companion_build.py`,
  which sets the lyrics byte in the target-specific companion before signing. The two independent bytes in
  `__TEXT,__sap_offline` default to zero in prebuilt and jailbreak binaries. When `SAPOfflineLyricsPatched` is false,
  Pixie then posts none of the notifications below and Retrine writes nothing.
- `NativeDownloads/src/Spotify/OfflineLyrics.m` lists the tracks of each download Spotify is asked to add or remove.
  It covers Spotify's own download controls (`NativeDownloads/src/Spotify/NativeOfflineAdapter.m`), the offline
  service calls from Spotify and from Pixie (`NativeDownloads/src/Spotify/SpotifyTransportHooks.m`), and Pixie's
  Delete in Downloaded tracks (`NativeDownloads/src/Library/OfflineLibraryDelete.m`). It posts the
  `SAPOfflineLyricsRequested` and `SAPOfflineLyricsRemoved` notifications. It reads an album's or playlist's tracks
  from Spotify, and a track's title and artist from Spotify's metadata (`SAPFetchOfflineLyricsMetadata`).
- `tweak/Sources/Shared/Lyrics/PixieLyricsQueue.m` listens for those notifications. Only verified download
  completions or a verified library scan admit tracks. The queue checks membership again when fetching metadata
  and projects the existing disk lyrics or a single batch lookup into SQLite. Changing sources refreshes the
  projection without deleting the player's lyrics. Both settings pages share **Download missing lyrics**.
- `tweak/Sources/Shared/Pixie/OfflineLyricsStore.swift` writes the row. It encodes the row with the Swift types
  Spotify itself uses for these rows, looked up in the app at run time, so the bytes match what Spotify reads, and
  checks that the row decodes back to the same lines. If those types are missing, the row does not decode back the
  same, or `lyrics_entities` has columns other than the two above, it writes nothing and logs why. A second table in
  `lyrics_offline.sqlite3`, `vitrine_lyrics_projection_v1`, records each row Retrine wrote and the row it replaced.
  When the download is removed, the replaced row goes back, unless Spotify has changed the row since; then Spotify's
  row stays. The store switches the file to SQLite's WAL journal mode, so Spotify's reads never wait for a write.

To check that a build has it, check that `offline_lyrics.applied` is `true` in the JSON report the build prints.
To check it on the phone, download a song with lyrics saving enabled and check the saved count on Pixie's
Lyrics page. Songs downloaded before a build with this feature was installed get lyrics from **Download missing
lyrics** on Pixie's Lyrics page. The rows carry a fixed gray background, not colors taken from the song, so
the lyrics page should show gray.

The optional UI fixtures need an already booted iPhone simulator:
`python3 NativeDownloads/tools/test_retrine_settings_ui.py` (iOS 26 or newer) and
`python3 NativeDownloads/tools/test_retrine_init.py` (Retrine root rows and init ownership).
`python3 NativeDownloads/tools/test_trace_platform.py` exercises the production notification
observers for nonblocking background posts and disabled/stale-generation delivery.
After simulator checks, run `xcrun simctl shutdown all` and
`osascript -e 'tell application "Simulator" to quit'`.
