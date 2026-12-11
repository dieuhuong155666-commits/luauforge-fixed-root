local Step = require("prometheus.step")
local Ast = require("prometheus.ast")
local visitast = require("prometheus.visitast")
local Parser = require("prometheus.parser")
local Enums = require("prometheus.enums")
local AstKind = Ast.AstKind

local DesugarLuau = Step:extend()
DesugarLuau.Description = "Lower Luau constructs and normalize generalized iteration for the VM"
DesugarLuau.Name = "Desugar Luau"
DesugarLuau.SettingsDescriptor = {}
function DesugarLuau:init(_) end

local function toRead(lhs)
	if lhs.kind == AstKind.AssignmentVariable then
		return Ast.VariableExpression(lhs.scope, lhs.id)
	end
	if lhs.kind == AstKind.AssignmentIndexing then
		return Ast.IndexExpression(lhs.base, lhs.index)
	end
	if lhs.kind == AstKind.VariableExpression or lhs.kind == AstKind.IndexExpression then
		return lhs
	end
	return lhs
end

local function bin(kind, lhs, rhs)
	if kind == AstKind.CompoundAddStatement then return Ast.AddExpression(lhs, rhs) end
	if kind == AstKind.CompoundSubStatement then return Ast.SubExpression(lhs, rhs) end
	if kind == AstKind.CompoundMulStatement then return Ast.MulExpression(lhs, rhs) end
	if kind == AstKind.CompoundDivStatement then return Ast.DivExpression(lhs, rhs) end
	if kind == AstKind.CompoundFloorDivStatement then return Ast.FloorDivExpression(lhs, rhs) end
	if kind == AstKind.CompoundModStatement then return Ast.ModExpression(lhs, rhs) end
	if kind == AstKind.CompoundPowStatement then return Ast.PowExpression(lhs, rhs) end
	if kind == AstKind.CompoundConcatStatement then return Ast.StrCatExpression(lhs, rhs) end
	return rhs
end

local compound = {
	[AstKind.CompoundAddStatement] = true,
	[AstKind.CompoundSubStatement] = true,
	[AstKind.CompoundMulStatement] = true,
	[AstKind.CompoundDivStatement] = true,
	[AstKind.CompoundFloorDivStatement] = true,
	[AstKind.CompoundModStatement] = true,
	[AstKind.CompoundPowStatement] = true,
	[AstKind.CompoundConcatStatement] = true,
}

-- The VM backend implements Lua's generic-for protocol (iterator, state,
-- control). Luau additionally permits `for k, v in table do` and `__iter`.
-- Emit one shared adapter per chunk instead of duplicating its implementation
-- at every loop; this reduces VM bootstrap size when a script has many loops.
local iteratorAdapterSource = [[
return function(_lf_gen, _lf_state, _lf_control)
    local _lf_type = type(_lf_gen)
    if _lf_type == "table" or _lf_type == "userdata" then
        local _lf_mt = getmetatable(_lf_gen)
        if type(_lf_mt) == "table" then
            local _lf_iter = rawget(_lf_mt, "__iter")
            local _lf_has_call = _lf_type == "table" and rawget(_lf_mt, "__call") ~= nil
            if _lf_iter ~= nil and not _lf_has_call then
                return _lf_iter(_lf_gen)
            end
        elseif _lf_mt ~= nil then
            -- A protected metatable is intentionally opaque to getmetatable.
            -- Preserve the original Luau generalized-for operand so Roblox's
            -- native VM can resolve __iter through its internal metatable path.
            return _lf_gen, _lf_state, _lf_control
        end
        if _lf_type == "table" then
            -- Luau visits the consecutive 1..k prefix until the first nil,
            -- then visits remaining keys through next in unspecified order.
            local _lf_limit = 0
            while rawget(_lf_gen, _lf_limit + 1) ~= nil do
                _lf_limit = _lf_limit + 1
            end
            local _lf_state2 = { limit = _lf_limit, index = 0, key = nil, array = true }
            local function _lf_next(_lf_table, _lf_s)
                if _lf_s.array then
                    _lf_s.index = _lf_s.index + 1
                    if _lf_s.index <= _lf_s.limit then
                        return _lf_s.index, rawget(_lf_table, _lf_s.index)
                    end
                    _lf_s.array = false
                end
                local _lf_key, _lf_value = next(_lf_table, _lf_s.key)
                while _lf_key ~= nil do
                    _lf_s.key = _lf_key
                    local _lf_key_type = type(_lf_key)
                    local _lf_is_prefix_key = _lf_key_type == "number"
                        and _lf_key >= 1 and _lf_key <= _lf_s.limit
                        and _lf_key % 1 == 0
                    if not _lf_is_prefix_key then
                        return _lf_key, _lf_value
                    end
                    _lf_key, _lf_value = next(_lf_table, _lf_s.key)
                end
                return nil
            end
            return _lf_next, _lf_gen, _lf_state2
        end
    end
    return _lf_gen, _lf_state, _lf_control
end
]]

