package.path = "./src/?.lua;./src/?/init.lua;" .. package.path
local Prometheus = require("prometheus")
local files = {
 "ambiguous-call.lua", "closures.lua", "coroutines.lua", "fibonacci.lua", "iterator.lua",
 "long3.lua", "loops.lua", "matrix.lua", "metatables.lua", "multi-return.lua", "primes.lua",
 "repeat-test.lua", "state-machine.lua", "strings.lua", "syntax.lua", "table-merge.lua", "upvalues.lua",
 "luau_compound_continue.lua",
}
local passed = 0
for i, name in ipairs(files) do
    local f = assert(io.open("./tests/" .. name, "rb"))
    local source = f:read("*a"); f:close()
    local cfg = {}
    for k,v in pairs(Prometheus.Presets.MaximumLuau) do cfg[k]=v end
    cfg.Seed = 445000 + i
    local ok, output = pcall(function()
        return Prometheus.Pipeline:fromConfig(cfg):apply(source, name)
    end)
    if not ok then error("regression compile failed for " .. name .. ": " .. tostring(output)) end
    assert(type(output) == "string" and #output > 0)
    passed = passed + 1
    print("compile-regression-ok", name, #output)
end
print("luau-project-regressions-ok", passed, "of", #files)
