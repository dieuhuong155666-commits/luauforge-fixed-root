# MaximumLuau — Roblox Luau compatibility profile

## What this profile does

`MaximumLuau` and `MaximumLuauNoAT` are Roblox target presets. Both keep the existing LuauForge AST pipeline and virtualize supported executable AST control-flow blocks through LuauForge's custom dispatcher. The VM path uses randomized dispatch-key layouts, an encoded block/slot stream (when the AT seal profile is selected), multi-bank dispatch, and existing register/upvalue machinery. `MaximumLuau` enables the three general bootstrap checks plus Roblox Path2D AT/API-reference hook checks; `MaximumLuauNoAT` omits AT. Constant protection remains a post-VM pass. `MaximumLuau` is the REST/API-runner default; `MaximumLuauNoAT` is an explicit opt-out.

**Architecture correction:** despite the legacy `Virtualization = "Full"` setting and older release wording, this backend is an AST basic-block virtualizer. It does not compile every Luau expression into a dedicated custom opcode or implement a complete Luau bytecode interpreter. The opcode table currently covers bootstrap/binding/seal/dispatch operations, while most expression semantics remain native Luau expressions inside VM blocks. The API now reports this accurately as `ast-basic-block-vm`.

The IronBrew 2 archive was reviewed for design patterns (VM-driven execution, instruction mutation, control-flow layout, constant protection, and closure/register handling). IronBrew 2 emits Lua 5.1-oriented output; its bytecode and C# runtime were not copied into this Luau path because they are not Roblox Luau bytecode-compatible. The integration is concept-level, implemented on LuauForge's own compiler and runtime.

## Anti-Tamper and Roblox hook checks

`MaximumLuau` runs three general Lua integrity checks before VM dispatch, followed by the supplied Roblox-specific AntiTamper profile adapted into generated Luau. A randomized profile (sample 1, 2, 3, 5, or 6) creates temporary `ScreenGui`, `Frame`, `Path2D`, and `Folder` instances; constructs `Path2DControlPoint` values; checks `GetLength`, `GetPositionOnCurve`, `GetTangentOnCurve`, and both arc-length query methods; validates result types and finite numbers; and checks destruction/reparenting behavior. A scheduler cancellation probe checks `task.spawn`, `task.wait`, `task.defer`, `task.delay`, and `task.cancel` once during bootstrap.

The anti-hook layer snapshots references to Roblox and Lua APIs used by the probe, including `Instance.new`, `UDim2.new`, `Path2DControlPoint.new`, task functions, `typeof`, `game.GetService`, `coroutine.status`, and selected primitive/string functions. These references are checked at bootstrap and every 256 VM dispatch iterations. The full Path2D behavior profile is captured at bootstrap and re-run every 4096 VM dispatch iterations. Failed checks invalidate the VM position, replace the embedded VM payload-state variable with a poison string, and return from the VM container before another handler runs. A bytecode hash seal is additionally emitted for the jump-table payload form; large-script fallback paths still receive AT and payload-state poisoning even when that optional seal string is absent.

The full Path2D probe is deliberately not run on every VM handler because it creates/destroys engine instances and runs multiple geometry queries. This cadence reduces hot-path work but does not make the VM cost-free. It can still cause false positives if a Roblox API changes behavior or if the runtime lacks the UI `Path2D`/`Path2DControlPoint` APIs. It cannot guarantee detection of hooks installed before the first check, hooks that preserve the observed behavior, or an adversary that patches the generated checks.

These checks are client-side heuristics, not trusted server-side anti-cheat. The `MaximumLuauNoAT` preset omits them. `MaximumLuauRealtime` remains a distinct legacy low-dispatch-overhead profile and does not use the VM Path2D integration.

## Luau lowering

The preprocessor removes syntax-only type information while preserving line breaks and lowers backtick interpolation to runtime concatenation. It currently handles common forms of:

