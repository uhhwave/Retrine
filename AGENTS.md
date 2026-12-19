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

During implementation, use `python3 scripts/harness-plan.py explain <changed-paths...>` and grep `harness/` build and runner scripts (`*build*.sh`, `*.sh`) for edited sources, updating affected link inputs when adding dependencies. Run the fast harnesses that directly compile or exercise the change (typically 1–5) with `python3 scripts/harness-plan.py run --names "Exact harness name"` before finishing, or skip local simulator runs while self-hosted CI is active on the same Mac and report deferred coverage. Report results and any skipped direct checks with reasons. For shared-header or core fan-out, inspect other callers statically and leave the broader matrix to GitHub CI; never run the full plan locally by default.

## This fork: extra Pixie tooling and CI

Upstream now owns the Pixie port for Spotify 9.2.6 (primary target, device-checked: downloads,
restart persistence, offline playback, export and sustained power/CPU). This fork additionally
keeps `NativeDownloads/tools/port_target.py` (the port scanner that produced the first 9.2.6
draft here on 2026-12-07), `NativeDownloads/tools/export_eevee_target.py` (Retrine target →
EeveeSpotifyReincarnated schema), and `NativeDownloads/tests/target_static.py` (IPA-free checks
for bytes, caves, shift fixed-point, descriptor decode and version-list consistency; skips IPAs
that are not present). Fork CI runs the Pixie python checks and Mac checks directly on GitHub
runners (`.github/workflows/pixie-tests.yml`, `mac-checks.yml`) because the upstream private
Retrine-CI dispatch is gated to `oneulddu/Retrine`. A disabled 9.2.10 target draft records the
scanner's sites and the new indirect quota pointers; enabling it needs a build and device proof.
