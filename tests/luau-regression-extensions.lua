package.path = "./src/?.lua;./src/?/init.lua;" .. package.path
local Parser = require("prometheus.parser")
local Enums = require("prometheus.enums")
local Unparser = require("prometheus.unparser")
local parser = Parser:new({ LuaVersion = Enums.LuaVersion.LuaU })
local cases = {
    [[const VALUE: number = 7
const function getValue(): number
    return VALUE
end
local result = getValue()]],
    [[local continue = 3
continue += 1
assert(continue == 4)]],
    [[local n = -7 // 2
n //= 2]],
    [[type Maybe<T> = T?
type Result<T> = { ok: boolean, value: T? } | { ok: false, error: string }
type Callback<T> = (value: T) -> T
local value: Maybe<number> = 4]],
    [[type Intersections = ({ read value: string } & { write count: number })
local value: Intersections = {}]],
    [[type Pack<T...> = (T...) -> ()
local function forward<T...>(...: T...): T...
    return ...
end
local a, b = forward<number, string>(7, "seven")]],
    [[local t = {1, 2, 3}
for k, v in t do
    print(k, v)
end]],
    [[local x = if true then 1 else 2]],
    [[@native
local function sum(a: number, b: number): number
 return a + b
end]],
    [[@[native, deprecated("old")]
local function old(x: number): number
 return x
end]],
    [[local f = @native function(x: number): number return x end]],
    [[type function Identity<T>(x: T): T
        if x == nil then
            return nil
        end
        return x
    end
    local value = 3]],
    [[export type function Pick<T>(x: T): T
        return x
    end
    local value = 4]],
    [[local const = 1
const = const + 1
local continue = 7
continue = continue + 1]],
}
for i, source in ipairs(cases) do
    local ast = parser:parse(source)
    assert(ast and ast.body, "parser did not return AST for case " .. i)
    print("parse-case-ok", i)
end
print("luau-extensions-parse-ok", #cases)
