# LuauForge v1.5.3 — Roblox AT / anti-hook integration validation

## Integrated behavior

The `MaximumLuau` preset uses one randomized profile from the supplied AntiTamper
sample set (1, 2, 3, 5, 6). At VM bootstrap it runs the existing Lua integrity
checks, a scheduler-cancellation probe, Roblox API reference capture, and the
Path2D behavioral profile. The quick API-reference check is repeated every 256
VM dispatches. The heavier Path2D probe is repeated every 4096 VM dispatches,
not on each callback or handler.

When a check fails, the VM execution position is invalidated and the generated
payload state is replaced with a poison marker when that bytecode state exists;
the VM container then returns. Large-program fallback output, which may not
have the jump-table bytecode variable, still invalidates the VM position and
aborts dispatch. The optional bytecode hash check is emitted only when the
jump-table payload is present.

`MaximumLuauNoAT` remains an explicit opt-out. `MaximumLuauRealtime` keeps its
separate legacy runtime-shield behavior and does not claim to use this Path2D
profile.

## Checks passed in the authoring environment

- `scripts/verify-roblox-at-hook.py`
- `scripts/validate-project.py`
- `scripts/verify-v145-hotpath.py`
- `scripts/verify-v152-integration.py`
- `scripts/verify-v153-at-default.py`
- `scripts/api-routing-smoke.py` (health, capabilities, and POST obfuscation routes)
- `python3 -m compileall -q api scripts`
- Lua 5.4 parser check of 136 ordinary Lua source files; the two intentional
  Luau syntax fixtures were excluded from the stock-Lua parser.
- `scripts/roblox-at-runtime-mock.lua` executed through the installed Lua 5.4
  C library: all five profiles passed; replacing `Instance.new` was detected;
  changing the Path2D `GetLength` behavior was detected by the deep probe.
- `scripts/run-flygui-host-compat.lua` executed through the Lua 5.4 C library
  with the project's Lua 5.1 environment-API compatibility shim. The generated
  `MaximumLuau` FlyGUI output loaded, bootstrapped, and passed the GUI/movement
  assertions plus 1000 simulated frame callbacks.

The host FlyGUI timing is diagnostic only. It is not Roblox frame-time data or
an FPS/ms guarantee.

## Not verified here

This environment does not provide the native Lua 5.1 executable, Docker/BuildKit,
Roblox Studio/client, or access to the user's Render service deployment. Thus a
native Lua 5.1 test run, `docker build`, live Render deployment, and actual
Roblox engine execution were not performed. The Dockerfile includes the native
Lua 5.1 and regression test chain so those checks run during an actual image
build, but that is not equivalent to this archive having passed a build here.

The AT is heuristic client-side detection. It cannot guarantee detection of a
hook already installed before the first baseline, a fully controlled client, or
an attacker who can patch/bypass the checks. The Path2D profile also requires a
Roblox runtime that supports the referenced UI APIs. Actual Roblox Studio/client
validation is required before making a 100% compatibility claim.
