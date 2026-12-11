# LuauForge v1.5.3 — full-project audit report

## Result

A full project scan and the available regression suite were run against this clean
project tree. The latest source fixes address the Lua 5.1 random-range issue,
the VM numeric-key serialization bug seen in the Render log, and a host-test
script that depended on a developer-only `/tmp` file.

**All checks listed as host/static checks below passed.** This environment does
not contain native Lua 5.1, Docker/BuildKit, or Roblox Studio, so this report
does not claim a native Render image build or Roblox client verification.

## Source and project repairs

- `src/prometheus/steps/EncryptStrings.lua`: replaced 44-bit/45-bit direct
  `math.random` intervals with three safe 15-bit draws and rejection sampling.
- `src/prometheus.lua`: fixed the Lua 5.1 large-range compatibility wrapper,
  including the one-argument `math.random(n)` form, integer-bound validation,
  and large integer ranges.
- `src/prometheus/unparser.lua`: numeric literals are emitted with `%.17g`
  precision. Lua 5.1's default `tostring(number)` can discard significant
  digits; this rounded large VM dispatch keys and caused emitted handler keys
  to differ from the runtime lookup keys. The full-VM FlyGUI bootstrap failure
  in the supplied Render log is covered by the new round-trip regression.
- Added `tests/lua51-random-range.lua` and
  `tests/number-literal-roundtrip.lua`; both are required by the project
  validator and run in the Dockerfile test chain.
- `scripts/run-flygui-host-compat.lua` no longer reads a debug artifact from
  `/tmp`; it executes the checked-in FlyGUI smoke test from the repository.
- Retained root-level `Dockerfile`, `render.yaml`, REST health route, and root
  Docker build context. Render config uses `./Dockerfile`, `.` and `/health`.

## Full-project inventory scan

- 211 project files scanned (generated Python caches excluded).
- No empty files, symlinks, or case-colliding paths found.
- 25 required project/build/test files verified by `scripts/validate-project.py`.
- 7 Python files parsed and compiled.
- 3 JSON files parsed; 6 YAML/YML files parsed.
- `package.json`, npm lockfile, and pnpm lockfile dependency declarations are
  consistent.
- 5 shell entry points syntax-checked with their declared shell.
- Node build-script syntax checked.
- 35 Markdown documents checked; no missing relative local links found.
- Lua `require()` references and Honkit book-page references checked against
  the repository tree.
- Dockerfile file guards resolve to existing build-context files.
- Render config points to the root Dockerfile and root context and uses `/health`.

## Regression checks passed in the available host harness

The runtime host is LuaTeX (Lua 5.3-compatible), not native Lua 5.1. The test
wrapper applies explicit compatibility shims for Lua 5.1 environment APIs and
random-range behavior. This gives useful regression coverage but is not
reported as a native Lua 5.1 execution.

- Lua source syntax pass using the available `texluac` parser wrapper.
- Lua 5.1 random-range regression, including the 44/45-bit ranges.
- Numeric literal round-trip: 8/8 values, including 15–16 digit VM keys.
- Luau extension parser: 14 cases.
- String decoder round-trip: 256 strings / 33,024 bytes.
- Project regression fixture compilation: 18/18.
- LuaU semantics compile-only regression.
- API trampoline semantics regression.
- VM and explicit no-AT smoke tests.
- Full-VM FlyGUI mock: generated output loaded, GUI/button path and 1,000
  callbacks exercised under the compatibility harness.
- no-AT FlyGUI mock: generated output loaded and 1,000 callbacks exercised.
- Large VM fallback: more than 256 blocks, both `MaximumLuau` and
  `MaximumLuauNoAT`, expected result `321`.
- Realtime mock: 10,000 frame callbacks.
- API default runner: implicit `MaximumLuau`, three-stage AT, generated output
  syntax check.
- REST routing smoke: `GET /health`, `GET /api/v1/capabilities`, and multiple
  `POST /api/v1/obfuscate` requests.
- Host compatibility launcher is self-contained and runs the checked-in test.
- Static VM dispatch, byte-map, stale URL and AT-default checks passed.

The host mock timings printed by the tests are diagnostic only. They are not
Roblox frame-time benchmarks and must not be used as a promise of in-game ms.

## Remaining target-environment verification

Not performed in this authoring environment:

- Native Lua 5.1 execution with Ubuntu's actual `lua5.1` and C `rand()` backend.
- `docker build` / BuildKit image build.
- Deployment on Render and live HTTP health/obfuscation requests.
- Roblox Studio/client execution against the actual Roblox engine.

The Dockerfile keeps the native Lua 5.1 regression chain enabled so the next
Render Docker build executes those tests instead of bypassing them. Passing
host tests does not prove every Luau engine behavior or guarantee that
client-side Anti-Tamper is unbypassable.
