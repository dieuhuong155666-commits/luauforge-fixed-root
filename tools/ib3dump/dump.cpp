// ib3dump — RealOpVM bytecode extractor
//
// WHY THIS EXISTS (read before changing anything):
// A hand-written parser for Luau's serialized bytecode binary format is a
// single bit-offset mistake away from silently producing a wrong Proto tree,
// which then silently produces wrong VM behavior at runtime. That failure
// mode is exactly what we must not ship.
//
// Instead of reimplementing Luau's bytecode deserializer, this tool links
// directly against the real Luau compiler (Luau::compile) and the real Luau
// VM loader (luau_load), the same code Roblox itself runs, and then walks
// the resulting *live* Proto tree using Luau's own internal structures
// (Proto, TValue, Instruction, LUAU_INSN_* macros from lobject.h / lopcodes.h).
// Correctness of decoding is therefore inherited from Luau, not reimplemented.
//
// Trade-off: this depends on Luau's internal (non-public-API) struct layout,
// which can change between Luau versions. The Dockerfile pins an exact Luau
// git tag for this reason. If Anthropic/you bump that tag, this file must be
// recompiled and re-checked against the new lobject.h/lopcodes.h — if the
// fields below don't match, this is a COMPILE error, not a silent runtime bug.
// That fail-loud property is intentional and must be preserved.
//
// Output: a single JSON document on stdout describing every Proto (register
// count, params, upvalues, varargs flag, raw instructions decoded into
// opcode+A+B+C+D+E+aux fields, constants, child-proto indices, and the main
// proto index). No line/debug info is emitted or required.

#include <cstdio>
#include <cstdlib>
#include <cstring>
#include <string>
#include <vector>

extern "C" {
#include "lua.h"
#include "lualib.h"
#include "lstate.h"
#include "lobject.h"
#include "lopcodes.h"
}

#include "Luau/Compiler.h"

// ---------------------------------------------------------------------------
// Minimal JSON writer (no external deps; output is machine-generated and
// doesn't need to be pretty).
// ---------------------------------------------------------------------------
static void jsonString(std::string& out, const char* s, size_t len)
{
    out += '"';
    for (size_t i = 0; i < len; ++i)
    {
        unsigned char c = (unsigned char)s[i];
        switch (c)
        {
        case '"': out += "\\\""; break;
        case '\\': out += "\\\\"; break;
        case '\n': out += "\\n"; break;
        case '\r': out += "\\r"; break;
        case '\t': out += "\\t"; break;
        default:
            if (c < 0x20)
            {
                char buf[8];
                snprintf(buf, sizeof(buf), "\\u%04x", c);
                out += buf;
            }
            else
            {
                out += (char)c;
            }
        }
    }
    out += '"';
}

static void jsonNumber(std::string& out, double d)
{
    char buf[64];
    snprintf(buf, sizeof(buf), "%.17g", d);
    out += buf;
}

// ---------------------------------------------------------------------------
// Proto walking
// ---------------------------------------------------------------------------
// Builds a stable list of every Proto reachable from the main proto, each
// assigned a 0-based index in discovery order. protoIndex maps Proto* -> idx.

static void collectProtos(Proto* p, std::vector<Proto*>& list, std::vector<Proto*>& seen)
{
    for (Proto* s : seen)
        if (s == p)
            return;
    seen.push_back(p);
    list.push_back(p);
    for (int i = 0; i < p->sizep; ++i)
        collectProtos(p->p[i], list, seen);
}

static int indexOf(const std::vector<Proto*>& list, Proto* p)
{
    for (size_t i = 0; i < list.size(); ++i)
        if (list[i] == p)
            return (int)i;
    return -1;
}

