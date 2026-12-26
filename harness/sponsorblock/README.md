# SponsorBlock

`sh harness/sponsorblock/build.sh` runs the parser, playback and observer checks, then checks private ID rules,
drafts, requests, refusals, redirect handling and uncertain responses against two loopback mocks. The host
uses `keychain-stub.m`, not the Mac Keychain.

`python3 -B scripts/harness-plan.py run --names "SponsorBlock editor"` drives the real editor against
`mock.py` in an isolated simulator, including Keychain storage, an episode change, a delayed response,
duplicate taps, rejection and missing confirmation. `bash harness/sponsorblock/build-sim.sh` only builds it.
Never test submissions or votes against the real server: the database is public and shared.
