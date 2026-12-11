#!/usr/bin/env python3
"""Exercise the Render-compatible REST routing and preset selection."""
import importlib.util
import json
from pathlib import Path
import threading
from urllib.request import Request, urlopen
from http.server import ThreadingHTTPServer

ROOT = Path(__file__).resolve().parents[1]
spec = importlib.util.spec_from_file_location("luauforge_api_server", ROOT / "api/server.py")
module = importlib.util.module_from_spec(spec)
spec.loader.exec_module(module)

captured = []

def fake_run(self, source, preset, lua_version, seed):
    captured.append((preset, lua_version, seed))
    if preset == "MaximumLuau":
        at = {"enabled": True, "profile": "roblox-path2d-integrity", "loaders": 4,
              "antiRobloxHook": True, "integritySeal": "conditional-on-jump-table-payload"}
    elif preset == "MaximumLuauRealtime":
        at = {"enabled": True, "profile": "anti-tamper-runtime-shield", "loaders": 2}
    else:
        at = {"enabled": False, "profile": "none", "loaders": 0}
    return {"ok": True, "success": True, "preset": preset, "antiTamper": at, "output": "-- smoke"}

module.H._run = fake_run
server = ThreadingHTTPServer(("127.0.0.1", 0), module.H)
thread = threading.Thread(target=server.serve_forever, daemon=True)
thread.start()
base = "http://127.0.0.1:%d" % server.server_address[1]

try:
    with urlopen(base + "/health", timeout=5) as response:
        health = json.loads(response.read().decode("utf-8"))
    assert health["ok"] is True
    assert health["presetDefault"] == "MAXIMUM_LUAU_VM"

    with urlopen(base + "/api/v1/capabilities", timeout=5) as response:
        caps = json.loads(response.read().decode("utf-8"))
    assert caps["defaultPreset"] == "MAXIMUM_LUAU_VM"
    assert "MAXIMUM_LUAU_VM" in caps["presets"]
    assert caps["antiTamper"]["MAXIMUM_LUAU_VM"]["profile"] == "roblox-path2d-integrity"
    assert caps["antiTamper"]["MAXIMUM_LUAU_VM"]["antiRobloxHook"] is True
    assert caps["antiTamper"]["MAXIMUM_LUAU_VM"]["deepPath2DCheck"] == "first-entry-and-every-4096-vm-dispatches"

    def post(payload):
        request = Request(
            base + "/api/v1/obfuscate",
            data=json.dumps(payload).encode("utf-8"),
            headers={"Content-Type": "application/json"},
            method="POST",
        )
        with urlopen(request, timeout=5) as response:
            return json.loads(response.read().decode("utf-8"))

    default = post({"source": "return 42", "target": "roblox"})
    assert default["preset"] == "MaximumLuau"
    assert default["antiTamper"]["enabled"] is True
    assert default["antiTamper"]["profile"] == "roblox-path2d-integrity"
    assert default["antiTamper"]["antiRobloxHook"] is True

    lua_version_default = post({"source": "return 42", "luaVersion": "Luau"})
    assert lua_version_default["preset"] == "MaximumLuau"
    assert lua_version_default["antiTamper"]["enabled"] is True

    explicit_no_at_with_version = post({"source": "return 42", "preset": "MAXIMUM_LUAU_VM_NO_AT", "luaVersion": "Luau"})
    assert explicit_no_at_with_version["preset"] == "MaximumLuauNoAT"
    assert explicit_no_at_with_version["antiTamper"]["enabled"] is False

    realtime = post({"source": "return 42", "target": "roblox", "preset": "MAXIMUM_LUAU_REALTIME"})
    assert realtime["preset"] == "MaximumLuauRealtime"
    assert realtime["antiTamper"]["enabled"] is True

    no_at = post({"source": "return 42", "target": "roblox", "preset": "MAXIMUM_LUAU_VM_NO_AT"})
    assert no_at["preset"] == "MaximumLuauNoAT"
    assert no_at["antiTamper"]["enabled"] is False

    assert [item[0] for item in captured] == [
        "MaximumLuau", "MaximumLuau", "MaximumLuauNoAT",
        "MaximumLuauRealtime", "MaximumLuauNoAT",
    ]
    print("REST routing smoke: PASS (Roblox Path2D AT + API hook profile)")
finally:
    server.shutdown()
    server.server_close()
    thread.join(timeout=5)
