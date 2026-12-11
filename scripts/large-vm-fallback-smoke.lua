-- Exercise the >256-block Roblox VM decision-tree path for both NoAT and AT profiles.
-- The AT profile requires a sufficient Roblox-like mock (Path2D, UDim2, task, etc.)
-- otherwise the integrity probe aborts the VM before the payload runs.
package.path = "./src/?.lua;./src/?/init.lua;" .. package.path
local Prometheus = require("prometheus")

local sourcePieces = {"_G.__lf_large_value = 0"}
for i = 1, 320 do
    sourcePieces[#sourcePieces + 1] = string.format(
        "if _G.__lf_large_value %% 7 == %d then _G.__lf_large_value = _G.__lf_large_value + 1 else _G.__lf_large_value = _G.__lf_large_value + 2 end",
        i % 7
    )
end
local source = table.concat(sourcePieces, "\n")
local expected = 0
for i = 1, 320 do
    if expected % 7 == i % 7 then expected = expected + 1 else expected = expected + 2 end
end

-- Full Roblox Path2D + scheduler mock (subset of roblox-at-runtime-mock.lua)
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

local function runProfile(presetName, seed, expectAT)
    local config = {}
    for key, value in pairs(Prometheus.Presets[presetName]) do config[key] = value end
    config.Seed = seed
    local output = Prometheus.Pipeline:fromConfig(config):apply(source, "large-no-at.lua")
    assert(type(output) == "string" and #output > 1024)
    if expectAT then
        assert(output:find("lf%-integrity%-probe"), "AT profile missing bootstrap marker")
    else
        assert(not output:find("lf-integrity-probe", 1, true), "No-AT output contains AT marker")
    end
    local loader = loadstring or load
    local chunk, err = loader(output)
    assert(type(chunk) == "function", tostring(err))
    _G.__lf_large_value = nil
    local ok, runtimeError = xpcall(chunk, debug.traceback)
    assert(ok, tostring(runtimeError))
    assert(_G.__lf_large_value == expected,
        string.format("%s large fallback mismatch: expected %d got %s", presetName, expected, tostring(_G.__lf_large_value)))
    print(string.format("large-fallback-smoke-ok preset=%s bytes=%d blocks_gt_256=true result=%d", presetName, #output, _G.__lf_large_value))
end

runProfile("MaximumLuauNoAT", 151025, false)
runProfile("MaximumLuau", 151026, true)
