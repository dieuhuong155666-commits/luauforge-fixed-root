#!/usr/bin/env python3
"""Static guardrails for the v1.5.3 AT-by-default profile."""
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]
read = lambda name: (ROOT / name).read_text(encoding="utf-8")

server = read("api/server.py")
runner = read("api/obfuscate.lua")
presets = read("src/presets.lua")
vm_at = read("src/prometheus/backend/vm_emit.lua")
dockerfile = read("Dockerfile")
api_smoke = read("scripts/api-default-runner-smoke.py")

assert '"presetDefault": "MAXIMUM_LUAU_VM"' in server
assert '"defaultPreset": "MAXIMUM_LUAU_VM"' in server
assert 'preset = "MaximumLuau"' in server
assert 'if not preset_supplied:\n                    preset = "MaximumLuau"' in server
assert 'local preset_name = arg[3] or "MaximumLuau"' in runner
assert 'ATLoaderProfile = "CustomThreeStage"' in presets
assert 'ATLoaderProfile = "None"' in presets  # Explicit no-AT preset remains available.
assert 'if self.lfATInjected or self.runtime ~= "Roblox" or self.atLoaderProfile ~= "CustomThreeStage"' in vm_at
assert 'Ast.NumberExpression(256)' in vm_at
assert 'roblox-path2d-integrity' in server
assert '"integritySeal": "conditional-on-jump-table-payload"' in server
assert '"enabled": False' in server
assert 'verify-v153-at-default.py' in dockerfile
assert 'api-routing-smoke.py' in dockerfile
assert 'api-default-runner-smoke.py' in dockerfile
assert "LUAUFORGE_SMOKE_OUTPUT" in api_smoke
assert "loadfile(arg[1])" not in api_smoke

# Lua 5.1 compatibility: large integer ranges must be assembled from safe
# 15-bit calls; the single-argument form must not recurse into itself.
random_compat = read("src/prometheus.lua")
string_encryptor = read("src/prometheus/steps/EncryptStrings.lua")
random_test = read("tests/lua51-random-range.lua")
assert "local function randomLargeInteger(minimum, maximum)" in random_compat
assert "return randomLargeInteger(minimum, maximum)" in random_compat
assert "return oldMathRandom(minimum, maximum)" in random_compat
assert "minimum = 1" in random_compat
assert "randomInteger(0, 17592186044415)" in string_encryptor
assert "randomInteger(0, 35184372088831)" in string_encryptor
assert "math.random(0, 35184372088832)" not in string_encryptor
assert "lua51-random-range-ok" in random_test
assert "tests/lua51-random-range.lua" in dockerfile

print("v1.5.3 AT and Lua 5.1 random compatibility static checks: PASS")
