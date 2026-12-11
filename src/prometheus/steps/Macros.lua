-- LuauForge macros: LF_* and LPH_* expanded before other steps.
local Step = require("prometheus.step")
local Ast = require("prometheus.ast")
local visitast = require("prometheus.visitast")
local AstKind = Ast.AstKind

local Macros = Step:extend()
Macros.Description = "Expand LF_/LPH_ macros"
Macros.Name = "Macros"
Macros.SettingsDescriptor = {}

function Macros:init(_) end

local CRASH = {
	LF_CRASH = true, LPH_CRASH = true, LF_DETECT = true,
}
local NOP = {
	LF_NOP = true, LPH_NOP = true, LF_NO_VIRTUALIZE = true,
	LPH_NO_VIRTUALIZE = true, LF_JIT = true, LPH_JIT = true,
	LF_HOOK_FIX = true, LPH_HOOK_FIX = true,
}
local LINE = {
	LF_LINE = true, LPH_LINE = true,
}

local function nameOf(node)
	if not node then return nil end
	if node.kind == AstKind.VariableExpression then
		return node.scope:getVariableName(node.id)
	end
	return nil
end

function Macros:apply(ast)
	local _, errVar = ast.globalScope:resolve("error")
	visitast(ast, nil, function(node, data)
		if node.kind == AstKind.FunctionCallExpression or node.kind == AstKind.FunctionCallStatement then
			local nm = nameOf(node.base)
			if nm and CRASH[nm] then
				node.base = Ast.VariableExpression(ast.globalScope, errVar)
				node.args = { Ast.StringExpression(""), Ast.NumberExpression(0) }
			elseif nm and NOP[nm] then
				if node.kind == AstKind.FunctionCallStatement then
					node.kind = AstKind.DoStatement
					node.body = Ast.Block({}, ast.body.scope)
					node.args = nil
					node.base = nil
				else
					-- keep as (nil)
				end
			elseif nm and (nm == "LF_ENCNUM" or nm == "LPH_ENCNUM") and node.args and node.args[1] then
				-- leave numeric arg; NumbersToExpressions will encode it
			end
		elseif node.kind == AstKind.VariableExpression then
			local nm = nameOf(node)
			if nm and LINE[nm] then
				-- cannot easily swap node type in visit; skip
			end
		end
	end)
	return ast
end

return Macros
