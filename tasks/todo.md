# Todo — Retrine branding & small polish tweaks

Companion to `tasks/plan.md`. One conventional Korean commit per task; no PRs, direct pushes to `uhhwave/Retrine` `main`.

## Phase 0 — Foundation
- [x] Task 0: Windows에서 검사 스크립트 실행되도록 수정 — `2a3f1bb1`.
- [x] Checkpoint 0: strings 0, repo-rules 0, harness plan 136 selected / 8 deferred.

## Phase 1 — Settings entry branding
- [x] Task 1: 진입행 → "Retrine Settings" (6개 언어) — `2926bffa`.
- [x] Task 2: "Mod" 행 → "Retrine" (6개 언어) — `b547cf4c`.
- [x] Task 3: 안내 문구·문서·하네스 일괄 정리 — `41514d58`.
- [x] Checkpoint 1: check-strings 0, check-repo-rules 0, test_translate_issue 34/34.

## Phase 2 — Plan label preset
- [x] Task 4: Retrine 보라색(0x8C33D9) 프리셋 + 하네스 케이스 — `6e9d8ddd`.
- [x] Checkpoint 2: strings 0; Mac 하네스는 Windows에서 보류.

## Phase 3 — Ad-blocking hardening
- [x] Task 5: 피드 광고 마커 정렬 + audit-faults 케이스 — `f83c2574`.
- [x] Task 6: 팝업 폴백 버튼 문구 확인 — `b827fe8d`.
- [x] Task 7: 네트워크 하네스 광고 경로 케이스 — `25588e78`.
- [x] Checkpoint 3: Mac/Foundation 하네스는 Windows에서 보류, CI 의존.

## Phase 4 — Copy, docs and test hygiene
- [x] Task 8: Spoof Premium 경고 문법 — `57f914f5`.
- [x] Task 9: 라이선스 안내 "Retrine's license" — `57f914f5`.
- [x] Task 10: 온보딩 광고 카드 문구 — `ae88a8c8`.
- [ ] Task 11: 중복 로컬라이제이션 키 통합 — 다음 세션.
- [x] Task 12: 버전 점검 스킬 문서 정정 — `8eed01e6`.
- [x] Task 13: 문서·주석 정리 (Theos 경로, Environment 주석, AdBlock 설명) — `9d399255`.
- [x] Task 14: README 구조 대조 검사 — `3f38b953`.
- [x] Task 15: 버전 게이트 보고 스크립트 — `3f38b953`.
- [x] Checkpoint 4: check-repo-rules 0, test_repo_rules 45/45.

## Final checkpoint
- [x] 로컬에서 실행 가능한 검사는 모두 통과; Mac/시뮬레이터 하네스는 Windows에서 보류하고 CI에 맡김.
- [x] 작업마다 짧은 한국어 conventional 커밋, fork main에 직접 푸시, PR 없음.
- [x] 사용자 결정 반영: 보라색 0x8C33D9, "Mod" → "Retrine", 광고 Tasks 5–7 및 선택 Tasks 14–15 포함.

## Deferred
- Task 11 (중복 키 통합) — 남은 유일한 plan 항목; 다음 세션에서 처리.
- Task 6 하네스 픽스처, Task 5/7 Mac 하네스 실행, Task 10 시뮬레이터 확인 — Mac/CI 필요.
