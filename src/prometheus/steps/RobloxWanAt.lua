local Step = require("prometheus.step")
local RobloxWanAt = Step:extend()
RobloxWanAt.Name = "RobloxWanAt"
RobloxWanAt.Description = "No-op: gate lives inside VM emit"
RobloxWanAt.SettingsDescriptor = {}
function RobloxWanAt:init(_) end
function RobloxWanAt:apply(ast) return ast end
return RobloxWanAt
