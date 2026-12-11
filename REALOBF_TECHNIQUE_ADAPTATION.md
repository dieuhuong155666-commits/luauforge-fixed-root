# RealObfuscator technique adaptation in LuauForge

This integration keeps LuauForge's current compiler, AST block VM, handler
closures, closure/upvalue machinery, string protection, API trampoline, presets,
REST API and Render Docker deployment. It does not replace them with the
RealObfuscator engine, Rust binary, parser, runtime or source code.

Selected architecture ideas adapted in LuauForge-native code:

1. **Physical record shuffle** — logical block IDs and successor edges remain
   unchanged, but the physical order used to install dispatch handlers is
   randomized per build.
2. **Multiple encoded dispatch layouts** — each logical block is assigned one
   of three build-specific key layouts using `(blockId + salt) % 3`.
3. **Two-stage affine key encoding** — each layout applies a distinct
   `((id * mul + base) * mul2 + base2)` key transform. The second and third
   layouts use disjoint numeric ranges to avoid cross-layout key collisions.
4. **Affine bank selection** — each layout selects one of four existing LuauForge
   handler banks using an odd multiplier modulo four plus an additive offset.
   Since the multiplier is odd, the mapping is a permutation of the four banks.
5. **Existing feedback record encoding** — the AT-enabled profile retains the
   existing `BackendEncode.program` metadata format, whose slot field is linked
   to the prior record state; its record order now follows the shuffled block
   order.

The implementation is original LuauForge code using concepts described by the
reference project. No RealObfuscator source, Rust executable, or binary is copied.

## Profiles

- `MaximumLuauNoAT`: same LuauForge VM and dispatch diversification; no AT
  loaders and no AT-only seal string. This is the REST/CLI Roblox default.
- `MaximumLuau`: same VM and dispatch diversification plus the existing
  three-stage AT bootstrap and bytecode integrity seal.

This backend is still the existing AST basic-block VM with diversified physical handler dispatch, not an instruction-level register bytecode VM. The three layouts are dispatch-key variants, not claims of
per-expression opcode aliases. Native Luau/Roblox protocols still exist wherever
required to preserve method lookup, userdata, iteration, closure and yielding
semantics. No client-side obfuscation can guarantee that instrumented runtime
memory or values can never be observed.
