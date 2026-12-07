# Target port report: Spotify 9.2.6

- Source target: `eevee-spotify-9.2.2-pixie-1.4` (9.2.2)
- Build: `920602785`
- Main UUID: `e6a02ac3684837989354259cb0f381e9`
- SpotifyShared UUID: `fd45c813211d3e86a880c9df77ce0d28`
- Draft: `NativeDownloads/targets/spotify-9.2.6.json` (admission enabled after manual review; downloads and export device-checked 2026-12-07)

## Sites

| Site | Status | Old | New | Detail |
| --- | --- | --- | --- | --- |
| `export.CacheKey` | matched | 0x1092c36e8 | 0x10732ab3c | unique 16-byte signature |
| `export.windows.cache_key_body` | matched | 0x1092c36f8 | 0x10732ab4c | unique 28-byte signature |
| `export.windows.layout2` | matched | 0x10a7bc700 | 0x10ab873cc | unique 12-byte signature; neighbour export.windows.layout3 was -0x144 away in the old build, now expects 0x10ab873dc |
| `export.windows.unseal_caller` | matched | 0x1099313fc | 0x100384224 | unique 24-byte signature |
| `native.mapping` | matched | 0x10972d6e0 | 0x105f00394 | unique 24-byte signature |
| `native.provider` | matched | 0x10972d67c | 0x105f00330 | unique 48-byte signature |
| `native.window` | matched | 0x1098d06d8 | 0x104b384d0 | unique 24-byte signature; neighbour export.MediaKeyPath was +0x18c away in the old build, now expects 0x104b384cc |
| `native.dlsym_stub` | binding | 0x10a868de0 | 0x10abe6eb4 | stub 5231 is bound to _dlsym |
| `export.CacheCipher` | function | 0x10936b554 | 0x107fe823c | first 24 instructions agree (normalized) (preferred over match at 0x108ebf24c); neighbour export.CacheCipherApple was -0x354 away in the old build, now expects 0x107601104 |
| `export.CacheCipherApple` | function | 0x10936b8a8 | 0x107601458 | 12 of 45 function chunks agree; neighbour export.CacheCipher was +0x354 away in the old build, now expects 0x107fe8590 |
| `export.MediaContext` | function | 0x109361888 | 0x109fc2d90 | 12 of 45 function chunks agree |
| `export.MediaKeyBlob` | function | 0x10993139c | 0x1003841c4 | first 38 instructions agree (normalized) |
| `export.MediaKeyPath` | function | 0x1098d054c | 0x104b38340 | first 16 instructions agree (normalized) (preferred over match at 0x104b38344); neighbour native.window was -0x18c away in the old build, now expects 0x104b38344 |
| `export.StreamKey` | function | 0x109ee7bcc | 0x10211fb8c | 7 of 45 function chunks agree |
| `export.UnsealedMediaKey` | function | 0x109362d60 | 0x106053588 | first 53 instructions agree (normalized) (preferred over match at 0x10a0149a0) |
| `export.windows.cache_storage_owner` | function | 0x1092c1888 | 0x10a9e6bc0 | 11 of 45 function chunks agree |
| `export.windows.layout0` | function | 0x1098d0a20 | 0x1008b59f4 | first 14 instructions agree (normalized) (preferred over match at 0x1046302f8) |
| `export.windows.layout3` | function | 0x10a7bc844 | 0x10ab87520 | 6 of 45 function chunks agree; neighbour export.windows.layout2 was +0x144 away in the old build, now expects 0x10ab87510 |
| `export.windows.share_wrapper_guard` | function | 0x100ed2b88 | 0x1013e0318 | first 37 instructions agree (normalized) (preferred over match at 0x107f94190); neighbour export.windows.share_constructor_guard was -0x424 away in the old build, now expects 0x101343f24 |
| `export.windows.unseal_guard` | function | 0x109362d58 | 0x106053580 | 4 of 45 function chunks agree |
| `native.setter` | function | 0x1098eb350 | 0x109de6074 | 121 of 192 instructions agree |
| `trace.Failure` | function | 0x1098d0a98 | 0x1088dd694 | first 16 instructions agree (normalized) (preferred over match at 0x104630370); neighbour export.windows.layout0 was +0x78 away in the old build, now expects 0x1008b5a6c |
| `trace.Success` | function | 0x1098d0a10 | 0x1008b59e4 | first 18 instructions agree (normalized) (preferred over match at 0x1046302e8) |
| `native.manager_vtable` | vtable | 0x10d9cc718 | 0x10deacc48 | setter is slot 69; its pointer site gives the vtable |
| `export.windows.layout1` | semantic | 0x1098d08bc | 0x1083a4d10 | context match (1 candidates), chose 0x1083a4d10 (descriptor 288); neighbour trace.Success was -0x154 away in the old build, now expects 0x1008b5890 |
| `export.windows.share_constructor_guard` | semantic | 0x100ed2fac | 0x101344348 | 91 candidates, chose 0x101344348; neighbour export.windows.share_wrapper_guard was +0x424 away in the old build, now expects 0x1013e073c |
| `export.MediaRecord` | anchored | 0x10993142c | 0x100384254 | placed by its old offset from a matched site |
| `native.call_site` | derived | 0x1098d06e4 | 0x104b384dc | window + 12 |
| `native.render_callback` | manual | 0x109f58804 | - | no byte signature; locate by hand |

