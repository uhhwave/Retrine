# Todo — Retrine branding & small polish tweaks

Companion to `tasks/plan.md`. One conventional Korean commit per task; no PRs, direct pushes to `uhhwave/Retrine` `main`.

## Phase 0 — Foundation

- [ ] **Task 0 (S):** Make `check-strings.py`, `check-repo-rules.py`, `harness-plan.py` runnable on Windows (fcntl guard, UTF-8 reads, path-separator normalization, scoped allow entry, AGENTS.md invocation note).

### Checkpoint 0
- [ ] All three checks run locally without OS-specific tracebacks; baseline recorded.

## Phase 1 — Settings entry branding

- [ ] **Task 1 (XS):** `settings.main.entry.title` default + 6 catalogs → "Retrine Settings".
- [ ] **Task 2 (XS):** `settings.main.mod.title` default + 6 catalogs → "Retrine" (or "About" — open question 2).
- [ ] **Task 3 (S):** Sweep user-visible "Mod Settings" copy in 5 SGL strings, READMEs, docs, issue template, scripts and harness fixtures. Leave `CHANGELOG.md` alone.

### Checkpoint 1
- [ ] `check-strings.py`, `check-repo-rules.py`, `test_translate_issue.py` clean.
- [ ] Harness string assertions updated; Mac harness deferred on Windows.

## Phase 2 — Plan label preset

- [ ] **Task 4 (S/M):** One-tap "Retrine" text + brand-colour preset in `PlanLabelSettings.m`, six catalogs and `harness/plan-label/check.m`. Blocked on open question 1.

### Checkpoint 2
- [ ] `bash harness/plan-label/check.sh` green (or deferred on Windows with reason).

## Phase 3 — Ad-blocking hardening (upstream already has ESR blocker)

- [ ] **Task 5 (XS):** `Feeds.m` hard markers aligned with `AdHubs.x`/`AdNetwork.x` vocabulary + `harness/audit-faults/check.m` cases.
- [ ] **Task 6 (XS/S):** `AdPopups.x` presentation fallback also reads button titles + Foundation fixture.
- [ ] **Task 7 (XS):** `harness/adblock/network-check.m` ad-route guard cases.

### Checkpoint 3
- [ ] `sh harness/adblock/build.sh` / `network-build.sh` green (deferred on Windows with reason).

## Phase 4 — Copy, docs and test hygiene

- [ ] **Task 8 (XS):** Fix Spoof Premium warning grammar in `AdBlockSettings.m` + 6 catalogs.
- [ ] **Task 9 (XS):** Licenses intro → "Retrine's license" + 6 catalogs.
- [ ] **Task 10 (XS):** Onboarding "No ads" card wording + 6 catalogs.
- [ ] **Task 11 (S):** Consolidate duplicate SGL key pairs (tab-bar reset, Updates).
- [ ] **Task 12 (XS):** Refresh `spotify-version-check` skill doc (remove phantom gate, update sweep tuple).
- [ ] **Task 13 (XS):** Docs/comment cleanup (`AGENTS.md` Theos path, `Environment.m` dangling article, `docs/tweaks.md` ad paragraph + "Retrine Settings" wording).
- [ ] **Task 14 (S, optional):** README parity check in `check-repo-rules.py`.
- [ ] **Task 15 (S, optional):** Test-only report of stale version-gate maps; no runtime gating changes.

## Final checkpoint
- [ ] All verification commands run or explicitly deferred with reasons.
- [ ] One Korean conventional commit per task; worktree clean after each push.
- [x] User decisions recorded: approve as-is, violet `0x8C33D9`, "Mod" → "Retrine", include Tasks 5–7 and optional 14–15.
