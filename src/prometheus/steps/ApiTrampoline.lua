-- Indirect Roblox namecall and selected property writes.
local Step = require("prometheus.step")
local Ast = require("prometheus.ast")
local Scope = require("prometheus.scope")
local visitast = require("prometheus.visitast")

local AstKind = Ast.AstKind

local ApiTrampoline = Step:extend()
ApiTrampoline.Description = "Indirect Roblox namecall and selected property writes."
ApiTrampoline.Name = "Api Trampoline"
ApiTrampoline.SettingsDescriptor = {}

function ApiTrampoline:init(_) end

local NAMECALL = {
	GetService = true,
	FindService = true,
	FindFirstChild = true,
	FindFirstChildOfClass = true,
	WaitForChild = true,
	Destroy = true,
	IsKeyDown = true,
	GetPropertyChangedSignal = true,
	Connect = true,
	Clone = true,
	IsA = true,
	GetChildren = true,
	GetDescendants = true,
	ClearAllChildren = true,
	FireServer = true,
	InvokeServer = true,
	FindFirstChildWhichIsA = true,
	GetAttribute = true,
	SetAttribute = true,
	IsLoaded = true,
	HttpGet = true,
	HttpGetAsync = true,
	GetBoundingBox = true,
	GetExtentsSize = true,
	ApplyImpulse = true,
	ApplyAngularImpulse = true,
	GetMass = true,
	GetNetworkOwner = true,
	SetNetworkOwner = true,
	IsGrounded = true,
	GetConnectedParts = true,
	GetJoints = true,
	GetTouchingParts = true,
	CanCollideWith = true,
	GetFriendsOnline = true,
	GetRankInGroup = true,
	IsInGroup = true,
	HasAppearanceLoaded = true,
	GetMouseLocation = true,
	IsMouseButtonPressed = true,
	GetKeysPressed = true,
	GetFocusedTextBox = true,
	IsGamepadButtonDown = true,
	GetNavigationGamepads = true,
	GamepadSupports = true,
	GetStringForKeyCode = true,

	Kick = true,
	LoadCharacter = true,
	TakeDamage = true,
	PivotTo = true,
	GetPivot = true,
	Fire = true,
	FireClient = true,
	FireAllClients = true,
	Disconnect = true,
	IsStudio = true,
	IsClient = true,
	IsServer = true,
	GetPlayers = true,
	GetPlayerFromCharacter = true,
	GetMouse = true,
	GetState = true,
	ChangeState = true,
	SetStateEnabled = true,
	GetPropertyChangedSignal = true,
	BindAction = true,
	UnbindAction = true,
	GetAttributeChangedSignal = true,
	Kick = true,
	PivotTo = true,
	GetPivot = true,
}


local SET_KEYS = {
	Name = true,
	Text = true,
	Parent = true,
	Size = true,
	Position = true,
	MaxForce = true,
	MaxTorque = true,
	Velocity = true,
	P = true,
	BackgroundColor3 = true,
	TextColor3 = true,
	TextSize = true,
	Font = true,
	Active = true,
	BorderSizePixel = true,
	BorderColor3 = true,
	TextXAlignment = true,
	BackgroundTransparency = true,
	Visible = true,
	ZIndex = true,
	CanCollide = true,
	WalkSpeed = true,
	JumpPower = true,
	PlatformStand = true,
	Disabled = true,
	AssemblyLinearVelocity = true,
	AssemblyAngularVelocity = true,
}

local function isGlobalName(expr, expected)
	if not expr or expr.kind ~= AstKind.VariableExpression then
		return false
	end
	local scope = expr.scope
	if not scope or not scope.isGlobal then
		return false
	end
	return scope:getVariableName(expr.id) == expected
end

local function isNewIndex(expr)
	if not expr or expr.kind ~= AstKind.IndexExpression or not isGlobalName(expr.base, "Instance") then
		return false
	end
	local idx = expr.index
	return idx and idx.kind == AstKind.StringExpression and idx.value == "new"
end

