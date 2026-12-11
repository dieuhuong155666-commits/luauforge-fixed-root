-- Roblox API mock regression for the FlyGUI VM/runtime bug.
-- This is a host-side smoke test; it is not a substitute for Roblox Studio.
package.path = "./src/?.lua;./src/?/init.lua;" .. package.path

-- This runtime test relies on the Lua 5.1 environment API. Other hosts may
-- compile and parse the VM output but cannot faithfully emulate getfenv/setfenv.
if _VERSION ~= "Lua 5.1" or type(getfenv) ~= "function" or type(setfenv) ~= "function" then
    print("roblox-flygui-vm-no-at-smoke-skipped: requires native Lua 5.1 getfenv/setfenv")
    return
end

local Prometheus = require("prometheus")
local config = {}
for key, value in pairs(Prometheus.Presets.MaximumLuauNoAT) do
    config[key] = value
end
config.Seed = 151001

local file = assert(io.open("./tests/fixtures/roblox_flygui.lua", "rb"))
local source = file:read("*a")
file:close()
local output = Prometheus.Pipeline:fromConfig(config):apply(source, "roblox_flygui.lua")
assert(type(output) == "string" and #output > 1024, "VM output missing")

local function signal()
    local result = { handlers = {} }
    function result:Connect(fn)
        table.insert(self.handlers, fn)
        return {
            Disconnect = function()
                for i, handler in ipairs(result.handlers) do
                    if handler == fn then
                        table.remove(result.handlers, i)
                        break
                    end
                end
            end,
        }
    end
    function result:Fire(...)
        for _, handler in ipairs(self.handlers) do
            handler(...)
        end
    end
    return result
end

local humanoid = { PlatformStand = false }
local root = { Parent = true }
local character = {
    FindFirstChildOfClass = function(_, name)
        if name == "Humanoid" then return humanoid end
    end,
    FindFirstChild = function(_, name)
        if name == "HumanoidRootPart" then return root end
    end,
}
local player = { Character = character, CharacterAdded = signal() }
function player:WaitForChild(name) return { Name = name } end
local players = { LocalPlayer = player }
local userInput = { IsKeyDown = function(_, key) return key == "W" end }
local runService = { RenderStepped = signal() }
local services = {
    Players = players,
    UserInputService = userInput,
    RunService = runService,
}
local mockGame = {
    GetService = function(_, name) return services[name] end,
}
_G.game = mockGame

local button
local mockInstance = {
    new = function(className)
        local instance = { ClassName = className }
        if className == "TextButton" then
            instance.MouseButton1Click = signal()
            button = instance
        end
        return instance
    end,
}
_G.Instance = mockInstance
_G.typeof = function(value)
    if value == mockGame then return "Instance" end
    return type(value)
end
_G.UDim2 = { new = function(...) return { ... } end }
_G.Color3 = {
    fromRGB = function(...) return { ... } end,
    new = function(...) return { ... } end,
}
_G.Enum = { KeyCode = {
    W = "W", S = "S", A = "A", D = "D",
    Space = "Space", LeftControl = "LeftControl",
} }

local function vector(x, y, z)
    return setmetatable({ X = x, Y = y, Z = z }, {
        __add = function(a, b) return vector(a.X + b.X, a.Y + b.Y, a.Z + b.Z) end,
        __sub = function(a, b) return vector(a.X - b.X, a.Y - b.Y, a.Z - b.Z) end,
        __mul = function(a, b)
            if type(a) == "number" then
                return vector(a * b.X, a * b.Y, a * b.Z)
            end
            return vector(a.X * b, a.Y * b, a.Z * b)
        end,
        __index = function(a, key)
            if key == "Magnitude" then
                return math.sqrt(a.X * a.X + a.Y * a.Y + a.Z * a.Z)
            elseif key == "Unit" then
                local magnitude = math.sqrt(a.X * a.X + a.Y * a.Y + a.Z * a.Z)
                if magnitude == 0 then return vector(0, 0, 0) end
                return vector(a.X / magnitude, a.Y / magnitude, a.Z / magnitude)
            end
        end,
    })
end
local vectorLibrary = { zero = vector(0, 0, 0), yAxis = vector(0, 1, 0) }
_G.Vector3 = setmetatable(vectorLibrary, {
    __call = function(_, x, y, z) return vector(x, y, z) end,
})
_G.workspace = {
    CurrentCamera = {
        CFrame = {
            LookVector = vector(0, 0, -1),
            RightVector = vector(1, 0, 0),
        },
    },
}

local clock = os.clock
local loadStart = clock()
local loader = loadstring or load
local chunk, loadError = loader(output)
assert(type(chunk) == "function", "generated Roblox VM did not load: " .. tostring(loadError))
local loadMs = (clock() - loadStart) * 1000
local executeStart = clock()
local ok, runtimeError = pcall(chunk)
local executeMs = (clock() - executeStart) * 1000
assert(ok, "generated Roblox VM failed to bootstrap: " .. tostring(runtimeError))
assert(button and button.Text == "FLY: OFF", "FlyGUI button was not created")

button.MouseButton1Click:Fire()
assert(button.Text == "FLY: ON" and humanoid.PlatformStand == true, "FlyGUI did not enter flying state")
runService.RenderStepped:Fire()
assert(root.AssemblyLinearVelocity and root.AssemblyLinearVelocity.Z == -50, "FlyGUI movement update failed")
local callbackStart = clock()
for _ = 1, 1000 do
    runService.RenderStepped:Fire()
end
local callbackMs = (clock() - callbackStart) * 1000
assert(root.AssemblyLinearVelocity and root.AssemblyLinearVelocity.Z == -50, "FlyGUI repeated callback update failed")
button.MouseButton1Click:Fire()
assert(button.Text == "FLY: OFF" and humanoid.PlatformStand == false, "FlyGUI did not stop flying")

print(string.format("roblox-flygui-vm-no-at-smoke-ok bytes=%d load_ms=%.2f vm_start_ms=%.2f callbacks=1000 callback_ms=%.2f", #output, loadMs, executeMs, callbackMs))
