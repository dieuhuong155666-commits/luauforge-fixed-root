-- LuauForge bytecode opcodes. IDs are unique and shuffled per build.

local Opcodes = {
	HALT = "HALT",
	LOADK = "LOADK",
	ADD = "ADD",
	CHK = "CHK",
	MARK = "MARK",
	CALL = "CALL",
	JMP = "JMP",
	XOR = "XOR",
}

function Opcodes.shuffledIds(rng)
	rng = rng or math.random
	local pool = {}
	for i = 1, 240 do
		pool[i] = i
	end
	for i = #pool, 2, -1 do
		local j = rng(1, i)
		pool[i], pool[j] = pool[j], pool[i]
	end
	return {
		HALT = pool[1],
		LOADK = pool[2],
		ADD = pool[3],
		CHK = pool[4],
		MARK = pool[5],
		CALL = pool[6],
		EXEC = pool[6],
		JMP = pool[7],
		XOR = pool[8],
		BIND = pool[9],
		NOP = pool[10],
		SOP_LOADADD = pool[11],
		SOP_XORCHK = pool[12],
		SOP_MARKX = pool[13],
		SOP_NOP = pool[14],
		SOP_GUARD = pool[15],
		SOP_ROLL = pool[16],
		SOP_BOOT = pool[17],
		SOP_BINDMARK = pool[18],
		SOP_SEAL = pool[19],
	}
end

return Opcodes
