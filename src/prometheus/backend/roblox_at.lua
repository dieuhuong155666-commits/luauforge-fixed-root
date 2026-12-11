-- Roblox Path2D integrity profile derived from the LuauForge AntiTamper suite.
-- This module runs at obfuscation time and emits Lua 5.1-compatible source for
-- the generated Luau output. It deliberately avoids executor-only globals.
local M = {}

local PROFILES = {
    [1] = {
        sample = 1, taskDelay = 146, digest = "c2b8652db2606bac8158f1031360616fa65118c4ff5ecac128f248862881671a",
        position = {0, 0, 0, 0}, size = {0, 123, 0, 102}, folderName = "479488",
        controlPoints = {
            {{0.125,-6,0,6},{0,-5,0,-8},{0,2,-0.0625,4}},
            {{0.5,-1,0.5,-7},{0,3,0,-8},{-0.125,2,0,4}},
            {{0,1,0.0625,-1},{0,0,0,0},{0,-2,0.125,0}},
            {{0.25,-8,0,2},{0,0,0,0},{0.0625,-3,0.125,2}},
            {{0.5,2,0.5,7},{0,5,0.125,3},{0,0,0,0}},
        },
        queries = {
            {method="GetLength"},
            {method="GetPositionOnCurve",t=0.6666666865348816},
            {method="GetPositionOnCurve",t=0.5},
            {method="GetPositionOnCurve",t=0.7142857313156128},
            {method="GetPositionOnCurve",t=0.1666666716337204},
            {method="GetTangentOnCurve",t=0.5714285969734192},
            {method="GetTangentOnCurve",t=0.3571428656578064},
            {method="GetTangentOnCurve",t=0.0714285746216774},
            {method="GetTangentOnCurve",t=0.800000011920929},
            {method="GetPositionOnCurveArcLength",t=0.1818181872367859},
            {method="GetPositionOnCurveArcLength",t=0.4000000059604645},
            {method="GetTangentOnCurveArcLength",t=0.4444444477558136},
            {method="GetTangentOnCurveArcLength",t=0.2142857164144516},
            {method="GetTangentOnCurveArcLength",t=0.6875},
        },
    },
    [2] = {
        sample = 2, taskDelay = 502, digest = "5ae69ab0c9216b0490f7c7901bd1fe6ced1a3f9689503e15da947f8efb79c28b",
        position = {0,0,0,0}, size = {0,114,0,193}, folderName = "1962067461",
        controlPoints = {
            {{0,9,0,-6},{0,0,0,0},{0,0,0,-7}},
            {{0,-4,0,-8},{0.125,-2,0.125,5},{0,-6,0,4}},
            {{0.5,-9,0.0625,-10},{0,0,0,0},{0,-7,0,-3}},
            {{0,-1,0.5,3},{0,0,0,0},{0,-5,0,3}},
            {{0.375,-6,0.375,3},{0.125,-6,0.125,5},{0,0,0,0}},
            {{0.25,8,0.5,5},{0,4,0,-6},{0,0,0,0}},
        },
        queries = {
            {method="GetLength"},
            {method="GetPositionOnCurve",t=0.6000000238418579},
            {method="GetPositionOnCurve",t=0.125},
            {method="GetPositionOnCurve",t=0.1428571492433548},
            {method="GetTangentOnCurve",t=0.5333333611488342},
            {method="GetTangentOnCurve",t=0.75},
            {method="GetTangentOnCurve",t=0.4285714328289032},
            {method="GetPositionOnCurveArcLength",t=0.8999999761581421},
            {method="GetPositionOnCurveArcLength",t=0.6000000238418579},
            {method="GetPositionOnCurveArcLength",t=0.5},
            {method="GetTangentOnCurveArcLength",t=0.1538461595773697},
            {method="GetTangentOnCurveArcLength",t=0.8333333134651184},
            {method="GetTangentOnCurveArcLength",t=0.8125},
        },
    },
    [3] = {
        sample = 3, taskDelay = 844, digest = "608fd9c4f38d2b3121cc54bd080647be6288582180d1ee003f44edf92d40ccb6",
        position = {0,0,0,0}, size = {0,158,0,153}, folderName = "1942460327",
        controlPoints = {
            {{0.25,9,0.25,1},{0,0,0,0},{0,0,0,0}},
            {{0,6,0,4},{0,-2,0,-4},{0,0,0,0}},
            {{0.5,-4,0.25,-3},{0,0,0,0},{-0.0625,0,0.125,3}},
            {{0,-2,0.5,-7},{0.125,-1,0,6},{0,1,0,5}},
            {{0.1875,-2,0,-2},{0,6,0,-5},{0,0,0,0}},
            {{0.375,8,0.1875,-9},{0,-3,-0.125,3},{0.125,7,0.125,-1}},
        },
        queries = {
            {method="GetLength"},
            {method="GetPositionOnCurve",t=0.0714285746216774},
            {method="GetPositionOnCurve",t=0.699999988079071},
            {method="GetPositionOnCurve",t=0.454545468091488},
            {method="GetPositionOnCurve",t=0.4000000059604645},
            {method="GetTangentOnCurve",t=0.0714285746216774},
            {method="GetTangentOnCurve",t=0.20000000298023224},
            {method="GetPositionOnCurveArcLength",t=0.20000000298023224},
            {method="GetPositionOnCurveArcLength",t=0.4375},
            {method="GetTangentOnCurveArcLength",t=0.6875},
            {method="GetTangentOnCurveArcLength",t=0.75},
            {method="GetTangentOnCurveArcLength",t=0.06666667014360428},
        },
    },
    [5] = {
        sample = 5, taskDelay = 225, digest = "b47f302e537a1e3c648025f54bd34d099846c881efba7e48253172d688b462f2",
        position = {0,0,0,0}, size = {0,162,0,188}, folderName = "1484690079",
        controlPoints = {
            {{0.0625,9,0.125,1},{0,4,0,5},{0,0,0,0}},
            {{0.5,-6,0,-10},{0,-5,0,-3},{0,-3,0,-5}},
            {{0,4,0.25,7},{0,0,0,0},{-0.125,4,0,-5}},
        },
        queries = {
            {method="GetLength"},
            {method="GetPositionOnCurve",t=0.2857142984867096},
            {method="GetPositionOnCurve",t=0.46666666865348816},
            {method="GetTangentOnCurve",t=0.75},
            {method="GetTangentOnCurve",t=0.1818181872367859},
            {method="GetTangentOnCurve",t=0.4000000059604645},
            {method="GetTangentOnCurve",t=0.2666666805744171},
            {method="GetPositionOnCurveArcLength",t=0.27272728085517883},
            {method="GetPositionOnCurveArcLength",t=0.0714285746216774},
            {method="GetTangentOnCurveArcLength",t=0.6000000238418579},
            {method="GetTangentOnCurveArcLength",t=0.2857142984867096},
            {method="GetTangentOnCurveArcLength",t=0.1666666716337204},
        },
    },
    [6] = {
        sample = 6, taskDelay = 510, digest = "d13bc4f87bf52005956238d641df5c178f01e45f27c52172d80749f1c447ada9",
        position = {0,0,0,0}, size = {0,211,0,132}, folderName = "1106469638",
        controlPoints = {
            {{0,6,0.0625,3},{0,-3,0,7},{0,0,0,0}},
            {{0,-3,0,-5},{0,0,0,0},{-0.125,2,0,-1}},
            {{0,-7,0.5,7},{0,5,0,-5},{0,0,0,-2}},
            {{0,4,0.5,-1},{0,0,0,0},{0,4,0,2}},
        },
        queries = {
            {method="GetLength"},
            {method="GetPositionOnCurve",t=0.875},
            {method="GetPositionOnCurve",t=0.23076923191547394},
            {method="GetPositionOnCurve",t=0.25},
            {method="GetTangentOnCurve",t=0.20000000298023224},
            {method="GetTangentOnCurve",t=0.6000000238418579},
            {method="GetTangentOnCurve",t=0.875},
            {method="GetPositionOnCurveArcLength",t=0.2222222238779068},
            {method="GetPositionOnCurveArcLength",t=0.8999999761581421},
            {method="GetPositionOnCurveArcLength",t=0.6666666865348816},
            {method="GetTangentOnCurveArcLength",t=0.800000011920929},
            {method="GetTangentOnCurveArcLength",t=0.625},
        },
    },
}

