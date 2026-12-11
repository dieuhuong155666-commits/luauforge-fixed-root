# LuauForge v1.5.3 full-scan and Render validation repair

This patch addresses the failures found in the latest Render build log and
adds project-wide verification without disabling the native Lua 5.1 checks.

- Fixed Lua 5.1 oversized random intervals in `EncryptStrings.lua`. The 44-bit
  secret key and 45-bit string seeds are now created from three safe 15-bit
  draws using rejection sampling.
- Fixed the `math.random(n)` compatibility wrapper in `src/prometheus.lua` so
  the one-argument form delegates to the saved native function rather than
  recursively calling the replacement. Large integer ranges are generated
  from safe chunks; invalid bounds are rejected.
- Added `tests/lua51-random-range.lua` to test zero-, one-, and two-argument
  random calls and the large integer ranges used by watermark/string
  protection. Docker runs this regression before the other Lua tests.
- Added a runtime guard to the two host-side FlyGUI VM mocks. They run under
  native Lua 5.1 (as installed by Docker) and skip only on alternate hosts
  without native `getfenv`/`setfenv`, whose environment semantics cannot be
  faithfully simulated by the local compatibility shim.
- Retained the prior API `-e` smoke-test fix, project validator, Lua syntax
  check, corrected Pages workflow, and root-level Render Dockerfile wiring.

The full-scan report records the checks that passed and explicitly separates
host compatibility tests from a real Docker/Lua 5.1 build. Docker/Render and
Roblox Studio were not available in the authoring environment, so they are not
claimed as verified.


## Numeric literal precision

- The Lua source unparser now serializes numeric values with `%.17g`, preserving IEEE-754 double values across Lua 5.1 and Luau.
- Added `tests/number-literal-roundtrip.lua` to verify high-range dispatch keys and ordinary numeric literals survive source emission and parsing.
- Docker validation runs this regression before VM runtime tests.

## Full-project follow-up: VM key precision

The supplied Render log then reached the Roblox FlyGUI full-VM test and failed
while bootstrapping the generated VM (`V` received a number where a table was
expected). The root cause was lossy numeric source emission: Lua 5.1's default
`tostring(number)` can round 15–16 digit dispatch keys. `src/prometheus/unparser.lua`
now emits numeric literals with `%.17g`, preserving the exact IEEE-754 value.
`tests/number-literal-roundtrip.lua` covers the dispatch-key-sized numbers.
The full-VM and no-AT FlyGUI host mocks, API trampoline, and large-VM fallback
were rerun after this change.

Also removed the developer-only `/tmp` dependency from
`scripts/run-flygui-host-compat.lua`; the launcher now uses the checked-in smoke
test. See `VALIDATION_REPORT.md` for the complete inventory and the precise
host-vs-target verification boundary.
