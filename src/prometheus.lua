-- This Script is Part of the Prometheus Obfuscator by levno-710
--
-- prometheus.lua
--
-- This file is the entrypoint for Prometheus

-- Configure package.path for require
local function script_path()
	local str = debug.getinfo(2, "S").source:sub(2)
	return str:match("(.*[/%\\])")
end

local oldPkgPath = package.path;
local srcDir = script_path() or ""
package.path = "/app/src/?.lua;/app/src/?/init.lua;" .. srcDir .. "?.lua;" .. package.path;

-- Math.random compatibility for Lua 5.1. Its C rand() backend only supports
-- small integer intervals, while this project uses 40-45 bit identifiers.
-- Compose three 15-bit draws (all safe on Lua 5.1) and use rejection sampling.
if not pcall(function()
    return math.random(1, 2^40);
end) then
    local oldMathRandom = math.random
    local randomBase = 32768
    local randomSpace = randomBase * randomBase * randomBase -- exactly 2^45

    local function randomLargeInteger(minimum, maximum)
        local range = maximum - minimum + 1
        if range < 1 or range > randomSpace then
            error("math.random interval is outside the supported Lua 5.1 range", 2)
        end
        local limit = math.floor(randomSpace / range) * range
        local value
        repeat
            value = oldMathRandom(0, randomBase - 1)
            value = value * randomBase + oldMathRandom(0, randomBase - 1)
            value = value * randomBase + oldMathRandom(0, randomBase - 1)
        until value < limit
        return minimum + (value % range)
    end

    math.random = function(minimum, maximum)
        if minimum == nil and maximum == nil then
            return oldMathRandom()
        end
        if maximum == nil then
            maximum = minimum
            minimum = 1
        end
        if type(minimum) ~= "number" or type(maximum) ~= "number"
            or minimum ~= math.floor(minimum) or maximum ~= math.floor(maximum) then
            error("bad argument to 'random' (interval is not an integer)", 2)
        end
        if minimum > maximum then
            error("bad argument to 'random' (interval is empty)", 2)
        end

        local range = maximum - minimum + 1
        if range - 1 > 2^31 - 1 then
            return randomLargeInteger(minimum, maximum)
        end
        return oldMathRandom(minimum, maximum)
    end
end

-- newproxy polyfill
_G.newproxy = _G.newproxy or function(arg)
    if arg then
        return setmetatable({}, {});
    end
    return {};
end


-- Require Prometheus Submodules
local Pipeline = require("prometheus.pipeline");
local highlight = require("highlightlua");
local colors = require("colors");
local Logger = require("logger");
local Presets = require("presets");
local Config = require("config");
local util = require("prometheus.util");

-- Restore package.path
package.path = oldPkgPath;

-- Export
return {
    Pipeline = Pipeline;
    colors = colors;
    Config = util.readonly(Config); -- Readonly
    Logger = Logger;
    highlight = highlight;
    Presets = Presets;
}

