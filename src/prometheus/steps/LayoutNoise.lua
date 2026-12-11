-- LayoutNoise: extra do-end wrappers change CFG shape before Vmify.
-- Semantic no-op. Different direction from adding more AntiTamper/Vmify passes.
local Step = require("prometheus.step")
local Ast = require("prometheus.ast")
local Scope = require("prometheus.scope")

local LayoutNoise = Step:extend()
LayoutNoise.Description = "Wraps statements in extra do-end blocks to diversify VM block layout."
LayoutNoise.Name = "Layout Noise"
LayoutNoise.SettingsDescriptor = {}

function LayoutNoise:init(_) end

function LayoutNoise:apply(ast)
	local stats = ast.body.statements
	if type(stats) ~= "table" or #stats < 1 then
		return ast
	end
	local out = {}
	for i = 1, #stats do
		local stat = stats[i]
		if stat and ast.body.scope and math.random(1, 3) ~= 1 then
			local sc = Scope:new(ast.body.scope)
			if stat.body and stat.body.scope and stat.body.scope.setParent then
				stat.body.scope:setParent(sc)
			end
			out[#out + 1] = Ast.DoStatement(Ast.Block({ stat }, sc))
		else
			out[#out + 1] = stat
		end
	end
	ast.body.statements = out
	return ast
end

return LayoutNoise
