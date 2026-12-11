# LuauForge v1.4.4 — Runtime performance report

## Why the VM profile can lag

The VM compiler converts function bodies into AST basic blocks. Calls to virtualized callbacks re-enter the VM container and its dispatcher. This is especially costly for `RenderStepped`, `Heartbeat`, `Stepped`, and other frequently invoked callbacks. The VM profile remains available for code where protection is more important than per-frame latency.

## New preset: MaximumLuauRealtime

- Luau preprocessing and compatibility lowering
- Identifier mangling
- String encryption
- Constant-array protection (selective, threshold 0.35)
- AntiTamper and RuntimeShield at script bootstrap
- No VM dispatcher, no generic API trampoline

This deliberately trades away VM-level virtualization and the three-stage VM bootstrap AT in exchange for native Luau callback execution. It is not an equivalent-strength replacement for `MaximumLuau`.

## FlyGUI mock comparison

Same Lua 5.3 host mock, same source fixture, 10,000 `RenderStepped` callback invocations:

| Profile | 10,000 callback invocations |
|---|---:|
| Preprocessed native source | 24.12 ms |
| MaximumLuauRealtime | 41.71 ms |
| MaximumLuau VM | 16,091 ms (earlier same-session run) |

Realtime profile output size: 25,774 bytes. Its smoke test checks GUI creation, ON/OFF toggle, `PlatformStand`, movement vector, and callback execution.

These numbers are comparative host-mock measurements, not Roblox Studio FPS measurements. Roblox engine behavior, scheduler load, and executor/client environment may differ.

## Validation

- 14/14 Luau extension parser cases
- 18/18 project compile regressions
- Roblox API trampoline semantics mock passed for the VM preset
- Luau semantics VM mock passed
- FlyGUI VM mock passed
- FlyGUI realtime mock passed, including 10,000 callback invocations
- Python API module syntax check passed

Docker build and Roblox Studio/client execution were not available in this environment. Do not treat these results as proof of 100% Roblox engine compatibility or absolute anti-dump protection.
