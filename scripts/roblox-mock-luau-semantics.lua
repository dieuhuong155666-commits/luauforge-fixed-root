-- Host-side Luau semantics regression. Not a substitute for Roblox Studio.
package.path = "./src/?.lua;./src/?/init.lua;" .. package.path
local Prometheus = require("prometheus")
local cfg = {}
for k,v in pairs(Prometheus.Presets.MaximumLuau) do cfg[k]=v end
cfg.Seed = 912337
local source = [[
local total = 0
for key, value in {10, 20, 30, alpha = 5} do
    total += value
end
assert(total == 65, "generalized table iteration failed")

local obj = setmetatable({items = {7, 8, 9}}, {
    __iter = function(self)
        return next, self.items, nil
    end,
})
local customTotal = 0
for key, value in obj do
    customTotal += value
end
assert(customTotal == 24, "__iter generalized iteration failed")

local callable = setmetatable({ 3, 4, other = 5 }, {
    __call = function() return "callable" end,
    __iter = function() error("__iter must not win when __call is present on a table") end,
})
local callableTotal = 0
for key, value in callable do
    callableTotal += value
end
assert(callableTotal == 12, "callable table iteration fallback failed")

local constValue = 11
local continue = 3
continue += 1
assert(continue == 4 and constValue == 11, "contextual identifier handling failed")

local floorValue = -7 // 2
assert(floorValue == -4, "floor division failed")
floorValue //= 2
assert(floorValue == -2, "compound floor division failed")

local callCount = 0
local items = { [1] = 4 }
local function getIndex()
    callCount += 1
    return 1
end
items[getIndex()] += 3
assert(callCount == 1 and items[1] == 7, "indexed compound LHS must be evaluated once")

local continueCount = 0
for i = 1, 5 do
    if i == 3 then
        continue
    end
    continueCount += 1
end
assert(continueCount == 4, "continue statement semantics failed")

local function makeIterator()
    local data = { 2, 4, 6 }
    local function iter(state, index)
        index = index + 1
        if data[index] then return index, data[index] end
    end
    return iter, data, 0
end
local iteratorTotal = 0
for index, value in makeIterator() do
    iteratorTotal += value
end
assert(iteratorTotal == 12, "generic iterator protocol failed")

local co = coroutine.create(function()
    coroutine.yield("yielded")
    return "finished"
end)
local resumed, yielded = coroutine.resume(co)
assert(resumed and yielded == "yielded", "coroutine yield failed")
local resumed2, finished = coroutine.resume(co)
assert(resumed2 and finished == "finished", "coroutine return failed")

-- Luau compile-time declarations and expression lowering.
type function Identity<T>(value: T): T
    return value
end
type Maybe<T> = T?
local function identity<T>(value: T): T
    return value
end
const VALUE: number = 13
const function addValue(x: number): number
    return x + VALUE
end
local genericResult = identity<number>(Identity(addValue(2)) :: number)
assert(genericResult == 15, "generic/type syntax lowering failed")
local function forward<T...>(...: T...): T...
    return ...
end
local packedA, packedB = forward<number, string>(7, "seven")
assert(packedA == 7 and packedB == "seven", "generic type-pack lowering failed")
local choice = if genericResult > 10 then "large" else "small"
assert(choice == "large", "if-expression execution failed")
local interpolated = `value={genericResult}`
assert(interpolated == "value=15", "interpolated string lowering failed")

-- Indexed compound assignment must evaluate base, key, and RHS once and in order.
local order = {}
local target = { value = 2 }
local function getBase()
    table.insert(order, "base")
    return target
end
local function getKey()
    table.insert(order, "key")
    return "value"
end
local function getRight()
    table.insert(order, "rhs")
    return 5
end
getBase()[getKey()] += getRight()
assert(target.value == 7, "indexed compound assignment result failed")
assert(table.concat(order, ",") == "base,key,rhs", "indexed compound assignment evaluation order failed")

-- Operator metamethods must survive the VM register path.
local left = setmetatable({ value = 20 }, {
    __idiv = function(a, b) return a.value // b end,
    __add = function(a, b) return a.value + b.value end,
})
local right = setmetatable({ value = 5 }, getmetatable(left))
assert(left // 4 == 5, "floor division metamethod failed")
assert(left + right == 25, "addition metamethod failed")

-- Multiple return values, nil holes, and method self must be preserved.
local function multi()
    return "first", nil, "third"
end
local a, b, c = multi()
assert(a == "first" and b == nil and c == "third", "multiple return values failed")
local methodObject = { value = 9 }
function methodObject:read(delta)
    return self.value + delta
end
assert(methodObject:read(4) == 13, "method self argument failed")

-- Nested closures/upvalues must survive the compiler and variable renamer.
local outerValue = 1
local function makeCounter(seed)
    local innerValue = seed
    return function(delta)
        outerValue += delta
        innerValue += delta
        return outerValue, innerValue
    end
end
local counter = makeCounter(10)
local outerResult, innerResult = counter(3)
assert(outerResult == 4 and innerResult == 13, "nested closure upvalues failed")
local outerResult2, innerResult2 = counter(2)
assert(outerResult2 == 6 and innerResult2 == 15, "mutable upvalue state failed")

-- Luau's table __len metamethod must not be replaced by raw table length.
local sized = setmetatable({ 1, 2, 3 }, { __len = function() return 91 end })
assert(#sized == 91, "table __len metamethod failed")

-- Nested continue/break paths must target the right loop.
local nestedCount = 0
for i = 1, 3 do
    for j = 1, 4 do
        if j == 2 then continue end
        if i == 3 and j == 4 then break end
        nestedCount += 1
    end
end
assert(nestedCount == 8, "nested continue/break failed")

-- Generic-for must preserve the iterator's state/control tuple.
local protocolTotal = 0
local function protocolIterator(state, index)
    index += 1
    if index <= state.max then return index, index * 2 end
end
for index, value in protocolIterator, { max = 3 }, 0 do
    protocolTotal += value
end
assert(protocolTotal == 12, "generic-for state/control tuple failed")

-- Table iteration stops its ordered prefix at the first gap, then sees other keys.
local sparse = { [1] = 2, [3] = 7, label = 4 }
local sparseSum = 0
for key, value in sparse do sparseSum += value end
assert(sparseSum == 13, "sparse generalized iteration lost values")

]]
local output = Prometheus.Pipeline:fromConfig(cfg):apply(source, "luau_semantics_regression.lua")
assert(type(output) == "string" and #output > #source)
if os.getenv("LUAUFORGE_COMPILE_ONLY") == "1" then
    print("roblox-luau-semantics-compile-ok", #output)
    return
end
_G.game = { GetService = function() return {} end }
_G.Instance = { new = function() return {} end }
_G.typeof = function(v) return type(v) end
_G.workspace = {}
local chunk, err = (loadstring or load)(output)
assert(chunk, tostring(err))
local ok, runtimeErr = pcall(chunk)
assert(ok, tostring(runtimeErr))
print("roblox-luau-semantics-vm-ok", #output)
