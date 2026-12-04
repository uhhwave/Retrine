# Target port report: Spotify 9.2.6

- Source target: `eevee-spotify-9.2.2-pixie-1.4` (9.2.2)
- Build: `920602785`
- Main UUID: `e6a02ac3684837989354259cb0f381e9`
- SpotifyShared UUID: `fd45c813211d3e86a880c9df77ce0d28`
- Draft: `C:\Users\wave\Retrine\NativeDownloads\targets\spotify-9.2.6.json` (admission disabled)

## Sites

| Site | Status | Old | New | Detail |
| --- | --- | --- | --- | --- |
| `export.CacheKey` | matched | 0x1092c36e8 | 0x10732ab3c | unique 16-byte signature |
| `export.windows.cache_key_body` | matched | 0x1092c36f8 | 0x10732ab4c | unique 28-byte signature |
| `export.windows.layout2` | matched | 0x10a7bc700 | 0x10ab873cc | unique 12-byte signature |
| `export.windows.unseal_caller` | matched | 0x1099313fc | 0x100384224 | unique 24-byte signature |
| `native.mapping` | matched | 0x10972d6e0 | 0x105f00394 | unique 24-byte signature |
| `native.provider` | matched | 0x10972d67c | 0x105f00330 | unique 48-byte signature |
| `native.window` | matched | 0x1098d06d8 | 0x104b384d0 | unique 24-byte signature |
| `native.dlsym_stub` | binding | 0x10a868de0 | 0x10abe6eb4 | stub 5231 is bound to _dlsym |
| `export.CacheCipher` | function | 0x10936b554 | 0x108ebf24c | 14 of 45 function chunks agree |
| `export.CacheCipherApple` | function | 0x10936b8a8 | 0x107601458 | 12 of 45 function chunks agree |
| `export.MediaContext` | function | 0x109361888 | 0x109fc2d90 | 12 of 45 function chunks agree |
| `export.MediaKeyPath` | function | 0x1098d054c | 0x104b38344 | 5 of 45 function chunks agree |
| `export.StreamKey` | function | 0x109ee7bcc | 0x10211fb8c | 7 of 45 function chunks agree |
| `export.UnsealedMediaKey` | function | 0x109362d60 | 0x10a0149a0 | 4 of 45 function chunks agree |
| `export.windows.cache_storage_owner` | function | 0x1092c1888 | 0x10a9e6bc0 | 11 of 45 function chunks agree |
| `export.windows.layout0` | function | 0x1098d0a20 | 0x1046302f8 | 2 of 45 function chunks agree |
| `export.windows.layout3` | function | 0x10a7bc844 | 0x10ab87520 | 6 of 45 function chunks agree |
| `export.windows.share_wrapper_guard` | function | 0x100ed2b88 | 0x107f94190 | 3 of 45 function chunks agree |
| `export.windows.unseal_guard` | function | 0x109362d58 | 0x106053580 | 4 of 45 function chunks agree |
| `native.setter` | function | 0x1098eb350 | 0x109de6074 | 121 of 192 instructions agree |
| `trace.Failure` | function | 0x1098d0a98 | 0x104630370 | 5 of 45 function chunks agree |
| `trace.Success` | function | 0x1098d0a10 | 0x1046302e8 | 2 of 45 function chunks agree |
| `export.windows.layout1` | semantic | 0x1098d08bc | 0x100a8e5a4 | 4096 loads, chose 0x100a8e5a4 |
| `export.windows.share_constructor_guard` | semantic | 0x100ed2fac | 0x107f722e4 | 91 candidates, chose 0x107f722e4 |
| `export.MediaKeyBlob` | anchored | 0x10993139c | 0x1003841c4 | placed by its old offset from a matched site |
| `export.MediaRecord` | anchored | 0x10993142c | 0x100384254 | placed by its old offset from a matched site |
| `native.call_site` | derived | 0x1098d06e4 | 0x104b384dc | window + 12 |
| `native.manager_vtable` | manual | 0x10d9cc718 | - | no pointer run matches the old methods; no run of code pointers near the setter |
| `native.render_callback` | manual | 0x109f58804 | - | no byte signature; locate by hand |

## Caves

Region `tail 0x10d5d6fe0, header 0x100004fb0`, export base `0x1000043b0`, stride `512`.

| Allocation | Address |
| --- | --- |
| `Failure` | `0x1000042b0` |
| `Request` | `0x1000040b0` |
| `Success` | `0x1000041b0` |
| `export:CacheCipher` | `0x10d5d69e0` |
| `export:CacheCipherApple` | `0x1000047b0` |
| `export:CacheKey` | `0x1000043b0` |
| `export:MediaContext` | `0x10d5d6be0` |
| `export:MediaKeyBlob` | `0x100004bb0` |
| `export:MediaKeyPath` | `0x1000049b0` |
| `export:MediaRecord` | `0x100004db0` |
| `export:StreamKey` | `0x1000045b0` |
| `export:UnsealedMediaKey` | `0x10d5d6de0` |
| `selector` | `0x100003fb0` |
| `setter` | `0x10d5d69b0` |

## Manager field shift

Suggested `144` (source was `136`), from 5 agreeing setter field accesses. Confirm against the counters.

## Still needs a person

- No signature, so the tool cannot place: `native.manager_vtable`, `native.render_callback`.
  - `manager_vtable`: find the C++ vtable whose first slot points at the offline manager's first virtual method (class dump or debugger).
  - `render_callback`: read it from the diagnostics/source graph proof, or leave the diagnostics gate closed.
- `provider_context_register`: confirm from the provider prologue (was `28`).
- `targets/runtime-*.json`: the ObjC method ABI is not verified by this tool. Run the runtime admission checks against the new binary.
- Header generation: `generate_target.layout_headers` decodes the export windows. If one changed instruction shape, `generate_headers` raises instead of guessing; that part still needs a person.
- Device: downloads, restart persistence, offline playback and deletion.

## Next steps

1. Review every `anchored`, `paired` and `manual` row above.
2. Register the draft: `load_target(ROOT / "targets/spotify-9.2.6.json")` and add it to `TARGETS`.
3. Add the version to `tests/target_foundation.py`, `tests/profiles.py` and `tests/profile_runtime.py`.
4. Only then set `admission.enabled` and the runtime flags, after the device proof.
