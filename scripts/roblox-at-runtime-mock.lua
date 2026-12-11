-- Runtime mock for the generated Roblox Path2D AT source.
-- This validates profile generation and detection logic on a Lua host;
-- it does not emulate the Roblox engine or replace Studio/client testing.
package.path = "./src/?.lua;./src/?/init.lua;" .. package.path

local RobloxAT = require("prometheus.backend.roblox_at")

local instanceMethods = {}
local services = {}
local mockGame = {}
function mockGame:GetService(name)
    return services[name]
end

local function newInstance(className)
    local instance = {
        ClassName = className,
        Name = className,
        _children = {},
        _destroyed = false,
    }
    setmetatable(instance, {
        __index = function(self, key)
            if key == "Parent" then return rawget(self, "_parent") end
            if key == "GetChildren" or key == "Destroy" or key == "WaitForChild" then
                return instanceMethods[key]
            end
            if self.ClassName == "Path2D" and instanceMethods.Path2D[key] then
                return instanceMethods.Path2D[key]
            end
            return rawget(self, key)
        end,
        __newindex = function(self, key, value)
            if key == "Parent" then
                if value and value._destroyed then error("cannot parent to destroyed instance") end
                local old = rawget(self, "_parent")
                if old and old._children then
                    for i, child in ipairs(old._children) do
                        if child == self then table.remove(old._children, i); break end
                    end
                end
                rawset(self, "_parent", value)
                if value and value._children then table.insert(value._children, self) end
            else
                rawset(self, key, value)
            end
        end,
    })
    if className == "Path2D" then instance._points = {} end
    return instance
end

function instanceMethods:GetChildren()
    local children = {}
    for i, child in ipairs(self._children) do children[i] = child end
    return children
end

function instanceMethods:Destroy()
    self._destroyed = true
    local parent = rawget(self, "_parent")
    if parent and parent._children then
        for i, child in ipairs(parent._children) do
            if child == self then table.remove(parent._children, i); break end
        end
    end
    rawset(self, "_parent", nil)
    for _, child in ipairs(self._children) do rawset(child, "_parent", nil) end
    self._children = {}
end

function instanceMethods:WaitForChild(name)
    if self._destroyed then return nil end
    for _, child in ipairs(self._children) do
        if child.Name == name then return child end
    end
    return nil
end

instanceMethods.Path2D = {
    SetControlPoints = function(self, points) self._points = points end,
    GetLength = function(self) return #self._points * 10 + 1 end,
    GetPositionOnCurve = function(_, t)
        return _G.UDim2.new(0, t * 100, 0, t * 70)
    end,
    GetPositionOnCurveArcLength = function(_, t)
        return _G.UDim2.new(0, t * 90, 0, t * 80)
    end,
    GetTangentOnCurve = function(_, t)
        return { _kind = "Vector2", X = t + 1, Y = t + 2 }
    end,
    GetTangentOnCurveArcLength = function(_, t)
        return { _kind = "Vector2", X = t + 3, Y = t + 4 }
    end,
}

_G.game = mockGame
_G.Instance = { new = newInstance }
_G.UDim2 = {
    new = function(xs, xo, ys, yo)
        return { _kind = "UDim2", X = { Scale = xs, Offset = xo }, Y = { Scale = ys, Offset = yo } }
    end,
}
_G.Path2DControlPoint = {
    new = function(position, left, right)
        return { _kind = "Path2DControlPoint", Position = position, LeftTangent = left, RightTangent = right }
    end,
}
_G.typeof = function(value)
    if value == mockGame then return "Instance" end
    if type(value) == "table" and value._kind then return value._kind end
    if type(value) == "table" and value.ClassName then return "Instance" end
    return type(value)
end

local function completedThread()
    local thread = coroutine.create(function() end)
    assert(coroutine.resume(thread))
    return thread
end
_G.task = {
    cancel = function() end,
    spawn = function() return completedThread() end,
    defer = function() return completedThread() end,
    delay = function() return completedThread() end,
    wait = function() return 0 end,
}
services.Players = newInstance("Players")

local function makeChecker(sample)
    local source = "local _lfBaseline, _lfCalls, _lfRefs = nil, 0, nil\n"
        .. "return function(blob)\n"
        .. RobloxAT.runtimeSource(sample)
        .. "\nreturn true\nend"
    local factory, message = loadstring(source, "LuauForge-AT-" .. tostring(sample))
    assert(factory, message)
    return factory()
end

for _, sample in ipairs(RobloxAT.samples()) do
    local checker = makeChecker(sample)
    assert(checker("mock-payload") == true, "initial AT capture failed for sample " .. sample)
    for _ = 2, 17 do
        assert(checker("mock-payload") == true, "stable Path2D recapture failed for sample " .. sample)
    end
end

-- A replaced Roblox constructor is rejected by the quick reference check.
do
    local checker = makeChecker(1)
    assert(checker(nil) == true)
    local original = Instance.new
    Instance.new = function(...) return original(...) end
    local accepted = checker(nil)
    Instance.new = original
    assert(accepted == false, "replaced Instance.new was not detected")
end

-- A changed Path2D result is rejected at the next scheduled deep probe.
do
    local checker = makeChecker(2)
    assert(checker(nil) == true)
    for _ = 2, 16 do assert(checker(nil) == true) end
    local original = instanceMethods.Path2D.GetLength
    instanceMethods.Path2D.GetLength = function(self) return original(self) + 1 end
    local accepted = checker(nil)
    instanceMethods.Path2D.GetLength = original
    assert(accepted == false, "changed Path2D behavior was not detected")
end

print("Roblox Path2D AT runtime mock: PASS (5 profiles, API replacement, deep behavior mismatch)")
