# Implementation Plan: Retrine branding & small polish tweaks

Source: user request in session (2026-12-21). Research performed read-only; no code changed yet.

## Overview

A batch of small, independently committable tweaks that make Retrine call itself Retrine:

1. **Foundation:** make the repo checks actually runnable on this Windows checkout (they currently fail for OS-specific reasons), so every later task can be verified locally.
2. Rename the Spotify-Settings entry row from **Mod Settings** to **Retrine Settings**, plus the "Mod" row and the user-visible copy that points at them.
3. Add a one-tap **"Retrine" preset** for the plan label (the "Spotify Free" text), using the existing `Shared/PlanLabel` custom-text/colour machinery and a brand colour.
4. Ad blocking: **upstream already has ESR's blocker and the fork is identical** — so instead of a nonexistent port, do three small evidence-backed hardening/test changes.
5. Copy/branding and docs/test hygiene fixes found during research.

Each numbered task is its own short conventional commit with a Korean message (repo convention). No PRs; direct push to `uhhwave/Retrine` `main` after each checkpoint.

## Research findings that shape the plan

- Fork `main` (`47dbf293`) = `upstream/main` (`ad944ae5`) + 20 fork-only commits (CI, Pixie tooling, README/AGENTS). **No branding or ad path differs** from upstream. Neither of the user's two branding changes exists upstream.
- `Mod Settings` is a single SGL key, `settings.main.entry.title`: source default at `tweak/Sources/App/ModSettings.x:429`, with en/es/ko/ru/vi/zh-Hans catalogs. `scripts/check-strings.py` requires `en.lproj` to match SGL defaults exactly and all catalogs to share the same key set — source default and all six catalogs must change together.
- The mod's *own* root page is already titled `@"Retrine"` (`ModSettings.x:392`); only the Spotify-Settings entry row still says "Mod Settings". Three strings already say "Retrine Settings" (`settings.localmusic.free_limit`, `settings.stats.recap.announce.settings`, `settings.stats.recap.prompt.message`) — the rename makes existing copy consistent.
- `Shared/PlanLabel` already supports custom text, foreground colour and badge background (`SGPlanLabelSetCustomText`, `SGPlanLabelSetCustomColorRGB`, `SGPlanLabelSetBackgroundColorRGB`) but has **no shipped preset**. There is no single brand-colour constant; the onboarding logo uses Apple-Music red `~0xFA2E47` → violet `~0x8C33D9` (`App/Onboarding/Tour.m:237-243`) and the settings accent fallback is `0x1ED760` (`Settings/SGPageStyle.m`).
- `Shared/AdBlock/` (17 files) is already ported from ESR; upstream ad commits are all ancestors of fork `main`. Deleted `docs/parity.md` recorded deliberate non-ported ESR hooks (no ObjC `-load` in the verified 9.1.90 binary), so "better ad blocking" must mean small, evidence-backed hardening — not new unverified hooks.
- The earlier local `check-strings.py` failure on `App/About/Licenses.m:36` (`Vitrine`) is a **Windows path-separator false positive** in the checker (`os.path.relpath` uses `\`, allow-list uses `/`), not a real translation problem. `check-repo-rules.py` crashed on Windows because `Path.read_text()` used cp1252. `harness-plan.py` imports POSIX-only `fcntl`. All three are Task 0.
- `SGSpotifyUses92Architecture()` does not exist in this checkout; the only reference is stale in `.agents/skills/spotify-version-check/SKILL.md`. The real 9.2 split is local (`AdNetwork.x:919-921`, `AdBlock.h:42-45`).

## Architecture decisions

- **Stable keys, changed copy:** keep SGL key names and change only English defaults plus translations, except where two keys are provably duplicates (Task 11).
- **One concern per commit:** entry rename, copy/docs, preset, each ad hardening change, and hygiene fixes land separately so a bad change is easy to revert.
- **No ad switch/gate changes:** do not alter `Hide ads`/`Hide upsells`/`Spoof Premium` semantics or version gates; those need a decrypted IPA and device proof.
- **Historical text stays historical:** never rewrite `CHANGELOG.md` entries.
- **Verify locally first:** Task 0 exists because three standard checks currently can't run on Windows; don't dismiss their failures as "CI is green" until fixed.

## Task list

### Phase 0 — Foundation (unblocks verification)

**Task 0 (S): Make the repo checks runnable on Windows**
- Description: Guard the `fcntl` import/lock usage in `scripts/harness-plan.py:19,1552,1561` on non-POSIX systems; pass `encoding="utf-8"` to `Path.read_text()` in `scripts/check-repo-rules.py:576,659`; normalize `os.path.relpath` separators before comparing with `scripts/strings-allow.txt` in `scripts/check-strings.py:328-329`, and scope the global `EeveeSpotify` allow entry to `App/About/Licenses.m`. Note the Windows invocation (`py -3` / `python -B`, not `python3`) in `AGENTS.md:10-12`.
- Acceptance criteria:
  - [ ] `python -B scripts/check-strings.py`, `python -B scripts/check-repo-rules.py`, `python -B scripts/harness-plan.py plan --all` all run to completion on Windows without OS-specific tracebacks or false positives.
  - [ ] macOS behaviour of the three scripts is unchanged.
- Verification: run all three commands locally; CI Mac jobs remain the regression backstop.
- Dependencies: None. Files: three `scripts/*.py`, `AGENTS.md`. Scope: S.

**Checkpoint 0**
- [ ] All three checks run locally; baseline results recorded before branding edits.

### Phase 1 — Settings entry branding

**Task 1 (XS): Rename the Spotify-Settings entry row to "Retrine Settings"**
- Description: Change the SGL default at `tweak/Sources/App/ModSettings.x:429` and the six catalog values for `settings.main.entry.title`.
- Acceptance criteria:
  - [ ] English default reads `Retrine Settings`; `en.lproj` matches it exactly.
  - [ ] es/ko/ru/vi/zh-Hans values still mean "Retrine settings" in each language.
  - [ ] `check-strings.py` reports no key/format problems.
- Verification: `python -B scripts/check-strings.py`; `bash harness/mod-settings/build.sh` on a Mac (on Windows: report deferred).
- Dependencies: Task 0. Files: `ModSettings.x`, six `Localizable.strings`. Scope: XS.

**Task 2 (XS): Rename the root "Mod" row to "Retrine"**
- Description: Change `SGL(@"settings.main.mod.title", @"Mod")` at `ModSettings.x:372` and its six translations so the row matches the already-titled "Retrine" root page. (Open question 2: "About" is the alternative.)
- Acceptance criteria:
  - [ ] Row title reads the chosen wording in every catalog.
  - [ ] Search keywords (`settings.search.mod.keywords`) still resolve.
- Verification: `python -B scripts/check-strings.py`; `bash harness/mod-settings/build.sh`.
- Dependencies: Task 1. Files: `ModSettings.x`, six catalogs. Scope: XS.

**Task 3 (S): Update copy that points to the renamed settings**
- Description: Replace user-visible "Mod Settings" phrasing in the five SGL strings found by research (`settings.environment.fallback.message`, `settings.karaoke.error.needs_model`, `settings.lyrics.pip.disabled`, `settings.translation.error.timeout`, `settings.translation.error.modelunavailable`) plus `README.md`, `README.en.md`, `docs/tweaks.md`, `docs/wireguard.md`, `.github/ISSUE_TEMPLATE/bug_report.yml`, `scripts/translate-issue.py`, `scripts/test_translate_issue.py`, `scripts/record-session.py`, and the `harness/driver`, `harness/lyrics-pip`, `harness/lyrics-translation`, `harness/tabbar` string fixtures that assert those messages. Keep `CHANGELOG.md` untouched.
- Acceptance criteria:
  - [ ] No current user-visible string still says "Mod Settings"; Korean docs use a consistent "Retrine 설정".
  - [ ] `scripts/test_translate_issue.py` passes with the updated expected string.
  - [ ] Harness fixtures assert the new wording.
- Verification: `python -B scripts/check-strings.py`; `python -B scripts/test_translate_issue.py`; `python -B scripts/check-repo-rules.py`.
- Dependencies: Tasks 1–2. Files: ~15 docs/script/fixture files. Scope: S.

**Checkpoint 1**
- [ ] `check-strings.py`, `check-repo-rules.py`, `test_translate_issue.py` clean; Mac harness deferred if on Windows.

### Phase 2 — Plan label preset

**Task 4 (S/M): One-tap "Retrine" plan-label preset**
- Description: Add a settings row that sets the plan label's custom text to `Retrine` and its foreground/badge colour to the chosen brand colour, reusing `SGPlanLabelSetCustomText` / `SGPlanLabelSetCustomColorRGB` / `SGPlanLabelSetBackgroundColorRGB`. Add SGL keys for the row title/footer and six translations; extend `harness/plan-label/check.m` with preset-on, reset, and summary assertions.
- Acceptance criteria:
  - [ ] Tapping the preset makes the "Spotify Free" label read `Retrine` in the chosen colour in both looks.
  - [ ] Reset restores Spotify's original text/colour; the summary string reflects the preset.
  - [ ] Existing custom-text/colour flows still pass.
- Verification: `bash harness/plan-label/check.sh`; `python -B scripts/check-strings.py`.
- Dependencies: Task 0; Phase 1 not required but land after it for cleaner history.
- Files likely touched: `tweak/Sources/Shared/PlanLabel/PlanLabelSettings.m`, `PlanLabel.h` if a constant is added, six catalogs, `harness/plan-label/check.m`. Scope: S/M.
- **Blocked on open question 1 (brand colour).**

**Checkpoint 2**
- [ ] Plan-label harness green; strings checks green.

### Phase 3 — Ad-blocking hardening (not a port)

**Task 5 (XS): Align feed hard markers with the existing ad vocabulary**
- Description: Add markers already present in `AdHubs.x`/`AdNetwork.x` (`mobile-display-ad-card`, `mobile-ads-display-ad-element`, `upgrade-component`, `ad-item`, `sponsored-item`, `leaderboard`, `fullbleed`) to `Feeds.m`'s `hardMarkers[]` — never bare `ad`/`ads`. Add positive cases and `keepMarkers` negatives to `harness/audit-faults/check.m`.
- Acceptance criteria:
  - [ ] Known ad-section marker names are stripped from feeds.
  - [ ] `filter`, `chip`, `pillar`, `browse:chips` sections still pass through.
- Verification: `python3 harness/audit-faults/build.py` (Mac/Foundation).
- Dependencies: None. Files: `Feeds.m`, `harness/audit-faults/check.m`. Scope: XS.

**Task 6 (XS/S): Complete the ad-popup presentation-time fallback**
- Description: `AdPopups.x` checks button titles at model init but its `presentPopUp:` fallback reads only title/body. Add guarded `readKey(model, @"primaryButtonTitle"/@"secondaryButtonTitle")` to `sells(...)`; add a small Foundation fixture for button-only sell words plus a no-drop case when Hide upsells is off.
- Acceptance criteria:
  - [ ] Button-only upsell dialogs are dropped under Hide upsells.
  - [ ] Unrelated buttons and a disabled switch leave dialogs untouched.
- Verification: `sh harness/adblock/build.sh` with the new fixture.
- Dependencies: None. Files: `AdPopups.x`, one harness fixture, possibly `harness/adblock/build.sh`. Scope: XS/S.

**Task 7 (XS): Guard ad-route classification in the network harness**
- Description: Add cases for `/ad-card/...`, `/sponsored-shelf/...`, `/esperanto/.../ads/...` (must block) and `/esperanto/.../metadata/load` (must not block) to `harness/adblock/network-check.m`. Pure test addition.
- Acceptance criteria:
  - [ ] Whole-token Esperanto rule and existing `adPaths[]` prefixes are locked against regressions.
- Verification: `sh harness/adblock/network-build.sh`; harness "Ad block hubs".
- Dependencies: None. Files: `harness/adblock/network-check.m`. Scope: XS.

**Checkpoint 3**
- [ ] Ad harnesses green on a Mac; on Windows report deferred coverage with reasons.

### Phase 4 — Copy, docs and test hygiene

**Task 8 (XS): Fix the Spoof Premium warning grammar**
- Description: `AdBlockSettings.m:9` fallback reads "This is the part of EeveeSpotify Spotify's takedown went after…" (missing possessive). Fix the English text and mirror it in all six catalogs (`en:3551`, etc.); ask a native speaker about the five translations before landing.
- Verification: `python -B scripts/check-strings.py`. Dependencies: Task 0. Scope: XS.

**Task 9 (XS): Fix the Licenses intro self-branding**
- Description: `Licenses.m:48` fallback and `settings.mod.licenses.intro` in all six catalogs call it "the mod's own license"; use "Retrine's license". Leave other "mod" phrasing for a separate pass.
- Verification: `python -B scripts/check-strings.py`. Dependencies: Task 0. Scope: XS.

**Task 10 (XS): Reword the onboarding "No ads" card**
- Description: `Tour.m:504-505` subtitle "No ads, no Premium upsells, and Premium spoofed." overstates the opt-in Spoof Premium switch (see `Tour.m:514-516`). Reword to "Hide ads, hide upsells, and optionally spoof Premium." in all six catalogs; it is also the accessibility hint at `Tour.m:509`.
- Verification: `python -B scripts/check-strings.py`; simulator check via `harness/onboarding` deferred off-Mac. Dependencies: Task 0. Scope: XS.

**Task 11 (S): Consolidate duplicate localization keys**
- Description: Two pairs of keys hold identical text in all six catalogs: `settings.tabbar.reset.alert.message` vs `settings.tabbar.reset_alert.message` (`NavbarSettings.m:319`, Redesigned `NavbarSettings.m:1081`), and `settings.mod.update.title` vs `settings.mod.updates.title` (`UpdatePage.m:111`, `AboutSettings.m:275`). Keep one key per pair; keep distinct page/row titles where they genuinely differ.
- Verification: `python -B scripts/check-strings.py --sync`; harnesses "Tab bar rendering", "Legacy tab bar", "Update offline". Dependencies: Task 0. Scope: S.

**Task 12 (XS): Refresh the version-check skill doc**
- Description: `.agents/skills/spotify-version-check/SKILL.md` references nonexistent `Core/SGSpotifyBuild.h` / `SGSpotifyUses92Architecture()` and a stale hook-sweep `VERSIONS` tuple. Point at the real local 9.2 split and the newest available `notes/spotify-<ver>/tools/`; consider adding `.agents/**` to `documentation_links()` in `check-repo-rules.py` in the same commit.
- Verification: grep for the removed symbol; `python -B scripts/check-repo-rules.py`. Dependencies: Task 0. Scope: XS.

**Task 13 (XS): Docs and comment cleanup**
- Description: Replace the absolute Theos path in `AGENTS.md:18` with `${THEOS:-$HOME/theos}`; remove the dangling article in `App/Onboarding/Environment.m:3-4`; restore a concise description of the existing ad-blocking stack in `docs/tweaks.md` and update its "Mod Settings UI framework" wording.
- Verification: `python -B scripts/check-repo-rules.py`; doc read-through. Dependencies: Task 3 for the docs wording. Scope: XS.

**Task 14 (S, optional): README parity check**
- Description: Add a small check in `check-repo-rules.py` asserting `README.md` and `README.en.md` have equal counts of `##` headings, table rows and local link targets, mirroring `scripts/test_translate_issue.py`.
- Verification: `python -B scripts/check-repo-rules.py`; `python -B scripts/test_repo_rules.py`. Dependencies: Task 0. Scope: S.

**Task 15 (S, optional): Report stale version-gate maps (test-only)**
- Description: `PlayerControls.x:1000-1001`, `SGWGAdmission.m:55-56`, `LocalMusicPlaybackRules.m:5` cap hardcoded version→build maps before 9.2.6/9.2.10. Add a check that reports which maps omit `SGSpotifySupportedVersions` — do **not** extend the runtime gates without device proof.
- Verification: `python -B scripts/check-repo-rules.py`; `scripts/test_repo_rules.py`. Dependencies: Task 0. Scope: S.

**Final checkpoint**
- [ ] All phases' verification commands run or explicitly deferred with reasons.
- [ ] One conventional Korean commit per task; direct pushes only; no PRs.
- [ ] Human review of brand colour, "Mod"/"About" wording, and which optional tasks to include.

## Risks and mitigations

| Risk | Impact | Mitigation |
|------|--------|------------|
| `check-strings.py` enforces exact SGL-default/en.lproj parity | High | Change source default and run `--sync` before editing the other five catalogs. |
| Adding ad markers could strip filter chips | High | Only use existing explicit ad vocab; keep `keepMarkers` negative cases in the harness. |
| Brand colour is subjective | Medium | Ask the user to pick before Task 4; offer red/violet/accent. |
| Mac/Theos harnesses unavailable on Windows | Medium | Report deferred coverage; rely on GitHub CI; never claim local simulator verification. |
| Rename sweeps may miss harness string assertions | Medium | Grep harness fixtures for the old wording after Tasks 1–3; `check-strings` does not cover harness code. |
| Duplicate-key consolidation could break a key still used elsewhere | Medium | Grep both keys across sources and catalogs before deleting. |
| Task 0 changes shared scripts | Medium | Run all three checks on Windows and confirm CI Mac jobs remain green. |

## Decisions (approved by user 2026-12-21)

1. Plan approved as-is, **including optional Tasks 14 and 15**.
2. **Brand colour: violet `0x8C33D9`** for the plan-label preset.
3. **Root "Mod" row → `Retrine`** (matches the root page title).
4. Docs/issue-template/script copy is its **own commit** (Task 3).
5. Ad-hardening Tasks 5–7 are **included**.
6. Task 8 translations: user has not volunteered a native-speaker review; keep the English fix and mirror the existing translations verbatim rather than inventing new wording, and flag it in the report.

## Task list target

Tasks and checkpoints are recorded in `tasks/todo.md`. No external tracker was designated in `AGENTS.md`.
