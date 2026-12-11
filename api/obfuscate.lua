package.path = "/app/src/?.lua;/app/src/?/init.lua;" .. package.path
local source_file, out_file = arg[1], arg[2]
local preset_name = arg[3] or "MaximumLuau"
local lua_version = arg[4] or "LuaU"
local pretty = arg[5] == "1"
local seed = tonumber(arg[6]) or 0
local aliases = {
  maximum_luau = "MaximumLuau", ["maximum-luau"] = "MaximumLuau", maximum = "MaximumLuau",
  maximum_luau_vm = "MaximumLuau", maximumluauvm = "MaximumLuau", ["maximum-luau-vm"] = "MaximumLuau",
  maximum_luau_no_at = "MaximumLuauNoAT", maximumluaunoat = "MaximumLuauNoAT", ["maximum-luau-vm-no-at"] = "MaximumLuauNoAT", noat = "MaximumLuauNoAT",
  maximum_luau_realtime = "MaximumLuauRealtime", ["maximum-luau-realtime"] = "MaximumLuauRealtime", realtime = "MaximumLuauRealtime",
  stronglua51 = "StrongLua51", lua51 = "StrongLua51", strong = "StrongLua51",
}

if not source_file or not out_file then io.stderr:write("missing paths\n") os.exit(2) end
local requestedPreset = tostring(preset_name)
preset_name = aliases[string.lower(requestedPreset)] or requestedPreset
local Prometheus = require("prometheus")
local preset = Prometheus.Presets[preset_name]
if not preset then io.stderr:write("unknown preset: "..tostring(preset_name).."\n") os.exit(3) end
local config = {}
for k,v in pairs(preset) do config[k]=v end
if lua_version == "Lua51" or lua_version == "LuaU" then config.LuaVersion = lua_version end
if (preset_name == "MaximumLuau" or preset_name == "MaximumLuauNoAT" or preset_name == "MaximumLuauRealtime") and config.LuaVersion ~= "LuaU" then
  io.stderr:write("Roblox Luau presets require LuaU target\n")
  os.exit(4)
end
if preset_name == "StrongLua51" and config.LuaVersion ~= "Lua51" then
  config.LuaVersion = "Lua51"
end
config.PrettyPrint = pretty
if seed and seed > 0 then config.Seed = seed end
local f = assert(io.open(source_file,"rb")); local source = f:read("*a"); f:close()
local Macros = require("prometheus.macros")
source = Macros.expand(source)
local ok, output = xpcall(function()
  return Prometheus.Pipeline:fromConfig(config):apply(source, "api-input.lua")
end, debug.traceback)
if not ok then io.stderr:write(tostring(output).."\n") os.exit(10) end
local Pack = require("prometheus.pack")
-- The Roblox VM presets already contain the LuauForge VM bootstrap. Do not
-- add a second loadstring-based wrapper: Roblox does not guarantee loadstring
-- is enabled in every execution context. Keep the legacy wrapper for Lua 5.1.
if preset_name ~= "MaximumLuau" and preset_name ~= "MaximumLuauNoAT" and preset_name ~= "MaximumLuauRealtime" then
  local hv, hus = Pack.multivm(output)
  if hus then output = hv end
end
local BANNER = "-- LuauForge protected output\n"
if output:sub(1, 12) ~= "-- LuauForge" then
  output = BANNER .. output
end
local o = assert(io.open(out_file,"wb")); o:write(output); o:close()
