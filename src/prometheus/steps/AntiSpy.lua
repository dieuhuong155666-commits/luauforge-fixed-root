local Step = require("prometheus.step")
local Parser = require("prometheus.parser")
local Enums = require("prometheus.enums")
local RandomStrings = require("prometheus.randomStrings")

local AntiSpy = Step:extend()
AntiSpy.Description = "Decoy Instance.new only (no GetService namecall for dumpers to harvest)."
AntiSpy.Name = "Anti Spy"
AntiSpy.SettingsDescriptor = {}
function AntiSpy:init(_) end

local function decoyBlock()
	return [[
do
	pcall(function()
		local I = Instance
		if type(I) == "table" or type(I) == "userdata" then
			local nw = I.new
			if type(nw) == "function" then
				local o = nw("Folder")
				if o then
					pcall(function() o.Parent = nil end)
					pcall(function() o:Destroy() end)
				end
			end
		end
	end)
end
]]
end

function AntiSpy:apply(ast)
	for _ = 1, 2 do
		local parsed = Parser:new({ LuaVersion = Enums.LuaVersion.Lua51 }):parse(decoyBlock())
		local st = parsed.body.statements[1]
		st.body.scope:setParent(ast.body.scope)
		table.insert(ast.body.statements, 1, st)
	end
	return ast
end

return AntiSpy