## Caves

Region `tail 0x10d5d6ce0, header 0x1000052b0`, export base `0x1000042b0`, stride `512`.

| Allocation | Address |
| --- | --- |
| `Failure` | `0x10d5d69e0` |
| `Request` | `0x1000040b0` |
| `Success` | `0x1000041b0` |
| `export:CacheCipher` | `0x1000046b0` |
| `export:CacheCipherApple` | `0x1000048b0` |
| `export:CacheKey` | `0x1000042b0` |
| `export:MediaContext` | `0x10d5d6ae0` |
| `export:MediaKeyBlob` | `0x100004cb0` |
| `export:MediaKeyPath` | `0x100004ab0` |
| `export:MediaRecord` | `0x100004eb0` |
| `export:StreamKey` | `0x1000044b0` |
| `export:UnsealedMediaKey` | `0x1000050b0` |
| `selector` | `0x100003fb0` |
| `setter` | `0x10d5d69b0` |

## Manager field shift

Suggested `152` (source was `136`), from 5 agreeing setter field accesses. Confirm against the counters.

## Still needs a person

- No signature, so the tool cannot place: `native.render_callback` (left at `0x0`; diagnostics gate stays closed).
- `native.manager_vtable` is resolved: the quota setter is slot 69 in both builds, and its only pointer site in 9.2.6 gives the vtable.
- Runtime ABI strings absent from both executables: `SPTFreeTierOfflineStatusUpdatingContentOperation.offlineSyncStatusForURL:` (its hook is nil-guarded).
- `provider_context_register`: 28 confirmed — provider+0x28 is `mov x28,x8` in 9.2.6 as in 9.2.2.
- `targets/runtime-*.json`: the ObjC method ABI is not verified by this tool. Run the runtime admission checks against the new binary.
- Header generation: `generate_target.layout_headers` decodes the export windows. If one changed instruction shape, `generate_headers` raises instead of guessing; that part still needs a person.
- Device: downloads and export verified on a phone (2026-12-07); restart persistence, offline playback and deletion not separately rechecked for 9.2.6.

## Next steps

1. Review every `anchored`, `paired`, `semantic` and `manual` row above.
2. Register the draft: `load_target(ROOT / "targets/spotify-9.2.6.json")` and add it to `TARGETS`.
3. Add the version to `tests/target_foundation.py`, `tests/profiles.py` and `tests/profile_runtime.py`.
4. Only then set `admission.enabled` and the runtime flags, after the device proof.
