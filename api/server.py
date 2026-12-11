#!/usr/bin/env python3
import json, os, subprocess, tempfile, threading, time, uuid
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer
from pathlib import Path
from shutil import which
from urllib.parse import urlparse
import sys

ROOT = Path(__file__).resolve().parents[1]
sys.path.insert(0, str(ROOT / "api"))

# --- RealOpVM (IB3-style bytecode-level VM) -------------------------------
# Experimental, opt-in only. See docs/REALVM_IB3_INTEGRATION.md for status,
# known gaps, and the validation checklist. This must stay strictly opt-in
# (explicit "engine":"realvm_experimental" AND "allowExperimental":true in
# the request body) until that checklist has actually been run - it is not
# a drop-in replacement for MaximumLuau/MaximumLuauNoAT yet and WILL reject
# any script touching a global, a service, or a builtin function, which is
# nearly all real Roblox scripts.
IB3DUMP_BIN = os.environ.get("IB3DUMP_BIN", str(ROOT / "tools/ib3dump/ib3dump"))
try:
    from ib3vm.codegen import CodeGen, UnsupportedOpcode
    _REALVM_IMPORT_ERROR = None
except Exception as _e:  # pragma: no cover - codegen.py has no deps, but be defensive
    CodeGen = None
    UnsupportedOpcode = Exception
    _REALVM_IMPORT_ERROR = str(_e)
MAX_BODY = int(os.getenv("LUAUFORGE_MAX_BODY", str(4 * 1024 * 1024)))
MAX_OUTPUT = int(os.getenv("LUAUFORGE_MAX_OUTPUT", str(32 * 1024 * 1024)))
JOB_TIMEOUT = int(os.getenv("LUAUFORGE_JOB_TIMEOUT", "300"))
# ib3dump only compiles+walks a Proto tree - it should never legitimately
# take anywhere near JOB_TIMEOUT. A short, separate budget means one odd
# input can't hold a worker-pool slot (JOBS semaphore) for 2x JOB_TIMEOUT
# (dump step + wrap step) the way a single shared timeout would.
REALVM_DUMP_TIMEOUT = min(JOB_TIMEOUT, int(os.getenv("LUAUFORGE_REALVM_DUMP_TIMEOUT", "20")))
REALVM_IR_MAX_BYTES = int(os.getenv("LUAUFORGE_REALVM_IR_MAX_BYTES", str(32 * 1024 * 1024)))
MAX_CONCURRENT = max(1, int(os.getenv("LUAUFORGE_MAX_CONCURRENT", "2")))
PORT = int(os.getenv("PORT", "10000"))
ALLOWED = [o.strip() for o in os.getenv("ALLOWED_ORIGINS", "*").split(",") if o.strip()]
JOBS = threading.BoundedSemaphore(MAX_CONCURRENT)


def dumps(o):
    return json.dumps(o, ensure_ascii=False, separators=(",", ":")).encode("utf-8")


