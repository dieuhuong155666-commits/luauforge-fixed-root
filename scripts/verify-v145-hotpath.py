#!/usr/bin/env python3
"""Static and deterministic checks for the v1.5.2 integrated LuauForge VM."""
from pathlib import Path
import random

ROOT = Path(__file__).resolve().parents[1]
read = lambda name: (ROOT / name).read_text(encoding="utf-8")

emit = read("src/prometheus/compiler/emit.lua")
compiler = read("src/prometheus/compiler/compiler.lua")
trampoline = read("src/prometheus/steps/ApiTrampoline.lua")
vm_emit = read("src/prometheus/backend/vm_emit.lua")
presets = read("src/presets.lua")
server = read("api/server.py")
cli = read("api/obfuscate.lua")

# LuauForge engine remains the existing AST/basic-block compiler and runtime.
assert "local BackendEncode = require(\"prometheus.backend.encode\")" in emit
assert "Ast.FunctionLiteralExpression({}, b.block)" in emit
assert "self.dispatchAliasSalt" in compiler and "self.posEncMul2B" in compiler
assert "self.bankMulC" in compiler

# RealObfuscator-inspired ideas are integrated into existing block dispatch:
# physical order shuffle, three dispatch-key layouts and affine bank selection.
assert "util.shuffle(blocks)" in emit
assert "local alias = (b.id + recordTag + (self.dispatchAliasSalt or 0)) % 3" in emit
assert "local recordWord = (b.id * 65536) + recordTag" in emit
assert "local function getRecordTag(blockId)" in emit
assert "Ast.VariableExpression(loopScope, recordTagVar)" in emit
assert "self.recordTagQuad" in compiler
assert "local function makeEncodedExpr(multiplier, baseConstant, multiplier2, baseConstant2)" in emit
assert "Ast.VariableExpression(loopScope, encKeyVar)" in emit
assert "local bankValue = Ast.AddExpression(" in emit
assert "Ast.VariableExpression(loopScope, bankMulVar)" in emit
assert "b._lfAlias = alias" in emit
# Large-program fallback keeps the same VM and uses an ordered threshold tree.
assert "local function buildBlockThresholdCondition(scope, leftId, rightId)" in emit
assert "Ast.LessThanOrEqualsExpression(" in emit
assert "local dispatchTree = buildElseifChain(blocks, 1, #blocks, treeScope)" in emit

# Existing lexical-capture and trampoline code remains intact.
assert "keyByText[s]" in trampoline
assert "Ast.LocalVariableDeclaration(bodyScope, keyVars, keyValues)" in trampoline
assert "function M.installAT(self, stats)" in vm_emit
assert "local AstKind = Ast.AstKind" in vm_emit

# No-AT profile keeps the same VM and protection passes, changing only the AT
# setting; the prior AT-enabled MaximumLuau preset is still available.
assert '["MaximumLuauNoAT"]' in presets
assert 'ATLoaderProfile = "None"' in presets
assert 'ATLoaderProfile = "CustomThreeStage"' in presets
assert 'local preset_name = arg[3] or "MaximumLuau"' in cli
assert '"MAXIMUM_LUAU_VM_NO_AT"' in server
assert 'preset = "MaximumLuau"' in server
assert '"profile": "none", "loaders": 0' in server

# Verify compiler-time and generated-runtime context-tag/key/bank formulas.
# Jump-table dispatch is used up to 256 logical blocks. All generated keys must
# remain exact IEEE-754 integers, and each (bank, key) must be unique per build.
rng = random.Random(152)
for _ in range(200):
    salt = rng.randrange(3)
    tag_quad = rng.randint(1, 65520)
    tag_mul = rng.randint(1, 65520)
    tag_add = rng.randint(1, 65520)
    bank_weight = rng.randint(1, 3)
    params = []
    for alias in range(3):
        params.append({
            "mul": rng.randrange(7, 42) * 2 + 1,
            "add": (rng.randint(120, 4000) if alias == 0 else rng.randint(130, 4200) if alias == 1 else rng.randint(140, 4200)),
            "xor": (rng.randint(47, 2043) if alias == 0 else rng.randint(53, 2053) if alias == 1 else rng.randint(59, 2063)),
            "extra": 0 if alias == 0 else rng.randint(3, 17),
            "mul2": rng.randrange(3, 14) * 2 + 1,
            "add2": (rng.randint(100, 10000) if alias == 0 else (2**38 if alias == 1 else 2**41) + rng.randint(100, 10000)),
            "bank_mul": rng.choice((1, 3)),
            "bank_add": rng.randrange(4),
        })
    seen = set()
    for block_id in range(1, 257):
        residue = block_id % 65521
        inner = (residue * tag_quad + tag_mul) % 65521
        tag = (residue * inner + tag_add) % 65521
        alias = (block_id + tag + salt) % 3
        p = params[alias]
        biases = [rng.randint(3, 19), rng.randint(2, 11), rng.randint(1, 9), rng.randint(1, 7), rng.randint(1, 5)]
        bias = 2*biases[0] + biases[1] + 2*biases[2] + 2*biases[3] + 3*biases[4]
        record_word = block_id * 65536 + tag
        compile_key = (record_word * p["mul"] + p["add"] + p["xor"] + bias + p["extra"]) * p["mul2"] + p["add2"]
        # Mirror makeEncodedExpr and the runtime tag calculation exactly.
        runtime_residue = block_id % 65521
        runtime_inner = (runtime_residue * tag_quad + tag_mul) % 65521
        runtime_tag = (runtime_residue * runtime_inner + tag_add) % 65521
        runtime_word = block_id * 65536 + runtime_tag
        runtime_key = (runtime_word * p["mul"] + (p["add"] + p["xor"] + p["extra"]) + bias) * p["mul2"] + p["add2"]
        compile_bank = (block_id * p["bank_mul"] + p["bank_add"] + (tag % 4) * bank_weight) % 4
        runtime_bank = (block_id * p["bank_mul"] + p["bank_add"] + (runtime_tag % 4) * bank_weight) % 4
        runtime_alias = (block_id + runtime_tag + salt) % 3
        assert compile_key == runtime_key
        assert compile_bank == runtime_bank
        assert alias == runtime_alias
        assert abs(compile_key) < 2**53, "dispatch key exceeds exact double integer range"
        identity = (compile_bank, compile_key)
        assert identity not in seen, "physical handler key collision"
        seen.add(identity)

print("v1.5.2-integrated-vm-static-checks-ok")
print("dispatch context-tag/key/bank simulations: 51200 records")
print("Note: this does not replace Lua 5.1 codegen or Roblox Studio runtime tests.")
