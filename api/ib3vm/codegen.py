"""
RealOpVM Lua codegen
=====================

Input: the JSON IR produced by tools/ib3dump/dump.cpp (one object per Proto,
instructions already decoded into {op:<LOP_* name>, a,b,c,d,e} plus aux words
as {"op":-1,"raw":N} entries).

Output: a single, self-contained Lua source string that is a register-based
bytecode interpreter plus the embedded (lightly encrypted) program data. This
file is meant to be the *input* fed into LuauForge's existing Lua pipeline
(cli.lua / the Prometheus steps), so that LuauForge's own EncryptStrings /
AntiTamper / ConstantArray / name-mangling passes still run on top of this
wrapper. That's the actual "combine IB3 + LuauForge" integration point:
IB3-style bytecode-level virtualization supplies *what* runs; LuauForge's
existing steps supply the *protection* around it.

Honesty notes (please keep these when editing this file):
  * Every opcode this module does NOT implement raises UnsupportedOpcode
    instead of silently skipping or guessing. A build that hits this is
    supposed to fail, loudly, in your CI/Render build logs - not ship.
  * GETGLOBAL / SETGLOBAL / GETIMPORT are implemented (global/service/
    builtin access - game:GetService, print, math.*, etc). Confidence is
    high-but-not-certain on GETIMPORT's exact bit layout specifically - see
    the long comment above dumpInstruction() in tools/ib3dump/dump.cpp for
    exactly what's verified-vs-assumed and how to check it.
  * Open (MULTRET) call-argument/return/setlist spans (e.g. `f(g())`,
    `print(...)`, `return ...`) are implemented via the `OPEN` span-tracking
    variable in the runtime template below, not via a stack-pointer model.
    This should be correct for bytecode shaped the way Luau's compiler
    actually emits it (open spans always consumed by the instruction
    immediately following the one that produced them) but has not been
    executed anywhere - validate it specifically, it's new.
  * FASTCALL / FASTCALL1 / FASTCALL2 / FASTCALL2K / FASTCALL3 are treated as
    NOP (including skipping their aux word where present). Luau's compiler
    always emits a correct, complete fallback instruction sequence right
    after a FASTCALL - FASTCALL is only ever an optional inlined fast path
    for a builtin call, never the only correct path. Treating it as NOP means
    we always take the (slower but always-correct) fallback path. This is a
    deliberate, documented scope decision, not an oversight.
"""

from __future__ import annotations

import json
import secrets
from dataclasses import dataclass, field


class UnsupportedOpcode(Exception):
    pass


# Opcodes implemented with real semantics below. Anything not in this set
# (and not in NOP_OPCODES) raises UnsupportedOpcode.
NOP_OPCODES = {
    "NOP", "BREAK", "COVERAGE",
    "FASTCALL", "FASTCALL1", "FASTCALL2", "FASTCALL2K", "FASTCALL3",
}

# Opcodes that consume a following raw aux word (mirrors the list in
# dump.cpp's dumpInstruction - kept in sync manually, see docs/REALVM note).
AUX_OPCODES = {
    "GETGLOBAL", "SETGLOBAL", "GETIMPORT", "GETTABLEKS", "SETTABLEKS",
    "NAMECALL", "JUMPIFEQ", "JUMPIFLE", "JUMPIFLT", "JUMPIFNOTEQ",
    "JUMPIFNOTLE", "JUMPIFNOTLT", "NEWTABLE", "SETLIST", "FORGLOOP",
    "LOADKX", "FASTCALL2", "FASTCALL2K", "JUMPXEQKNIL", "JUMPXEQKB",
    "JUMPXEQKN", "JUMPXEQKS",
}

# No longer refused - see the confidence note in tools/ib3dump/dump.cpp
# above dumpInstruction() for exactly what's verified-vs-assumed here.
REFUSED_OPCODES: set = set()


@dataclass
class Proto:
    numparams: int
    maxstacksize: int
    nups: int
    is_vararg: bool
    code: list
    k: list
    p: list
    index: int
    # Filled in by analyze(): set of register slots that are ever captured
    # by-reference by a child closure's CAPTURE instruction, i.e. must be
    # boxed. Determines how CLOSEUPVALS and NEWCLOSURE/CAPTURE are lowered.
    boxed_regs: set = field(default_factory=set)


