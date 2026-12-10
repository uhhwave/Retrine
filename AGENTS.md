# Retrine

Retrine is an Objective-C and Logos Theos tweak injected into the decrypted Spotify iOS app.

Layers under `tweak/Sources/`: Core, Headers, Diagnostics, Settings, Shared, Native, Redesigned, App.

From the repository root, run the source, localization and repository checks:

```sh
scripts/check-layers.sh
scripts/check-strings.py
scripts/check-repo-rules.py
```

Build the tweak without installing it on a device:

```sh
THEOS=/Users/oneul/theos env -u MAKELEVEL gmake -C tweak
```

To list the full harness plan, or inspect which harnesses CI selects for changed paths supplied one per line on standard input:

```sh
python3 scripts/harness-plan.py plan --all
python3 scripts/harness-plan.py plan --changed-from -
```

These commands are for CI selection and inspection, not bulk local execution. When shared headers or core files fan out to many harnesses, run only the directly relevant harnesses locally (typically 1–5) and leave the broader matrix to GitHub CI. Check changed-symbol callers in other harnesses statically with `grep` instead of running or editing unrelated simulator harnesses.

## This fork: Pixie on Spotify 9.2.6

Retrine supports Spotify 9.1.90, 9.2.0, 9.2.2 and 9.2.6 (9.2.2 is the release base, `SGSpotifyMadeFor`);
9.2.4 is likely-working only. Pixie admits all four: 9.2.2's profile (Eevee `8c08046`) was device-checked
upstream, and 9.2.6's profile was ported mechanically by `NativeDownloads/tools/port_target.py` from the
9.2.2 target, verified statically against the clean IPA (setter loads, vtable slot 69, cave branches,
`layout1` by context sequence with its descriptor via a BL helper stub), then device-checked here
(song downloads and audio export, 2026-12-07). `render_callback` is unset in 9.2.6 (diagnostics stay
fail-closed) and `SPTFreeTierOfflineStatusUpdatingContentOperation` was removed in 9.2.6 (its hook is
nil-guarded). Full evidence: `NativeDownloads/targets/spotify-9.2.6.json.report.md`.

Fork-only tooling/checks: `NativeDownloads/tools/port_target.py` is the target scanner;
`NativeDownloads/tools/export_eevee_target.py` converts a Retrine target to Eevee's schema;
`NativeDownloads/tests/target_static.py` verifies every available target (bytes, caves, shift,
descriptor, version-list consistency). CI on this fork runs the Pixie python checks and Mac checks
directly on GitHub runners (`.github/workflows/pixie-tests.yml`, `mac-checks.yml`) because the
upstream private Retrine-CI dispatch is gated to `oneulddu/Retrine`.
