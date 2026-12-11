# LuauForge API

Based on Prometheus by Elias Oelschner, https://github.com/prometheus-lua/Prometheus.

Default REST/API-runner preset: `MAXIMUM_LUAU_VM` (LuauForge AST VM with three bootstrap checks, Roblox Path2D behavioral AT, and Roblox API hook-reference checks). `MAXIMUM_LUAU_VM_NO_AT` is available only as an explicit opt-out. `MAXIMUM_LUAU_REALTIME` is the low-dispatch-overhead AT profile for latency-sensitive scripts.

Not a C# rewrite. Not Luraph. Not undumpable.

## v1.4.5 VM hot-path optimization

This release keeps the VM preset and its AT pipeline (three general bootstrap checks plus the Roblox-specific Path2D profile). It does not switch the default to the native/realtime profile. It removes the repeated linear bytecode bind-mark scan from the VM dispatcher and uses build-specific encoded bank/key table lookups for supported jump-table programs. The VM dispatcher therefore performs direct table lookups per block instead of re-scanning the bytecode string. For larger programs, the existing balanced decision-tree dispatcher remains in use.

For the AT-enabled `MaximumLuau` preset, the three Lua bootstrap checks and the Roblox-specific Path2D/scheduler probe run before the first payload dispatch. API references are checked at startup and every 256 VM dispatch entries; the more expensive Path2D behavioral profile is re-captured at startup and every 4096 VM dispatch entries. Failed checks poison the VM position and embedded payload state before aborting the container. `MaximumLuauNoAT` omits these checks and the optional AT-only bytecode seal while retaining the same VM backend.

`ApiTrampoline` now materializes each obfuscated API method/property key once in the script bootstrap instead of rebuilding `string.char(...)` on every hot callback. The method names remain indirect.

## Roblox Luau profile

`MaximumLuau` uses the AST basic-block VM, build-specific dispatch encoding, three bootstrap integrity checks, Roblox Path2D behavioral AT, Roblox API-reference hook checks, VM payload poisoning on failed checks, string encryption, constant protection, API trampolines, and identifier mangling. `MaximumLuauNoAT` uses the same LuauForge VM and source-protection passes without injecting AT. It is an explicit opt-out and is not selected by default for Roblox REST requests. `MaximumLuauRealtime` remains available when explicitly requested; it does not use VM dispatch and is not the VM profile.

Important limitation: the current backend is AST basic-block virtualization, not a custom bytecode VM for every individual expression. VM dispatch has an unavoidable cost relative to native Luau. These optimizations reduce avoidable overhead; they cannot make VM execution have native performance. Client-side AT can detect some integrity changes but cannot guarantee unbypassable anti-bot or anti-dump protection. Roblox Studio/client runtime validation is still required before claiming full Roblox compatibility.

REST routes and the Render Docker service contract are retained. Docker build/runtime validation must be performed in the target Render environment.


## Render hotfix (v1.4.5-r1)

This revision fixes the `AstKind` nil reference in `src/prometheus/backend/vm_emit.lua` that stopped the Docker build during `VmEmit.installAT()`. See `PATCH_NOTES_1.4.5_RENDER_FIX.txt` for the exact cause and validation results.

## Integrated VM diversification (v1.5.1)

The Roblox VM remains LuauForge's existing AST basic-block VM. Selected ideas
from RealObfuscator's VM design are adapted inside this backend rather than
replacing the compiler/runtime: physical handler-installation order is shuffled
independently from logical block IDs; three per-build dispatch-key layouts are
selected from each block ID; each layout uses a two-stage affine encoding and an
independent affine four-bank selector. The existing closure/upvalue machinery,
handler functions, statement fusion, and direct bank lookup remain in place.

`MaximumLuauNoAT` is the no-AT variant of the same VM. It retains the LuauForge
VM and its normal source transformations but skips all VM AT/hook checks and
does not emit the optional AT-only bytecode-seal string. `MaximumLuau` retains the
three general bootstrap checks plus Roblox Path2D AT and anti-hook checks. Since v1.5.3, Roblox REST requests without an explicit
preset select `MaximumLuau`; `MaximumLuauNoAT` is an explicit opt-out.

This is dispatch-record diversification, not a replacement register VM and not
a claim that every Luau expression is compiled to a private opcode. Native
protocol behavior required for Roblox method calls, userdata, iteration and
yielding remains governed by the existing compiler semantics. No client-side
obfuscator can guarantee that runtime instrumentation will never observe code
or values once they are executed.


### Large program fallback regression
The existing AST VM uses a balanced decision tree when a compiled script exceeds 256 blocks. v1.5.1-r1 hardens this path with integer-safe midpoint thresholds and an out-of-range guard. The Docker build runs a 320-branch test against both `MaximumLuauNoAT` and `MaximumLuau`.


