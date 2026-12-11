#!/usr/bin/env python3
"""Static integrity checks for the LuauForge Render/API project."""
from __future__ import annotations

import ast
import json
import re
import subprocess
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]

REQUIRED_FILES = (
    "Dockerfile",
    "render.yaml",
    ".dockerignore",
    "README.md",
    "api/server.py",
    "api/obfuscate.lua",
    "src/config.lua",
    "src/prometheus.lua",
    "src/prometheus/luau_preprocessor.lua",
    "src/prometheus/backend/encode.lua",
    "src/prometheus/backend/vm_emit.lua",
    "src/prometheus/backend/roblox_at.lua",
    "src/prometheus/steps/AntiTamper.lua",
    "src/prometheus/steps/Vmify.lua",
    "scripts/api-default-runner-smoke.py",
    "scripts/api-routing-smoke.py",
    "scripts/run-luau-project-regressions.lua",
    "scripts/roblox-mock-luau-semantics.lua",
    "scripts/verify-v153-at-default.py",
    "scripts/verify-roblox-at-hook.py",
    "scripts/run-flygui-host-compat.lua",
    "scripts/docker-smoke-test.lua",
    "scripts/roblox-mock-flygui-smoke.lua",
    "scripts/roblox-at-runtime-mock.lua",
    "tests/luau-regression-extensions.lua",
    "tests/string-decoder-roundtrip.lua",
    "tests/lua51-random-range.lua",
    "tests/number-literal-roundtrip.lua",
)

missing = [name for name in REQUIRED_FILES if not (ROOT / name).is_file()]
if missing:
    raise SystemExit("missing required project files: " + ", ".join(missing))

empty = [
    path.relative_to(ROOT).as_posix()
    for path in ROOT.rglob("*")
    if path.is_file() and path.stat().st_size == 0
    and not any(part in {".git", "node_modules", "__pycache__"} for part in path.parts)
]
if empty:
    raise SystemExit("unexpected empty project files: " + ", ".join(empty))

# Parse every checked-in Python source without importing application modules.
python_files = sorted(
    path for folder in (ROOT / "api", ROOT / "scripts")
    for path in folder.rglob("*.py")
)
for path in python_files:
    ast.parse(path.read_text(encoding="utf-8"), filename=str(path))

# Validate JSON manifests and documentation metadata.
for name in ("package.json", "package-lock.json", "doc/book.json"):
    with (ROOT / name).open(encoding="utf-8") as handle:
        json.load(handle)

# Parse the checked-in shell entry points with their declared interpreters.
for name, shell in (("install.sh", "sh"), ("prometheus-lua", "sh"), ("scripts/run-tests.sh", "bash")):
    result = subprocess.run(
        [shell, "-n", str(ROOT / name)],
        text=True,
        stdout=subprocess.PIPE,
        stderr=subprocess.PIPE,
    )
    if result.returncode:
        raise SystemExit(f"{shell} syntax error in {name}: {result.stderr.strip()}")

# Dockerfile file guards must point to files that exist in the build context.
dockerfile = (ROOT / "Dockerfile").read_text(encoding="utf-8")
for absolute in re.findall(r"test -f /app/([^\s\\]+)", dockerfile):
    if not (ROOT / absolute).is_file():
        raise SystemExit(f"Dockerfile references missing build input: {absolute}")
if 'CMD ["python3","/app/api/server.py"]' not in dockerfile:
    raise SystemExit("Dockerfile does not start the REST API server")

# Render must build from the repository root and probe the API health endpoint.
render = (ROOT / "render.yaml").read_text(encoding="utf-8")
for expected in ("runtime: docker", "dockerfilePath: ./Dockerfile", "dockerContext: .", "healthCheckPath: /health"):
    if expected not in render:
        raise SystemExit(f"render.yaml is missing required setting: {expected}")

# Ensure the documentation workflow builds the present Honkit docs, not a
# frontend directory that is not part of this backend/API distribution.
package = json.loads((ROOT / "package.json").read_text(encoding="utf-8"))
if set(package.get("scripts", {})) != {"docs:build"}:
    raise SystemExit("package.json scripts contain stale or unsupported workspace commands")
if not (ROOT / "doc/book.json").is_file() or not (ROOT / "scripts/build-docs.mjs").is_file():
    raise SystemExit("documentation build inputs are incomplete")
pages = (ROOT / ".github/workflows/pages.yml").read_text(encoding="utf-8")
if "pnpm run docs:build" not in pages or "path: site" not in pages:
    raise SystemExit("Pages workflow must publish the generated site directory")

# Catch regressions in the Lua 5.1 -e smoke-test invocation.
smoke = (ROOT / "scripts/api-default-runner-smoke.py").read_text(encoding="utf-8")
if "LUAUFORGE_SMOKE_OUTPUT" not in smoke or "loadfile(arg[1])" in smoke:
    raise SystemExit("Lua 5.1 output syntax smoke test still depends on arg[1]")

print(f"Project validation: PASS ({len(REQUIRED_FILES)} required files, {len(python_files)} Python files)")
