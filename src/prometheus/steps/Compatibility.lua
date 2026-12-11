local Step = require("prometheus.step")
local Parser = require("prometheus.parser")
local Enums = require("prometheus.enums")

local Compatibility = Step:extend()
Compatibility.Description = "Luau/Roblox shims: unpack, typeof, clamp"
Compatibility.Name = "Compatibility"
Compatibility.SettingsDescriptor = {}
function Compatibility:init(_) end

local CODE = [=[
do
	if type(unpack) ~= "function" and type(table) == "table" and type(table.unpack) == "function" then
		unpack = table.unpack
	end
	if type(typeof) ~= "function" then
		typeof = type
	end
	if type(math) == "table" and type(math.clamp) ~= "function" then
		math.clamp = function(x, a, b)
			if x < a then return a end
			if x > b then return b end
			return x
		end
	end
	if type(table) == "table" and type(table.find) ~= "function" then
		table.find = function(t, v, s)
			for i = s or 1, #t do
				if t[i] == v then return i end
			end
		end
	end
	if type(table) == "table" and type(table.create) ~= "function" then
		table.create = function(n, v)
			local t = {}
			if v ~= nil then
				for i = 1, n or 0 do
					t[i] = v
				end
			end
			return t
		end
	end
	if type(math) == "table" and type(math.round) ~= "function" then
		math.round = function(x)
			if x >= 0 then
				return math.floor(x + 0.5)
			end
			return math.ceil(x - 0.5)
		end
	end
	if type(string) == "table" and type(string.split) ~= "function" then
		string.split = function(s, sep)
			sep = sep or ","
			local t, i = {}, 1
			local p = 1
			while true do
				local a, b = string.find(s, sep, p, true)
				if not a then
					t[i] = string.sub(s, p)
					return t
				end
				t[i] = string.sub(s, p, a - 1)
				i = i + 1
				p = b + 1
			end
		end
	end

if type(bit32) ~= "table" then
bit32 = {}
local function bx(a, b)
a = a % 4294967296
b = b % 4294967296
local r, p = 0, 1
for _ = 1, 32 do
if a % 2 ~= b % 2 then r = r + p end
a = math.floor(a / 2)
b = math.floor(b / 2)
p = p * 2
end
return r
end
function bit32.bxor(a, b) return bx(a or 0, b or 0) end
function bit32.band(a, b)
a, b = (a or 0) % 4294967296, (b or 0) % 4294967296
local r, p = 0, 1
for _ = 1, 32 do
if a % 2 == 1 and b % 2 == 1 then r = r + p end
a = math.floor(a / 2)
b = math.floor(b / 2)
p = p * 2
end
return r
end
function bit32.bor(a, b)
a, b = (a or 0) % 4294967296, (b or 0) % 4294967296
local r, p = 0, 1
for _ = 1, 32 do
if a % 2 == 1 or b % 2 == 1 then r = r + p end
a = math.floor(a / 2)
b = math.floor(b / 2)
p = p * 2
end
return r
end
function bit32.bnot(a) return bx(a or 0, 4294967295) end
function bit32.lshift(a, n)
return math.floor(((a or 0) % 4294967296) * (2 ^ (n or 0))) % 4294967296
end
function bit32.rshift(a, n)
return math.floor(((a or 0) % 4294967296) / (2 ^ (n or 0))) % 4294967296
end
end
if type(math) == "table" and type(math.sign) ~= "function" then
math.sign = function(x)
if x > 0 then return 1 end
if x < 0 then return -1 end
return 0
end
end
if type(math) == "table" and type(math.lerp) ~= "function" then
math.lerp = function(a, b, t) return a + (b - a) * t end
end
if type(table) == "table" and type(table.pack) ~= "function" then
table.pack = function(...)
local t = { ... }
t.n = select("#", ...)
return t
end
end
end
]=]

function Compatibility:apply(ast)
	local parsed = Parser:new({ LuaVersion = Enums.LuaVersion.Lua51 }):parse(CODE)
	local doStat = parsed.body.statements[1]
	doStat.body.scope:setParent(ast.body.scope)
	table.insert(ast.body.statements, 1, doStat)
	return ast
end

return Compatibility