def _flatten_aux(code: list) -> list:
    """Pairs each instruction with its aux word (or None) and returns a list
    of (insn, aux_raw_or_None), dropping the standalone aux entries."""
    out = []
    i = 0
    while i < len(code):
        insn = code[i]
        aux = None
        if insn["op"] in AUX_OPCODES and i + 1 < len(code) and code[i + 1]["op"] == -1:
            aux = code[i + 1]["raw"]
            i += 1
        out.append((insn, aux))
        i += 1
    return out


def analyze_captures(protos: list[Proto]):
    """CAPTURE instructions follow NEWCLOSURE and declare, per upvalue slot
    of the *child* closure, where it comes from in the *parent*: by value
    (register, copied once), by reference (register, must be a live box
    shared with the parent so later writes are visible), or from the
    parent's own upvalue list (pass-through). Fields per real Luau CAPTURE:
    A = capture type (0=VAL, 1=REF, 2=UPVAL), B = source register/upvalue
    index. This function marks every parent register ever captured by
    reference as boxed, so the interpreter always stores it as a 1-field
    table instead of a bare value."""
    for p in protos:
        flat = _flatten_aux(p.code)
        for idx, (insn, aux) in enumerate(flat):
            if insn["op"] == "NEWCLOSURE" or insn["op"] == "DUPCLOSURE":
                j = idx + 1
                while j < len(flat) and flat[j][0]["op"] == "CAPTURE":
                    cap = flat[j][0]
                    if cap["a"] == 1:  # REF
                        p.boxed_regs.add(cap["b"])
                    j += 1


def _xor_encode(data: bytes, key: bytes) -> bytes:
    return bytes(b ^ key[i % len(key)] for i, b in enumerate(data))


def _lua_byte_array_literal(data: bytes, key: bytes) -> str:
    enc = _xor_encode(data, key)
    return ",".join(str(b) for b in enc)


class CodeGen:
    def __init__(self, ir: dict):
        self.protos = [
            Proto(
                numparams=pr["numparams"],
                maxstacksize=pr["maxstacksize"],
                nups=pr["nups"],
                is_vararg=pr["is_vararg"],
                code=pr["code"],
                k=pr["k"],
                p=pr["p"],
                index=i,
            )
            for i, pr in enumerate(ir["protos"])
        ]
        self.main_proto = ir["mainProto"]
        analyze_captures(self.protos)
        self.key = secrets.token_bytes(32)

    def check_supported(self):
        for p in self.protos:
            for insn in p.code:
                op = insn["op"]
                if op == -1:
                    continue
                if op in REFUSED_OPCODES:
                    raise UnsupportedOpcode(
                        f"proto {p.index}: {op} must be resolved before this "
                        f"stage (ib3dump should have already refused this)"
                    )
                if op in NOP_OPCODES:
                    continue
                if op not in _HANDLERS:
                    raise UnsupportedOpcode(
                        f"proto {p.index}: opcode {op} has no RealOpVM handler yet. "
                        f"Add one in codegen.py (_HANDLERS) and in the Lua "
                        f"runtime template before enabling it - do not remove "
                        f"this check to silence the error."
                    )

    def emit_constant_table(self, p: Proto) -> str:
        parts = []
        for k in p.k:
            if k["t"] == "nil":
                parts.append("nil")
            elif k["t"] == "bool":
                parts.append("true" if k["v"] else "false")
            elif k["t"] == "num":
                parts.append(repr(float(k["v"])))
            elif k["t"] == "str":
                parts.append(_lua_quote(k["v"]))
            else:
                raise UnsupportedOpcode(f"unsupported constant kind {k['t']}")
        return "{" + ",".join(parts) + "}"

    def emit_proto_table(self) -> str:
        entries = []
        for p in self.protos:
            flat = _flatten_aux(p.code)
            insns = []
            for insn, aux in flat:
                op = insn["op"]
                entry = (
                    f'{{op="{op}",a={insn["a"]},b={insn["b"]},c={insn["c"]},'
                    f'd={insn["d"]},e={insn["e"]},aux={aux if aux is not None else "nil"}}}'
                )
                insns.append(entry)
            code_lit = "{" + ",".join(insns) + "}"
            k_lit = self.emit_constant_table(p)
            child_lit = "{" + ",".join(str(c + 1) for c in p.p) + "}"  # 1-based for Lua
            boxed_lit = "{" + ",".join(f"[{r}]=true" for r in sorted(p.boxed_regs)) + "}"
            entries.append(
                "{"
                f"numparams={p.numparams},maxstack={p.maxstacksize},"
                f"nups={p.nups},vararg={'true' if p.is_vararg else 'false'},"
                f"code={code_lit},k={k_lit},protos={child_lit},boxed={boxed_lit}"
                "}"
            )
        return "{" + ",".join(entries) + "}"

    def generate(self) -> str:
        self.check_supported()
        proto_table = self.emit_proto_table()
        return _RUNTIME_TEMPLATE.format(
            protos=proto_table,
            main=self.main_proto + 1,  # 1-based
        )


