-- Host-only compatibility harness for Lua 5.3/texlua; never shipped as production.
_G.newproxy = _G.newproxy or function(withMeta)
    local value = {}
    if withMeta then setmetatable(value, {}) end
    return value
end
_G.getfenv = _G.getfenv or function(target)
    local fn = target
    if type(target) == "number" then
        local info = debug.getinfo(target + 1, "f")
        fn = info and info.func or nil
    end
    if type(fn) ~= "function" then return _G end
    for index = 1, 100 do
        local name, value = debug.getupvalue(fn, index)
        if name == "_ENV" then return value end
        if name == nil then break end
    end
    return _G
end
_G.setfenv = _G.setfenv or function(target, env)
    local fn = target
    if type(target) == "number" then
        local info = debug.getinfo(target + 1, "f")
        fn = info and info.func or nil
    end
    assert(type(fn) == "function", "setfenv target must be function")
    for index = 1, 100 do
        local name = debug.getupvalue(fn, index)
        if name == "_ENV" then
            debug.upvaluejoin(fn, index, function() return env end, 1)
            return target
        elseif name == nil then break end
    end
    return target
end
_G.loadstring = _G.loadstring or load
local nativeUnpack = table.unpack
_G.unpack = function(value, first, last)
    if type(value) ~= "table" then
        error("DEBUG_UNPACK_BAD_TYPE=" .. type(value) .. " value=" .. tostring(value), 2)
    end
    return nativeUnpack(value, first, last)
end
_G._VERSION = "Lua 5.1"
package.path = "./src/?.lua;./src/?/init.lua;" .. package.path
-- Run the checked-in smoke test. Keep the harness self-contained; it must not
-- depend on developer-specific /tmp files or debug-only generated artifacts.
dofile("./scripts/roblox-mock-flygui-smoke.lua")
