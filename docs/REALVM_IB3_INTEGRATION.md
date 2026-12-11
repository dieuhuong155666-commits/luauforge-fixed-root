# RealOpVM: bytecode-level (IB3-style) VM for LuauForge — status

## Embedding decision (why this is opt-in, not the new default)

This is now wired into the running server (`api/server.py`, new
`_run_realvm` path) and built into the Docker image (`Dockerfile`'s RealOpVM
stage), so it is genuinely embedded, not just a design doc. It is **not**
the default and does **not** replace `MaximumLuau`/`MaximumLuauNoAT`,
reachable only via an explicit `"engine":"realvm_experimental"` +
`"allowExperimental":true` in the request body.

Reason: as shipped, RealOpVM refuses any script that touches a global, a
Roblox service, or a builtin function (`GETGLOBAL`/`SETGLOBAL`/`GETIMPORT`
are deliberately unimplemented, see below) — i.e. almost every real Roblox
script — and it has never been executed anywhere. The existing AST VM, by
contrast, has a real test suite and is already serving production traffic.
Making RealOpVM the default today would break essentially everything that
currently works. Promote it only after the validation checklist below
passes; until then, treat `available: true` in `/api/v1/capabilities` as
"the binary built", not "this is safe to use."

## This round: the two blocking opcode gaps are now implemented (not yet verified)

- **GETGLOBAL / SETGLOBAL / GETIMPORT** (globals, services, builtins -
  `game:GetService`, `print`, `math.floor`, ...) are no longer refused.
  `dump.cpp` emits them like any other aux-using opcode; `codegen.py`
  resolves them against `_G` at runtime. GETIMPORT's bit-packing is based
  on Luau's own public `BytecodeBuilder::getImportId()` helper shape
  (`count<<30|id0<<20|id1<<10|id2`), which is higher-confidence than a pure
  guess but still unverified - see the long comment above
  `dumpInstruction()` in `tools/ib3dump/dump.cpp` for exactly what to check
  and how.
- **Open (MULTRET) call-argument/return/setlist spans** (`f(g())`,
  `print(...)`, `return ...`, a trailing `t = {a, b, f()}`) are now
  implemented via an `OPEN` span-tracking variable in the generated
  interpreter, instead of raising an error. This should match real Luau
  semantics because the compiler only ever emits an open span immediately
  before the one instruction that consumes it - but this is new, untested
  code, validate it specifically.
- **Found and fixed a real bug from the previous round while re-deriving
  this**: `SETLIST`'s table-insertion start index was read from the wrong
  instruction field (`e` instead of `aux`). It was wrong since the first
  draft and nothing caught it, because nothing had executed it yet - exactly
  the failure mode the validation checklist below exists to catch for
  everything else in this file too.

A minimal synthetic-IR smoke test (bypassing `ib3dump`, feeding `codegen.py`
a hand-built IR for `print("hello")`) runs end-to-end in this sandbox and
produces a structurally-balanced Lua file. That is **not** a correctness
test - there is still no `lua`/`luau` interpreter available here to execute
the output and check it actually does what it should. Do not treat "it
generates code" as "it works."

## Deploy-layer hardening (done last round, independent of the VM correctness gaps)

These don't require the Luau toolchain to verify and were fixed directly:

- **Dockerfile is now multi-stage.** `ib3dump` builds in a throwaway
  `realvm-builder` stage; only the compiled binary crosses into the final
  image. `build-essential`/`cmake`/`git`/the Luau source checkout no longer
  ship in the runtime image. Smaller image = faster Render pull + cold
  start, smaller attack surface. `ENABLE_REALVM=0` still works as an escape
  hatch (the builder stage then emits a stub that exits 127).
- **Final image runs as a non-root user.**
- **`HEALTHCHECK` added**, calling the server's own `/ready` route, so
  Render/any orchestrator can tell when a container is actually ready
  instead of routing traffic to it immediately on process start.
- **Graceful `SIGTERM`/`SIGINT` handling** in `api/server.py` — Render sends
  `SIGTERM` on every redeploy/restart/scale event; previously the process
  died mid-response, which looks like a connection-reset bug to callers.
