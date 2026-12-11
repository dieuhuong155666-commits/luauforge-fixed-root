local acc = 0
local function add(a, b)
	return a + b
end
local function fact(n)
	if n <= 1 then
		return 1
	end
	return n * fact(n - 1)
end
local function fold(n)
	local s = 0
	for i = 1, n do
		s = add(s, i)
	end
	return s
end
local function deep(n, k)
	if n <= 0 then
		return k
	end
	return deep(n - 1, k + n)
end
local t = { a = 1, b = 2, c = 3 }
local sumt = 0
for _, v in pairs(t) do
	sumt = sumt + v
end
local arr = { 10, 20, 30, 40 }
local suma = 0
for i = 1, #arr do
	suma = suma + arr[i]
end
local s = "xy"
s = s .. "z"
local up = 0
local function bump(x)
	up = up + x
	return up
end
bump(3)
bump(4)
local function va(...)
	return select("#", ...)
end
local closures = {}
for i = 1, 5 do
	local cap = i * 10
	closures[i] = function(d)
		return cap + d
	end
end
local cl = closures[1](1) + closures[5](2)
for i = 1, 80 do
	acc = add(acc, i)
end
print("ACC", acc)
print("FACT", fact(6))
print("FOLD", fold(20))
print("DEEP", deep(10, 0))
print("TAB", sumt)
print("ARR", suma)
print("STR", s, #s)
print("UP", up)
print("VA", va(1, nil, 3))
print("CL", cl)
print("DONE_LONG")
