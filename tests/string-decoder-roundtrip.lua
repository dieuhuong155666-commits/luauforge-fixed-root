-- Regression test for the generated lazy string decoder.
-- Runs on Lua 5.1 (Docker) and compatible Lua hosts.
package.path = "./src/?.lua;./src/?/init.lua;" .. package.path

math.randomseed(152025)
local EncryptStrings = require("prometheus.steps.EncryptStrings")
local service = EncryptStrings:CreateEncryptionService()

local decoderChunk, compileError = loadstring(service.genCode())
assert(decoderChunk, compileError)
decoderChunk()

local bytes = {}
for value = 0, 255 do
    bytes[#bytes + 1] = string.char(value)
end
local binarySample = table.concat(bytes)
local largeSample = binarySample .. string.rep("LuauForge/RealObfuscator/Roblox/", 1024)

local encryptedBinary, binarySeed = service.encrypt(binarySample)
local encryptedLarge, largeSeed = service.encrypt(largeSample)

local binaryKey = DECRYPT(encryptedBinary, binarySeed)
local largeKey = DECRYPT(encryptedLarge, largeSeed)
assert(STRINGS[binaryKey] == binarySample, "binary string round-trip mismatch")
assert(STRINGS[largeKey] == largeSample, "large string round-trip mismatch")
assert(DECRYPT(encryptedLarge, largeSeed) == largeSeed, "lazy cache key mismatch")
assert(STRINGS[largeSeed] == largeSample, "lazy cache lookup mismatch")

print("string-decoder-roundtrip-ok", #binarySample, #largeSample)
