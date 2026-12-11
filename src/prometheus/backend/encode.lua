-- Pack VM block ids into a small bytecode blob.

local Opcodes = require("prometheus.backend.opcodes")

local Encode = {}

local function bxor(a, b)
	local r, p = 0, 1
	a = math.floor(tonumber(a) or 0)
	b = math.floor(tonumber(b) or 0)
	if a < 0 then a = 0 end
	if b < 0 then b = 0 end
	while a > 0 or b > 0 do
		local aa, bb = a % 2, b % 2
		if aa ~= bb then
			r = r + p
		end
		a = math.floor(a / 2)
		b = math.floor(b / 2)
		p = p * 2
	end
	return r
end

function Encode.bxor(a, b)
	return bxor(a, b)
end

function Encode.pack(blocks)
	local map = Opcodes.shuffledIds(math.random)
	local key = math.random(1, 200) + 11
	local parts = { string.char(map.EXEC % 256, key % 256) }
	for _, b in ipairs(blocks or {}) do
		local id = tonumber(b.id) or 0
		if id < 0 then id = 0 end
		local x = bxor(id, key)
		local b0 = x % 256
		local b1 = math.floor(x / 256) % 256
		local b2 = math.floor(x / 65536) % 256
		parts[#parts + 1] = string.char(map.EXEC % 256, b0, b1, b2)
	end
	parts[#parts + 1] = string.char(map.HALT % 256)
	return table.concat(parts), key, map
end

function Encode.program(blocks, options)
    options = options or {}
	local map = Opcodes.shuffledIds(math.random)
	local k1 = math.random(1, 90)
	local k2 = math.random(1, 90)
	local expect = (k1 + k2) % 256
	local function bxor(a, b)
		local r, pwr = 0, 1
		a, b = a % 256, b % 256
		for _ = 1, 8 do
			if a % 2 ~= b % 2 then r = r + pwr end
			a = math.floor(a / 2)
			b = math.floor(b / 2)
			pwr = pwr * 2
		end
		return r
	end
	local parts = {
		string.char(map.SOP_BOOT % 256, k1 % 256, k2 % 256, expect),
	}
	local slots = {}
	local state = expect
	for i, b in ipairs(blocks or {}) do
		local id = tonumber(b.id) or 0
		if id < 0 then id = 0 end
		slots[id] = i
		b._lfSlot = i
		local p0 = id % 256
		local p1 = math.floor(id / 256) % 256
		local p2 = math.floor(id / 65536) % 256
		local p3 = math.floor(id / 16777216) % 256
		local slot = bxor(i, state)
		parts[#parts + 1] = string.char(map.SOP_BINDMARK % 256, p0, p1, p2, p3, slot)
		state = (state + i + p0) % 256
	end
	parts[#parts + 1] = string.char(map.SOP_SEAL % 256, #(blocks or {}) % 256)
	parts[#parts + 1] = string.char(map.HALT % 256)
	local blob = table.concat(parts)
	return blob, {
		ops = map,
        runtime = options.Runtime or "Lua51",
        atLoaderProfile = options.ATLoaderProfile or "None",
        atLoaders = (options.Runtime == "Roblox" and options.ATLoaderProfile == "CustomThreeStage") and 3 or 0,
        virtualization = options.Virtualization or "Full",
		blen = #blob,
		expect = expect,
		k1 = k1,
		k2 = k2,
		prologue = 9,
		slots = slots,
		n = #(blocks or {}),
	}
end

return Encode