- `type` and `export type` aliases;
- local, loop-variable, parameter, and return annotations;
- generic function parameter lists and generic call type arguments;
- `::` type casts;
- backtick interpolated strings;
- compile-time attributes such as `@native` and `@optimize`.

The parser/compiler handles the tested runtime constructs, including contextual `const`, `continue`, compound assignments (`//=` included), floor division, if-expressions, backtick interpolation, generic function syntax, generic type packs, and generalized iteration over tables. The generalized-iteration adapter preserves standard iterator/state/control triples, runs visible `__iter` metamethods, honors the callable-table fallback, and falls back to Roblox's native generalized-for path when a metatable is protected and cannot be inspected from user code.

**This is not a claim of complete Luau-language conformance.** The official Luau grammar includes a broad type language, type functions, type packs, attributes, and evolving syntax. The preprocessor strips type-only information; it is not a Luau type checker. Runtime behavior for protected metatables and host userdata may need the actual Roblox VM. Unsupported AST nodes must fail compilation rather than be silently emitted as cleartext. The profile must be tested in Roblox Studio before production use.

## REST API and Render

The existing REST routes and request/response structure are retained:

- `GET /health`, `GET /ready`;
- `GET /api/v1/version`, `GET /api/version`;
- `GET /api/v1/capabilities`;
- `POST /api/v1/obfuscate`, `POST /api/obfuscate`.

The Docker image continues to use the same Python HTTP server, `PORT` environment variable (default 10000), and `render.yaml` Docker service. The Docker build checks required VM/preprocessor modules, Luau syntax-extension parsing, the AST-handler audit, compile-only Luau semantic cases, API trampoline behavior, the typed/interpolated sample, and the FlyGUI Roblox API mock.

The live Render service is not changed by editing this repository archive. Deploy the updated ZIP/repository to the existing Render service to activate these changes.

## v1.4.3 compatibility audit and fixes

- Added `?`, `|`, and `&` to the Luau tokenizer's symbol-character set. The token list already contained these symbols, but the character gate rejected them before type preprocessing, breaking optional, union, and intersection type syntax.
- Parameter type erasure now recognizes annotated varargs (`...: T...`) as well as named parameters. Added parser regressions for generic type packs, optional types, unions, intersections, table property modifiers, and function types.
- Generalized iteration now checks `__call` fallback for tables with `__iter`, preserves the ordered contiguous array prefix up to the first nil, and handles protected metatables by leaving the original iterable for Roblox's native generalized-for implementation.
- Added runtime regression tests for indexed compound-assignment evaluation order, generic type packs, if-expressions, interpolation, floor-division and arithmetic metamethods, multiple return values, nested closures/upvalues, coroutine yield/resume, sparse table iteration, `__len`, and nested `continue`/`break`.
- Added an explicit no-op statement handler so the AST/compiler handler audit has no unhandled statement kinds.
- Corrected `ApiTrampoline`/VM documentation and API capability metadata: the current VM virtualizes AST basic blocks; it is not yet a full per-expression custom Luau bytecode ISA. Legacy `Virtualization = "Full"` remains accepted for backward API compatibility.
- Preserved REST routes, request/response shape, Dockerfile, `PORT`, and `render.yaml`; API version is bumped to 1.4.3.

## Validation performed for this archive

- Luau grammar extension parser suite: 14/14 cases passed under the available Lua 5.4 host.
- Roblox API mock FlyGUI: VM bootstrap, ScreenGui/Button creation, ON/OFF toggle, `Humanoid.PlatformStand`, and W-key velocity update passed; generated output was about 111 KB, load phase about 3.4 ms, and VM bootstrap about 507 ms in the final local mock run. These timings are host/mock measurements, not Roblox performance measurements.
- Roblox API trampoline regression: custom `Factory.new` and custom `GetService` are preserved while global `Instance.new` and `game:GetService` are transformed.
- Luau semantics regression: generalized iteration, `__iter`, callable-table fallback, generic iterator triple, floor division, type erasure, generic type packs, if-expressions, interpolation, metamethods, indexed compound evaluation order, varargs, multiple returns, coroutines, nested upvalues, `__len`, and nested loop control passed in a Lua 5.4 host with Roblox API mocks.
- Existing fixture compile regression: 18/18 files passed.
- AST handler audit: no unhandled expression or statement kinds.