## v1.5.2 integrated VM hardening and decoder optimization

This release keeps the LuauForge compiler, AST basic-block VM, handler closures,
closure/upvalue engine, presets, REST API and Render Docker service. It does not
replace the VM with the reference project's standalone Rust/register VM.

The existing VM dispatch now binds each logical block key to a build-specific
quadratic record-context tag before its two affine key stages. The tag also
participates in alias and bank selection. Physical handler order remains
independently shuffled; four handler banks, decoy entries, three non-overlapping key domains,
and the existing closure/upvalue runtime remain in place. This is reversible
obfuscation, not cryptographic encryption.

The lazy string decoder now builds its byte lookup in one linear pass using an
odd affine permutation modulo 256 and assembles decoded bytes with
`table.concat`, avoiding the previous random table-removal shuffle during
startup and repeated quadratic string concatenation during long-string decode.
The per-script lazy cache and feedback-dependent byte stream are retained.

The old Netlify URL has been removed from presets, macros, Docker environment,
REST environment defaults and generated output banners. The default watermark
content is now simply `LuauForge`.

This remains an AST basic-block VM, not a register-bytecode compiler for every
Luau expression. Native protocol behavior remains necessary for Roblox userdata,
method lookup, generalized iteration, closures and yielding. Unsupported
syntax must fail or be reported as fallback according to the selected profile.
No client-side obfuscator can guarantee that runtime instrumentation never
observes executed code or values.


### v1.5.2 regression coverage

The Docker build also executes `tests/string-decoder-roundtrip.lua`, covering a
round-trip containing every byte value (0–255), a 33 KB mixed payload, and the
lazy string-cache path. Local checks in the authoring workspace used LuaTeX
(Lua 5.3-compatible); Docker/Render and Roblox Studio execution remain target-
environment validation tasks.


## v1.5.3 Anti-Tamper default and Render REST

- Roblox REST requests without a `preset` use `MaximumLuau` (the existing AST basic-block VM with bootstrap checks, Roblox Path2D AT, API-reference hook checks, and conditional bytecode seal).
- `api/obfuscate.lua` also defaults to `MaximumLuau` when invoked without a preset.
- `MaximumLuauNoAT` remains available only as an explicit compatibility/performance opt-out; do not select it when AT is required.
- `MaximumLuauRealtime` remains the lower-dispatch-overhead option: AT and RuntimeShield run at script bootstrap, but it omits VM dispatch and therefore has less virtualization.
- The REST route names, JSON request shape, `PORT`, Docker runtime, health endpoint and `render.yaml` service contract remain compatible. The response now reports `antiTamper.enabled`, the selected AT profile and whether the VM integrity seal is active.

AT is client-side tamper detection, not a guarantee against a determined instrumented client. No obfuscator can guarantee that runtime code or values are never observable after execution. Roblox Studio/client testing is still needed for engine-specific compatibility and real frame-time measurements.


### Full-scan hotfix: numeric literal precision

VM dispatch keys can exceed the precision preserved by Lua 5.1's default `tostring(number)`. The source unparser therefore emits numeric literals with `%.17g` precision so generated dispatch-table keys round-trip exactly as IEEE-754 doubles. This is covered by `tests/number-literal-roundtrip.lua` and is part of the Docker build validation.


## v1.5.3 Roblox AT / anti-hook integration

The Roblox VM preset now embeds a randomized profile from the supplied AntiTamper sample set (1, 2, 3, 5, 6). It creates temporary `ScreenGui`/`Frame`/`Path2D` objects, constructs the profile's `Path2DControlPoint` set, checks `GetLength`, position/tangent queries (including arc-length methods), validates finite `UDim2`/`Vector2` results, and verifies instance lifecycle/folder behavior. The scheduler cancellation probe runs once at bootstrap. A stable reference set covers core Lua primitives, `Instance.new`, `UDim2.new`, `Path2DControlPoint.new`, task scheduler functions, `typeof`, `game.GetService`, and relevant string/coroutine functions.

The quick reference check runs at bootstrap and every 256 VM dispatches. Full Path2D re-capture runs at bootstrap and every 4096 VM dispatches. This avoids putting the expensive geometry probe on every VM instruction. On failure, the VM position is invalidated and the embedded payload state is replaced with a poison string before the VM container returns. The bytecode hash check is emitted only for the jump-table payload form.

This is heuristic client-side detection, not a guarantee against hooks already installed before the first check, a fully controlled runtime, or an adversary that patches the checks. The Path2D profile requires a Roblox runtime that supports the documented UI `Path2D` and `Path2DControlPoint` APIs. Host mocks and Docker syntax tests do not replace a real Roblox Studio/client test.
