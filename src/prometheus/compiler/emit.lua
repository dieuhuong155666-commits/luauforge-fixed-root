-- This Script is Part of the Prometheus Obfuscator by levno-710
--
-- emit.lua
--
-- This Script contains the container function body emission for the compiler.

local Ast = require("prometheus.ast");
local Scope = require("prometheus.scope");
local util = require("prometheus.util");
local constants = require("prometheus.compiler.constants");
local BackendEncode = require("prometheus.backend.encode");
local VmEmit = require("prometheus.backend.vm_emit");
local Parser = require("prometheus.parser");
local Enums = require("prometheus.enums");
local AstKind = Ast.AstKind;

local MAX_REGS = constants.MAX_REGS;

return function(Compiler)
    local function hasAnyEntries(tbl)
        return type(tbl) == "table" and next(tbl) ~= nil;
    end

    local function unionLookupTables(a, b)
        local out = {};
        for k, v in pairs(a or {}) do
            out[k] = v;
        end
        for k, v in pairs(b or {}) do
            out[k] = v;
        end
        return out;
    end

    local function canMergeParallelAssignmentStatements(statA, statB)
        if type(statA) ~= "table" or type(statB) ~= "table" then
            return false;
        end

        if statA.usesUpvals or statB.usesUpvals then
            return false;
        end

        local a = statA.statement;
        local b = statB.statement;
        if type(a) ~= "table" or type(b) ~= "table" then
            return false;
        end
        if a.kind ~= AstKind.AssignmentStatement or b.kind ~= AstKind.AssignmentStatement then
            return false;
        end

        if type(a.lhs) ~= "table" or type(a.rhs) ~= "table" or type(b.lhs) ~= "table" or type(b.rhs) ~= "table" then
            return false;
        end

        if #a.lhs ~= #a.rhs or #b.lhs ~= #b.rhs then
            return false;
        end

        -- Avoid merging vararg/call assignments because they can affect multi-return behavior.
        local function hasUnsafeRhs(rhsList)
            for _, rhsExpr in ipairs(rhsList) do
                if type(rhsExpr) ~= "table" then
                    return true;
                end
                local kind = rhsExpr.kind;
                if kind == AstKind.FunctionCallExpression or kind == AstKind.PassSelfFunctionCallExpression or kind == AstKind.VarargExpression then
                    return true;
                end
            end
            return false;
        end
        if hasUnsafeRhs(a.rhs) or hasUnsafeRhs(b.rhs) then
            return false;
        end

        local aReads = type(statA.reads) == "table" and statA.reads or {};
        local aWrites = type(statA.writes) == "table" and statA.writes or {};
        local bReads = type(statB.reads) == "table" and statB.reads or {};
        local bWrites = type(statB.writes) == "table" and statB.writes or {};

        -- Allow merging even if one statement has no writes (e.g., x = o(x) style assignments)
        -- Only require that at least one of them has writes
        if not hasAnyEntries(aWrites) and not hasAnyEntries(bWrites) then
            return false;
        end

        for r in pairs(aReads) do
            if bWrites[r] then
                return false;
            end
        end

        for r, b in pairs(aWrites) do
            if bWrites[r] or bReads[r] then
                return false;
            end
        end

        return true;
    end

    local function mergeParallelAssignmentStatements(statA, statB)
        local lhs = {};
        local rhs = {};
        local aLhs, bLhs = statA.statement.lhs, statB.statement.lhs;
        local aRhs, bRhs = statA.statement.rhs, statB.statement.rhs;
        for i = 1, #aLhs do lhs[i] = aLhs[i]; end
        for i = 1, #bLhs do lhs[#aLhs + i] = bLhs[i]; end
        for i = 1, #aRhs do rhs[i] = aRhs[i]; end
        for i = 1, #bRhs do rhs[#aRhs + i] = bRhs[i]; end

        return {
            statement = Ast.AssignmentStatement(lhs, rhs),
            writes = unionLookupTables(statA.writes, statB.writes),
            reads = unionLookupTables(statA.reads, statB.reads),
            usesUpvals = statA.usesUpvals or statB.usesUpvals,
        };
    end

    local function mergeAdjacentParallelAssignments(blockstats)
        local merged = {};
        local i = 1;
        while i <= #blockstats do
            local stat = blockstats[i];
            i = i + 1;

            while i <= #blockstats and canMergeParallelAssignmentStatements(stat, blockstats[i]) do
                stat = mergeParallelAssignmentStatements(stat, blockstats[i]);
                i = i + 1;
            end

            table.insert(merged, stat);
        end
        return merged;
    end

    function Compiler:emitContainerFuncBody()
        local blocks = {};

        util.shuffle(self.blocks);
        util.shuffle(self.blocks);

        for i, block in ipairs(self.blocks) do
            local id = block.id;
            local blockstats = block.statements;

            for i = 2, #blockstats do
                local stat = blockstats[i];
                local reads = stat.reads;
                local writes = stat.writes;
                local maxShift = 0;
                local usesUpvals = stat.usesUpvals;
                for shift = 1, i - 1 do
                    local stat2 = blockstats[i - shift];

                    if stat2.usesUpvals and usesUpvals then
                        break;
                    end

                    local reads2 = stat2.reads;
                    local writes2 = stat2.writes;
                    local f = true;

                    for r, b in pairs(reads2) do
                        if(writes[r]) then
                            f = false;
                            break;
                        end
                    end

                    if f then
                        for r, b in pairs(writes2) do
                            if(writes[r]) then
                                f = false;
                                break;
                            end
                            if(reads[r]) then
                                f = false;
                                break;
                            end
                        end
                    end

                    if not f then
                        break
                    end

                    maxShift = shift;
                end

                local shift = math.random(0, maxShift);
                for j = 1, shift do
                    blockstats[i - j], blockstats[i - j + 1] = blockstats[i - j + 1], blockstats[i - j];
                end
            end

            local mergedBlockStats = mergeAdjacentParallelAssignments(blockstats);
            for _=1, 11 do
                mergedBlockStats = mergeAdjacentParallelAssignments(mergedBlockStats);
            end

            blockstats = {};
            for _, stat in ipairs(mergedBlockStats) do
                table.insert(blockstats, stat.statement);
            end

            local block = { id = id, index = i, block = Ast.Block(blockstats, block.scope) }
            table.insert(blocks, block);
        end

        table.sort(blocks, function(a, b)
            if type(a) ~= "table" or type(b) ~= "table" then return false end
            return (a.id or 0) < (b.id or 0)
        end);
        if #blocks >= 6 then
            self.lfSplitId = blocks[math.max(1, math.floor(#blocks / 3))].id;
            self.lfSplitId2 = blocks[math.max(2, math.floor(#blocks * 2 / 3))].id;
        elseif #blocks >= 4 then
            self.lfSplitId = blocks[math.max(1, math.floor(#blocks / 2))].id;
            self.lfSplitId2 = nil;
        else
            self.lfSplitId = nil;
            self.lfSplitId2 = nil;
        end

        local useJumpTable = (#blocks <= 256);
        -- Physical handler order is independent from logical block ids. The
        -- control-flow graph still addresses logical ids; only record emission
        -- and closure installation are shuffled for each build.
        if useJumpTable and #blocks > 1 then
            util.shuffle(blocks);
        end
        -- Derive a build-specific context tag for every logical block. The
        -- physical handler order is shuffled independently; the tag binds the
        -- handler key to its logical block and this build's record parameters.
        -- This is a contextual record transform, not cryptographic encryption.
        local recordTagMod = self.recordTagMod or 65521;
        local function getRecordTag(blockId)
            local r = (tonumber(blockId) or 0) % recordTagMod;
            local inner = (r * (self.recordTagQuad or 1) + (self.recordTagMul or 1)) % recordTagMod;
            return (r * inner + (self.recordTagAdd or 1)) % recordTagMod;
        end
        if useJumpTable then
            for _, b in ipairs(blocks) do
                b._lfRecordTag = getRecordTag(b.id);
            end
        end
        local dispatchVar, dispatchAssigns, whileBody;

        if useJumpTable then
            dispatchVar = self.containerFuncScope:addVariable();
            dispatchVarB = self.containerFuncScope:addVariable();
            dispatchVarC = self.containerFuncScope:addVariable();
            dispatchVarD = self.containerFuncScope:addVariable();
            dispatchAssigns = {};
            do
                local needsATSeal = self.runtime == "Roblox" and self.atLoaderProfile == "CustomThreeStage";
                if needsATSeal then
                    local blob, prog = BackendEncode.program(blocks, {
                        Runtime = self.runtime,
                        ATLoaderProfile = self.atLoaderProfile,
                        Virtualization = self.virtualization,
                    });
                    self.lfBytecode = blob;
                    self.lfProg = prog;
                    self.lfBytecodeKey = prog and prog.expect or 0;
                    self.lfExecOp = prog and prog.ops and prog.ops.CALL or 33;
                    self.lfNeedBcInit = true;
                    self.lfBytecodeVar = self.lfBytecodeVar or self.containerFuncScope:addVariable();
                    self.lfMapVar = self.lfMapVar or self.containerFuncScope:addVariable();
                elseif self.runtime == "Roblox" then
                    -- No-AT Roblox profile uses the same VM dispatch tables, but
                    -- skips the AT-only seal program and its unused client string.
                    self.lfBytecode = false;
                    self.lfProg = nil;
                    self.lfNeedBcInit = false;
                    self.lfBytecodeVar = nil;
                    self.lfMapVar = nil;
                else
                    local blob, prog = BackendEncode.program(blocks, {
                        Runtime = self.runtime,
                        ATLoaderProfile = self.atLoaderProfile,
                        Virtualization = self.virtualization,
                    });
                    self.lfBytecode = blob;
                    self.lfProg = prog;
                    self.lfBytecodeKey = prog and prog.expect or 0;
                    self.lfExecOp = prog and prog.ops and prog.ops.CALL or 33;
                    self.lfNeedBcInit = true;
                    self.lfBytecodeVar = self.lfBytecodeVar or self.containerFuncScope:addVariable();
                    self.lfMapVar = self.lfMapVar or self.containerFuncScope:addVariable();
                end
            end
            local CHUNK = 6;
            local i = 1;
            while i <= #blocks do
                local last = math.min(i + CHUNK - 1, #blocks);
                local facScope = Scope:new(self.containerFuncScope);
                local tabVar = facScope:addVariable();
                local tabVarB = facScope:addVariable();
                local tabVarC = facScope:addVariable();
                local tabVarD = facScope:addVariable();
                local facStats = {};
                for j = i, last do
                    local b = blocks[j];
                    local fnScope = Scope:new(facScope);
                    b.block.scope:setParent(fnScope);
                    local recordTag = b._lfRecordTag or 0;
                    local alias = (b.id + recordTag + (self.dispatchAliasSalt or 0)) % 3;
                    local mul, add, xorv, extra, mul2, add2, bankMul, bankAdd;
                    if alias == 1 then
                        mul, add, xorv = self.posEncMulB or self.posEncMul, self.posEncAddB or 0, self.posEncXorB or 0;
                        extra, mul2, add2 = self.posRtBiasB or 0, self.posEncMul2B or 1, self.posEncAdd2B or 0;
                        bankMul, bankAdd = self.bankMulB or 1, self.bankAddB or 0;
                    elseif alias == 2 then
                        mul, add, xorv = self.posEncMulC or self.posEncMul, self.posEncAddC or 0, self.posEncXorC or 0;
                        extra, mul2, add2 = self.posRtBiasC or 0, self.posEncMul2C or 1, self.posEncAdd2C or 0;
                        bankMul, bankAdd = self.bankMulC or 1, self.bankAddC or 0;
                    else
                        mul, add, xorv = self.posEncMul or 1, self.posEncAdd or 0, self.posEncXor or 0;
                        extra, mul2, add2 = 0, self.posEncMul2 or 1, self.posEncAdd2 or 0;
                        bankMul, bankAdd = self.bankMul or 1, self.bankAdd or 0;
                    end
                    local recordWord = (b.id * 65536) + recordTag;
                    local pre = (recordWord * mul) + add + xorv + 2 * (self.posRtBias or 0) + (self.posRtBias2 or 0) + 2 * (self.posRtBias3 or 0) + 2 * (self.posRtBias4 or 0) + 3 * (self.posRtBias5 or 0) + extra;
                    local enc = (pre * mul2) + add2;
                    local bank = ((b.id * bankMul + bankAdd + (recordTag % 4) * (self.recordTagBankWeight or 1)) % 4);
                    local targetTab = (bank == 0 and tabVar) or (bank == 1 and tabVarB) or (bank == 2 and tabVarC) or tabVarD;
                    local handlerFn = Ast.FunctionLiteralExpression({}, b.block);
                    table.insert(facStats, Ast.AssignmentStatement({
                        Ast.AssignmentIndexing(
                            Ast.VariableExpression(facScope, targetTab),
                            Ast.NumberExpression(enc)
                        )
                    }, {
                        handlerFn
                    }));
                    b._lfEnc = enc;
                    b._lfBank = bank;
                    b._lfAlias = alias;
                end
                table.insert(dispatchAssigns, Ast.FunctionCallStatement(
                    Ast.FunctionLiteralExpression({
                        Ast.VariableExpression(facScope, tabVar),
                        Ast.VariableExpression(facScope, tabVarB),
                        Ast.VariableExpression(facScope, tabVarC),
                        Ast.VariableExpression(facScope, tabVarD)
                    }, Ast.Block(facStats, facScope)),
                    {
                        Ast.VariableExpression(self.containerFuncScope, dispatchVar),
                        Ast.VariableExpression(self.containerFuncScope, dispatchVarB),
                        Ast.VariableExpression(self.containerFuncScope, dispatchVarC),
                        Ast.VariableExpression(self.containerFuncScope, dispatchVarD)
                    }
                ));
                i = last + 1;
            end
            do
                local used = {};
                for _, b in ipairs(blocks) do
                    used[b._lfEnc] = true;
                end
                local decoyScope = Scope:new(self.containerFuncScope);
                local decoyTab = decoyScope:addVariable();
                local decoyTabB = decoyScope:addVariable();
                local decoyTabC = decoyScope:addVariable();
                local decoyTabD = decoyScope:addVariable();
                local decoyStats = {};
                local nDecoy = math.min(10, math.max(4, math.floor(#blocks / 3)));
                local tabs = {decoyTab, decoyTabB, decoyTabC, decoyTabD};
                for n = 1, nDecoy do
                    local fake;
                    repeat
                        fake = math.random(50, 80000);
                    until not used[fake];
                    used[fake] = true;
                    local fnScope = Scope:new(decoyScope);
                    local target = tabs[((n - 1) % 4) + 1];
                    table.insert(decoyStats, Ast.AssignmentStatement({
                        Ast.AssignmentIndexing(
                            Ast.VariableExpression(decoyScope, target),
                            Ast.NumberExpression(fake)
                        )
                    }, {
                        Ast.FunctionLiteralExpression({}, Ast.Block({}, fnScope))
                    }));
                end
                table.insert(dispatchAssigns, Ast.FunctionCallStatement(
                    Ast.FunctionLiteralExpression({
                        Ast.VariableExpression(decoyScope, decoyTab),
                        Ast.VariableExpression(decoyScope, decoyTabB),
                        Ast.VariableExpression(decoyScope, decoyTabC),
                        Ast.VariableExpression(decoyScope, decoyTabD)
                    }, Ast.Block(decoyStats, decoyScope)),
                    {
                        Ast.VariableExpression(self.containerFuncScope, dispatchVar),
                        Ast.VariableExpression(self.containerFuncScope, dispatchVarB),
                        Ast.VariableExpression(self.containerFuncScope, dispatchVarC),
                        Ast.VariableExpression(self.containerFuncScope, dispatchVarD)
                    }
                ));
            end
            -- Dispatch uses the already-generated per-build encoded key and
            -- randomized bank. Do not rescan the bytecode blob to rediscover a
            -- block slot on every executed block.
            local loopScope = self.whileScope or Scope:new(self.containerFuncScope);
            loopScope:setParent(self.containerFuncScope);
            local handlerVar = loopScope:addVariable();
            local vmPick = loopScope:addVariable();
            local aliasVar = loopScope:addVariable();
            local bankMulVar = loopScope:addVariable();
            local bankAddVar = loopScope:addVariable();
            local encKeyVar = loopScope:addVariable();
            local recordResidueVar = loopScope:addVariable();
            local recordTagVar = loopScope:addVariable();
            loopScope:addReferenceToHigherScope(self.containerFuncScope, self.posVar, 4);
            self.lfLuLen = self.lfLuLen or self.containerFuncScope:addVariable();
            self.lfXLen = self.lfXLen or self.containerFuncScope:addVariable();
            self.lfVmLen = self.lfVmLen or self.containerFuncScope:addVariable();
            self.lfLfLen = self.lfLfLen or self.containerFuncScope:addVariable();
            self.lfRbxLen = self.lfRbxLen or self.containerFuncScope:addVariable();
            self.lfBankArr = self.lfBankArr or self.containerFuncScope:addVariable();
            loopScope:addReferenceToHigherScope(self.containerFuncScope, self.lfLuLen);
            loopScope:addReferenceToHigherScope(self.containerFuncScope, self.lfXLen);
            loopScope:addReferenceToHigherScope(self.containerFuncScope, self.lfVmLen);
            loopScope:addReferenceToHigherScope(self.containerFuncScope, self.lfLfLen);
            loopScope:addReferenceToHigherScope(self.containerFuncScope, self.lfRbxLen);
            loopScope:addReferenceToHigherScope(self.containerFuncScope, self.lfBankArr);
            local weightedTerms = {
                { self.lfLuLen, self.posRtBias or 0 },
                { self.lfXLen, self.posRtBias2 or 0 },
                { self.lfVmLen, self.posRtBias3 or 0 },
                { self.lfLfLen, self.posRtBias4 or 0 },
                { self.lfRbxLen, self.posRtBias5 or 0 },
            };
            local function makeEncodedExpr(multiplier, baseConstant, multiplier2, baseConstant2)
                -- The key binds both the logical block id and its per-build
                -- contextual record tag before applying the two affine stages.
                local result = Ast.NumberExpression(baseConstant);
                for _, term in ipairs(weightedTerms) do
                    result = Ast.AddExpression(
                        result,
                        Ast.MulExpression(
                            Ast.VariableExpression(self.containerFuncScope, term[1]),
                            Ast.NumberExpression(term[2])
                        )
                    );
                end
                local recordWord = Ast.AddExpression(
                    Ast.MulExpression(
                        Ast.VariableExpression(self.containerFuncScope, self.posVar),
                        Ast.NumberExpression(65536)
                    ),
                    Ast.VariableExpression(loopScope, recordTagVar)
                );
                local pre = Ast.AddExpression(
                    Ast.MulExpression(recordWord, Ast.NumberExpression(multiplier)),
                    result
                );
                return Ast.AddExpression(
                    Ast.MulExpression(pre, Ast.NumberExpression(multiplier2)),
                    Ast.NumberExpression(baseConstant2)
                );
            end
            local encExprA = makeEncodedExpr(
                self.posEncMul or 1,
                (self.posEncAdd or 0) + (self.posEncXor or 0),
                self.posEncMul2 or 1,
                self.posEncAdd2 or 0
            );
            local encExprB = makeEncodedExpr(
                self.posEncMulB or self.posEncMul or 1,
                (self.posEncAddB or 0) + (self.posEncXorB or 0) + (self.posRtBiasB or 0),
                self.posEncMul2B or 1,
                self.posEncAdd2B or 0
            );
            local encExprC = makeEncodedExpr(
                self.posEncMulC or self.posEncMul or 1,
                (self.posEncAddC or 0) + (self.posEncXorC or 0) + (self.posRtBiasC or 0),
                self.posEncMul2C or 1,
                self.posEncAdd2C or 0
            );
            -- Build distinct AST variable nodes for each use. Reusing one
            -- node instance in multiple parents can confuse scope/parent
            -- bookkeeping in later AST passes.
            local recordResidueExpr = Ast.ModExpression(
                Ast.VariableExpression(self.containerFuncScope, self.posVar),
                Ast.NumberExpression(self.recordTagMod or 65521)
            );
            local recordInnerExpr = Ast.ModExpression(
                Ast.AddExpression(
                    Ast.MulExpression(
                        Ast.VariableExpression(loopScope, recordResidueVar),
                        Ast.NumberExpression(self.recordTagQuad or 1)
                    ),
                    Ast.NumberExpression(self.recordTagMul or 1)
                ),
                Ast.NumberExpression(self.recordTagMod or 65521)
            );
            local recordTagExpr = Ast.ModExpression(
                Ast.AddExpression(
                    Ast.MulExpression(
                        Ast.VariableExpression(loopScope, recordResidueVar),
                        recordInnerExpr
                    ),
                    Ast.NumberExpression(self.recordTagAdd or 1)
                ),
                Ast.NumberExpression(self.recordTagMod or 65521)
            );
            local aliasExpr = Ast.ModExpression(
                Ast.AddExpression(
                    Ast.AddExpression(
                        Ast.VariableExpression(self.containerFuncScope, self.posVar),
                        Ast.VariableExpression(loopScope, recordTagVar)
                    ),
                    Ast.NumberExpression(self.dispatchAliasSalt or 0)
                ),
                Ast.NumberExpression(3)
            );
            local bankMixed = Ast.AddExpression(
                Ast.AddExpression(
                    Ast.MulExpression(
                        Ast.VariableExpression(self.containerFuncScope, self.posVar),
                        Ast.VariableExpression(loopScope, bankMulVar)
                    ),
                    Ast.VariableExpression(loopScope, bankAddVar)
                ),
                Ast.MulExpression(
                    Ast.ModExpression(Ast.VariableExpression(loopScope, recordTagVar), Ast.NumberExpression(4)),
                    Ast.NumberExpression(self.recordTagBankWeight or 1)
                )
            );
            local bankValue = Ast.AddExpression(
                Ast.ModExpression(bankMixed, Ast.NumberExpression(4)),
                Ast.NumberExpression(1)
            );
            local aliasOneScope = Scope:new(loopScope);
            local aliasTwoScope = Scope:new(loopScope);
            local aliasSelect = Ast.IfStatement(
                Ast.EqualsExpression(Ast.VariableExpression(loopScope, aliasVar), Ast.NumberExpression(1)),
                Ast.Block({
                    Ast.AssignmentStatement({Ast.AssignmentVariable(loopScope, encKeyVar)}, {encExprB}),
                    Ast.AssignmentStatement({Ast.AssignmentVariable(loopScope, bankMulVar)}, {Ast.NumberExpression(self.bankMulB or 1)}),
                    Ast.AssignmentStatement({Ast.AssignmentVariable(loopScope, bankAddVar)}, {Ast.NumberExpression(self.bankAddB or 0)}),
                }, aliasOneScope),
                {
                    {
                        condition = Ast.EqualsExpression(Ast.VariableExpression(loopScope, aliasVar), Ast.NumberExpression(2)),
                        body = Ast.Block({
                            Ast.AssignmentStatement({Ast.AssignmentVariable(loopScope, encKeyVar)}, {encExprC}),
                            Ast.AssignmentStatement({Ast.AssignmentVariable(loopScope, bankMulVar)}, {Ast.NumberExpression(self.bankMulC or 1)}),
                            Ast.AssignmentStatement({Ast.AssignmentVariable(loopScope, bankAddVar)}, {Ast.NumberExpression(self.bankAddC or 0)}),
                        }, aliasTwoScope),
                    }
                },
                nil
            );
            whileBody = Ast.Block({
                Ast.LocalVariableDeclaration(loopScope, {recordResidueVar}, {recordResidueExpr}),
                Ast.LocalVariableDeclaration(loopScope, {recordTagVar}, {recordTagExpr}),
                Ast.LocalVariableDeclaration(loopScope, {aliasVar}, {aliasExpr}),
                Ast.LocalVariableDeclaration(loopScope, {encKeyVar}, {encExprA}),
                Ast.LocalVariableDeclaration(loopScope, {bankMulVar}, {Ast.NumberExpression(self.bankMul or 1)}),
                Ast.LocalVariableDeclaration(loopScope, {bankAddVar}, {Ast.NumberExpression(self.bankAdd or 0)}),
                aliasSelect,
                Ast.LocalVariableDeclaration(loopScope, {vmPick}, {
                    Ast.IndexExpression(
                        Ast.VariableExpression(self.containerFuncScope, self.lfBankArr),
                        bankValue
                    )
                }),
                Ast.LocalVariableDeclaration(loopScope, {handlerVar}, {
                    Ast.IndexExpression(
                        Ast.VariableExpression(loopScope, vmPick),
                        Ast.VariableExpression(loopScope, encKeyVar)
                    )
                }),
                Ast.IfStatement(
                    Ast.VariableExpression(loopScope, handlerVar),
                    Ast.Block({
                        Ast.FunctionCallStatement(Ast.VariableExpression(loopScope, handlerVar), {})
                    }, Scope:new(loopScope)),
                    {},
                    Ast.Block({
                        Ast.AssignmentStatement({
                            Ast.AssignmentVariable(self.containerFuncScope, self.posVar)
                        }, { Ast.NilExpression() })
                    }, Scope:new(loopScope))
                )
            }, loopScope);
        else
            local function buildBlockThresholdCondition(scope, leftId, rightId)
                -- Block ids are sorted and integer-valued. A midpoint using <=
                -- handles adjacent ids too (where floor(midpoint) == leftId).
                local bound = math.floor((leftId + rightId) / 2);
                return Ast.LessThanOrEqualsExpression(
                    self:pos(scope),
                    Ast.NumberExpression(bound)
                );
            end
            local function buildInvalidPositionBlock(pScope)
                local invalidScope = Scope:new(pScope);
                invalidScope:addReferenceToHigherScope(self.containerFuncScope, self.posVar);
                return Ast.Block({
                    Ast.AssignmentStatement({
                        Ast.AssignmentVariable(self.containerFuncScope, self.posVar)
                    }, { Ast.NilExpression() })
                }, invalidScope);
            end
            local function buildElseifChain(tb, l, r, pScope)
                if r < l then
                    return buildInvalidPositionBlock(pScope);
                end
                local len = r - l + 1;
                if len == 1 then
                    tb[l].block.scope:setParent(pScope);
                    return tb[l].block;
                end
                if len <= 4 then
                    local ifScope = Scope:new(pScope);
                    local elseifs = {};
                    tb[l].block.scope:setParent(ifScope);
                    local firstCondition = buildBlockThresholdCondition(ifScope, tb[l].id, tb[l + 1].id);
                    local firstBody = tb[l].block;
                    for i = l + 1, r - 1 do
                        tb[i].block.scope:setParent(ifScope);
                        table.insert(elseifs, {
                            condition = buildBlockThresholdCondition(ifScope, tb[i].id, tb[i + 1].id),
                            body = tb[i].block
                        });
                    end
                    tb[r].block.scope:setParent(ifScope);
                    return Ast.Block({
                        Ast.IfStatement(firstCondition, firstBody, elseifs, tb[r].block)
                    }, ifScope);
                end
                local mid = l + math.ceil(len / 2);
                local leftLast = mid - 1;
                local bound = math.floor((tb[leftLast].id + tb[mid].id) / 2);
                local ifScope = Scope:new(pScope);
                local lBlock = buildElseifChain(tb, l, leftLast, ifScope);
                local rBlock = buildElseifChain(tb, mid, r, ifScope);
                local condition = Ast.LessThanOrEqualsExpression(
                    self:pos(ifScope),
                    Ast.NumberExpression(bound)
                );
                return Ast.Block({
                    Ast.IfStatement(condition, lBlock, {}, rBlock)
                }, ifScope);
            end
            self.lfShadowA = self.containerFuncScope:addVariable();
            self.lfShadowB = self.containerFuncScope:addVariable();
            local treeScope = Scope:new(self.containerFuncScope);
            local dispatchTree = buildElseifChain(blocks, 1, #blocks, treeScope);
            -- The upvalue-length sentinel is negative; all real block ids are
            -- positive. Reject out-of-range positions before entering the tree.
            local validPosition = Ast.AndExpression(
                Ast.GreaterThanOrEqualsExpression(
                    self:pos(treeScope),
                    Ast.NumberExpression(blocks[1].id)
                ),
                Ast.LessThanOrEqualsExpression(
                    self:pos(treeScope),
                    Ast.NumberExpression(blocks[#blocks].id)
                )
            );
            whileBody = Ast.Block({
                Ast.IfStatement(
                    validPosition,
                    dispatchTree,
                    {},
                    buildInvalidPositionBlock(treeScope)
                )
            }, treeScope);
            do
                local noATRoblox = self.runtime == "Roblox" and self.atLoaderProfile == "None";
                local bcVar;
                if noATRoblox then
                    self.lfBytecode = false;
                    self.lfBytecodeKey = nil;
                    self.lfNeedBcInit = false;
                    self.lfBytecodeVar = nil;
                    -- The legacy fallback tree no longer consumes this probe;
                    -- reserve an AST-local id only for construction of its
                    -- dormant diagnostic expression below, without emitting a blob.
                    bcVar = self.containerFuncScope:addVariable();
                else
                    local blob, key = BackendEncode.pack(blocks);
                    self.lfBytecode = blob;
                    self.lfBytecodeKey = key;
                    bcVar = self.containerFuncScope:addVariable();
                    self.lfBytecodeVar = bcVar;
                    self.whileScope:addReferenceToHigherScope(self.containerFuncScope, bcVar, 2);
                end
                local chkScope = Scope:new(self.whileScope);
                whileBody.scope:setParent(chkScope);
                local posExpr = Ast.VariableExpression(self.containerFuncScope, self.posVar);
                local packed = Ast.FunctionCallExpression(
                    Ast.IndexExpression(Ast.VariableExpression(self.scope, self.stringVar or self.unpackVar), Ast.StringExpression("char")),
                    {
                        Ast.ModExpression(posExpr, Ast.NumberExpression(256)),
                    }
                );
                -- Lightweight membership: key-xor id must sit in blob (string.find).
                -- string.char(pos%256) is only a probe; full 3-byte pack is in blob.
                local findCall = Ast.FunctionCallExpression(
                    Ast.IndexExpression(
                        Ast.VariableExpression(self.containerFuncScope, bcVar),
                        Ast.StringExpression("find")
                    ),
                    {
                        Ast.FunctionCallExpression(
                            Ast.IndexExpression(
                                Ast.VariableExpression(self.scope, self.unpackVar),
                                Ast.StringExpression("char")
                            ),
                            {
                                Ast.ModExpression(
                                    Ast.VariableExpression(self.containerFuncScope, self.posVar),
                                    Ast.NumberExpression(256)
                                )
                            }
                        ),
                        Ast.NumberExpression(1),
                        Ast.BooleanExpression(true),
                    }
                );
                -- Avoid depending on string table layout: use global string via extra var if present.
                -- Fallback: always run if-tree; bytecode blob still emitted as constant.
                whileBody = Ast.Block({
                    Ast.DoStatement(whileBody),
                }, chkScope);
                if not noATRoblox then
                    self.lfNeedBcInit = true;
                end
            end
        end
        if self.whileScope then
            -- Ensure whileScope is properly connected
            self.whileScope:setParent(self.containerFuncScope);
        end

        self.whileScope:addReferenceToHigherScope(self.containerFuncScope, self.returnVar, 1);
        self.whileScope:addReferenceToHigherScope(self.containerFuncScope, self.posVar);

        self.containerFuncScope:addReferenceToHigherScope(self.scope, self.unpackVar);

        local shadowVar = self.lfShadowA or self.containerFuncScope:addVariable();
        local shadowVar2 = self.lfShadowB or self.containerFuncScope:addVariable();
        self.whileScope:addReferenceToHigherScope(self.containerFuncScope, shadowVar, 3);
        self.whileScope:addReferenceToHigherScope(self.containerFuncScope, shadowVar2, 3);
        if self.stateVar then
            self.whileScope:addReferenceToHigherScope(self.containerFuncScope, self.stateVar, 2);
        end

        if whileBody.scope ~= self.whileScope and whileBody.scope.parentScope ~= self.whileScope then
            whileBody.scope:setParent(self.whileScope);
        end
        local guardedWhileStats = {}
        table.insert(guardedWhileStats, Ast.DoStatement(whileBody))
        table.insert(guardedWhileStats, Ast.AssignmentStatement({
            Ast.AssignmentVariable(self.containerFuncScope, shadowVar)
        }, {
            Ast.VariableExpression(self.containerFuncScope, self.posVar)
        }))
        table.insert(guardedWhileStats, Ast.AssignmentStatement({
            Ast.AssignmentVariable(self.containerFuncScope, shadowVar2)
        }, {
            Ast.VariableExpression(self.containerFuncScope, shadowVar)
        }))
        local guardedWhileBody = Ast.Block(guardedWhileStats, self.whileScope);

        local declarations = {
            self.returnVar,
            shadowVar,
            shadowVar2,
        }

        for i, var in pairs(self.registerVars) do
            if(i ~= MAX_REGS) then
                table.insert(declarations, var);
            end
        end

        local stats = {}

        if self.maxUsedRegister >= MAX_REGS then
            table.insert(stats, Ast.LocalVariableDeclaration(self.containerFuncScope, {self.registerVars[MAX_REGS]}, {Ast.TableConstructorExpression({})}));
        end

        if self.stateVar then
            table.insert(stats, Ast.LocalVariableDeclaration(self.containerFuncScope, {self.stateVar}, {Ast.TableConstructorExpression({})}));
            table.insert(stats, Ast.AssignmentStatement({
                Ast.AssignmentIndexing(
                    Ast.VariableExpression(self.containerFuncScope, self.stateVar),
                    Ast.NumberExpression(self.posNonceKey or 0)
                )
            }, {
                Ast.NumberExpression(self.posEncXor or 0)
            }));
        end
        table.insert(stats, Ast.LocalVariableDeclaration(self.containerFuncScope, util.shuffle(declarations), {}));
        if self.lfNeedBcInit and self.lfBytecodeVar and self.lfBytecode then
            table.insert(stats, Ast.LocalVariableDeclaration(self.containerFuncScope, {self.lfBytecodeVar}, {
                Ast.StringExpression(self.lfBytecode)
            }));
        end
        table.insert(stats, Ast.AssignmentStatement({
            Ast.AssignmentVariable(self.containerFuncScope, shadowVar)
        }, {
            Ast.VariableExpression(self.containerFuncScope, self.posVar)
        }));
        table.insert(stats, Ast.AssignmentStatement({
            Ast.AssignmentVariable(self.containerFuncScope, shadowVar2)
        }, {
            Ast.VariableExpression(self.containerFuncScope, shadowVar)
        }));
        if useJumpTable and dispatchVar then
            table.insert(stats, Ast.LocalVariableDeclaration(self.containerFuncScope, {dispatchVar}, {Ast.TableConstructorExpression({})}));
            if dispatchVarB then
                table.insert(stats, Ast.LocalVariableDeclaration(self.containerFuncScope, {dispatchVarB}, {Ast.TableConstructorExpression({})}));
            end
            if dispatchVarC then
                table.insert(stats, Ast.LocalVariableDeclaration(self.containerFuncScope, {dispatchVarC}, {Ast.TableConstructorExpression({})}));
            end
            if dispatchVarD then
                table.insert(stats, Ast.LocalVariableDeclaration(self.containerFuncScope, {dispatchVarD}, {Ast.TableConstructorExpression({})}));
            end
            if self.lfLuLen then
                table.insert(stats, Ast.LocalVariableDeclaration(self.containerFuncScope, {self.lfLuLen, self.lfXLen, self.lfVmLen, self.lfLfLen, self.lfRbxLen}, {
                    Ast.NumberExpression(2),
                    Ast.NumberExpression(1),
                    Ast.NumberExpression(2),
                    Ast.NumberExpression(2),
                    Ast.NumberExpression(3),
                }));
            end
            if self.lfBankArr and dispatchVar and dispatchVarB and dispatchVarC and dispatchVarD then
                table.insert(stats, Ast.LocalVariableDeclaration(self.containerFuncScope, {self.lfBankArr}, {
                    Ast.TableConstructorExpression({
                        Ast.TableEntry(Ast.VariableExpression(self.containerFuncScope, dispatchVar)),
                        Ast.TableEntry(Ast.VariableExpression(self.containerFuncScope, dispatchVarB)),
                        Ast.TableEntry(Ast.VariableExpression(self.containerFuncScope, dispatchVarC)),
                        Ast.TableEntry(Ast.VariableExpression(self.containerFuncScope, dispatchVarD)),
                    })
                }));
            end
            for _, assign in ipairs(dispatchAssigns or {}) do
                table.insert(stats, assign);
            end
        end

        -- AT is installed separately from the jump-table bytecode decoder so
        -- it also covers the large-script fallback path (>256 VM blocks).
        VmEmit.installAT(self, stats);
        if self.lfATPeriodicGate then
            table.insert(guardedWhileBody.statements, 1, self.lfATPeriodicGate)
        end
        -- The runtime no longer reparses the same bind-mark bytecode and
        -- performs a linear scan per basic block. The bytecode seal is checked
        -- by the one-time/periodic AT helper; dispatch remains encoded.
        do
            local gScope, gId = self.containerFuncScope:resolve("game");
            local nilScope = Scope:new(self.containerFuncScope);
            table.insert(stats, Ast.IfStatement(
                Ast.EqualsExpression(
                    Ast.VariableExpression(gScope, gId),
                    Ast.NilExpression()
                ),
                Ast.Block({
                    Ast.AssignmentStatement({
                        Ast.AssignmentVariable(self.containerFuncScope, self.posVar)
                    }, { Ast.NilExpression() })
                }, nilScope),
                {},
                nil
            ));
        end
        table.insert(stats, Ast.WhileStatement(guardedWhileBody, Ast.AndExpression(
            Ast.VariableExpression(self.containerFuncScope, self.posVar),
            Ast.EqualsExpression(
                Ast.VariableExpression(self.containerFuncScope, shadowVar),
                Ast.VariableExpression(self.containerFuncScope, self.posVar)
            )
        )));


        -- The container exit marker is build-specific and known at compile
        -- time. Keep it as a numeric VM state marker; do not derive it from a
        -- runtime proxy or invoke a length metamethod on captured values.
        table.insert(stats, Ast.AssignmentStatement({
            Ast.AssignmentVariable(self.containerFuncScope, self.posVar)
        }, {
            Ast.NumberExpression(self.containerExitSentinel)
        }));

        table.insert(stats, Ast.ReturnStatement{
            Ast.FunctionCallExpression(Ast.VariableExpression(self.scope, self.unpackVar), {
                Ast.VariableExpression(self.containerFuncScope, self.returnVar)
            });
        });

        return Ast.Block(stats, self.containerFuncScope);
    end
end
