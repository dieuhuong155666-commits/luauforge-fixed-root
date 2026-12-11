package.path = "./src/?.lua;./src/?/init.lua;" .. package.path
local Prometheus = require("prometheus")
local cfg = {}
for k,v in pairs(Prometheus.Presets.MaximumLuau) do cfg[k]=v end
cfg.Seed = 773301
local source = [[
local Factory = {}
function Factory.new(value)
    return { Value = value }
end
local made = Factory.new(42)
assert(made.Value == 42, "custom Factory.new was rewritten incorrectly")

local custom = {
    Prefix = "ok:",
    GetService = function(self, name)
        return self.Prefix .. name
    end,
}
assert(custom:GetService("custom") == "ok:custom", "custom GetService was rewritten incorrectly")

local service = game:GetService("Players")
assert(service.Name == "Players", "game:GetService trampoline failed")
local instance = Instance.new("Folder")
assert(instance.ClassName == "Folder", "Instance.new trampoline failed")
]]
local output = Prometheus.Pipeline:fromConfig(cfg):apply(source, "api_trampoline_regression.lua")
_G.game = { GetService = function(_, name) return { Name = name } end }
_G.Instance = { new = function(name) return { ClassName = name } end }
_G.typeof = function(value) return type(value) end
local chunk, err = (loadstring or load)(output)
assert(chunk, tostring(err))
local ok, runtimeErr = pcall(chunk)
assert(ok, tostring(runtimeErr))
print("roblox-api-trampoline-semantics-ok", #output)
