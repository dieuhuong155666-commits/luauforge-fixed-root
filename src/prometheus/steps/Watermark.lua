-- This Script is Part of the Prometheus Obfuscator by levno-710
--
-- Watermark.lua
--
-- This Script provides a Step that will add a watermark to the script

local Step = require("prometheus.step");
local Ast = require("prometheus.ast");
local Scope = require("prometheus.scope");

local Watermark = Step:extend();
Watermark.Description = "This Step will add a watermark to the script";
Watermark.Name = "Watermark";

Watermark.SettingsDescriptor = {
  Content = {
    name = "Content",
    description = "The Content of the Watermark",
    type = "string",
    default = "This Script is Part of the Prometheus Obfuscator by levno-710",
  },
  CustomVariable = {
    name = "Custom Variable",
    description = "The Variable that will be used for the Watermark",
    type = "string",
    default = "_WATERMARK",
  }
}

function Watermark:init(settings)
	
end

function Watermark:apply(ast)
  local body = ast.body;
  if string.len(self.Content) > 0 then
    local scope, variable = ast.globalScope:resolve(self.CustomVariable);
    local watermark = Ast.AssignmentVariable(ast.globalScope, variable);

    local functionScope = Scope:new(body.scope);
    functionScope:addReferenceToHigherScope(ast.globalScope, variable);
    
    local arg = functionScope:addVariable();
    -- Embed only via string.char bytes (no plaintext watermark literal).
    local bytes = {};
    for i = 1, #self.Content do
      bytes[i] = Ast.NumberExpression(string.byte(self.Content, i));
    end
    local _, stringVar = ast.globalScope:resolve("string");
    local charCall = Ast.FunctionCallExpression(
      Ast.IndexExpression(Ast.VariableExpression(ast.globalScope, stringVar), Ast.StringExpression("char")),
      bytes
    );
    table.insert(ast.body.statements, 1, Ast.AssignmentStatement({watermark}, {charCall}));
  end
end

return Watermark;