class H(BaseHTTPRequestHandler):
    def log_message(self, fmt, *a):
        sys.stderr.write("[LuauForge] " + (fmt % a) + "\n")

    def _cors(self):
        origin = self.headers.get("Origin")
        if "*" in ALLOWED:
            return origin or "*"
        return origin if origin in ALLOWED else (ALLOWED[0] if ALLOWED else "*")

    def _send(self, status, payload):
        body = dumps(payload)
        self.send_response(status)
        self.send_header("Content-Type", "application/json; charset=utf-8")
        self.send_header("Content-Length", str(len(body)))
        self.send_header("Access-Control-Allow-Origin", self._cors())
        self.send_header("Vary", "Origin")
        self.send_header("X-Request-ID", getattr(self, "rid", ""))
        self.end_headers()
        self.wfile.write(body)

    def do_OPTIONS(self):
        self.send_response(204)
        self.send_header("Access-Control-Allow-Origin", self._cors())
        self.send_header("Access-Control-Allow-Methods", "GET, POST, OPTIONS")
        self.send_header("Access-Control-Allow-Headers", "Content-Type, X-Request-ID")
        self.end_headers()

    def do_GET(self):
        self.rid = self.headers.get("X-Request-ID") or uuid.uuid4().hex
        path = urlparse(self.path).path.rstrip("/") or "/"
        if path in {"/", "/health", "/api/health"}:
            return self._send(200, {"ok": True, "version": "1.5.3-roblox-at-hook-integrated", "engine": "LuauForge", "presetDefault": "MAXIMUM_LUAU_VM"})
        if path == "/ready":
            required = [
                ROOT / "src/prometheus.lua",
                ROOT / "src/prometheus/backend/vm_emit.lua",
                ROOT / "src/prometheus/backend/roblox_at.lua",
                ROOT / "src/prometheus/backend/encode.lua",
                ROOT / "src/prometheus/luau_preprocessor.lua",
                ROOT / "src/prometheus/steps/Vmify.lua",
                ROOT / "scripts/docker-smoke-test.lua",
                ROOT / "scripts/roblox-mock-flygui-smoke.lua",
                ROOT / "scripts/roblox-mock-flygui-no-at-smoke.lua",
                ROOT / "scripts/large-vm-fallback-smoke.lua",
                ROOT / "scripts/roblox-mock-flygui-realtime-smoke.lua",
                ROOT / "scripts/roblox-mock-api-trampoline.lua",
                ROOT / "tests/luau-regression-extensions.lua",
                ROOT / "api/obfuscate.lua",
            ]
            ok = all(item.is_file() for item in required) and bool(which("lua5.1"))
            return self._send(200 if ok else 503, {"ok": bool(ok), "ready": bool(ok), "engine": "LuauForge"})
        if path in {"/api/v1/version", "/api/version"}:
            return self._send(200, {"ok": True, "version": "1.5.3-roblox-at-hook-integrated", "engine": "LuauForge"})
        if path == "/api/v1/capabilities":
            return self._send(200, {
                "ok": True,
                "defaultPreset": "MAXIMUM_LUAU_VM",
                "presets": ["MAXIMUM_LUAU_VM", "MAXIMUM_LUAU_REALTIME", "MAXIMUM_LUAU_VM_NO_AT", "STRONGLUA51"],
                "luaVersions": ["LuaU", "Lua51"],
                "targets": ["roblox", "luau", "lua51"],
                "virtualization": "profile-dependent",
                "virtualizationDetail": {
                    "MAXIMUM_LUAU_VM_NO_AT": "Existing LuauForge AST basic-block VM with shuffled physical handler order, three dispatch-key layouts, two-stage affine record keys, and affine bank selection; no AT",
                    "MAXIMUM_LUAU_VM": "Existing LuauForge AST basic-block VM with three Lua integrity loaders, Roblox API-reference integrity checks, a randomized Path2D behavior profile, and VM payload-state poisoning on failed checks",
                    "MAXIMUM_LUAU_REALTIME": "native Luau execution with string/constant protection and runtime integrity checks; no VM dispatch overhead",
                },
                "luauLowering": ["type-aliases", "type-annotations", "type-casts", "generic-function-types",
                                 "generic-call-arguments", "generic-type-packs", "annotated-varargs", "type-functions",
                                 "optional-union-intersection-types", "backtick-interpolation", "compile-time-attributes", "floor-division",
                                 "continue", "if-expressions", "generalized-table-iteration"],
                "realOpVM": {
                    "status": "experimental-opt-in-only",
                    "engine": "realvm_experimental",
                    "requires": {"engine": "realvm_experimental", "allowExperimental": True},
                    "available": bool(which(IB3DUMP_BIN)) and CodeGen is not None,
                    "knownGaps": [
                        "GETGLOBAL/SETGLOBAL/GETIMPORT implemented but unverified (bit layout for GETIMPORT is high-confidence, not certain - see tools/ib3dump/dump.cpp)",
                        "open (MULTRET) call-argument/return/setlist spans implemented but unverified (new span-tracking logic, not yet executed anywhere)",
                        "no table/closure/vector constants (ib3dump aborts if encountered)",
                        "FASTCALL family treated as NOP (always takes the slower fallback path, never the inlined one)",
                        "not yet executed against a real Luau reference implementation anywhere - see docs/REALVM_IB3_INTEGRATION.md",
                    ],
                    "docs": "docs/REALVM_IB3_INTEGRATION.md",
                },
                "antiTamper": {
                    "MAXIMUM_LUAU_VM_NO_AT": {"profile": "none", "loaders": 0},
                    "MAXIMUM_LUAU_VM": {
                        "profile": "roblox-path2d-integrity",
                        "loaders": 4,
                        "bytecodeSeal": "conditional-on-jump-table-payload",
                        "antiRobloxHook": True,
                        "quickCheck": "first-entry-and-every-256-vm-dispatches",
                        "deepPath2DCheck": "first-entry-and-every-4096-vm-dispatches",
                        "failureAction": "poison-vm-payload-state-and-abort-dispatch",
                    },
                    "MAXIMUM_LUAU_REALTIME": {"profile": "AntiTamper+RuntimeShield", "loaders": 2},
                },
            })
        return self._send(404, {"ok": False, "error": {"code": "not_found", "message": "unknown"}})

    def do_POST(self):
        self.rid = self.headers.get("X-Request-ID") or uuid.uuid4().hex
        path = urlparse(self.path).path.rstrip("/")
        if path not in {"/api/v1/obfuscate", "/api/obfuscate"}:
            return self._send(404, {"ok": False, "error": {"code": "not_found", "message": "unknown"}})
        try:
            n = int(self.headers.get("Content-Length") or 0)
        except ValueError:
            return self._send(400, {"ok": False, "error": {"code": "invalid_length", "message": "invalid Content-Length"}})
        if n < 0:
            return self._send(400, {"ok": False, "error": {"code": "invalid_length", "message": "invalid Content-Length"}})
        if n > MAX_BODY:
            return self._send(413, {"ok": False, "error": {"code": "too_large", "message": "body too large"}})
        try:
            payload = json.loads((self.rfile.read(n) if n else b"{}").decode("utf-8") or "{}")
        except Exception:
            return self._send(400, {"ok": False, "error": {"code": "invalid_json", "message": "invalid JSON"}})
        if not isinstance(payload, dict):
            return self._send(400, {"ok": False, "error": {"code": "invalid_payload", "message": "JSON body must be an object"}})
        source = payload.get("source") or payload.get("code") or ""
        if not isinstance(source, str) or not source.strip():
            return self._send(400, {"ok": False, "error": {"code": "source_required", "message": "source is required"}})
        target_supplied = payload.get("target") is not None
        preset_supplied = payload.get("preset") is not None and str(payload.get("preset")).strip() != ""
        target = str(payload.get("target") or "luau").lower()
        if target in {"roblox", "luau", "luauu", "lua-u"}:
            requested_preset = str(payload.get("preset") or "").lower()
            if requested_preset in {"maximumluaunoat", "maximum_luau_vm_no_at", "maximum-luau-vm-no-at", "noat"}:
                preset = "MaximumLuauNoAT"
            elif requested_preset in {"maximumluau", "maximumluauvm", "maximum_luau_vm", "maximum-luau-vm", "vm"}:
                preset = "MaximumLuau"
            elif requested_preset in {"maximumluaurealtime", "maximum_luau_realtime", "maximum-luau-realtime", "realtime"}:
                preset = "MaximumLuauRealtime"
            else:
                preset = "MaximumLuau"
            lua_version = "LuaU"
            target_family = "luau"
        elif target in {"lua51", "lua5.1", "lua"}:
            preset, lua_version = "StrongLua51", "Lua51"
            target_family = "lua51"
        else:
            return self._send(400, {"ok": False, "error": {"code": "invalid_target", "message": "target must be roblox, luau, or lua51"}})
        requested_version = str(payload.get("luaVersion") or "").lower()
        requested_family = None
        if requested_version in {"lua51", "lua5.1"}:
            requested_family = "lua51"
        elif requested_version in {"luau", "roblox"}:
            requested_family = "luau"
        elif requested_version:
            return self._send(400, {"ok": False, "error": {"code": "invalid_lua_version", "message": "luaVersion must be LuaU, Roblox, or Lua51"}})
        if requested_family and target_supplied and requested_family != target_family:
            return self._send(400, {"ok": False, "error": {"code": "target_version_mismatch", "message": "target and luaVersion select different runtimes"}})
        if requested_family and not target_supplied:
            if requested_family == "lua51":
                preset, lua_version = "StrongLua51", "Lua51"
            else:
                if not preset_supplied:
                    preset = "MaximumLuau"
                lua_version = "LuaU"
        try:
            seed = int(payload.get("seed") or 0)
        except (TypeError, ValueError):
            return self._send(400, {"ok": False, "error": {"code": "invalid_seed", "message": "seed must be an integer"}})

        engine = str(payload.get("engine") or "").lower()
        if engine == "realvm_experimental":
            if payload.get("allowExperimental") is not True:
                return self._send(400, {"ok": False, "error": {
                    "code": "experimental_opt_in_required",
                    "message": "engine=realvm_experimental also requires \"allowExperimental\": true. "
                               "Read docs/REALVM_IB3_INTEGRATION.md first: this engine currently refuses "
                               "any script that touches a global, a Roblox service, or a builtin function.",
                }})
            if not JOBS.acquire(timeout=1):
                return self._send(429, {"ok": False, "error": {"code": "busy", "message": "busy"}})
            try:
                r = self._run_realvm(source, seed)
            finally:
                JOBS.release()
            return self._send(r.pop("status", 200), r)

        if not JOBS.acquire(timeout=1):
            return self._send(429, {"ok": False, "error": {"code": "busy", "message": "busy"}})
        try:
            r = self._run(source, preset, lua_version, seed)
        finally:
            JOBS.release()
        return self._send(r.pop("status", 200), r)

    def _run_realvm(self, source, seed):
        # Experimental bytecode-level (IB3-style) backend. See the big
        # warning comment near IB3DUMP_BIN above and
        # docs/REALVM_IB3_INTEGRATION.md. This NEVER silently falls back to
        # the AST VM on failure - a failure here is reported as a failure,
        # because silently switching engines would hide exactly the kind of
        # behavior change a caller needs to know about.
        if CodeGen is None:
            return {"ok": False, "status": 500, "error": {
                "code": "realvm_unavailable",
                "message": f"ib3vm.codegen failed to import: {_REALVM_IMPORT_ERROR}",
            }}
        if not which(IB3DUMP_BIN):
            return {"ok": False, "status": 501, "error": {
                "code": "realvm_not_built",
                "message": "tools/ib3dump/ib3dump was not built into this image. "
                           "See Dockerfile's RealOpVM stage and docs/REALVM_IB3_INTEGRATION.md.",
            }}
        with tempfile.TemporaryDirectory(prefix="lf-realvm-") as td:
            td = Path(td)
            src = td / "in.lua"
            src.write_text(source, encoding="utf-8")
            t0 = time.monotonic()
            try:
                p = subprocess.run([IB3DUMP_BIN, str(src), "=input"], cwd=str(ROOT),
                                   text=True, stdout=subprocess.PIPE, stderr=subprocess.PIPE,
                                   timeout=REALVM_DUMP_TIMEOUT)
            except subprocess.TimeoutExpired:
                # A real Luau compile+walk taking >20s almost certainly means
                # a pathological input (huge/deeply-recursive), not a slow
                # but valid one - fail instead of eating a worker slot.
                return {"ok": False, "status": 504, "error": {
                    "code": "timeout", "message": f"ib3dump exceeded {REALVM_DUMP_TIMEOUT}s"}}
            if p.returncode != 0:
                # Expected outcome for most real scripts today (exit 5 = hit
                # GETGLOBAL/SETGLOBAL/GETIMPORT, see dump.cpp). Not a server bug.
                return {"ok": False, "status": 422, "error": {
                    "code": "realvm_dump_failed",
                    "message": (p.stderr or p.stdout or "ib3dump failed")[-4000:],
                }}
            if len(p.stdout.encode("utf-8", "surrogatepass")) > REALVM_IR_MAX_BYTES:
                return {"ok": False, "status": 422, "error": {
                    "code": "realvm_ir_too_large",
                    "message": f"decoded bytecode IR exceeded {REALVM_IR_MAX_BYTES} bytes"}}
            try:
                ir = json.loads(p.stdout)
                lua_src = CodeGen(ir).generate()
            except UnsupportedOpcode as e:
                return {"ok": False, "status": 422, "error": {"code": "realvm_unsupported_opcode", "message": str(e)}}
            except Exception as e:
                return {"ok": False, "status": 422, "error": {"code": "realvm_codegen_failed", "message": str(e)}}

            # Layer LuauForge's existing string-encryption/name-mangling
            # protection on top of the generated VM wrapper, via the normal
            # Lua pipeline, same as any other request.
            wrapped_src = td / "wrapped.lua"
            wrapped_out = td / "wrapped.out.lua"
            wrapped_src.write_text(lua_src, encoding="utf-8")
            env = os.environ.copy()
            env["LUA_PATH"] = "/app/src/?.lua;/app/src/?/init.lua;;"
            cmd = ["lua5.1", str(ROOT / "api/obfuscate.lua"), str(wrapped_src), str(wrapped_out),
                   "MaximumLuauNoAT", "LuaU", "0", str(seed)]
            remaining = max(5, JOB_TIMEOUT - (time.monotonic() - t0))
            try:
                p2 = subprocess.run(cmd, cwd=str(ROOT), env=env, text=True,
                                    stdout=subprocess.PIPE, stderr=subprocess.PIPE, timeout=remaining)
            except subprocess.TimeoutExpired:
                return {"ok": False, "status": 504, "error": {"code": "timeout", "message": "timeout"}}
            if p2.returncode != 0 or not wrapped_out.exists():
                return {"ok": False, "status": 422, "error": {
                    "code": "realvm_wrap_failed",
                    "message": (p2.stderr or p2.stdout or "fail")[-4000:],
                }}
            output = wrapped_out.read_text(encoding="utf-8")
            return {
                "ok": True, "success": True, "requestId": self.rid,
                "engine": "RealOpVM-experimental+LuauForge",
                "experimental": True,
                "validated": False,
                "warning": "RealOpVM has not completed the validation checklist in "
                           "docs/REALVM_IB3_INTEGRATION.md. Do not use for anything "
                           "you depend on yet.",
                "target": "roblox", "runtime": "Roblox Luau",
                "output": output, "inputSize": len(source.encode()), "outputSize": len(output.encode()),
                "virtualization": "real-bytecode-opcode-vm",
            }

    def _run(self, source, preset, lua_version, seed):
        with tempfile.TemporaryDirectory(prefix="lf-") as td:
            td = Path(td)
            src, out = td / "in.lua", td / "out.lua"
            src.write_text(source, encoding="utf-8")
            env = os.environ.copy()
            env["LUA_PATH"] = "/app/src/?.lua;/app/src/?/init.lua;;"
            env["LUAUFORGE_WATERMARK"] = env.get("LUAUFORGE_WATERMARK") or "LuauForge"
            cmd = ["lua5.1", str(ROOT / "api/obfuscate.lua"), str(src), str(out), preset, lua_version, "0", str(seed)]
            try:
                p = subprocess.run(cmd, cwd=str(ROOT), env=env, text=True, stdout=subprocess.PIPE, stderr=subprocess.PIPE, timeout=JOB_TIMEOUT)
            except subprocess.TimeoutExpired:
                return {"ok": False, "status": 504, "error": {"code": "timeout", "message": "timeout"}}
            if p.returncode != 0 or not out.exists():
                return {"ok": False, "status": 422, "error": {"code": "compile_failed", "message": (p.stderr or p.stdout or "fail")[-4000:]}}
            output = out.read_text(encoding="utf-8")
            if len(output.encode()) > MAX_OUTPUT:
                return {"ok": False, "status": 422, "error": {"code": "output_too_large", "message": "output too large"}}
            is_luau = preset in {"MaximumLuau", "MaximumLuauNoAT", "MaximumLuauRealtime"}
            is_vm = preset in {"MaximumLuau", "MaximumLuauNoAT"}
            no_at = preset == "MaximumLuauNoAT"
            if not is_luau:
                at_info = None
            elif no_at:
                at_info = {"enabled": False, "profile": "none", "loaders": 0}
            elif is_vm:
                at_info = {
                    "enabled": True,
                    "profile": "roblox-path2d-integrity",
                    "loaders": 4,
                    "position": "vm-bootstrap-and-dispatch-loop",
                    "quickCheck": "first-entry-and-every-256-vm-dispatches",
                    "deepPath2DCheck": "first-entry-and-every-4096-vm-dispatches",
                    "antiRobloxHook": True,
                    "integritySeal": "conditional-on-jump-table-payload",
                    "failureAction": "poison-vm-payload-state-and-abort-dispatch",
                }
            else:
                at_info = {
                    "enabled": True,
                    "profile": "legacy-anti-tamper-runtime-shield",
                    "loaders": 2,
                    "position": "script-bootstrap",
                    "repeatCheck": False,
                }
            return {"ok": True, "success": True, "requestId": self.rid, "preset": preset,
                    "target": "roblox" if is_luau else "lua51",
                    "runtime": "Roblox Luau" if is_luau else "Lua 5.1",
                    "antiTamper": at_info,
                    "output": output, "inputSize": len(source.encode()), "outputSize": len(output.encode()),
                    "engine": "LuauForge", "virtualization": "ast-basic-block-vm" if is_vm else "native-luau-performance-profile"}


if __name__ == "__main__":
    import signal

    httpd = ThreadingHTTPServer(("0.0.0.0", PORT), H)
    print("[LuauForge] 0.0.0.0:%s" % PORT, flush=True)

    # Render sends SIGTERM on every redeploy/restart/scale-down. Without this,
    # Python's default SIGTERM handling kills the process immediately,
    # cutting off in-flight requests mid-response (looks like a server bug
    # to the caller: a connection reset instead of a real HTTP error).
    # httpd.shutdown() must be called from a thread other than the one
    # running serve_forever(), hence the background thread here.
    def _graceful_shutdown(signum, _frame):
        print(f"[LuauForge] received signal {signum}, shutting down gracefully", flush=True)
        threading.Thread(target=httpd.shutdown, daemon=True).start()

    signal.signal(signal.SIGTERM, _graceful_shutdown)
    signal.signal(signal.SIGINT, _graceful_shutdown)

    httpd.serve_forever()
    httpd.server_close()
    print("[LuauForge] stopped", flush=True)
