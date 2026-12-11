local x = 0
x += 5
for i = 1, 6 do
	if i == 3 then
		continue
	end
	x += i
end
print("LUAU", x)
print("DONE_LUAU")