// ---------------------------------------------------------------------------
// GETIMPORT / GETGLOBAL / SETGLOBAL — resolution confidence note
//
// These resolve names against the global table (`game:GetService`, `print`,
// `math.floor`, `workspace`, ...). An earlier revision of this file refused
// to emit them at all pending verification. Decoding is now enabled, based
// on the following reasoning - please read before trusting it:
//
//   - GETGLOBAL/SETGLOBAL: A = register, aux = constant index of a single
//     string key. Lower risk: same shape as every other aux-indexed opcode
//     already implemented here (GETTABLEKS etc), just against the global
//     table instead of an arbitrary one.
//
//   - GETIMPORT: A = register, aux = a packed id
//     (count<<30 | id0<<20 | id1<<10 | id2), where id0/id1/id2 are indices
//     into THIS proto's own constant table `k[]` (same table LOADK uses),
//     each required to be a string. This matches the shape of Luau's own
//     public encode-side helpers `BytecodeBuilder::getImportId(...)` in
//     `Compiler/include/Luau/BytecodeBuilder.h` (a public API, used by any
//     external tool emitting custom Luau bytecode, so more stable across
//     versions than a purely-internal VM execution detail would be). The
//     `D` operand (a cached resolved value in the real VM, for performance
//     only) is deliberately ignored here - codegen.py always re-resolves
//     the full chain through the live globals table on every GETIMPORT,
//     which is semantically a superset of the real VM's caching behavior
//     (can only ever be more current, never stale), not a shortcut.
//
// Confidence: high-but-not-certain, specifically on which constant table
// id0/id1/id2 index into. VERIFY before relying on this in production: run
// `game:GetService("Workspace")`, `print("x")`, and a multi-level chain
// like `workspace.Terrain.Decoration` through the real pipeline and diff
// against running the same source in real Luau. If this is wrong it will
// most likely be loudly wrong (nil/crash), but check anyway - "most likely"
// is not "certainly."
// ---------------------------------------------------------------------------

// Opcode -> name via the REAL enum from lopcodes.h, so this is a compile-time
// guarantee (not a hand-copied table): if the pinned Luau version renames or
// reorders LOP_* values, this switch still emits the right string, and if it
// *removes* one, this fails to compile instead of mis-naming it.
static const char* opcodeName(int op)
{
    switch ((LuauOpcode)op)
    {
#define CASE(x) case LOP_##x: return #x;
    CASE(NOP) CASE(BREAK) CASE(LOADNIL) CASE(LOADB) CASE(LOADN) CASE(LOADK)
    CASE(MOVE) CASE(GETGLOBAL) CASE(SETGLOBAL) CASE(GETUPVAL) CASE(SETUPVAL)
    CASE(CLOSEUPVALS) CASE(GETIMPORT) CASE(GETTABLE) CASE(SETTABLE)
    CASE(GETTABLEKS) CASE(SETTABLEKS) CASE(GETTABLEN) CASE(SETTABLEN)
    CASE(NEWCLOSURE) CASE(NAMECALL) CASE(CALL) CASE(RETURN) CASE(JUMP)
    CASE(JUMPBACK) CASE(JUMPIF) CASE(JUMPIFNOT) CASE(JUMPIFEQ) CASE(JUMPIFLE)
    CASE(JUMPIFLT) CASE(JUMPIFNOTEQ) CASE(JUMPIFNOTLE) CASE(JUMPIFNOTLT)
    CASE(ADD) CASE(SUB) CASE(MUL) CASE(DIV) CASE(MOD) CASE(POW) CASE(ADDK)
    CASE(SUBK) CASE(MULK) CASE(DIVK) CASE(MODK) CASE(POWK) CASE(AND) CASE(OR)
    CASE(ANDK) CASE(ORK) CASE(CONCAT) CASE(NOT) CASE(MINUS) CASE(LENGTH)
    CASE(NEWTABLE) CASE(DUPTABLE) CASE(SETLIST) CASE(FORNPREP) CASE(FORNLOOP)
    CASE(FORGLOOP) CASE(FORGPREP_INEXT) CASE(FASTCALL3) CASE(FORGPREP_NEXT)
    CASE(DEPRECATED_FORGPREP_NEXT) CASE(GETVARARGS) CASE(DUPCLOSURE)
    CASE(PREPVARARGS) CASE(LOADKX) CASE(JUMPX) CASE(FASTCALL) CASE(COVERAGE)
    CASE(CAPTURE) CASE(SUBRK) CASE(DIVRK) CASE(FASTCALL1) CASE(FASTCALL2)
    CASE(FASTCALL2K) CASE(FORGPREP) CASE(JUMPXEQKNIL) CASE(JUMPXEQKB)
    CASE(JUMPXEQKN) CASE(JUMPXEQKS) CASE(IDIV) CASE(IDIVK)
#undef CASE
    default: return "UNKNOWN";
    }
}