def _lua_quote(s: str) -> str:
    out = ['"']
    for ch in s:
        o = ord(ch)
        if ch == '"':
            out.append('\\"')
        elif ch == "\\":
            out.append("\\\\")
        elif ch == "\n":
            out.append("\\n")
        elif o < 0x20 or o > 0x7E:
            out.append("\\%d" % o)
        else:
            out.append(ch)
    out.append('"')
    return "".join(out)


# A handler is "implemented" just by being a key in this set; the actual
# semantics live in the Lua runtime template's dispatch table below, written
# by hand to mirror real Luau VM semantics (lvmexecute.cpp). Keeping this as
# a flat name list (rather than generating Lua from Python per-opcode) keeps
# the interpreter easy to read, diff, and hand-verify against a real Luau
# checkout.
_HANDLERS = {
    "LOADNIL", "LOADB", "LOADN", "LOADK", "LOADKX", "MOVE",
    "GETUPVAL", "SETUPVAL", "CLOSEUPVALS",
    "GETGLOBAL", "SETGLOBAL", "GETIMPORT",
    "GETTABLE", "SETTABLE", "GETTABLEKS", "SETTABLEKS", "GETTABLEN", "SETTABLEN",
    "NEWCLOSURE", "DUPCLOSURE", "CAPTURE",
    "NAMECALL", "CALL", "RETURN",
    "JUMP", "JUMPBACK", "JUMPIF", "JUMPIFNOT",
    "JUMPIFEQ", "JUMPIFLE", "JUMPIFLT", "JUMPIFNOTEQ", "JUMPIFNOTLE", "JUMPIFNOTLT",
    "JUMPXEQKNIL", "JUMPXEQKB", "JUMPXEQKN", "JUMPXEQKS",
    "ADD", "SUB", "MUL", "DIV", "MOD", "POW", "IDIV",
    "ADDK", "SUBK", "MULK", "DIVK", "MODK", "POWK", "IDIVK",
    "AND", "OR", "ANDK", "ORK",
    "CONCAT", "NOT", "MINUS", "LENGTH",
    "NEWTABLE", "DUPTABLE", "SETLIST",
    "FORNPREP", "FORNLOOP",
    "FORGPREP", "FORGPREP_INEXT", "FORGPREP_NEXT", "FORGLOOP",
    "GETVARARGS", "PREPVARARGS", "JUMPX",
}

