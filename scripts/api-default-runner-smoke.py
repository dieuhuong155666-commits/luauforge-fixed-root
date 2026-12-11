#!/usr/bin/env python3
"""Run the standalone API obfuscator with no preset and verify AT output."""
import os
from pathlib import Path
import subprocess
import tempfile
from shutil import which

ROOT = Path(__file__).resolve().parents[1]
LUA = which("lua5.1")
if not LUA:
    raise SystemExit("lua5.1 is required for the API default runner smoke test")

env = os.environ.copy()
env["LUA_PATH"] = str(ROOT / "src/?.lua") + ";" + str(ROOT / "src/?/init.lua") + ";;"
env["LUAUFORGE_WATERMARK"] = env.get("LUAUFORGE_WATERMARK") or "LuauForge"

with tempfile.TemporaryDirectory(prefix="luauforge-api-default-") as temp_dir:
    temp = Path(temp_dir)
    source = temp / "input.lua"
    output = temp / "output.lua"
    source.write_text("local answer = 40 + 2\n_G.__luauforge_api_smoke = answer\nreturn answer\n", encoding="utf-8")

    result = subprocess.run(
        [LUA, str(ROOT / "api/obfuscate.lua"), str(source), str(output)],
        cwd=str(ROOT), env=env, text=True, capture_output=True, timeout=180,
    )
    if result.returncode != 0 or not output.is_file():
        raise SystemExit((result.stderr or result.stdout or "API runner failed")[-4000:])

    generated = output.read_text(encoding="utf-8")
    assert generated.startswith("-- LuauForge protected output"), "missing LuauForge banner"
    assert "lf-integrity-probe" in generated, "default runner did not inject VM Anti-Tamper"
    assert "Path2DControlPoint" in generated, "default runner did not inject the Roblox Path2D AT profile"
    assert "__LF_AT_POISON_" in generated, "default runner did not inject VM payload poisoning"
    assert len(generated.encode("utf-8")) > 256, "generated output unexpectedly short"

    # Lua 5.1 does not guarantee a global `arg` table for chunks passed with
    # `-e`. Pass the path through the environment instead of indexing arg[1].
    syntax_env = env.copy()
    syntax_env["LUAUFORGE_SMOKE_OUTPUT"] = str(output)
    syntax = subprocess.run(
        [LUA, "-e", "local p=os.getenv('LUAUFORGE_SMOKE_OUTPUT'); assert(p); local f,e=loadfile(p); assert(f,e)"],
        cwd=str(ROOT), env=syntax_env, text=True, capture_output=True, timeout=30,
    )
    if syntax.returncode != 0:
        raise SystemExit((syntax.stderr or syntax.stdout or "generated output failed Lua 5.1 syntax load")[-4000:])

    print("API default runner smoke: PASS (MaximumLuau + Roblox Path2D AT/hook guards + output syntax)")
