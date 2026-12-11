-- This Script is Part of the Prometheus Obfuscator by levno-710
--
-- Vmify.lua
--
-- This Script provides a Complex Obfuscation Step that will compile the entire Script to  a fully custom bytecode that does not share it's instructions
-- with lua, making it much harder to crack than other lua obfuscators

local Step = require("prometheus.step");
local Compiler = require("prometheus.compiler.compiler");

local Vmify = Step:extend();
Vmify.Description = "Virtualizes supported AST control-flow blocks through a custom dispatcher and encoded block map. This is basic-block virtualization, not a complete per-expression Luau bytecode compiler.";
Vmify.Name = "Vmify";

Vmify.SettingsDescriptor = {
    Runtime = {
        type = "enum",
        values = { "Lua51", "Luau", "Roblox" },
        default = "Lua51",
        description = "Target runtime used by VM bootstrap validation.",
    },
    ATLoaderProfile = {
        type = "enum",
        values = { "None", "CustomThreeStage" },
        default = "None",
        description = "Run three independent integrity loaders before VM payload dispatch.",
    },
    Virtualization = {
        type = "enum",
        values = { "Full" },
        default = "Full",
        description = "Virtualize supported AST control-flow blocks. This does not yet compile every Luau expression into a dedicated VM instruction.",
    },
}

function Vmify:init() end

function Vmify:apply(ast)
    -- Create Compiler
	local compiler = Compiler:new({
        Runtime = self.Runtime,
        ATLoaderProfile = self.ATLoaderProfile,
        Virtualization = self.Virtualization,
    });

    -- Compile the Script into a bytecode vm
    return compiler:compile(ast);
end

return Vmify;