# The Lua runtime itself: a from-scratch register VM implementing the above
# opcode set. See docs/REALVM_IB3_INTEGRATION.md for the verification plan -
# this has NOT been executed against a real Luau reference implementation in
# this environment (no `luau`/`lua` binary and no network were available
# while writing it) and must be run through tests/ with real tooling before
# it is trusted in production.
_RUNTIME_TEMPLATE = r"""
-- Generated by RealOpVM (ib3dump + codegen.py). Do not hand-edit; re-run the
-- generator instead. See docs/REALVM_IB3_INTEGRATION.md for scope/limits.
local PROTOS = {protos}
local MAIN = {main}

local function box(v) return {{v = v}} end

local function run(protoIdx, upvals, ...)
  local proto = PROTOS[protoIdx]
  local R = {{}}
  local varargs = {{}}
  local nparams = proto.numparams
  do
    local args = {{...}}
    for i = 1, nparams do
      R[i - 1] = args[i]
    end
    if proto.vararg then
      for i = nparams + 1, select("#", ...) do
        varargs[#varargs + 1] = args[i]
      end
    end
  end
  for reg in pairs(proto.boxed) do
    R[reg] = box(R[reg])
  end

  local function getR(i)
    local v = R[i]
    if proto.boxed[i] then return v.v end
    return v
  end
  local function setR(i, v)
    if proto.boxed[i] then
      if R[i] == nil then R[i] = box(v) else R[i].v = v end
    else
      R[i] = v
    end
  end

  local code = proto.code
  local k = proto.k
  local pc = 1
  -- Tracks the most recent "open" (MULTRET) result span: set by CALL/
  -- NAMECALL (when their result count is open, encoded count 0) and by
  -- GETVARARGS (when its count is open). Consumed by whichever instruction
  -- immediately needs an open argument/value span starting at that same
  -- base register: CALL/NAMECALL (open argument list), RETURN (open return
  -- list), SETLIST (open value list). This mirrors how Luau's own compiler
  -- only ever emits an "open count" operand immediately adjacent to the
  -- instruction that produced it - see docs/REALVM_IB3_INTEGRATION.md.
  local OPEN = nil -- {{base = <register>, vals = {{...}}, count = N}}

  while true do
    local insn = code[pc]
    if insn == nil then return end
    local op, a, b, c, d, e, aux = insn.op, insn.a, insn.b, insn.c, insn.d, insn.e, insn.aux
    pc = pc + 1

    if op == "LOADNIL" then
      setR(a, nil)
    elseif op == "LOADB" then
      setR(a, b ~= 0)
      if c ~= 0 then pc = pc + c end
    elseif op == "LOADN" then
      setR(a, d)
    elseif op == "LOADK" then
      setR(a, k[d + 1])
    elseif op == "LOADKX" then
      setR(a, k[aux + 1])
    elseif op == "MOVE" then
      setR(a, getR(b))
    elseif op == "GETUPVAL" then
      setR(a, upvals[b + 1].v)
    elseif op == "SETUPVAL" then
      upvals[b + 1].v = getR(a)
    elseif op == "GETGLOBAL" then
      setR(a, _G[k[aux + 1]])
    elseif op == "SETGLOBAL" then
      _G[k[aux + 1]] = getR(a)
    elseif op == "GETIMPORT" then
      -- Real Luau runtime (what this generated code ultimately runs under)
      -- provides bit32; this does NOT need to work under the plain lua5.1
      -- that only hosts the obfuscator pipeline itself - see the note above
      -- dumpInstruction() in tools/ib3dump/dump.cpp for the bit layout.
      local count = bit32.rshift(aux, 30)
      local id0 = bit32.band(bit32.rshift(aux, 20), 0x3FF)
      local id1 = bit32.band(bit32.rshift(aux, 10), 0x3FF)
      local id2 = bit32.band(aux, 0x3FF)
      local v = _G[k[id0 + 1]]
      if count > 1 then v = v[k[id1 + 1]] end
      if count > 2 then v = v[k[id2 + 1]] end
      setR(a, v)
    elseif op == "CLOSEUPVALS" then
      for reg in pairs(proto.boxed) do
        if reg >= a and R[reg] ~= nil then
          R[reg] = box(R[reg].v)
        end
      end
    elseif op == "GETTABLE" then
      setR(a, getR(b)[getR(c)])
    elseif op == "SETTABLE" then
      getR(b)[getR(c)] = getR(a)
    elseif op == "GETTABLEKS" then
      setR(a, getR(b)[k[aux + 1]])
    elseif op == "SETTABLEKS" then
      getR(b)[k[aux + 1]] = getR(a)
    elseif op == "GETTABLEN" then
      setR(a, getR(b)[c + 1])
    elseif op == "SETTABLEN" then
      getR(b)[c + 1] = getR(a)
    elseif op == "NEWCLOSURE" or op == "DUPCLOSURE" then
      local childIdx = d + 1
      local caps = {{}}
      local j = pc
      while code[j] and code[j].op == "CAPTURE" do
        local capInsn = code[j]
        if capInsn.a == 0 then
          caps[#caps + 1] = box(getR(capInsn.b))
        elseif capInsn.a == 1 then
          caps[#caps + 1] = R[capInsn.b]
        else
          caps[#caps + 1] = upvals[capInsn.b + 1]
        end
        j = j + 1
      end
      pc = j
      local capturedUpvals = caps
      setR(a, function(...)
        return run(childIdx, capturedUpvals, ...)
      end)
    elseif op == "CAPTURE" then
      -- consumed by the NEWCLOSURE/DUPCLOSURE handler above; should not be
      -- reached standalone.
    elseif op == "NAMECALL" or op == "CALL" then
      local fn, args, outBase, nresults
      if op == "NAMECALL" then
        local self_ = getR(b)
        fn = self_[k[aux + 1]]
        outBase = b
        args = {{self_}}
        if c == 0 then
          -- open argument span: everything the immediately preceding
          -- open-producing instruction left starting at register b+1.
          if OPEN and OPEN.base == b + 1 then
            for i = 1, OPEN.count do args[#args + 1] = OPEN.vals[i] end
          end
        else
          for i = 1, c - 1 do args[#args + 1] = getR(b + i) end
        end
        nresults = d - 1
      else
        fn = getR(a)
        outBase = a
        args = {{}}
        if b == 0 then
          if OPEN and OPEN.base == a + 1 then
            for i = 1, OPEN.count do args[i] = OPEN.vals[i] end
          end
        else
          for i = 1, b - 1 do args[i] = getR(a + i) end
        end
        nresults = c - 1
      end
      local results = {{fn(table.unpack(args))}}
      if nresults == -1 then
        for i2, v in ipairs(results) do setR(outBase + i2 - 1, v) end
        OPEN = {{base = outBase, vals = results, count = #results}}
      else
        for i2 = 1, nresults do setR(outBase + i2 - 1, results[i2]) end
        OPEN = nil
      end
    elseif op == "RETURN" then
      local nret = b - 1
      if nret == -1 then
        if OPEN and OPEN.base == a then
          return table.unpack(OPEN.vals, 1, OPEN.count)
        end
        return
      else
        local out = {{}}
        for i = 0, nret - 1 do out[i + 1] = getR(a + i) end
        return table.unpack(out)
      end
    elseif op == "JUMP" then
      pc = pc + d
    elseif op == "JUMPBACK" then
      pc = pc + d
    elseif op == "JUMPIF" then
      if getR(a) then pc = pc + d end
    elseif op == "JUMPIFNOT" then
      if not getR(a) then pc = pc + d end
    elseif op == "JUMPIFEQ" then
      if getR(a) == getR(aux) then pc = pc + d end
    elseif op == "JUMPIFLE" then
      if getR(a) <= getR(aux) then pc = pc + d end
    elseif op == "JUMPIFLT" then
      if getR(a) < getR(aux) then pc = pc + d end
    elseif op == "JUMPIFNOTEQ" then
      if getR(a) ~= getR(aux) then pc = pc + d end
    elseif op == "JUMPIFNOTLE" then
      if not (getR(a) <= getR(aux)) then pc = pc + d end
    elseif op == "JUMPIFNOTLT" then
      if not (getR(a) < getR(aux)) then pc = pc + d end
    elseif op == "JUMPXEQKNIL" then
      local isNil = getR(a) == nil
      if isNil == (c ~= 0) then pc = pc + d end
    elseif op == "JUMPXEQKB" then
      local v = getR(a)
      if (v == true or v == false) and (v == (b ~= 0)) == (c ~= 0) then pc = pc + d end
    elseif op == "JUMPXEQKN" then
      if (getR(a) == k[aux + 1]) == (c ~= 0) then pc = pc + d end
    elseif op == "JUMPXEQKS" then
      if (getR(a) == k[aux + 1]) == (c ~= 0) then pc = pc + d end
    elseif op == "ADD" then setR(a, getR(b) + getR(c))
    elseif op == "SUB" then setR(a, getR(b) - getR(c))
    elseif op == "MUL" then setR(a, getR(b) * getR(c))
    elseif op == "DIV" then setR(a, getR(b) / getR(c))
    elseif op == "MOD" then setR(a, getR(b) % getR(c))
    elseif op == "POW" then setR(a, getR(b) ^ getR(c))
    elseif op == "IDIV" then setR(a, getR(b) // getR(c))
    elseif op == "ADDK" then setR(a, getR(b) + k[c + 1])
    elseif op == "SUBK" then setR(a, getR(b) - k[c + 1])
    elseif op == "MULK" then setR(a, getR(b) * k[c + 1])
    elseif op == "DIVK" then setR(a, getR(b) / k[c + 1])
    elseif op == "MODK" then setR(a, getR(b) % k[c + 1])
    elseif op == "POWK" then setR(a, getR(b) ^ k[c + 1])
    elseif op == "IDIVK" then setR(a, getR(b) // k[c + 1])
    elseif op == "AND" then
      local bv = getR(b)
      setR(a, (bv ~= false and bv ~= nil) and getR(c) or bv)
    elseif op == "OR" then
      local bv = getR(b)
      setR(a, (bv ~= false and bv ~= nil) and bv or getR(c))
    elseif op == "ANDK" then
      local bv = getR(b)
      setR(a, (bv ~= false and bv ~= nil) and k[c + 1] or bv)
    elseif op == "ORK" then
      local bv = getR(b)
      setR(a, (bv ~= false and bv ~= nil) and bv or k[c + 1])
    elseif op == "CONCAT" then
      local s = getR(b)
      for i = b + 1, c do s = s .. getR(i) end
      setR(a, s)
    elseif op == "NOT" then setR(a, not getR(b))
    elseif op == "MINUS" then setR(a, -getR(b))
    elseif op == "LENGTH" then setR(a, #getR(b))
    elseif op == "NEWTABLE" then setR(a, {{}})
    elseif op == "DUPTABLE" then
      local src = k[d + 1]
      local t = {{}}
      for kk, vv in pairs(src) do t[kk] = vv end
      setR(a, t)
    elseif op == "SETLIST" then
      -- NOTE: the table-start index is `aux`, not `e` - an earlier revision
      -- of this file used `e` here, which was wrong (untested, so it never
      -- surfaced). Fixed now; this is exactly the kind of bug the
      -- validation checklist in docs/REALVM_IB3_INTEGRATION.md exists to
      -- catch for everything else in this file too.
      local t = getR(a)
      local n = c - 1
      if n == -1 then
        if OPEN and OPEN.base == b then
          for i = 1, OPEN.count do t[aux + i - 1] = OPEN.vals[i] end
        end
      else
        for i = 0, n - 1 do
          t[aux + i] = getR(b + i)
        end
      end
    elseif op == "FORNPREP" then
      local limit, step, idx = getR(a), getR(a + 1), getR(a + 2)
      if step == 0 then error("RealOpVM: 'for' step is zero") end
      local cont
      if step > 0 then cont = idx <= limit else cont = idx >= limit end
      if not cont then pc = pc + d end
    elseif op == "FORNLOOP" then
      local limit, step, idx = getR(a), getR(a + 1), getR(a + 2)
      idx = idx + step
      local cont
      if step > 0 then cont = idx <= limit else cont = idx >= limit end
      if cont then
        setR(a + 2, idx)
        setR(a + 3, idx)
        pc = pc + d
      end
    elseif op == "FORGPREP" or op == "FORGPREP_INEXT" or op == "FORGPREP_NEXT" then
      -- no special iterator-fastpath distinction made here; all generic-for
      -- loops go through FORGLOOP's plain call path below.
    elseif op == "FORGLOOP" then
      local iterFn, state, control = getR(a), getR(a + 1), getR(a + 2)
      local results = {{iterFn(state, control)}}
      if results[1] == nil then
        -- loop ends; fall through (no pc change: next instruction is after loop)
      else
        for i = 1, aux do
          setR(a + 2 + i, results[i])
        end
        setR(a + 2, results[1])
        pc = pc + d
      end
    elseif op == "GETVARARGS" then
      local n = b - 1
      if n == -1 then
        for i, v in ipairs(varargs) do setR(a + i - 1, v) end
        OPEN = {{base = a, vals = varargs, count = #varargs}}
      else
        for i = 0, n - 1 do setR(a + i, varargs[i + 1]) end
        OPEN = nil
      end
    elseif op == "PREPVARARGS" then
      -- varargs table already populated at frame setup; nothing to do.
    elseif op == "JUMPX" then
      pc = pc + e
    end
  end
end

return function(...)
  return run(MAIN, {{}}, ...)
end
"""
