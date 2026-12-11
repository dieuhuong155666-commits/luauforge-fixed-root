package.path='./src/?.lua;./src/?/init.lua;'..package.path
local Ast=require('prometheus.ast')
local expr=require('prometheus.compiler.expressions')
local stat=require('prometheus.compiler.statements')
for k,v in pairs(Ast.AstKind) do
 if k:find('Expression') then if not expr[v] and v~='TopNode' and v~='Block' then print('NO_EXPR',k,v) end
 elseif k:find('Statement') then if not stat[v] then print('NO_STAT',k,v) end end
end
