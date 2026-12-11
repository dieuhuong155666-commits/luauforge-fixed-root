-- Fetch/decode/execute loop. Slot is recovered only if XOR ran.

local Ast = require("prometheus.ast")
local Scope = require("prometheus.scope")
local Parser = require("prometheus.parser")
local Enums = require("prometheus.enums")
local RobloxAT = require("prometheus.backend.roblox_at")
local AstKind = Ast.AstKind

local M = {}

local function neq(a, b)
	return Ast.NotEqualsExpression(a, b)
end

local function registerOuter(self, value)
    local id = self.scope:addVariable()
    self.lfOuterInitializers = self.lfOuterInitializers or {}
    table.insert(self.lfOuterInitializers, { id = id, value = value })
    return id
end

local function bytecodeHash(value)
    local h = 5381
    for i = 1, #value do
        h = (h * 33 + string.byte(value, i)) % 2147483647
    end
    return h
end

function M.installAT(self, stats)
    if self.lfATInjected or self.runtime ~= "Roblox" or self.atLoaderProfile ~= "CustomThreeStage" then
        return
    end

    local cs = self.containerFuncScope
    if not cs then return end

    -- The runtime checker is a closure: its baseline and API references survive
    -- calls, while the expensive Path2D profile is sampled only every 16 AT
    -- checkpoints (the cheap checkpoint still runs at the VM's normal cadence).
    local samples = RobloxAT.samples()
    local sample = samples[math.random(1, #samples)]
    local loaders = {
        [=[do
            local _env = (type(getfenv) == "function" and getfenv(0)) or _G
            if type(_env) ~= "table" then return end
            local _type, _pcall, _error = _env["type"], _env["pcall"], _env["error"]
            local _select, _tostring = _env["select"], _env["tostring"]
            local _string = _env["string"]
            if _type(_type) ~= "function" or _type(_pcall) ~= "function" or _type(_error) ~= "function"
                or _type(_select) ~= "function" or _type(_tostring) ~= "function" or _type(_string) ~= "table" then
                return
            end
            local _ok, _value = _pcall(function() return 9137 end)
            if not _ok or _value ~= 9137 then return end
            local _ok2, _err = _pcall(function() _error("lf-integrity-probe", 0) end)
            if _ok2 or _type(_err) ~= "string"
                or _string.find(_err, "lf-integrity-probe", 1, true) == nil then
                return
            end
            if _string.byte(_string.char(76, 70), 2) ~= 70
                or _select(2, "a", "b") ~= "b"
                or _tostring(37) ~= "37" then
                return
            end
        end]=],
        [=[do
            local _env = (type(getfenv) == "function" and getfenv(0)) or _G
            if type(_env) ~= "table" then return end
            local _table = _env["table"]
            if type(_table) ~= "table" then return end
            local _insert, _remove, _concat = _table.insert, _table.remove, _table.concat
            local _setmeta, _getmeta = _env["setmetatable"], _env["getmetatable"]
            if type(_insert) ~= "function" or type(_remove) ~= "function"
                or type(_concat) ~= "function" or type(_setmeta) ~= "function"
                or type(_getmeta) ~= "function" then
                return
            end
            local _items = {}
            _insert(_items, "11")
            _insert(_items, "29")
            if #_items ~= 2 or _items[2] ~= "29" then return end
            if _remove(_items, 1) ~= "11" or _concat(_items, ",") ~= "29" then return end
            local _captured = 4
            local _closure = function(delta)
                _captured = _captured + delta
                return _captured
            end
            if _closure(3) ~= 7 or _closure(2) ~= 9 then return end
            local _mt = { __index = function(_, key) return "lf:" .. key end }
            local _obj = _setmeta({}, _mt)
            if _obj.missing ~= "lf:missing" or _getmeta(_obj) ~= _mt then return end
            local _count, _first, _middle, _last = (function(...)
                return select("#", ...), ...
            end)("head", nil, "tail")
            if _count ~= 3 or _first ~= "head" or _middle ~= nil or _last ~= "tail" then
                return
            end
        end]=],
        [=[do
            local _env = (type(getfenv) == "function" and getfenv(0)) or _G
            if type(_env) ~= "table" then return end
            local _game, _instance, _typeof = _env["game"], _env["Instance"], _env["typeof"]
            local _type, _pcall = _env["type"] or type, _env["pcall"] or pcall
            if _game == nil or _type(_typeof) ~= "function" or _type(_pcall) ~= "function"
                or _type(_instance) ~= "table" or _type(_instance["new"]) ~= "function" then
                return
            end
            local _ok, _kind = _pcall(_typeof, _game)
            if not _ok or _kind ~= "Instance" then return end
            local _ok2, _getService = _pcall(function() return _game["GetService"] end)
            if not _ok2 or _type(_getService) ~= "function" then return end
        end]=],
    }
    table.insert(loaders, RobloxAT.runtimeSource(sample))

    if type(self.lfBytecode) == "string" then
        local hashSource = string.format([=[do
            if type(blob) ~= "string" or #blob ~= %d then return end
            local _h = 5381
            for _i = 1, #blob do
                _h = (_h * 33 + string.byte(blob, _i)) %% 2147483647
            end
            if _h ~= %d then return end
        end]=], #self.lfBytecode, bytecodeHash(self.lfBytecode))
        table.insert(loaders, hashSource)
    end

    local factoryScope = Scope:new(self.scope)
    local baselineVar = factoryScope:addVariable("_lfBaseline")
    local callsVar = factoryScope:addVariable("_lfCalls")
    local refsVar = factoryScope:addVariable("_lfRefs")
    local checkSource = "return function(blob)\n"
        .. "local _lfCheckOk, _lfCheckResult = pcall(function()\n"
        .. table.concat(loaders, "\n")
        .. "\nreturn true\nend)\n"
        .. "return _lfCheckOk and _lfCheckResult == true\nend"
    local parsed = Parser:new({
        LuaVersion = Enums.LuaVersion.Lua51,
        GlobalScope = factoryScope,
    }):parse(checkSource)
    local returnedFunction = parsed.body.statements[1]
    assert(returnedFunction and returnedFunction.kind == AstKind.ReturnStatement,
        "failed to construct Roblox AT closure")
    local checkFunction = returnedFunction.args[1]
    local factoryBody = Ast.Block({
        Ast.LocalVariableDeclaration(factoryScope, { baselineVar, callsVar, refsVar }, {
            Ast.NilExpression(), Ast.NumberExpression(0), Ast.NilExpression()
        }),
        Ast.ReturnStatement({ checkFunction }),
    }, factoryScope)
    local atCheckInitializer = Ast.FunctionCallExpression(
        Ast.FunctionLiteralExpression({}, factoryBody), {}
    )
    local atCheckVar = registerOuter(self, atCheckInitializer)
    local atPassedVar = registerOuter(self, Ast.BooleanExpression(false))
    local atCounterVar = registerOuter(self, Ast.NumberExpression(0))

    cs:addReferenceToHigherScope(self.scope, atPassedVar, 1)

    local poisonString = "__LF_AT_POISON_" .. tostring(bytecodeHash(tostring(self.lfBytecode or "") .. tostring(math.random(1, 2147483646))))
    local function poisonAssignments(scope)
        scope:addReferenceToHigherScope(cs, self.posVar, 1)
        local assignments = {
            Ast.AssignmentStatement({ Ast.AssignmentVariable(cs, self.posVar) }, { Ast.NilExpression() }),
        }
        if self.lfBytecodeVar then
            scope:addReferenceToHigherScope(cs, self.lfBytecodeVar, 1)
            assignments[#assignments + 1] = Ast.AssignmentStatement({
                Ast.AssignmentVariable(cs, self.lfBytecodeVar)
            }, { Ast.StringExpression(poisonString) })
        end
        return assignments
    end

    local function checkCall()
        local blobExpr = self.lfBytecodeVar
            and Ast.VariableExpression(cs, self.lfBytecodeVar)
            or Ast.NilExpression()
        return Ast.FunctionCallExpression(Ast.VariableExpression(self.scope, atCheckVar), { blobExpr })
    end
    local function poisonIfFailed(scope)
        scope:addReferenceToHigherScope(self.scope, atCheckVar, 1)
        local failedStats = poisonAssignments(scope)
        table.insert(failedStats, Ast.ReturnStatement({}))
        local failed = Ast.IfStatement(
            Ast.NotExpression(checkCall()),
            Ast.Block(failedStats, scope),
            {},
            nil
        )
        return failed
    end

    local firstScope = Scope:new(cs)
    firstScope:addReferenceToHigherScope(self.scope, atPassedVar, 1)
    firstScope:addReferenceToHigherScope(self.scope, atCounterVar, 1)
    local firstStats = { poisonIfFailed(Scope:new(firstScope)) }
    table.insert(firstStats, Ast.AssignmentStatement({
        Ast.AssignmentVariable(self.scope, atPassedVar)
    }, { Ast.BooleanExpression(true) }))
    table.insert(firstStats, Ast.AssignmentStatement({
        Ast.AssignmentVariable(self.scope, atCounterVar)
    }, { Ast.NumberExpression(0) }))
    local firstBody = Ast.Block(firstStats, firstScope)

    local periodicScope = Scope:new(self.whileScope or cs)
    periodicScope:addReferenceToHigherScope(self.scope, atPassedVar, 1)
    periodicScope:addReferenceToHigherScope(self.scope, atCounterVar, 1)
    local dueScope = Scope:new(periodicScope)
    dueScope:addReferenceToHigherScope(self.scope, atCheckVar, 1)
    dueScope:addReferenceToHigherScope(self.scope, atCounterVar, 1)
    if self.lfBytecodeVar then dueScope:addReferenceToHigherScope(cs, self.lfBytecodeVar, 1) end
    local dueFailureScope = Scope:new(dueScope)
    dueFailureScope:addReferenceToHigherScope(self.scope, atPassedVar, 1)
    local dueStats = {
        Ast.AssignmentStatement({ Ast.AssignmentVariable(self.scope, atPassedVar) }, { Ast.BooleanExpression(false) }),
    }
    for _, statement in ipairs(poisonAssignments(dueFailureScope)) do
        table.insert(dueStats, statement)
    end
    table.insert(dueStats, Ast.ReturnStatement({}))
    local dueBody = Ast.Block({
        Ast.AssignmentStatement({ Ast.AssignmentVariable(self.scope, atCounterVar) }, { Ast.NumberExpression(0) }),
        Ast.IfStatement(
            Ast.NotExpression(checkCall()),
            Ast.Block(dueStats, dueFailureScope),
            {},
            nil
        ),
    }, dueScope)
    local periodicBody = Ast.Block({
        Ast.AssignmentStatement({ Ast.AssignmentVariable(self.scope, atCounterVar) }, {
            Ast.AddExpression(Ast.VariableExpression(self.scope, atCounterVar), Ast.NumberExpression(1))
        }),
        Ast.IfStatement(
            Ast.GreaterThanOrEqualsExpression(Ast.VariableExpression(self.scope, atCounterVar), Ast.NumberExpression(128)),
            dueBody,
            {},
            nil
        ),
    }, periodicScope)

    local gate = Ast.IfStatement(
        Ast.NotExpression(Ast.VariableExpression(self.scope, atPassedVar)),
        firstBody,
        {},
        nil
    )
    self.lfATPeriodicGate = Ast.IfStatement(
        Ast.VariableExpression(self.scope, atPassedVar),
        periodicBody,
        {},
        nil
    )
    local insertAt = 1
    if self.lfBytecodeVar then
        for i, stat in ipairs(stats) do
            if stat.kind == AstKind.LocalVariableDeclaration then
                for _, id in ipairs(stat.ids or {}) do
                    if id == self.lfBytecodeVar then insertAt = i + 1 end
                end
            end
        end
    end
    table.insert(stats, insertAt, gate)
    self.lfATInjected = true
end

-- The legacy bind-mark linear scanner was removed in v1.4.5. The VM
-- dispatcher now uses direct encoded bank/key lookup in compiler/emit.lua.

return M
