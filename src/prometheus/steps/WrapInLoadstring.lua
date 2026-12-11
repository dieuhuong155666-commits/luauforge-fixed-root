-- Hybrid wrapper: split VM source into chunks, reassemble, loadstring/load.
local Step = require("prometheus.step")
local Ast = require("prometheus.ast")
local Scope = require("prometheus.scope")

local WrapInLoadstring = Step:extend()
WrapInLoadstring.Description = "Hybrid chunked loadstring wrapper"
WrapInLoadstring.Name = "Wrap in Loadstring"
WrapInLoadstring.SettingsDescriptor = {}

function WrapInLoadstring:init(_) end

function WrapInLoadstring:apply(ast, pipeline)
    return ast
end
function WrapInLoadstring._disabled(ast, pipeline)
	if not pipeline or not pipeline.unparser then
		return ast
	end
	local src = pipeline.unparser:unparse(ast)
	if type(src) ~= "string" or #src < 1 then
		return ast
	end

	local n = 1
	if #src > 800000 then
		n = 2
	end
	local parts = {}
	local size = math.ceil(#src / n)
	for i = 1, n do
		local a = (i - 1) * size + 1
		local b = math.min(#src, i * size)
		if a <= b then
			parts[#parts + 1] = src:sub(a, b)
		end
	end

	local g = ast.globalScope
	local scope = Scope:new(g)
	local _, loadstringVar = g:resolve("loadstring")
	local _, loadVar = g:resolve("load")
	scope:addReferenceToHigherScope(g, loadstringVar)
	scope:addReferenceToHigherScope(g, loadVar)

	local expr = Ast.StringExpression(parts[1] or "")
	for i = 2, #parts do
		expr = Ast.StrCatExpression(expr, Ast.StringExpression(parts[i]))
	end

	local loader = Ast.OrExpression(
		Ast.VariableExpression(g, loadstringVar),
		Ast.VariableExpression(g, loadVar)
	)
	local run = Ast.FunctionCallExpression(
		Ast.FunctionCallExpression(loader, { expr }),
		{ Ast.VarargExpression() }
	)
	ast.body = Ast.Block({
		Ast.ReturnStatement({ run }),
	}, scope)
	return ast
end

return WrapInLoadstring
