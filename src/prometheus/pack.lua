local M = {}

local MARK = string.char(1)

local function tokens(s)
	local freq = {}
	for w in s:gmatch("[_%w][_%w]+") do
		if #w >= 4 then
			freq[w] = (freq[w] or 0) + 1
		end
	end
	local list = {}
	for w, c in pairs(freq) do
		local save = (c - 1) * (#w - 2) - (#w + 3)
		if save > 40 then
			list[#list + 1] = { w = w, c = c, save = save }
		end
	end
	table.sort(list, function(a, b) return a.save > b.save end)
	local dict = {}
	for i = 1, math.min(128, #list) do
		dict[#dict + 1] = list[i].w
	end
	table.sort(dict, function(a, b) return #a > #b end)
	return dict
end

local function encode_src(src, dict)
	local out = src
	for i, w in ipairs(dict) do
		out = out:gsub(w, MARK .. string.char(64 + i), 1e9)
	end
	return out
end

local function longlit(s)
	local n = 0
	local close
	repeat
		close = "]" .. string.rep("=", n) .. "]"
		n = n + 1
	until not s:find(close, 1, true)
	local open = "[" .. string.rep("=", n - 1) .. "["
	return open .. s .. close
end

function M.wrap(src)
	if type(src) ~= "string" or #src < 400 then
		return src, false, #src, #src
	end
	local dict = tokens(src)
	if #dict == 0 then
		return src, false, #src, #src
	end
	local body = encode_src(src, dict)
	local dlit = {}
	for _, w in ipairs(dict) do
		dlit[#dlit + 1] = string.format("%q", w)
	end
	local head = "local __d={" .. table.concat(dlit, ",") .. "}\n"
	head = head .. "local __s=" .. longlit(body) .. "\n"
	head = head .. "for __i=#__d,1,-1 do local __p=string.char(1,64+__i) local __a, __b={}, 1 while true do local __x,__y=__s:find(__p,__b,true) if not __x then break end __a[#__a+1]=__s:sub(__b,__x-1) __a[#__a+1]=__d[__i] __b=__y+1 end __a[#__a+1]=__s:sub(__b) __s=table.concat(__a) end\n"
	head = head .. "return (loadstring or load)(__s)(...)\n"
	if #head >= #src * 0.98 then
		return src, false, #src, #src
	end
	return head, true, #src, #head
end


local SYM = { [0] = " ", [1] = "\t", [2] = string.char(11), [3] = string.char(12) }

function M.hardvm(src)
	if type(src) ~= "string" or #src < 200 then
		return src, false
	end
	local k = "#('LUAUFORGE')+#('VM')+#('X')"
	local out = "local __H={}\n"
	out = out .. "__H[" .. k .. "]=(function(...)\n" .. src .. "\nend)\n"
	out = out .. "local __i=" .. k .. "\n"
	out = out .. "local __fn=__H[__i]\n"
	out = out .. "if type(__fn)~='function' then return end\n"
	out = out .. "return __fn(...)\n"
	return out, true
end

function M.wswrap(src)
	if type(src) ~= "string" or #src < 200 then
		return src, false
	end
	local k1, k2, k3 = #"LUAUFORGE", #"VM", #"RBX"
	local xored = {}
	for i = 1, #src do
		xored[#xored + 1] = string.char((src:byte(i) + k1 + k2 + k3) % 256)
	end
	src = table.concat(xored)
	local n = #src
	local a1, a2 = math.floor(n / 3), math.floor(2 * n / 3)
	local function enc(s)
		local parts = {}
		for i = 1, #s do
			local b = s:byte(i)
			parts[#parts + 1] = SYM[math.floor(b / 64) % 4]
			parts[#parts + 1] = SYM[math.floor(b / 16) % 4]
			parts[#parts + 1] = SYM[math.floor(b / 4) % 4]
			parts[#parts + 1] = SYM[b % 4]
		end
		return table.concat(parts)
	end
	local c1, c2, c3 = enc(src:sub(1, a1)), enc(src:sub(a1 + 1, a2)), enc(src:sub(a2 + 1))
	local w1,w2,w3 = "_a"..math.random(10,99), "_b"..math.random(10,99), "_c"..math.random(10,99)
	local dec = "local __k=#('LUAUFORGE')+ #('VM')+ #('RBX')\n"
	dec = dec .. "local "..w1.."=[[W" .. c1 .. "]]\n"
	dec = dec .. "local "..w2.."=[[W" .. c2 .. "]]\n"
	dec = dec .. "local "..w3.."=[[W" .. c3 .. "]]\n"
	dec = dec .. "local function __dec(w) local o,b,n,v,k={},{},0,0,0 local u=unpack or table.unpack for i=2,#w do local c=w:byte(i) local d=(c==32 and 0) or (c==9 and 1) or (c==11 and 2) or (c==12 and 3) if d then v=v*4+d n=n+1 if n==4 then k=k+1 b[k]=v n=0 v=0 if k==64 then o[#o+1]=string.char(u(b,1,k)) k=0 end end end end if k>0 then o[#o+1]=string.char(u(b,1,k)) end return table.concat(o) end\n"
	dec = dec .. "if #"..w1.."<8 or #"..w2.."<8 or #"..w3.."<8 then return end\n"
	dec = dec .. "local __raw=__dec("..w1..")..__dec("..w2..")..__dec("..w3..")\n"
	dec = dec .. "local __out,__bat,__bk={}, {}, 0\n"
	dec = dec .. "local __u=unpack or table.unpack\n"
	dec = dec .. "for __i=1,#__raw do __bk=__bk+1 __bat[__bk]=(__raw:byte(__i)-__k)%256 if __bk==64 then __out[#__out+1]=string.char(__u(__bat,1,__bk)) __bk=0 end end\n"
	dec = dec .. "if __bk>0 then __out[#__out+1]=string.char(__u(__bat,1,__bk)) end\n"
	dec = dec .. "local __src=table.concat(__out)\n"
	dec = dec .. "local __fn=(loadstring or load)(__src)\n"
	dec = dec .. "if type(__fn)~='function' then return end\n"
	dec = dec .. "return __fn(...)\n"
	return dec, true
end


function M.multivm(src)
	if type(src) ~= "string" or #src < 80 then
		return src, false
	end
	local function layer(inner, tag)
		local k1 = math.random(3, 40)
		local k2 = math.random(3, 40)
		local expect = (k1 + k2) % 256
		local LOADADD = math.random(11, 30)
		local NOP = LOADADD + math.random(2, 5)
		local CHKCALL = NOP + math.random(2, 6)
		local blob = string.char(LOADADD, k1, k2, NOP, CHKCALL, expect)
		local key = "#('" .. tag .. "')+#('VM')+#('RBX')"
		local decoy = math.random(90, 500)
		return table.concat({
			"local __H,__D,__F={},{},{}",
			"local __nk=(string.byte('A')==65 and string.char(65)=='A' and #('VM')==2) and 0 or 9",
			"__D[" .. decoy .. "]=function() return nil end",
			"__F[" .. (decoy + 3) .. "]=function() return 0 end",
			"__H[" .. key .. "+__nk]=(function(...)",
			inner,
			"end)",
			"local __bc=" .. string.format("%q", blob),
			"local __pc,__r1,__r2=1,0,0",
			"while __pc<=#__bc do",
			"local __op=__bc:byte(__pc) __pc=__pc+1",
			"if __op==" .. LOADADD .. " then __r1=__bc:byte(__pc) __r2=__bc:byte(__pc+1) __r1=__r1+__r2 __pc=__pc+2",
			"elseif __op==" .. NOP .. " then",
			"elseif __op==" .. CHKCALL .. " then if (__r1%256)~=__bc:byte(__pc) or __nk~=0 then return end __pc=__pc+1 local __fn=__H[" .. key .. "+__nk] if type(__fn)~='function' or __fn==__D[" .. decoy .. "] or __fn==__F[" .. (decoy + 3) .. "] then return end return __fn(...)",
			"else return end",
			"end",
		}, "\n")
	end
	local a = layer(src, "LUAUFORGE")
	return layer(a, "LFVM"), true
end

return M

