local Step = require("prometheus.step")
local Ast = require("prometheus.ast")
local visitast = require("prometheus.visitast")
local Unparser = require("prometheus.unparser")
local Parser = require("prometheus.parser")
local Enums = require("prometheus.enums")
local AstKind = Ast.AstKind

local ExtractHotNative = Step:extend()
ExtractHotNative.Name = "ExtractHotNative"
ExtractHotNative.Description = "Lift Heartbeat/Connect/update* bodies out of Vmify (native after one load)"
ExtractHotNative.SettingsDescriptor = {}
function ExtractHotNative:init(_) end

local HOT_CALL = {
	Connect = true, connect = true, Once = true,
	BindToRenderStep = true,
}
local HOT_NAME = {
	updatefly = true, update = true, onheartbeat = true,
	onrender = true, render = true, stepped = true, fly = true,
}

local function hotName(s)
	if type(s) ~= "string" then return false end
	s = string.lower(s)
	if HOT_NAME[s] then return true end
	if s:find("heartbeat", 1, true) or s:find("renderstep", 1, true) then return true end
	if s:find("update", 1, true) and (#s < 24) then return true end
	return false
end

function ExtractHotNative:apply(ast)
	local unparser = Unparser:new({ LuaVersion = Enums.LuaVersion.Lua51, PrettyPrint = false })
	local parser = Parser:new({ LuaVersion = Enums.LuaVersion.Lua51 })
	local lifted = {}

	local function liftFn(fnNode)
		local src = unparser:unparseExpression(fnNode, 0)
		if type(src) ~= "string" or #src < 8 then return nil end
		local chunk = "return (" .. src .. ")"
		local quoted = string.format("%q", chunk)
		local loadSrc = "assert((loadstring or load)(" .. quoted .. "))()"
		local ok, parsed = pcall(function()
			return parser:parse("do local _=" .. loadSrc .. " end")
		end)
		if not ok or not parsed then return nil end
		-- parsed.body.statements[1] is DoStatement with local
		local doStat = parsed.body.statements[1]
		if not doStat or not doStat.body or not doStat.body.statements[1] then return nil end
		local decl = doStat.body.statements[1]
		local expr = decl.expressions and decl.expressions[1]
		return expr
	end

	visitast(ast, nil, function(node)
		if node.kind == AstKind.PassSelfFunctionCallExpression or node.kind == AstKind.PassSelfFunctionCallStatement then
			local n = node.passSelfFunctionName
			if HOT_CALL[n] and node.args then
				for i, a in ipairs(node.args) do
					if a.kind == AstKind.FunctionLiteralExpression then
						local e = liftFn(a)
						if e then node.args[i] = e end
					end
				end
			end
		elseif node.kind == AstKind.FunctionCallExpression then
			local base = node.base
			if base and base.kind == AstKind.IndexExpression then
				local idx = base.index
				local name = idx and (idx.value or (idx.scope and idx.id and idx.scope.getVariableName and idx.scope:getVariableName(idx.id)))
				if type(name) == "string" and HOT_CALL[name] and node.args then
					for i, a in ipairs(node.args) do
						if a.kind == AstKind.FunctionLiteralExpression then
							local e = liftFn(a)
							if e then node.args[i] = e end
						end
					end
				end
			end
		elseif node.kind == AstKind.LocalFunctionDeclaration then
			local nm = node.getName and node:getName()
			if hotName(nm) then
				local fn = Ast.FunctionLiteralExpression(node.args, node.body)
				local e = liftFn(fn)
				if e then
					lifted[#lifted + 1] = { node = node, expr = e }
				end
			end
		end
		return node
	end)

	if #lifted > 0 then
		local stmts = ast.body.statements
		for i = #stmts, 1, -1 do
			for _, L in ipairs(lifted) do
				if stmts[i] == L.node then
					stmts[i] = Ast.LocalVariableDeclaration(L.node.scope, { L.node.id }, { L.expr })
				end
			end
		end
	end
	return ast
end

return ExtractHotNative
