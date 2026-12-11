# LuauForge v1.4.5 – VM hot-path review

## Preserved protection

- `MaximumLuau` remains the Roblox REST default.
- AST basic-block VM remains enabled.
- The three custom AT loaders remain in the VM bootstrap.
- Full AT checks run before first payload dispatch and repeat every 256 VM container entries.
- String encryption, constant protection, API trampoline and identifier mangling remain in the preset.

## Hot-path changes

1. **Dispatch:** replaced the old repeated linear scan of the bind-mark bytecode with randomized bank/key table lookup for the jump-table path (up to 256 blocks). Per-block dispatch is now a direct pair of table lookups after calculating the build-specific key and bank. Larger scripts retain the balanced decision-tree path.
2. **AT cadence:** moved three loader bodies into a private helper allocated in the outer script closure. The complete probes no longer rerun on every event callback. A first-entry check is mandatory; subsequent full integrity checks run every 256 VM container entries. Each complete pass includes the bytecode length and polynomial seal check.
3. **API key caching:** `ApiTrampoline` now builds each obfuscated method/property key once at script bootstrap, rather than evaluating `string.char(...)` for every callback invocation.
4. **API default:** REST and CLI defaults now select `MaximumLuau`, not `MaximumLuauRealtime`. The realtime/native profile remains opt-in.

## Verification and limitations

- Static source checks confirm the VM dispatch path no longer calls the old `lfDecVar` bytecode scanner.
- Python syntax compilation is used for `api/server.py`.
- Encoded bank/key mapping can be checked by deterministic arithmetic simulation, but that is not a substitute for executing generated Lua.
- No Roblox Studio/Luau runtime or Docker daemon is available in this environment. Therefore no Roblox runtime benchmark, generated-output execution test, or Render Docker build is claimed here.
- Expected improvement is structural (removing repeated O(B) blob scans from each block dispatch, caching method strings, and amortizing AT probes). Actual frame-time gains must be measured in Roblox Studio with the same workload and device.

## Architecture statement

This backend currently virtualizes AST basic blocks; it does not compile every expression into a separate custom bytecode instruction. Do not describe it as a full per-expression custom-bytecode VM.
