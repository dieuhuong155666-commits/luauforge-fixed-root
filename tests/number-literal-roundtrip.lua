-- Numeric source literals must preserve exact Lua/Luau double values.
package.path = "./src/?.lua;./src/?/init.lua;" .. package.path

local Ast = require("prometheus.ast")
local Enums = require("prometheus.enums")
local Unparser = require("prometheus.unparser")

local unparser = Unparser:new({ LuaVersion = Enums.LuaVersion.Lua51 })
local cases = {
    602583555086789,
    999999999999999,
    1234567890123456,
    274877909476,
    2199023261228,
    -602583555086789,
    0.125,
    -0.0,
}

for index, value in ipairs(cases) do
    local source = unparser:unparseExpression(Ast.NumberExpression(value))
    local decoded = tonumber(source)
    assert(decoded == value, string.format(
        "number literal did not round-trip at case %d: %.17g -> %s -> %.17g",
        index, value, source, decoded or 0
    ))
end

print("number-literal-roundtrip-ok", #cases)
