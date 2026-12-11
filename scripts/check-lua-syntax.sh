#!/usr/bin/env bash
# Syntax-check every Lua 5.1 source file in the project. The two excluded files
# are deliberate Luau source fixtures consumed by the Luau parser regression.
set -euo pipefail

command -v luac5.1 >/dev/null 2>&1 || {
  echo "luac5.1 is required for Lua syntax validation" >&2
  exit 127
}

find . -type f -name '*.lua' \
  ! -path './tests/luau_compound_continue.lua' \
  ! -path './tests/fixtures/roblox_flygui.lua' \
  -print0 | xargs -0 -r -n 1 luac5.1 -p

echo "Lua 5.1 syntax validation: PASS"
