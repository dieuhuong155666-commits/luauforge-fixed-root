-- LuauForge WatermarkCheck (no plaintext banner, no trailing global dump)
local Step = require("prometheus.step");
local Ast = require("prometheus.ast");
local Scope = require("prometheus.scope");

local WatermarkCheck = Step:extend();
WatermarkCheck.Description = "Bind output to an embedded watermark reconstructed from bytes.";
WatermarkCheck.Name = "WatermarkCheck";

WatermarkCheck.SettingsDescriptor = {
  Content = {
    name = "Content",
    description = "The Content of the WatermarkCheck",
    type = "string",
    default = "LuauForge",
  },
}

local function callNameGenerator(generatorFunction, ...)
	if(type(generatorFunction) == "table") then
		generatorFunction = generatorFunction.generateName;
	end
	return generatorFunction(...);
end

function WatermarkCheck:init(_) end

local function charExpr(ast, content)
	local bytes = {};
	for i = 1, #content do
		bytes[i] = Ast.NumberExpression(string.byte(content, i));
	end
	local _, stringVar = ast.globalScope:resolve("string");
	return Ast.FunctionCallExpression(
		Ast.IndexExpression(Ast.VariableExpression(ast.globalScope, stringVar), Ast.StringExpression("char")),
		bytes
	);
end

local function failBlock(ast)
	local _, errVar = ast.globalScope:resolve("error");
	local bodyScope = Scope:new(ast.body.scope);
	bodyScope:addReferenceToHigherScope(ast.globalScope, errVar);
	return Ast.Block({
		Ast.FunctionCallStatement(
			Ast.VariableExpression(ast.globalScope, errVar),
			{ Ast.NumberExpression(0), Ast.NumberExpression(0) }
		)
	}, bodyScope);
end

function WatermarkCheck:apply(ast, pipeline)
	self.CustomVariable = "_" .. callNameGenerator(pipeline.namegenerator, math.random(10000000000, 100000000000));
	local _, variable = ast.globalScope:resolve(self.CustomVariable);
	local watermarkVar = Ast.AssignmentVariable(ast.globalScope, variable);
	local watermarkRef = Ast.VariableExpression(ast.globalScope, variable);
	local expected = charExpr(ast, self.Content);
	table.insert(ast.body.statements, 1, Ast.AssignmentStatement({watermarkVar}, {expected}));
	local bad = Ast.NotEqualsExpression(watermarkRef, charExpr(ast, self.Content));
	table.insert(ast.body.statements, 2, Ast.IfStatement(bad, failBlock(ast), {}, nil));
end

return WatermarkCheck;
