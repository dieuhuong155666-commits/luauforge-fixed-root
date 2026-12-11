local Step = require("prometheus.step")
local Parser = require("prometheus.parser")
local Enums = require("prometheus.enums")
local logger = require("logger")

local AntiTamper = Step:extend()
AntiTamper.Description = "Environment integrity probes from Luraph-style suite. No hang."
AntiTamper.Name = "Anti Tamper"
AntiTamper.SettingsDescriptor = {
	UseDebug = {
		type = "boolean",
		default = false,
		description = "Reserved. Debug hooks stay off for executor compatibility.",
	},
}

function AntiTamper:init(_) end

-- Subset of the provided suite that is safe on Lua 5.1 + Roblox when APIs exist.
local CODE = [=[
do
	local crashed = false
	local function die()
		if crashed then
			return
		end
		crashed = true
		error("", 0)
	end
	local function need(v)
		if not v then
			die()
		end
	end

	local refs = {
		assert = assert,
		error = error,
		getmetatable = getmetatable,
		next = next,
		pairs = pairs,
		pcall = pcall,
		rawequal = rawequal,
		rawget = rawget,
		rawset = rawset,
		select = select,
		setmetatable = setmetatable,
		tonumber = tonumber,
		tostring = tostring,
		type = type,
		xpcall = xpcall,
		stringByte = string.byte,
		stringChar = string.char,
		stringSub = string.sub,
		tableInsert = table.insert,
		tableRemove = table.remove,
		mathFloor = math.floor,
	}

	local pcallIntact2 = false
	local pcallIntact = pcall(function()
		pcallIntact2 = true
	end) and pcallIntact2
	need(pcallIntact)

	local okE, errE = pcall(function()
		error(string.char(76,70,65,84), 0)
	end)
	need(okE == false and type(errE) == "string" and string.find(errE, string.char(76,70,65,84), 1, true) ~= nil)

	need(type(refs.pcall) == "function")
	need(type(refs.next) == "function" and type(refs.pairs) == "function")
	need(type(refs.xpcall) == "function")
	need(type(refs.error) == "function")
	need(type(refs.select) == "function")
	need(1 + 1 == 2)
	need(tostring(1) == "1")
	need(string.char(65) == "A")
	need(#"abc" == 3)
	need(math.floor(1.9) == 1)
	need(math.floor(-1.25) == -2)
	need(string.byte("A") == 65 and string.char(65) == "A")
	need(#"VM" == 2)
	need(math.abs(-17) == 17)
	need(select(2, "a", "b") == "b")
	need((7 % 4) == 3)
	do
		local bag = {}
		table.insert(bag, 4)
		table.insert(bag, 5)
		need(#bag == 2 and bag[2] == 5)
		table.remove(bag, 1)
		need(#bag == 1 and bag[1] == 5)
	end
	need(math.abs(-17) == 17)
	need(tonumber("ff", 16) == 255)
	need(string.sub("abcd", 2, 3) == "bc")
	need(string.byte("A") == 65)
	need(rawequal(refs.pcall, pcall))
	need(select(2, "a", "b", "c") == "b")
	do
		local bag = {}
		table.insert(bag, 4)
		table.insert(bag, 5)
		need(bag[1] == 4 and bag[2] == 5 and #bag == 2)
		table.remove(bag, 1)
		need(bag[1] == 5 and #bag == 1)
	end
	need((7 % 4) == 3)

	local s1 = string.char(116,101,115,116)
	local ok1, s2 = pcall(function()
		error(s1, 0)
	end)
	need(ok1 == false and type(s2) == "string" and string.find(s2, s1, 1, true) ~= nil)

	local handled, s4 = xpcall(function()
		error(s1, 0)
	end, function(message)
		return string.char(104,97,110,100,108,101,100,58) .. tostring(message)
	end)
	need(handled == false and type(s4) == "string" and string.find(s4, string.char(104,97,110,100,108,101,100,58), 1, true) == 1)

	local function f1(...)
		return select("#", ...), ...
	end
	local count, first, second, third = f1("head", nil, "tail")
	need(count == 3 and first == "head" and second == nil and third == "tail")

	local function f2()
		return 17, nil, 29
	end
	need(select("#", f2()) == 3)
	local r1, r2, r3 = f2()
	need(r1 == 17 and r2 == nil and r3 == 29)

	local closures = {}
	for index = 1, 3 do
		local captured = index
		closures[index] = function(increment)
			captured = captured + increment
			return captured
		end
	end
	need(closures[1](4) == 5 and closures[1](2) == 7 and closures[2](3) == 5 and closures[3](1) == 4)

	local writes = {}
	local metatable = {
		__index = function(_, key)
			return string.char(105,110,100,101,120,58) .. tostring(key)
		end,
		__newindex = function(_, key, value)
			writes[key] = value
		end,
		__add = function(left, right)
			return rawget(left, "value") + rawget(right, "value")
		end,
		__tostring = function()
			return string.char(111,98,106,101,99,116)
		end,
	}
	local left = setmetatable({ value = 13 }, metatable)
	local right = setmetatable({ value = 7 }, metatable)
	need(left.missing == "index:missing")
	left.recorded = 41
	need(writes.recorded == 41)
	need(left + right == 20)
	need(tostring(left) == "object" and getmetatable(left) == metatable)
	rawset(left, "raw", 53)
	need(rawget(left, "raw") == 53 and rawequal(left, left) and not rawequal(left, right))

	local values = { 4, 1, 3 }
	table.insert(values, 2, 2)
	need(table.concat(values, ",") == "4,2,1,3")
	need(table.remove(values, 1) == 4)
	table.sort(values)
	need(table.concat(values, ",") == "1,2,3")

	local pairCount = 0
	for key, value in pairs({ alpha = 1, beta = 2 }) do
		need((key == "alpha" and value == 1) or (key == "beta" and value == 2))
		pairCount = pairCount + 1
	end
	need(pairCount == 2)

	local binary = "A\0z"
	need(string.byte(binary, 1) == 65 and string.byte(binary, 2) == 0 and string.byte(binary, 3) == 122)
	need(string.char(65, 0, 122) == binary)
	need(string.sub("abcdef", 2, -2) == "bcde")
	need(string.reverse("abc\0") == "\0cba")
	need(string.rep("xy", 3) == "xyxyxy" and #"a\0b" == 3)
	need(string.format("%02x:%s", 15, "ok") == "0f:ok")

	need(math.min(9, 3, 7) == 3 and math.max(9, 3, 7) == 9)
	local nan = 0 / 0
	need(math.huge > 1e308 and nan ~= nan and ((-17) % 5) == 3)

	if type(bit32) == "table" and type(bit32.bxor) == "function" then
		need(bit32.bxor(1431655765, 252645135) == 1520781989 or bit32.bxor(255, 255) == 0)
		need(bit32.band(255, 15) == 15)
	end



	local arrayCount = 0
	for index, value in ipairs({ 3, 5, 7 }) do
		need(value == index * 2 + 1)
		arrayCount = arrayCount + 1
	end
	need(arrayCount == 3)

	if type(coroutine) == "table" and type(coroutine.create) == "function" then
		pcall(function()
			local thread = coroutine.create(function(value)
				local resumed = coroutine.yield(value + 1)
				return resumed + 2
			end)
			if coroutine.status(thread) == "suspended" then
				coroutine.resume(thread, 9)
				coroutine.resume(thread, 11)
			end
		end)
	end

	if type(debug) == "table" and type(debug.traceback) == "function" then
		pcall(function()
			debug.traceback("trace")
		end)
	end

	if type(buffer) == "table" and type(buffer.fromstring) == "function" then
		local s5 = string.char(0, 1, 127, 128, 255, 65, 0, 90)
		local okb, buf = pcall(buffer.fromstring, s5)
		if okb and buf ~= nil and type(buffer.len) == "function" then
			need(buffer.len(buf) == #s5)
		end
	end

	-- rbx API probes moved into VM init (no GetService/Folder leak)

	need(next == refs.next and pairs == refs.pairs and setmetatable == refs.setmetatable)
	need(assert == refs.assert and error == refs.error and pcall == refs.pcall
		and select == refs.select and type == refs.type and tostring == refs.tostring
		and tonumber == refs.tonumber and rawget == refs.rawget and rawset == refs.rawset
		and string.byte == refs.stringByte and string.char == refs.stringChar
		and string.sub == refs.stringSub and table.insert == refs.tableInsert
		and math.floor == refs.mathFloor)
end
]=]

local BLOCKS = {
	[=[do local function need(v) if not v then error("",0) end end need(type(pcall)=="function") need(type(error)=="function") need(type(select)=="function") need(pcall(function() return 1 end)) end]=],
	[=[do local function need(v) if not v then error("",0) end end need(string.char(65)=="A") need(string.byte("A")==65) need(#"VM"==2) need(string.byte("A")==65 and string.char(65)=="A") end]=],
	[=[do local function need(v) if not v then error("",0) end end need(math.floor(1.9)==1) need(math.abs(-17)==17) need((7%4)==3) need(tonumber("ff",16)==255) end]=],
	[=[do local function need(v) if not v then error("",0) end end local bag={} table.insert(bag,4) table.insert(bag,5) need(#bag==2 and bag[2]==5) table.remove(bag,1) need(#bag==1 and bag[1]==5) need(rawequal(pcall,pcall)) need(select(2,"a","b")=="b") end]=],
}
function AntiTamper:apply(ast, pipeline)
	if pipeline.PrettyPrint then
		logger:warn(string.format('"%s" cannot be used with PrettyPrint, ignoring "%s"', self.Name, self.Name))
		return ast
	end
	local parser = Parser:new({ LuaVersion = Enums.LuaVersion.Lua51 })
	local parsed = parser:parse(CODE)
	local doStat = parsed.body.statements[1]
	doStat.body.scope:setParent(ast.body.scope)
	table.insert(ast.body.statements, 1, doStat)
	return ast
end

return AntiTamper