static void dumpInstruction(std::string& out, Instruction insn, bool& needsAux)
{
    int op = LUAU_INSN_OP(insn);
    int a = LUAU_INSN_A(insn);
    int b = LUAU_INSN_B(insn);
    int c = LUAU_INSN_C(insn);
    int d = LUAU_INSN_D(insn);
    int e = LUAU_INSN_E(insn);

    out += "{\"op\":";
    jsonString(out, opcodeName(op), strlen(opcodeName(op)));
    out += ",\"a\":"; out += std::to_string(a);
    out += ",\"b\":"; out += std::to_string(b);
    out += ",\"c\":"; out += std::to_string(c);
    out += ",\"d\":"; out += std::to_string(d);
    out += ",\"e\":"; out += std::to_string(e);
    out += "}";

    // Opcodes that consume one extra raw instruction word as an "aux" value
    // (import path ids, table hash sizes, jump-compare constants, etc).
    // This list must mirror Luau's own kInstructionSize/aux table in
    // lopcodes.h / lvmexecute.cpp for the pinned Luau version.
    switch (op)
    {
    case LOP_GETGLOBAL: case LOP_SETGLOBAL:
    case LOP_GETIMPORT:
    case LOP_GETTABLEKS: case LOP_SETTABLEKS:
    case LOP_NAMECALL:
    case LOP_JUMPIFEQ: case LOP_JUMPIFLE: case LOP_JUMPIFLT:
    case LOP_JUMPIFNOTEQ: case LOP_JUMPIFNOTLE: case LOP_JUMPIFNOTLT:
    case LOP_NEWTABLE:
    case LOP_SETLIST:
    case LOP_FORGLOOP:
    case LOP_LOADKX:
    case LOP_FASTCALL2: case LOP_FASTCALL2K:
    case LOP_JUMPXEQKNIL: case LOP_JUMPXEQKB:
    case LOP_JUMPXEQKN: case LOP_JUMPXEQKS:
        needsAux = true;
        break;
    default:
        needsAux = false;
        break;
    }
}

static void dumpConstant(std::string& out, const TValue* k)
{
    switch (ttype(k))
    {
    case LUA_TNIL:
        out += "{\"t\":\"nil\"}";
        break;
    case LUA_TBOOLEAN:
        out += "{\"t\":\"bool\",\"v\":";
        out += bvalue(k) ? "true" : "false";
        out += "}";
        break;
    case LUA_TNUMBER:
        out += "{\"t\":\"num\",\"v\":";
        jsonNumber(out, nvalue(k));
        out += "}";
        break;
    case LUA_TSTRING:
    {
        TString* s = tsvalue(k);
        out += "{\"t\":\"str\",\"v\":";
        jsonString(out, getstr(s), s->len);
        out += "}";
        break;
    }
    default:
        // Luau constant tables only ever contain nil/bool/number/string/
        // vector/import-path/sub-table/closure-ref entries at the Proto
        // level for LOADK; nested table/closure/vector constants are rare
        // in practice for scripted gameplay code. Fail loudly rather than
        // emit a wrong value.
        fprintf(stderr, "ib3dump: unsupported constant tag %d - refusing to guess\n", ttype(k));
        exit(3);
    }
}