function ApiTrampoline:apply(ast)
	local bodyScope = ast.body.scope
	local gsVar = bodyScope:addVariable()
	local nwVar = bodyScope:addVariable()
	local setVar = bodyScope:addVariable()
	local _, gameVar = ast.globalScope:resolve("game")
	local _, instVar = ast.globalScope:resolve("Instance")
	local _, pcallVar = ast.globalScope:resolve("pcall")
	local _, stringVar = ast.globalScope:resolve("string")

	-- Cache encoded API keys once in the script bootstrap. The previous
	-- implementation rebuilt string.char(...) on every method call, which is
	-- especially expensive for RenderStepped/Heartbeat callbacks.
	local keyVars, keyValues, keyByText = {}, {}, {}
	local function keyExpr(s, useScope)
		local id = keyByText[s]
		if not id then
			id = bodyScope:addVariable()
			keyByText[s] = id
			local bytes = {}
			for i = 1, #s do
				bytes[i] = Ast.NumberExpression(string.byte(s, i))
			end
			table.insert(keyVars, id)
			table.insert(keyValues, Ast.FunctionCallExpression(
				Ast.IndexExpression(Ast.VariableExpression(ast.globalScope, stringVar), Ast.StringExpression("char")),
				bytes
			))
		end
		if useScope and useScope ~= bodyScope then
			useScope:addReferenceToHigherScope(bodyScope, id)
		end
		return Ast.VariableExpression(bodyScope, id)
	end

	bodyScope:addReferenceToHigherScope(ast.globalScope, gameVar)
	bodyScope:addReferenceToHigherScope(ast.globalScope, stringVar)
	bodyScope:addReferenceToHigherScope(ast.globalScope, instVar)
	bodyScope:addReferenceToHigherScope(ast.globalScope, pcallVar)

	local fnScope = Scope:new(bodyScope)
	fnScope:addReferenceToHigherScope(ast.globalScope, gameVar)
	fnScope:addReferenceToHigherScope(ast.globalScope, instVar)

	local setScope = Scope:new(bodyScope)
	local sObj = setScope:addVariable()
	local sKey = setScope:addVariable()
	local sVal = setScope:addVariable()
	local setFn = Ast.FunctionLiteralExpression({
		Ast.VariableExpression(setScope, sObj),
		Ast.VariableExpression(setScope, sKey),
		Ast.VariableExpression(setScope, sVal),
	}, Ast.Block({
		Ast.AssignmentStatement({
			Ast.AssignmentIndexing(
				Ast.VariableExpression(setScope, sObj),
				Ast.VariableExpression(setScope, sKey)
			)
		}, {
			Ast.VariableExpression(setScope, sVal)
		})
	}, setScope))

	table.insert(ast.body.statements, 1, Ast.LocalVariableDeclaration(bodyScope, { gsVar, nwVar, setVar }, {
		Ast.NilExpression(),
		Ast.NilExpression(),
		setFn,
	}))
	table.insert(ast.body.statements, 2, Ast.FunctionCallStatement(
		Ast.VariableExpression(ast.globalScope, pcallVar),
		{
			Ast.FunctionLiteralExpression({}, Ast.Block({
				Ast.AssignmentStatement({
					Ast.AssignmentVariable(bodyScope, gsVar),
					Ast.AssignmentVariable(bodyScope, nwVar),
				}, {
					Ast.IndexExpression(Ast.VariableExpression(ast.globalScope, gameVar), keyExpr("GetService", fnScope)),
					Ast.IndexExpression(Ast.VariableExpression(ast.globalScope, instVar), keyExpr("new", fnScope)),
				})
			}, fnScope))
		}
	))

	local function ref(data)
		if data.scope and data.scope ~= bodyScope then
			data.scope:addReferenceToHigherScope(bodyScope, gsVar)
			data.scope:addReferenceToHigherScope(bodyScope, nwVar)
			data.scope:addReferenceToHigherScope(bodyScope, setVar)
		end
	end

	visitast(ast, nil, function(node, data)
		if node.kind == AstKind.PassSelfFunctionCallStatement and NAMECALL[node.passSelfFunctionName] then
			ref(data)
			local args = { node.base }
			for i = 1, #node.args do
				local a = node.args[i]
				if a and a.kind == AstKind.StringExpression then
					args[i + 1] = keyExpr(a.value, data.scope)
				else
					args[i + 1] = a
				end
			end
			if (node.passSelfFunctionName == "GetService" or node.passSelfFunctionName == "FindService")
				and isGlobalName(node.base, "game") then
				return Ast.FunctionCallStatement(
					Ast.IndexExpression(Ast.VariableExpression(ast.globalScope, gameVar), keyExpr(node.passSelfFunctionName, data.scope)),
					args
				)
			end
			return Ast.FunctionCallStatement(
				Ast.IndexExpression(node.base, keyExpr(node.passSelfFunctionName, data.scope)),
				args
			)
		end
		if node.kind == AstKind.PassSelfFunctionCallExpression and NAMECALL[node.passSelfFunctionName] then
			ref(data)
			local args = { node.base }
			for i = 1, #node.args do
				local a = node.args[i]
				if a and a.kind == AstKind.StringExpression then
					args[i + 1] = keyExpr(a.value, data.scope)
				else
					args[i + 1] = a
				end
			end
			if (node.passSelfFunctionName == "GetService" or node.passSelfFunctionName == "FindService")
				and isGlobalName(node.base, "game") then
				return Ast.FunctionCallExpression(
					Ast.IndexExpression(Ast.VariableExpression(ast.globalScope, gameVar), keyExpr(node.passSelfFunctionName, data.scope)),
					args
				)
			end
			return Ast.FunctionCallExpression(
				Ast.IndexExpression(node.base, keyExpr(node.passSelfFunctionName, data.scope)),
				args
			)
		end
		if (node.kind == AstKind.FunctionCallStatement or node.kind == AstKind.FunctionCallExpression) and isNewIndex(node.base) then
			ref(data)
			local nargs = {}
			for i = 1, #node.args do
				local a = node.args[i]
				if a and a.kind == AstKind.StringExpression then
					nargs[i] = keyExpr(a.value, data.scope)
				else
					nargs[i] = a
				end
			end
			if node.kind == AstKind.FunctionCallStatement then
				return Ast.FunctionCallStatement(Ast.VariableExpression(bodyScope, nwVar), nargs)
			end
			return Ast.FunctionCallExpression(Ast.VariableExpression(bodyScope, nwVar), nargs)
		end
		if node.kind == AstKind.AssignmentStatement and node.lhs and node.rhs and #node.lhs == 1 and #node.rhs == 1 then
			local lhs = node.lhs[1]
			if lhs.kind == AstKind.AssignmentIndexing then
				local idx = lhs.index
				if idx and idx.kind == AstKind.StringExpression and SET_KEYS[idx.value] then
					ref(data)
					return Ast.FunctionCallStatement(
						Ast.VariableExpression(bodyScope, setVar),
						{ lhs.base, keyExpr(idx.value, data.scope), node.rhs[1] }
					)
				end
			end
		end
		return node
	end)

	if #keyVars > 0 then
		table.insert(ast.body.statements, 1,
			Ast.LocalVariableDeclaration(bodyScope, keyVars, keyValues)
		)
	end

	return ast
end

return ApiTrampoline