- **Fixed a worker-pool starvation bug in `_run_realvm`:** it used to run
  two subprocesses (`ib3dump`, then the Lua wrap step) each with the full
  `JOB_TIMEOUT`, so one slow/pathological request could hold a
  `JOBS` semaphore slot (only `MAX_CONCURRENT`, default 2) for up to 2x
  `JOB_TIMEOUT`, starving other requests. `ib3dump` now gets its own short
  `REALVM_DUMP_TIMEOUT` (default 20s — it only compiles+walks a Proto tree,
  it should never legitimately need anywhere near `JOB_TIMEOUT`), and the
  wrap step gets whatever of `JOB_TIMEOUT` is left, so total worst case is
  back to ~`JOB_TIMEOUT`, not 2x.
- Added a cap (`LUAUFORGE_REALVM_IR_MAX_BYTES`) on the decoded-IR JSON size
  before `json.loads`/codegen, as defense in depth against a pathological
  input producing a huge IR.

## Not done yet (honest gap, since "ms thấp" was asked about the VM itself too)

The interpreter in `codegen.py` dispatches opcodes via a long Lua
`if/elseif` chain. The standard way to make a register-VM dispatch loop
faster is a dispatch table of closures (`handlers[op](...)`) instead of a
string-compare chain. This is a real, known optimization — it has **not**
been applied yet, because touching the interpreter's hot loop again, on top
of it already being unexecuted/unverified (see below), would stack two
unverified changes on top of each other. Once the correctness checklist
below passes once with the current if/elseif form, converting to a dispatch
table is a good next step — and should be re-verified against the same
checklist afterward, since it changes control flow even if semantics are
meant to stay identical.

## What this is

A new, **experimental, not-yet-enabled** backend that virtualizes the real
Luau bytecode instruction stream (the same opcodes Roblox's own compiler and
VM use), instead of LuauForge's existing AST-basic-block virtualizer.

Architecture:

1. `tools/ib3dump/dump.cpp` — a small C++ tool linked against the real Luau
   compiler and VM (built from source, pinned tag). It compiles your source
   with `Luau::compile`, loads the result with the real `luau_load`, then
   walks the *live* `Proto` tree using Luau's own internal structs. This
   avoids hand-reimplementing Luau's serialized bytecode binary format,
   which is the highest-risk place to introduce a silent correctness bug.
   Output: JSON IR (opcodes by name, operands, constants, child protos).
2. `api/ib3vm/codegen.py` — turns that JSON into a Lua source file: a
   register-based bytecode interpreter plus the embedded program data.
3. That generated Lua file is meant to be fed back into LuauForge's existing
   pipeline (`cli.lua`) so LuauForge's own `EncryptStrings`, `AntiTamper`,
   `ConstantArray`, and name-mangling steps still protect it. IB3's
   contribution is bytecode-level virtualization; LuauForge's existing steps
   are still the obfuscation/anti-tamper layer around it.

## Why it is not wired into the default `/api/v1/obfuscate` path yet

Three things need to happen first, in this order:

1. **GETGLOBAL / SETGLOBAL / GETIMPORT are deliberately unimplemented.**
   These resolve global/service/builtin access (`game:GetService(...)`,
   `print`, `math.floor`, `workspace`, ...) — i.e. almost every real Roblox
   script hits at least one. `dump.cpp` refuses (exit code 5) rather than
   guess at the operand layout, because this author could not verify the
   exact bit layout against the pinned Luau source from memory alone, and
   getting it wrong here is a *silent* bug (wrong global resolved, or a
   crash far from the real cause) that would affect nearly every script.
   **Action required:** open the pinned tag's `VM/src/lvmexecute.cpp` and
   read `VM_CASE(LOP_GETGLOBAL)`, `VM_CASE(LOP_SETGLOBAL)`,
   `VM_CASE(LOP_GETIMPORT)` directly, then implement resolution in
   `dump.cpp` (search for `g_sawUnresolvedGlobalOpcode` for the exact spot)
   and the matching Lua runtime case in `codegen.py`'s `_RUNTIME_TEMPLATE`.