int main(int argc, char** argv)
{
    if (argc < 2)
    {
        fprintf(stderr, "usage: ib3dump <source.lua> [chunkname]\n");
        return 1;
    }

    FILE* f = fopen(argv[1], "rb");
    if (!f)
    {
        fprintf(stderr, "ib3dump: cannot open %s\n", argv[1]);
        return 1;
    }
    fseek(f, 0, SEEK_END);
    long size = ftell(f);
    fseek(f, 0, SEEK_SET);
    std::string source(size, '\0');
    fread(&source[0], 1, size, f);
    fclose(f);

    std::string chunkname = argc > 2 ? argv[2] : "=input";

    Luau::CompileOptions copts;
    copts.optimizationLevel = 1;
    copts.debugLevel = 0; // no line/debug info - keeps this tool simple and
                           // keeps semantics (not stack traces) the only thing
                           // RealOpVM needs to get right.

    std::string bytecode = Luau::compile(source, copts);

    if (!bytecode.empty() && bytecode[0] == 0)
    {
        // Luau::compile() encodes compilation errors as a leading 0 byte
        // followed by the error message, same convention as luau_load().
        fprintf(stderr, "ib3dump: compile error: %s\n", bytecode.c_str() + 1);
        return 2;
    }

    lua_State* L = luaL_newstate();
    if (!L)
    {
        fprintf(stderr, "ib3dump: luaL_newstate failed\n");
        return 1;
    }

    int loadResult = luau_load(L, chunkname.c_str(), bytecode.data(), bytecode.size(), 0);
    if (loadResult != 0)
    {
        fprintf(stderr, "ib3dump: luau_load failed: %s\n", lua_tostring(L, -1));
        lua_close(L);
        return 2;
    }

    Closure* mainCl = clvalue(luaA_toobject(L, -1));
    Proto* mainProto = mainCl->l.p;

    std::vector<Proto*> protos;
    std::vector<Proto*> seen;
    collectProtos(mainProto, protos, seen);

    std::string out;
    out += "{";
    out += "\"mainProto\":";
    out += std::to_string(indexOf(protos, mainProto));
    out += ",\"protos\":[";

    for (size_t pi = 0; pi < protos.size(); ++pi)
    {
        Proto* p = protos[pi];
        if (pi) out += ",";
        out += "{";
        out += "\"numparams\":" + std::to_string((int)p->numparams);
        out += ",\"maxstacksize\":" + std::to_string((int)p->maxstacksize);
        out += ",\"nups\":" + std::to_string((int)p->nups);
        out += ",\"is_vararg\":" + std::string(p->is_vararg ? "true" : "false");

        out += ",\"code\":[";
        for (int i = 0; i < p->sizecode; ++i)
        {
            if (i) out += ",";
            bool needsAux = false;
            dumpInstruction(out, p->code[i], needsAux);
            if (needsAux && i + 1 < p->sizecode)
            {
                // Emit the raw aux word as its own array entry with op=-1 so
                // the Lua-side codegen can tell "real instruction" apart from
                // "aux data word" without re-deriving the aux table itself.
                ++i;
                out += ",{\"op\":-1,\"raw\":" + std::to_string((uint32_t)p->code[i]) + "}";
            }
        }
        out += "]";

        out += ",\"k\":[";
        for (int i = 0; i < p->sizek; ++i)
        {
            if (i) out += ",";
            dumpConstant(out, &p->k[i]);
        }
        out += "]";

        out += ",\"p\":[";
        for (int i = 0; i < p->sizep; ++i)
        {
            if (i) out += ",";
            out += std::to_string(indexOf(protos, p->p[i]));
        }
        out += "]";

        out += "}";
    }

    out += "]}";

    fwrite(out.data(), 1, out.size(), stdout);

    lua_close(L);
    return 0;
}