local function quote(value)
    return string.format("%q", value)
end

local function serialize(value)
    local kind = type(value)
    if kind == "string" then return quote(value) end
    if kind == "number" then return string.format("%.17g", value) end
    if kind == "boolean" then return tostring(value) end
    if kind ~= "table" then error("unsupported AT profile value: " .. kind) end
    local parts = {"{"}
    for key, child in pairs(value) do
        local keyText
        if type(key) == "number" then keyText = "[" .. tostring(key) .. "]="
        else keyText = "[" .. quote(key) .. "]=" end
        parts[#parts + 1] = keyText .. serialize(child) .. ","
    end
    parts[#parts + 1] = "}"
    return table.concat(parts)
end

function M.samples()
    return {1, 2, 3, 5, 6}
end

function M.runtimeSource(sample)
    local profile = PROFILES[sample]
    assert(profile, "invalid Roblox AT profile")
    local profileSource = serialize(profile)
    return string.format([=[
local _lfProfile = %s
local function _lfFinite(_v)
    return type(_v) == "number" and _v == _v and math.abs(_v) < math.huge
end
local function _lfFmt(_v)
    if not _lfFinite(_v) then error("invalid engine number", 0) end
    return string.format("%%.17g", _v)
end
local function _lfCapturePath()
    local _objects = {}
    local function _create(_class)
        local _object = Instance.new(_class)
        _objects[#_objects + 1] = _object
        return _object
    end
    local _ok, _result = pcall(function()
        assert(type(Instance) == "table" and type(Instance.new) == "function", "Instance.new unavailable")
        assert(type(UDim2) == "table" and type(UDim2.new) == "function", "UDim2.new unavailable")
        assert(type(Path2DControlPoint) == "table" and type(Path2DControlPoint.new) == "function", "Path2DControlPoint unavailable")
        assert(type(typeof) == "function", "typeof unavailable")
        assert(type(task) == "table" and type(task.cancel) == "function", "task.cancel unavailable")
        local _gui = _create("ScreenGui")
        local _frame = _create("Frame")
        _frame.Position = UDim2.new(_lfProfile.position[1], _lfProfile.position[2], _lfProfile.position[3], _lfProfile.position[4])
        _frame.Size = UDim2.new(_lfProfile.size[1], _lfProfile.size[2], _lfProfile.size[3], _lfProfile.size[4])
        _frame.Parent = _gui
        local _curve = _create("Path2D")
        _curve.Parent = _frame
        assert(typeof(_curve) == "Instance", "Path2D instance mismatch")
        local _points = {}
        for _i, _p in ipairs(_lfProfile.controlPoints) do
            _points[_i] = Path2DControlPoint.new(
                UDim2.new(_p[1][1], _p[1][2], _p[1][3], _p[1][4]),
                UDim2.new(_p[2][1], _p[2][2], _p[2][3], _p[2][4]),
                UDim2.new(_p[3][1], _p[3][2], _p[3][3], _p[3][4])
            )
        end
        _curve:SetControlPoints(_points)
        local _parts = {_lfProfile.digest, tostring(_lfProfile.sample), tostring(#_points)}
        local _methodRefs = {}
        for _i, _query in ipairs(_lfProfile.queries) do
            local _method = _curve[_query.method]
            assert(type(_method) == "function", "Path2D method unavailable: " .. _query.method)
            _methodRefs[_query.method] = _method
            local _value
            if _query.t == nil then _value = _method(_curve)
            else _value = _method(_curve, _query.t) end
            local _kind = typeof(_value)
            _parts[#_parts + 1] = _query.method
            _parts[#_parts + 1] = _kind
            if _query.method == "GetLength" then
                assert(_kind == "number" and _lfFinite(_value) and _value >= 0, "Path2D length mismatch")
                _parts[#_parts + 1] = _lfFmt(_value)
            elseif string.find(_query.method, "Position", 1, true) then
                assert(_kind == "UDim2", "Path2D position result mismatch")
                local _x, _y = _value.X, _value.Y
                assert(_x and _y and _lfFinite(_x.Scale) and _lfFinite(_x.Offset) and _lfFinite(_y.Scale) and _lfFinite(_y.Offset), "invalid Path2D UDim2")
                _parts[#_parts + 1] = _lfFmt(_x.Scale)
                _parts[#_parts + 1] = _lfFmt(_x.Offset)
                _parts[#_parts + 1] = _lfFmt(_y.Scale)
                _parts[#_parts + 1] = _lfFmt(_y.Offset)
            else
                assert(_kind == "Vector2", "Path2D tangent result mismatch")
                assert(_lfFinite(_value.X) and _lfFinite(_value.Y), "invalid Path2D Vector2")
                _parts[#_parts + 1] = _lfFmt(_value.X)
                _parts[#_parts + 1] = _lfFmt(_value.Y)
            end
            assert(_curve[_query.method] == _methodRefs[_query.method], "Path2D method reference changed during probe")
        end
        _gui:Destroy()
        _parts[#_parts + 1] = tostring(_frame.Parent == nil)
        _parts[#_parts + 1] = tostring(_curve.Parent == nil)
        local _parent, _child = _create("Folder"), _create("Folder")
        local _empty = #_parent:GetChildren() == 0
        _parent:Destroy()
        local _accepted = pcall(function() _child.Parent = _parent end)
        _child.Name = _lfProfile.folderName
        local _found = _parent:WaitForChild(_lfProfile.folderName, 0)
        _parts[#_parts + 1] = tostring(_empty)
        _parts[#_parts + 1] = tostring(_accepted)
        _parts[#_parts + 1] = tostring(_found == _child)
        _parts[#_parts + 1] = tostring(_found == nil)
        _parts[#_parts + 1] = tostring(_child.Parent == nil)
        _child:Destroy()
        return table.concat(_parts, "|")
    end)
    local _cleanupErrors = 0
    for _i = #_objects, 1, -1 do
        local _clean = pcall(function() _objects[_i]:Destroy() end)
        if not _clean then _cleanupErrors = _cleanupErrors + 1 end
    end
    if not _ok or _cleanupErrors > 0 or type(_result) ~= "string" then return nil end
    return _result
end
local function _lfSchedulerProbe()
    local _threads = {}
    local _resumed = false
    local function _remember(_thread)
        assert(_thread ~= nil, "scheduler did not return a thread")
        _threads[#_threads + 1] = _thread
        return _thread
    end
    local _ok = pcall(function()
        local _first = _remember(task.spawn(function() task.wait(0); _resumed = true end))
        _remember(task.spawn(function() end))
        _remember(task.defer(function() _resumed = true end))
        _remember(task.delay(_lfProfile.taskDelay, function() _resumed = true end))
        for _, _thread in ipairs(_threads) do
            local _status = coroutine.status(_thread)
            if _status ~= "dead" then task.cancel(_thread) end
            assert(coroutine.status(_thread) == "dead", "task.cancel did not stop thread")
        end
    end)
    local _cleanupErrors = 0
    for _i = #_threads, 1, -1 do
        local _clean = pcall(function()
            if coroutine.status(_threads[_i]) ~= "dead" then task.cancel(_threads[_i]) end
            assert(coroutine.status(_threads[_i]) == "dead")
        end)
        if not _clean then _cleanupErrors = _cleanupErrors + 1 end
    end
    return _ok and _cleanupErrors == 0 and not _resumed
end
local function _lfQuickIntegrity()
    if type(Instance) ~= "table" or type(UDim2) ~= "table" or type(Path2DControlPoint) ~= "table" or type(task) ~= "table" then return false end
    if type(Instance.new) ~= "function" or type(UDim2.new) ~= "function" or type(Path2DControlPoint.new) ~= "function" then return false end
    if type(task.cancel) ~= "function" or type(task.spawn) ~= "function" or type(task.wait) ~= "function"
        or type(task.defer) ~= "function" or type(task.delay) ~= "function" then return false end
    if type(typeof) ~= "function" or type(game) ~= "userdata" and typeof(game) ~= "Instance" then return false end
    if type(game.GetService) ~= "function" then return false end
    if _lfRefs == nil then
        _lfRefs = {
            instanceNew = Instance.new, udimNew = UDim2.new, pointNew = Path2DControlPoint.new,
            taskCancel = task.cancel, taskSpawn = task.spawn, taskWait = task.wait,
            taskDefer = task.defer, taskDelay = task.delay, coroutineStatus = coroutine.status,
            typeofFn = typeof, getService = game.GetService, pcallFn = pcall,
            typeFn = type, charFn = string.char, byteFn = string.byte,
        }
    else
        if Instance.new ~= _lfRefs.instanceNew or UDim2.new ~= _lfRefs.udimNew
            or Path2DControlPoint.new ~= _lfRefs.pointNew or task.cancel ~= _lfRefs.taskCancel
            or task.spawn ~= _lfRefs.taskSpawn or task.wait ~= _lfRefs.taskWait
            or task.defer ~= _lfRefs.taskDefer or task.delay ~= _lfRefs.taskDelay
            or coroutine.status ~= _lfRefs.coroutineStatus
            or typeof ~= _lfRefs.typeofFn or game.GetService ~= _lfRefs.getService
            or pcall ~= _lfRefs.pcallFn or type ~= _lfRefs.typeFn
            or string.char ~= _lfRefs.charFn or string.byte ~= _lfRefs.byteFn then
            return false
        end
    end
    local _ok, _players = pcall(game.GetService, game, "Players")
    if not _ok or typeof(_players) ~= "Instance" then return false end
    return true
end
_lfCalls = _lfCalls + 1
if not _lfQuickIntegrity() then return false end
if _lfBaseline == nil then
    if not _lfSchedulerProbe() then return false end
    _lfBaseline = _lfCapturePath()
    if _lfBaseline == nil then return false end
elseif _lfCalls > 1 and (_lfCalls - 1) %% 16 == 0 then
    local _observed = _lfCapturePath()
    if _observed == nil or _observed ~= _lfBaseline then return false end
end
]=], profileSource)
end

return M
