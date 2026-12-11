-- Real macros: ENCSTR arithmetic-encodes; NO_VIRTUALIZE/ENCFUNC wrap loadstring.

local function bitop(op, a, b)
	a, b = tonumber(a) or 0, tonumber(b) or 0
	local r, p = 0, 1
	while a > 0 or b > 0 do
		local aa, bb = a % 2, b % 2
		local bit = 0
		if op == "xor" and aa ~= bb then bit = 1
		elseif op == "and" and aa == 1 and bb == 1 then bit = 1
		elseif op == "or" and (aa == 1 or bb == 1) then bit = 1
		end
		if bit == 1 then r = r + p end
		a, b, p = math.floor(a / 2), math.floor(b / 2), p * 2
	end
	return tostring(r)
end

local M = {}

local function bake_id()
	return tostring(math.random(100000, 9999999))
end

local function encode_string_lit(inner)
	-- inner includes quotes
	local q = inner:sub(1, 1)
	if q ~= '"' and q ~= "'" then
		return inner
	end
	local s = inner:sub(2, -2)
	s = s:gsub("\\n", "\n"):gsub("\\t", "\t"):gsub("\\r", "\r"):gsub('\\"', '"'):gsub("\\\\", "\\")
	local k = math.random(17, 230)
	local parts = {}
	for i = 1, #s do
		parts[#parts + 1] = tostring((s:byte(i) + k) % 256)
	end
	if #parts == 0 then
		return '""'
	end
	return string.format(
		'(function() local k=%d local t={%s} local o="" for i=1,#t do o=o..string.char((t[i]-k)%%256) end return o end)()',
		k, table.concat(parts, ",")
	)
end

local function match_call(src, name)
	local out = {}
	local i = 1
	local pat = "%f[%w_]" .. name .. "%s*%("
	while true do
		local a, b = src:find(pat, i)
		if not a then
			break
		end
		local p = b
		local depth = 1
		while p < #src and depth > 0 do
			p = p + 1
			local c = src:sub(p, p)
			if c == "(" then
				depth = depth + 1
			elseif c == ")" then
				depth = depth - 1
			end
		end
		if depth == 0 then
			out[#out + 1] = { a, p, src:sub(b + 1, p - 1) }
			i = p + 1
		else
			break
		end
	end
	return out
end

local function wrap_load(expr)
	local escaped = expr:gsub("\\", "\\\\"):gsub('"', '\\"'):gsub("\n", "\\n"):gsub("\r", "\\r")
	return 'assert((loadstring or load)("return (" .. "' .. escaped .. '" .. ")"))()'
end

local function wrap_hotpaths(src)
	local names = { ":Connect(", ":connect(", ".Connect(", ".connect(" }
	local i = 1
	local out = {}
	while i <= #src do
		local best, kind = nil, nil
		for _, n in ipairs(names) do
			local a = src:find(n, i, true)
			if a and (not best or a < best) then
				best, kind = a, n
			end
		end
		if not best then
			out[#out + 1] = src:sub(i)
			break
		end
		out[#out + 1] = src:sub(i, best + #kind - 1)
		local p = best + #kind
		local depth = 1
		while p <= #src and depth > 0 do
			local c = src:sub(p, p)
			if c == "(" then depth = depth + 1
			elseif c == ")" then depth = depth - 1
			end
			if depth > 0 then p = p + 1 end
		end
		local inner = src:sub(best + #kind, p - 1)
		if inner:find("LF_NO_VIRTUALIZE", 1, true) or inner:find("LPH_NO_VIRTUALIZE", 1, true) then
			out[#out + 1] = inner
		elseif inner:find("%f[%w_]function%f[%W]") then
			out[#out + 1] = "LF_NO_VIRTUALIZE(" .. inner .. ")"
		else
			out[#out + 1] = inner
		end
		i = p
	end
	return table.concat(out)
end

function M.expand(src)
	if type(src) ~= "string" then
		return src
	end
	if src:sub(-1) ~= "\n" then
		src = src .. "\n"
	end
	src = src:gsub("%-%-%[%[LF_BLOCK_BEGIN%]%].-%-%-%[%[LF_BLOCK_END%]%]", "")
	src = src:gsub("%-%-#LF_SKIP_START.-%-%-#LF_SKIP_END", "")

	-- ENCSTR / LPH_ENCSTR real encode
	src = src:gsub("%f[%w_]LPH_ENCSTR%s*%((%b\"\")%)", encode_string_lit)
	src = src:gsub("%f[%w_]LF_ENCSTR%s*%((%b\"\")%)", encode_string_lit)
	src = src:gsub("%f[%w_]LF_STR%s*%((%b\"\")%)", encode_string_lit)

	-- Force VM: NO_VIRTUALIZE/ENCFUNC keep inner AST, no loadstring escape.
	local function apply_keep(name)
		local hits = match_call(src, name)
		for i = #hits, 1, -1 do
			local a, p, inner = hits[i][1], hits[i][2], hits[i][3]
			inner = inner:match("^%s*(.-)%s*$")
			src = src:sub(1, a - 1) .. "(" .. inner .. ")" .. src:sub(p + 1)
		end
	end
	apply_keep("LPH_NO_VIRTUALIZE")
	apply_keep("LF_NO_VIRTUALIZE")
	apply_keep("LPH_ENCFUNC")
	apply_keep("LF_ENCFUNC")

	local line = 0
	src = src:gsub("([^\n]*)\n", function(row)
		line = line + 1
		row = row:gsub("%f[%w_]LF_LINE%f[%W]", tostring(line))
		row = row:gsub("%f[%w_]LPH_LINE%f[%W]", tostring(line))
		row = row:gsub("%f[%w_]LF_FILE%f[%W]", '"api-input.lua"')
		return row .. "\n"
	end)
	src = src:gsub("%f[%w_]LF_CRASH%s*%(%s*%)", 'error("", 0)')
	src = src:gsub("%f[%w_]LPH_CRASH%s*%(%s*%)", 'error("", 0)')
	src = src:gsub("%f[%w_]LF_DETECT%s*%(%s*%)", 'error("", 0)')
	src = src:gsub("%f[%w_]LF_CRASH%s*%(%s*(\"[^\"]*\")%s*%)", "error(%1, 0)")
	src = src:gsub("%f[%w_]LPH_CRASH%s*%(%s*(\"[^\"]*\")%s*%)", "error(%1, 0)")
	src = src:gsub("%f[%w_]LF_ASSERT%s*%((.-)%)", "assert(%1)")
	src = src:gsub("%f[%w_]LPH_ASSERT%s*%((.-)%)", "assert(%1)")
	src = src:gsub("%f[%w_]LF_JIT_ULTRA%s*%(%s*%)", "nil")
	src = src:gsub("%f[%w_]LPH_JIT_ULTRA%s*%(%s*%)", "nil")
	src = src:gsub("%f[%w_]LF_JIT_MAX%s*%(%s*%)", "nil")
	src = src:gsub("%f[%w_]LPH_JIT_MAX%s*%(%s*%)", "nil")
	src = src:gsub("%f[%w_]LF_JIT%s*%(%s*%)", "nil")
	src = src:gsub("%f[%w_]LPH_JIT%s*%(%s*%)", "nil")
	src = src:gsub("%f[%w_]LF_HOOK_FIX%s*%(%s*%)", "nil")
	src = src:gsub("%f[%w_]LPH_HOOK_FIX%s*%(%s*%)", "nil")
	src = src:gsub("%f[%w_]LPH_NO_UPVALUES%s*%(%s*%)", "nil")
	src = src:gsub("%f[%w_]LF_ENCNUM%s*%(([%d%.]+)%)", function(n)
		local k = math.random(4, 80)
		return string.format("((%s+%d)-%d)", n, k, k)
	end)
	src = src:gsub("%f[%w_]LPH_ENCNUM%s*%(([%d%.]+)%)", function(n)
		local k = math.random(4, 80)
		return string.format("((%s+%d)-%d)", n, k, k)
	end)
	src = src:gsub("%f[%w_]LPH_IF%s*%((.-),(.-),(.-)%)", "((%1) and (%2) or (%3))")
	src = src:gsub("%f[%w_]LF_IF%s*%((.-),(.-),(.-)%)", "((%1) and (%2) or (%3))")
	src = src:gsub("%f[%w_]LPH_AND%s*%((.-),(.-)%)", "((%1) and (%2))")
	src = src:gsub("%f[%w_]LF_AND%s*%((.-),(.-)%)", "((%1) and (%2))")
	src = src:gsub("%f[%w_]LPH_OR%s*%((.-),(.-)%)", "((%1) or (%2))")
	src = src:gsub("%f[%w_]LF_OR%s*%((.-),(.-)%)", "((%1) or (%2))")
	src = src:gsub("%f[%w_]LPH_NOT%s*%((.-)%)", "(not (%1))")
	src = src:gsub("%f[%w_]LF_NOT%s*%((.-)%)", "(not (%1))")
	src = src:gsub("%f[%w_]LPH_XOR%s*%((%d+)%s*,%s*(%d+)%)", function(a,b)
			local x,y=tonumber(a) or 0, tonumber(b) or 0
			local r,p=0,1
			while x>0 or y>0 do
				local aa,bb=x%2,y%2
				if aa~=bb then r=r+p end
				x,y,p=math.floor(x/2),math.floor(y/2),p*2
			end
			return tostring(r)
		end)
		src = src:gsub("%f[%w_]LF_XOR%s*%((%d+)%s*,%s*(%d+)%)", function(a,b)
			local x,y=tonumber(a) or 0, tonumber(b) or 0
			local r,p=0,1
			while x>0 or y>0 do
				local aa,bb=x%2,y%2
				if aa~=bb then r=r+p end
				x,y,p=math.floor(x/2),math.floor(y/2),p*2
			end
			return tostring(r)
		end)
	src = src:gsub("%f[%w_]LF_NUM%s*%((.-)%)", "(%1)")
	src = src:gsub("%f[%w_]LF_OBFUSCATED%f[%W]", "true")
	src = src:gsub("%f[%w_]LPH_OBFUSCATED%f[%W]", "true")
	src = src:gsub("%f[%w_]LF_STRONG%f[%W]", "true")
	src = src:gsub("%f[%w_]LF_TRUE%f[%W]", "true")
	src = src:gsub("%f[%w_]LF_FALSE%f[%W]", "false")
	src = src:gsub("%f[%w_]LF_NIL%f[%W]", "nil")
	src = src:gsub("%f[%w_]LF_VERSION%f[%W]", '"LuauForge"')
	src = src:gsub("%f[%w_]LPH_VERSION%f[%W]", '"LuauForge"')
	src = src:gsub("%f[%w_]LF_PLATFORM%f[%W]", '"luau"')
	src = src:gsub("%f[%w_]LF_WATERMARK%f[%W]", '"LuauForge"')
	src = src:gsub("%f[%w_]LPH_WATERMARK%f[%W]", '"LuauForge"')
	src = src:gsub("%f[%w_]LF_ID%s*%(%s*%)", function() return bake_id() end)
	src = src:gsub("%f[%w_]LPH_ID%s*%(%s*%)", function() return bake_id() end)
	src = src:gsub("%f[%w_]LF_RANDOM%s*%(%s*%)", function()
		return tostring(math.random(1, 1000000))
	end)

	src = src:gsub("%f[%w_]LPH_BAND%s*%((%d+)%s*,%s*(%d+)%)", function(a,b) return bitop("and", a, b) end)
	src = src:gsub("%f[%w_]LF_BAND%s*%((%d+)%s*,%s*(%d+)%)", function(a,b) return bitop("and", a, b) end)
	src = src:gsub("%f[%w_]LPH_BOR%s*%((%d+)%s*,%s*(%d+)%)", function(a,b) return bitop("or", a, b) end)
	src = src:gsub("%f[%w_]LF_BOR%s*%((%d+)%s*,%s*(%d+)%)", function(a,b) return bitop("or", a, b) end)
	src = src:gsub("%f[%w_]LPH_SHL%s*%((%d+)%s*,%s*(%d+)%)", function(a,b)
		return tostring((tonumber(a) or 0) * (2 ^ (tonumber(b) or 0)))
	end)
	src = src:gsub("%f[%w_]LPH_SHR%s*%((%d+)%s*,%s*(%d+)%)", function(a,b)
		return tostring(math.floor((tonumber(a) or 0) / (2 ^ (tonumber(b) or 0))))
	end)
	src = src:gsub("%f[%w_]LPH_MIN%s*%((%-?%d+)%s*,%s*(%-?%d+)%)", function(a,b)
		a,b=tonumber(a),tonumber(b); return tostring(a<b and a or b)
	end)
	src = src:gsub("%f[%w_]LPH_MAX%s*%((%-?%d+)%s*,%s*(%-?%d+)%)", function(a,b)
		a,b=tonumber(a),tonumber(b); return tostring(a>b and a or b)
	end)
	src = src:gsub("%f[%w_]LPH_LEN%s*%((%b\"\")%)", function(s)
		return tostring(#s-2)
	end)
	src = src:gsub("%f[%w_]LPH_BOOL%s*%((.-)%)", "(not not (%1))")
	src = src:gsub("%f[%w_]LF_BOOL%s*%((.-)%)", "(not not (%1))")

	src = src:gsub("%f[%w_]LPH_CLAMP%s*%((%-?%d+)%s*,%s*(%-?%d+)%s*,%s*(%-?%d+)%)", function(v,a,b)
		v,a,b=tonumber(v),tonumber(a),tonumber(b)
		if v < a then return tostring(a) end
		if v > b then return tostring(b) end
		return tostring(v)
	end)
	src = src:gsub("%f[%w_]LPH_ABS%s*%((%-?%d+)%)", function(n)
		return tostring(math.abs(tonumber(n) or 0))
	end)
	src = src:gsub("%f[%w_]LPH_FLAT%s*%((.-)%)", "(%1)")
	src = src:gsub("%f[%w_]LF_FLAT%s*%((.-)%)", "(%1)")
	src = src:gsub("%f[%w_]LPH_FAST%s*%(%s*%)", "nil")

	src = src:gsub("%f[%w_]LPH_MOD%s*%((%-?%d+)%s*,%s*(%-?%d+)%)", function(a,b)
		a,b=tonumber(a) or 0, tonumber(b) or 1
		if b == 0 then return "0" end
		return tostring(a % b)
	end)
	src = src:gsub("%f[%w_]LPH_POW%s*%((%-?%d+)%s*,%s*(%-?%d+)%)", function(a,b)
		return tostring((tonumber(a) or 0) ^ (tonumber(b) or 0))
	end)
	src = src:gsub("%f[%w_]LPH_EQ%s*%((.-),(.-)%)", "((%1)==(%2))")
	src = src:gsub("%f[%w_]LPH_NE%s*%((.-),(.-)%)", "((%1)~=(%2))")
	src = src:gsub("%f[%w_]LPH_GT%s*%((.-),(.-)%)", "((%1)>(%2))")
	src = src:gsub("%f[%w_]LPH_LT%s*%((.-),(.-)%)", "((%1)<(%2))")
	src = src:gsub("%f[%w_]LPH_GE%s*%((.-),(.-)%)", "((%1)>=(%2))")
	src = src:gsub("%f[%w_]LPH_LE%s*%((.-),(.-)%)", "((%1)<=(%2))")
	src = src:gsub("%f[%w_]LPH_PICK%s*%((.-),(.-),(.-)%)", "((%1) and (%2) or (%3))")
	src = src:gsub("%f[%w_]LPH_TERN%s*%((.-),(.-),(.-)%)", "((%1) and (%2) or (%3))")
	src = src:gsub("%f[%w_]LPH_ONCE%s*%((.-)%)", "(%1)")
	src = src:gsub("%f[%w_]LPH_IDENT%s*%((.-)%)", "(%1)")
	src = src:gsub("%f[%w_]LF_MOD%s*%((%-?%d+)%s*,%s*(%-?%d+)%)", function(a,b)
		a,b=tonumber(a) or 0, tonumber(b) or 1
		if b == 0 then return "0" end
		return tostring(a % b)
	end)


	src = src:gsub("%f[%w_]LPH_FLOOR%s*%((%-?[%d%.]+)%)", function(n)
		return tostring(math.floor(tonumber(n) or 0))
	end)
	src = src:gsub("%f[%w_]LPH_CEIL%s*%((%-?[%d%.]+)%)", function(n)
		return tostring(math.ceil(tonumber(n) or 0))
	end)
	src = src:gsub("%f[%w_]LPH_SIGN%s*%((%-?[%d%.]+)%)", function(n)
		n = tonumber(n) or 0
		if n > 0 then return "1" end
		if n < 0 then return "-1" end
		return "0"
	end)
	return src
end

return M
