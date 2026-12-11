#!/usr/bin/env python3
"""Static guardrails for Roblox Path2D Anti-Tamper and hook checks."""
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]
read = lambda name: (ROOT / name).read_text(encoding="utf-8")

at = read("src/prometheus/backend/roblox_at.lua")
vm = read("src/prometheus/backend/vm_emit.lua")
emit = read("src/prometheus/compiler/emit.lua")
server = read("api/server.py")
mock = read("scripts/roblox-mock-flygui-smoke.lua")
runtime_mock = read("scripts/roblox-at-runtime-mock.lua")
dockerfile = read("Dockerfile")

# The original sample families, engine calls and result types must remain present.
for sample in ("[1] =", "[2] =", "[3] =", "[5] =", "[6] ="):
    assert sample in at, f"missing original AT profile {sample}"
for name in (
    "GetLength", "GetPositionOnCurve", "GetTangentOnCurve",
    "GetPositionOnCurveArcLength", "GetTangentOnCurveArcLength",
    "Path2DControlPoint.new", "SetControlPoints", "ScreenGui",
    "folderName", "taskDelay",
):
    assert name in at, f"missing Path2D/scheduler AT behavior: {name}"

# Hook-reference checks and full probes must be bounded and not run per handler.
for name in (
    "Instance.new", "UDim2.new", "Path2DControlPoint.new", "task.cancel",
    "task.spawn", "task.wait", "task.defer", "task.delay", "game.GetService",
    "coroutine.status", "string.char", "string.byte",
):
    assert name in at, f"missing Roblox API reference guard: {name}"
assert "_lfCalls > 1 and (_lfCalls - 1) %% 16 == 0" in at
assert "_lfSchedulerProbe()" in at
assert "Ast.NumberExpression(256)" in vm
assert "__LF_AT_POISON_" in vm
assert "local _lfCheckOk, _lfCheckResult = pcall(function()" in vm
assert "self.lfBytecodeVar" in vm
assert "local RobloxAT = require(\"prometheus.backend.roblox_at\")" in vm

# Ensure the periodic AST gate is inserted into the actual guarded VM loop,
# after the gate is created by VmEmit.installAT.
install = emit.index("VmEmit.installAT(self, stats);")
insert = emit.index("table.insert(guardedWhileBody.statements, 1, self.lfATPeriodicGate)")
assert insert > install
assert "table.insert(guardedWhileStats, self.lfATPeriodicGate)" not in emit

# REST capability reporting must not claim every legacy/realtime preset uses it.
assert '"profile": "roblox-path2d-integrity"' in server
assert '"antiRobloxHook": True' in server
assert '"first-entry-and-every-4096-vm-dispatches"' in server
assert "MaximumLuauRealtime" in server and "legacy-anti-tamper-runtime-shield" in server

# Host test stubs support the new scheduler cancellation check.
for name in ("completedThread", "defer =", "delay =", "spawn ="):
    assert name in mock, f"Roblox mock does not stub {name}"
for name in ("for _, sample in ipairs(RobloxAT.samples())", "replaced Instance.new", "changed Path2D behavior"):
    assert name in runtime_mock, f"AT runtime mock missing check: {name}"
assert "lua5.1 /app/scripts/roblox-at-runtime-mock.lua" in dockerfile

print("Roblox Path2D AT + anti-hook static checks: PASS")
