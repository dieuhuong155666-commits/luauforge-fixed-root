-- LuauForge RuntimeShield: Roblox-safe probes. No debug, no hang, no string.dump, no executor names.
local Step = require("prometheus.step")
local Parser = require("prometheus.parser")
local Enums = require("prometheus.enums")
local RandomStrings = require("prometheus.randomStrings")

local RuntimeShield = Step:extend()
RuntimeShield.Description = "Distributed runtime integrity without debug or infinite loops."
RuntimeShield.Name = "Runtime Shield"
RuntimeShield.SettingsDescriptor = {}

function RuntimeShield:init(_) end

local function blockA()
	local tok = RandomStrings.randomString()
	return string.format([[
do
	local _ok = true
	local _char, _byte, _sub = string.char, string.byte, string.sub
	if type(_char) ~= "function" or type(_byte) ~= "function" or type(_sub) ~= "function" then _ok = false end
	if _byte(_char(65, 66, 67), 2) ~= 66 then _ok = false end
	if _sub(_char(76, 117, 97, 117), 1, 2) ~= _char(76, 117) then _ok = false end
	local _u = unpack or table.unpack
	if type(_u) ~= "function" then _ok = false end
	if type(pcall) ~= "function" or type(type) ~= "function" or type(select) ~= "function" then _ok = false end
	if tonumber("10") ~= 10 then _ok = false end
	if select(1, 7, 8) ~= 7 then _ok = false end
	if type(next) ~= "function" then _ok = false end
	local a, b = pcall(function() return %q end)
	if not a or b ~= %q then _ok = false end
	local _t = {1, 2, 3}
	if select("#", _u(_t)) ~= 3 then _ok = false end
	if not _ok then
		error("Tamper Detected!", 0)
	end
end
]], tok, tok)
end

local function blockB()
	return [[
do
	local _ok = true
	local mt = {}
	local obj = {}
	local seen = 0
	mt.__index = function(_, k)
		seen = seen + 1
		return k
	end
	setmetatable(obj, mt)
	if obj[1] ~= 1 then _ok = false end
	if seen < 1 then _ok = false end
	local okp, _ = pcall(function()
		return string.rep("x", 3) == "xxx"
	end)
	if not okp then _ok = false end
	if type(setmetatable) ~= "function" or type(getmetatable) ~= "function" then _ok = false end
	if getmetatable(obj) ~= mt then _ok = false end
	if not _ok then
		error("Tamper Detected!", 0)
	end
end
]]
end

function RuntimeShield:apply(ast, pipeline)
	local chunks = { blockA(), blockB() }
	for i = #chunks, 1, -1 do
		local parsed = Parser:new({ LuaVersion = Enums.LuaVersion.Lua51 }):parse(chunks[i])
		local doStat = parsed.body.statements[1]
		doStat.body.scope:setParent(ast.body.scope)
		table.insert(ast.body.statements, 1, doStat)
	end
	local parsedEnd = Parser:new({ LuaVersion = Enums.LuaVersion.Lua51 }):parse(blockB())
	local endStat = parsedEnd.body.statements[1]
	endStat.body.scope:setParent(ast.body.scope)
	table.insert(ast.body.statements, endStat)
	return ast
end

return RuntimeShield
