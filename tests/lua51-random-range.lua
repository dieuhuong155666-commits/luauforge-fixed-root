-- Lua 5.1 math.random compatibility regression.
-- Requiring the main entrypoint installs the large-range compatibility wrapper
-- on hosts whose C rand() backend cannot accept 40+ bit intervals.
package.path = "./src/?.lua;./src/?/init.lua;" .. package.path

local Prometheus = require("prometheus")
assert(type(Prometheus.Pipeline) == "table")

local function checkRange(low, high, draw)
    for i = 1, 128 do
        local value = draw()
        assert(type(value) == "number" and value >= low and value <= high,
            string.format("random value outside [%s, %s]: %s", low, high, tostring(value)))
        assert(value == math.floor(value), "integer random API returned a non-integer")
    end
end

checkRange(1, 100000000000, function() return math.random(100000000000) end)
checkRange(10000000000, 100000000000, function() return math.random(10000000000, 100000000000) end)
checkRange(0, 17592186044415, function() return math.random(0, 17592186044415) end)
checkRange(0, 35184372088831, function() return math.random(0, 35184372088831) end)

for i = 1, 16 do
    local value = math.random()
    assert(value >= 0 and value < 1, "zero-argument math.random contract broken")
end

print("lua51-random-range-ok")
