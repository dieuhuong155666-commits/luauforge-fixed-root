-- This Script is Part of the Prometheus Obfuscator by levno-710
--
-- presets.lua
--
-- This Script provides the predefined obfuscation presets for Prometheus

return {
	-- Minifies your code. Does not obfuscate it. No performance loss.
	["Minify"] = {
		LuaVersion = "Lua51",
		VarNamePrefix = "",
		NameGenerator = "MangledShuffled",
		PrettyPrint = false,
		Seed = 0,
		Steps = {},
	},

	-- Weak obfuscation. Very readable, low performance loss.
	["Weak"] = {
		LuaVersion = "Lua51",
		VarNamePrefix = "",
		NameGenerator = "MangledShuffled",
		PrettyPrint = false,
		Seed = 0,
		Steps = {
			{ Name = "Vmify", Settings = {} },
			{
				Name = "ConstantArray",
				Settings = {
					Threshold = 1,
					StringsOnly = true
				},
			},
			{ Name = "WrapInFunction", Settings = {} },
		},
	},

	-- This is here for the tests.lua file.
	-- It helps isolate any problems with the Vmify step.
	-- It is not recommended to use this preset for obfuscation.
	-- Use the Weak, Medium, or Strong for obfuscation instead.
	["Vmify"] = {
		LuaVersion = "Lua51",
		VarNamePrefix = "",
		NameGenerator = "MangledShuffled",
		PrettyPrint = false,
		Seed = 0,
		Steps = {
			{ Name = "Vmify", Settings = {} },
		},
	},

	-- Medium obfuscation. Moderate obfuscation, moderate performance loss.
	["Medium"] = {
		LuaVersion = "Lua51",
		VarNamePrefix = "",
		NameGenerator = "MangledShuffled",
		PrettyPrint = false,
		Seed = 0,
		Steps = {
			{ Name = "EncryptStrings", Settings = {} },
			{
				Name = "AntiTamper",
				Settings = {
					UseDebug = false,
				},
			},
			{ Name = "Vmify", Settings = {} },
			{
				Name = "ConstantArray",
				Settings = {
					Threshold = 1,
					StringsOnly = true,
					Shuffle = true,
					Rotate = true,
					LocalWrapperThreshold = 0,
				},
			},
			{ Name = "NumbersToExpressions", Settings = {} },
			{ Name = "WrapInFunction", Settings = {} },
		},
	},

	-- Strong obfuscation, high performance loss.
	["Strong"] = {
		LuaVersion = "Lua51",
		VarNamePrefix = "",
		NameGenerator = "MangledShuffled",
		PrettyPrint = false,
		Seed = 0,
		Steps = {
			{ Name = "Vmify", Settings = {} },
			{ Name = "EncryptStrings", Settings = {} },
			{
				Name = "AntiTamper",
				Settings = {
					UseDebug = false,
				},
			},
			{ Name = "Vmify", Settings = {} },
			{
				Name = "ConstantArray",
				Settings = {
					Threshold = 1,
					StringsOnly = true,
					Shuffle = true,
					Rotate = true,
					LocalWrapperThreshold = 0
				},
			},
			{
				Name = "NumbersToExpressions",
				Settings = {
					NumberRepresentationMutation = true
				},
			},
			{ Name = "WrapInFunction", Settings = {} },
		},
	},

	["VmifyOuter"] = {
		LuaVersion = "LuaU",
		VarNamePrefix = "",
		NameGenerator = "MangledShuffled",
		PrettyPrint = false,
		Seed = 0,
		Steps = {
			{ Name = "Vmify", Settings = {} },
		},
	},
	["MaximumLuau"] = {
		LuaVersion = "LuaU",
		VarNamePrefix = "",
		NameGenerator = "MangledShuffled",
		PrettyPrint = false,
		Seed = 0,
		Steps = {
			{ Name = "Macros", Settings = {} },
			{ Name = "DesugarLuau", Settings = {} },
			{ Name = "Compatibility", Settings = {} },
			{ Name = "WatermarkCheck", Settings = { Content = "LuauForge" } },
			{ Name = "AddVararg", Settings = {} },
			{ Name = "EncryptStrings", Settings = {} },
			{ Name = "ApiTrampoline", Settings = {} },
			{
				Name = "Vmify",
				Settings = {
					Runtime = "Roblox",
					ATLoaderProfile = "CustomThreeStage",
					Virtualization = "Full",
					PerformanceProfile = "Balanced",
				},
			},
			{ Name = "ConstantArray", Settings = { Threshold = 0.35, StringsOnly = true, Shuffle = true, Rotate = true, Encoding = "mixed", LocalWrapperThreshold = 0, LocalWrapperCount = 0, LocalWrapperArgCount = 4 } },
		},
	},
	["MaximumLuauNoAT"] = {
		LuaVersion = "LuaU",
		VarNamePrefix = "",
		NameGenerator = "MangledShuffled",
		PrettyPrint = false,
		Seed = 0,
		Steps = {
			{ Name = "Macros", Settings = {} },
			{ Name = "DesugarLuau", Settings = {} },
			{ Name = "Compatibility", Settings = {} },
			{ Name = "WatermarkCheck", Settings = { Content = "LuauForge" } },
			{ Name = "AddVararg", Settings = {} },
			{ Name = "EncryptStrings", Settings = {} },
			{ Name = "ApiTrampoline", Settings = {} },
			{
				Name = "Vmify",
				Settings = {
					Runtime = "Roblox",
					ATLoaderProfile = "None",
					Virtualization = "Full",
					PerformanceProfile = "Balanced",
				},
			},
			{ Name = "ConstantArray", Settings = { Threshold = 0.35, StringsOnly = true, Shuffle = true, Rotate = true, Encoding = "mixed", LocalWrapperThreshold = 0, LocalWrapperCount = 0, LocalWrapperArgCount = 4 } },
		},
	},
	["MaximumLuauRealtime"] = {
		LuaVersion = "LuaU",
		VarNamePrefix = "",
		NameGenerator = "MangledShuffled",
		PrettyPrint = false,
		Seed = 0,
		Steps = {
			{ Name = "Macros", Settings = {} },
			{ Name = "DesugarLuau", Settings = {} },
			{ Name = "Compatibility", Settings = {} },
			{ Name = "WatermarkCheck", Settings = { Content = "LuauForge" } },
			{ Name = "AntiTamper", Settings = { UseDebug = false } },
			{ Name = "RuntimeShield", Settings = {} },
			{ Name = "AddVararg", Settings = {} },
			{ Name = "EncryptStrings", Settings = {} },
			{ Name = "ConstantArray", Settings = { Threshold = 0.35, StringsOnly = true, Shuffle = true, Rotate = true, Encoding = "mixed", LocalWrapperThreshold = 0, LocalWrapperCount = 0, LocalWrapperArgCount = 4 } },
		},
	},
	["StrongLua51"] = {
		LuaVersion = "Lua51",
		VarNamePrefix = "",
		NameGenerator = "MangledShuffled",
		PrettyPrint = false,
		Seed = 0,
		Steps = {
			{ Name = "AntiTamper", Settings = { UseDebug = false } },
			{ Name = "RuntimeShield", Settings = {} },
			{ Name = "EncryptStrings", Settings = {} },
			{ Name = "Vmify", Settings = {} },
			{ Name = "ConstantArray", Settings = { Threshold = 1, StringsOnly = true, Shuffle = true, Rotate = true, LocalWrapperThreshold = 0 } },
			{ Name = "NumbersToExpressions", Settings = { NumberRepresentationMutation = true } },
			{ Name = "SplitStrings", Settings = { Threshold = 1, MinLength = 3, MaxLength = 7, ConcatenationType = "custom" } },
			{ Name = "WrapInFunction", Settings = {} },
		},
	},
}