2. **Open (MULTRET) call-argument spans are not supported** — i.e. a call
   whose argument list ends with another multi-return call or `...`, where
   the real bytecode encodes "take everything currently on the stack" rather
   than a fixed count. `codegen.py`'s `CALL`/`NAMECALL` handlers raise a Lua
   error for this today. This is common enough (e.g. `f(g())`,
   `print(...)`) that it must be fixed before this is usable, not just
   before it's "complete."

3. **Nothing in this backend has been executed.** This sandbox had no
   network access and no `lua`/`luau`/`dotnet` installed, so none of
   `dump.cpp`, `codegen.py`, or the generated Lua runtime have been compiled
   or run anywhere. Treat all of it as an unverified first draft of the
   architecture and the common-path opcode semantics, not as tested code.

## Validation checklist (run this before trusting RealOpVM with anything)

Do this in an environment with network + Docker (e.g. your own machine, or
the Render build itself):

1. `docker build` the image (the `Dockerfile` already has the RealOpVM
   builder stage merged in). If `g++` fails to find a `LOP_*`/`Proto`/
   `TValue` symbol, that's expected-possible — it means the pinned Luau
   tag's internal headers moved; fix `opcodeName()`/field access in
   `dump.cpp` to match, don't suppress the error.
2. Specifically verify GETIMPORT's bit layout and the new `OPEN` span
   mechanism (both just implemented, see the section above) with at least:
   `print("x")`, `game:GetService("Workspace")`, a multi-level chain like
   `workspace.Terrain.Decoration`, `print(string.format("%d", 1))` (nested
   call as an open arg), and `local function f() return 1,2,3 end; local
   t = {{f()}}` (open SETLIST). Diff against real Luau output for each.
3. Build a small test harness that, for every file in `tests/*.lua`:
   - compiles+dumps it with `ib3dump`,
   - runs it through `codegen.py`,
   - executes the generated Lua VM output under a real Lua 5.1 (same
     interpreter the existing Dockerfile already uses for its own tests),
   - runs the **original** `tests/*.lua` file under the real Luau CLI
     (`luau` binary, built alongside `luau-compile` in the same stage),
   - diffs stdout/return values between the two. Any mismatch is a bug in
     RealOpVM, not in the test.
5. Only after (4) passes for all existing fixtures, consider wiring a new
   preset (e.g. `MaximumLuauRealVM`) into `presets.lua` and a new API field
   into `api/server.py`, gated behind an explicit opt-in flag so the
   existing stable `MaximumLuau`/`MaximumLuauNoAT` behavior for current
   users is never silently changed.

## Explicitly out of scope / known gaps in this first draft

- No support for table/closure/vector-typed constants (only nil/bool/
  number/string). `dump.cpp` aborts with a clear message if encountered.
- `FASTCALL`/`FASTCALL1`/`FASTCALL2`/`FASTCALL2K`/`FASTCALL3` are treated as
  NOP (the always-correct non-inlined fallback path runs instead). This is
  a deliberate perf-for-safety trade, not a bug, but it does mean generated
  code is slower than Roblox's native fast-call path.
- No debug/line info is preserved (errors inside the VM will not carry
  meaningful Luau line numbers — only RealOpVM's own internal pc).
- `FORGPREP_INEXT`/`FORGPREP_NEXT`/`FORGPREP` are currently all collapsed
  into "do nothing, let FORGLOOP call the iterator generically." This is
  semantically fine for well-behaved `__iter`/stateless-iterator loops, but
  has not been checked against Roblox's generalized-iteration edge cases
  (protected metatables, `__call` fallback) that LuauForge's own AST VM
  already had to special-case (see `ROBLOX_LUAU_FULL_VM.md`).

## Bottom line

This is a real, buildable-in-principle architecture (not a stub/mockup),
and the two riskiest subsystems (bytecode decoding, and "which opcodes are
even real") are delegated to Luau's own source rather than hand-reimplemented,
specifically to avoid the class of bug that matters most. But it has three
known, load-bearing gaps (above) and zero execution so far. "100% Luau +
Roblox support, no bugs" is not an honest claim for *any* VM-level
obfuscator to make on day one, including this one — closing the gaps above
and running the validation checklist is what would make that claim earnable.