local function createIteratorAdapter(rootScope)
    local parser = Parser:new({ LuaVersion = Enums.LuaVersion.Lua51, GlobalScope = rootScope })
    local helperAst = parser:parse(iteratorAdapterSource)
    local ret = helperAst.body.statements[1]
    local fn = ret and ret.args and ret.args[1]
    if not fn or fn.kind ~= AstKind.FunctionLiteralExpression then
        error("Luau generalized-iteration adapter could not be constructed", 0)
    end
    return fn
end

local function normalizeGeneralizedFor(statement, rootScope, adapterId)
    if statement.__luau_generalized_normalized or not statement.expressions or #statement.expressions == 0 then
        return
    end
    if statement.parentScope ~= rootScope then
        statement.parentScope:addReferenceToHigherScope(rootScope, adapterId)
    end
    statement.expressions = {
        Ast.FunctionCallExpression(Ast.VariableExpression(rootScope, adapterId), statement.expressions)
    }
    statement.__luau_generalized_normalized = true
end

local function walkBlock(block, rootScope, adapterId)
    if not block or not block.statements then
        return
    end

    local rewritten = {}
    for _, original in ipairs(block.statements) do
        local st = original
        if st.kind == AstKind.ForInStatement then
            normalizeGeneralizedFor(st, rootScope, adapterId)
        end

        if compound[st.kind] and st.lhs.kind == AstKind.AssignmentIndexing then
            -- Luau's indexed compound assignment evaluates the base and key
            -- exactly once, before evaluating the RHS. Lower it with fresh
            -- temporaries so the VM and host runtime preserve that ordering.
            local baseId = block.scope:addVariable()
            local indexId = block.scope:addVariable()
            rewritten[#rewritten + 1] = Ast.LocalVariableDeclaration(block.scope,
                { baseId, indexId }, { st.lhs.base, st.lhs.index })
            local baseRead = Ast.VariableExpression(block.scope, baseId)
            local indexRead = Ast.VariableExpression(block.scope, indexId)
            local baseWrite = Ast.VariableExpression(block.scope, baseId)
            local indexWrite = Ast.VariableExpression(block.scope, indexId)
            rewritten[#rewritten + 1] = Ast.AssignmentStatement({
                Ast.AssignmentIndexing(baseWrite, indexWrite)
            }, {
                bin(st.kind, Ast.IndexExpression(baseRead, indexRead), st.rhs)
            })
            st = nil
        elseif compound[st.kind] then
            rewritten[#rewritten + 1] = Ast.AssignmentStatement({ st.lhs }, {
                bin(st.kind, toRead(st.lhs), st.rhs)
            })
            st = nil
        else
            rewritten[#rewritten + 1] = st
        end

        if st then
            if st.body then walkBlock(st.body, rootScope, adapterId) end
            if st.thenBody then walkBlock(st.thenBody, rootScope, adapterId) end
            if st.elseBody then walkBlock(st.elseBody, rootScope, adapterId) end
            if st.elseifs then
                for _, e in ipairs(st.elseifs) do
                    if e.body then walkBlock(e.body, rootScope, adapterId) end
                end
            end
        else
            -- The newly emitted statements contain only expressions from the
            -- original statement and have no nested blocks to visit.
        end
    end
    block.statements = rewritten
end

function DesugarLuau:apply(ast)
    local rootScope = ast.body.scope
    local hasForIn = false
    visitast(ast, nil, function(node)
        if node.kind == AstKind.ForInStatement then hasForIn = true end
    end)

    local adapterId
    if hasForIn then
        adapterId = rootScope:addVariable()
        local adapter = createIteratorAdapter(rootScope)
        table.insert(ast.body.statements, 1,
            Ast.LocalVariableDeclaration(rootScope, { adapterId }, { adapter }))
    end

    walkBlock(ast.body, rootScope, adapterId)
    visitast(ast, nil, function(node)
        if node.kind == AstKind.FunctionDeclaration
            or node.kind == AstKind.LocalFunctionDeclaration
            or node.kind == AstKind.FunctionLiteralExpression then
            if node.body then
                walkBlock(node.body, rootScope, adapterId)
            end
        end
    end)
    return ast
end

return DesugarLuau