## Validation boundary

All execution tests above ran on a local Lua 5.4 host with mocks, not Roblox Studio/client. The container does not have Roblox's Luau VM, a real Lua 5.1 executable, or Docker available, so a real Roblox runtime run and Render image build were not performed. Roblox userdata/metatable behavior, engine datatypes and services, scheduler/event timing, security context restrictions, and full Roblox API interaction remain unverified. This release improves tested coverage but does **not** claim 100% Roblox compatibility. Do not label the current dispatcher as a complete custom Luau bytecode VM.


## Runtime performance profile (v1.4.4)

`MaximumLuauRealtime` is the low-overhead profile. It omits VM dispatch and instead uses identifier mangling, string encryption, constant protection, AntiTamper, and RuntimeShield. It is intended for scripts with frequent callbacks. `MaximumLuau` remains VM-oriented and retains the three-stage VM bootstrap. `MaximumLuauNoAT` retains the same VM backend without AT checks. Both incur VM dispatch cost; no-AT does not mean that runtime code is impossible to observe.


## Realtime trade-off

`MaximumLuauRealtime` is a separate low-overhead preset. It retains name mangling, string encryption, constant protection, AntiTamper, and RuntimeShield while omitting VM wrapping so event callbacks do not pay a VM dispatch loop on every invocation. It is intentionally weaker than the VM-oriented `MaximumLuau` profile. The two profiles cannot simultaneously provide full callback virtualization and native-level frame latency.

## VM performance work (v1.4.5)

The v1.4.5 release kept `MaximumLuau` as the default. In v1.5.3, the REST/API-runner default is restored to `MaximumLuau` so AT is enabled unless callers explicitly select `MaximumLuauNoAT`. This does not replace either VM profile with the native/realtime preset. It reduces avoidable VM cost inside the protected profile: dispatch for jump-table programs uses direct build-specific bank/key table lookups instead of a repeated linear bytecode scan; API trampoline keys are materialized once at script bootstrap; the three Lua bootstrap checks and Roblox API-reference checks run before the first payload dispatch, with quick reference rechecks every 256 VM dispatches and full Path2D behavior rechecks every 4096 dispatches. The realtime preset remains an explicit opt-in and is not used as a fallback. It avoids VM dispatch overhead but provides less virtualization than the VM profile.

These changes optimize the VM path; they do not eliminate the fundamental cost of running virtualized code instead of native Luau. The backend remains AST basic-block virtualization rather than a custom instruction for every expression. Roblox Studio runtime benchmarking is still required to quantify frame-time improvements on the target client.


## v1.5.1 integrated dispatch diversification

The existing LuauForge AST basic-block VM is retained. For jump-table programs,
handler closures are installed in a shuffled physical order while their logical
block IDs and CFG edges remain unchanged. Each block selects one of three
per-build dispatch-key layouts using a salted modulo selector. Each layout uses
a two-stage affine key transform and an odd-multiplier affine bank permutation
across the existing four handler banks. The no-AT preset is `MaximumLuauNoAT`;
`MaximumLuau` keeps the three-stage bootstrap. This does not replace the AST
block VM with instruction-level register bytecode.


## v1.5.1-r1 large-program fallback
For programs exceeding 256 basic blocks, the existing LuauForge AST VM uses its balanced threshold-tree dispatcher rather than the small-program handler-bank table. The fallback now partitions sorted logical block IDs with integer-safe `<= midpoint` comparisons and rejects positions outside the valid block-id range before dispatch. `scripts/large-vm-fallback-smoke.lua` exercises 320 source branches (over 256 VM blocks) in both AT-enabled and no-AT profiles. This is a regression test in the Lua host harness, not proof of Roblox Studio compatibility.
