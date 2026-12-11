package.path = "/app/src/?.lua;/app/src/?/init.lua;" .. package.path
local Prometheus = require("prometheus")
local config = {}
for key, value in pairs(Prometheus.Presets.MaximumLuau) do
    config[key] = value
end
config.Seed = 271828
local source = [=[
export type Result<T> = {
    value: T,
    ok: boolean,
}

@native
local function identity<T>(value: T): T
    return value :: T
end

local label = `LuauForge {identity("Roblox")}`
local total = 0
for index = 1, 4 do
    total += index
end
local function build(value: number): (number) -> number
    local captured = value
    return function(delta: number): number
        captured += delta
        return captured
    end
end
local update = build(total)
return label, update(3)
]=]
local output = Prometheus.Pipeline:fromConfig(config):apply(source, "docker-smoke.lua")
assert(type(output) == "string" and #output > 256, "VM output missing")
local compiled, compileError = loadstring(output)
assert(type(compiled) == "function", "generated output is not Lua 5.1 syntax: " .. tostring(compileError))
assert(not output:find("local total", 1, true), "source statement leaked outside the VM output")
assert(not output:find("identity", 1, true), "typed source identifier leaked in clear text")
assert(output:find("lf-integrity-probe", 1, true), "AT-enabled MaximumLuau lost its VM bootstrap checks")

local noATConfig = {}
for key, value in pairs(Prometheus.Presets.MaximumLuauNoAT) do
    noATConfig[key] = value
end
noATConfig.Seed = 271829
local noATOutput = Prometheus.Pipeline:fromConfig(noATConfig):apply(source, "docker-smoke-no-at.lua")
assert(type(noATOutput) == "string" and #noATOutput > 256, "no-AT VM output missing")
local noATCompiled, noATCompileError = loadstring(noATOutput)
assert(type(noATCompiled) == "function", "no-AT generated output is not Lua 5.1 syntax: " .. tostring(noATCompileError))
assert(not noATOutput:find("lf-integrity-probe", 1, true), "no-AT preset unexpectedly injected AT code")
assert(not noATOutput:find("local total", 1, true), "source statement leaked in no-AT VM output")
print("luauforge-vm-smoke-ok:" .. tostring(#output))
print("luauforge-vm-no-at-smoke-ok:" .. tostring(#noATOutput))
