-- Source-level lowering for Luau syntax that has no runtime representation.
-- This intentionally preserves byte positions/newlines when erasing types so
-- parser diagnostics remain close to the original input.
local Tokenizer = require("prometheus.tokenizer")
local Enums = require("prometheus.enums")

local M = {}

local function longBracketOpen(src, i)
    if src:sub(i, i) ~= "[" then return nil end
    local j = i + 1
    while src:sub(j, j) == "=" do j = j + 1 end
    if src:sub(j, j) == "[" then
        return src:sub(i + 1, j - 1), j + 1
    end
    return nil
end

local function skipLongBracket(src, i)
    local eq, bodyStart = longBracketOpen(src, i)
    if not eq then return nil end
    local close = "]" .. eq .. "]"
    local at = src:find(close, bodyStart, true)
    return at and (at + #close) or (#src + 1)
end

local function skipQuoted(src, i, quote)
    i = i + 1
    while i <= #src do
        local c = src:sub(i, i)
        if c == "\\" then
            i = i + 2
        elseif c == quote then
            return i + 1
        else
            i = i + 1
        end
    end
    return #src + 1
end

local function skipComment(src, i)
    if src:sub(i, i + 1) ~= "--" then return nil end
    local longEnd = skipLongBracket(src, i + 2)
    if longEnd then return longEnd end
    local nl = src:find("\n", i + 2, true)
    return nl and (nl + 1) or (#src + 1)
end

local function decodeBacktickText(text)
    local out, i = {}, 1
    local map = {
        ["n"] = "\n", ["r"] = "\r", ["t"] = "\t", ["\\"] = "\\",
        ["`"] = "`", ["{"] = "{", ["}"] = "}", ["\""] = "\"",
    }
    while i <= #text do
        local c = text:sub(i, i)
        if c == "\\" and i < #text then
            local n = text:sub(i + 1, i + 1)
            out[#out + 1] = map[n] or n
            i = i + 2
        else
            out[#out + 1] = c
            i = i + 1
        end
    end
    return table.concat(out)
end

local function findInterpolationEnd(src, start)
    local depth, i = 1, start
    while i <= #src do
        local c = src:sub(i, i)
        if c == "\\" then
            i = i + 2
        elseif c == "'" or c == '"' then
            i = skipQuoted(src, i, c)
        elseif c == "-" and src:sub(i, i + 1) == "--" then
            i = skipComment(src, i)
        elseif c == "[" then
            i = skipLongBracket(src, i) or (i + 1)
        elseif c == "{" then
            depth = depth + 1
            i = i + 1
        elseif c == "}" then
            depth = depth - 1
            if depth == 0 then return i end
            i = i + 1
        else
            i = i + 1
        end
    end
    return nil
end

local function lowerInterpolatedStrings(src)
    local out, i = {}, 1
    while i <= #src do
        local c = src:sub(i, i)
        if c == "'" or c == '"' then
            local j = skipQuoted(src, i, c)
            out[#out + 1] = src:sub(i, j - 1)
            i = j
        elseif c == "-" and src:sub(i, i + 1) == "--" then
            local j = skipComment(src, i)
            out[#out + 1] = src:sub(i, j - 1)
            i = j
        elseif c == "[" then
            local j = skipLongBracket(src, i)
            if j then
                out[#out + 1] = src:sub(i, j - 1)
                i = j
            else
                out[#out + 1] = c
                i = i + 1
            end
        elseif c == "`" then
            local parts, text, j, interpolated = {}, {}, i + 1, false
            while j <= #src do
                local ch = src:sub(j, j)
                if ch == "\\" and j < #src then
                    text[#text + 1] = ch .. src:sub(j + 1, j + 1)
                    j = j + 2
                elseif ch == "`" then
                    break
                elseif ch == "{" then
                    local close = findInterpolationEnd(src, j + 1)
                    if not close then
                        error("Luau interpolation: missing closing '}'", 0)
                    end
                    interpolated = true
                    local literal = decodeBacktickText(table.concat(text))
                    if #literal > 0 then parts[#parts + 1] = string.format("%q", literal) end
                    text = {}
                    local expression = src:sub(j + 1, close - 1)
                    if expression:match("^%s*$") then
                        error("Luau interpolation: empty expression", 0)
                    end
                    parts[#parts + 1] = "tostring(" .. expression .. ")"
                    j = close + 1
                else
                    text[#text + 1] = ch
                    j = j + 1
                end
            end
            if j > #src then error("Luau interpolation: missing closing '`'", 0) end
            local literal = decodeBacktickText(table.concat(text))
            if #literal > 0 then parts[#parts + 1] = string.format("%q", literal) end
            if not interpolated then
                out[#out + 1] = string.format("%q", literal)
            elseif #parts == 0 then
                out[#out + 1] = '""'
            else
                out[#out + 1] = "(" .. table.concat(parts, " .. ") .. ")"
            end
            i = j + 1
        else
            out[#out + 1] = c
            i = i + 1
        end
    end
    return table.concat(out)
end

local function tokenText(t)
    return t and (t.source or t.value) or ""
end

local function blankRange(chars, first, last)
    for p = first, last do
        local c = chars[p]
        if c ~= "\n" and c ~= "\r" then chars[p] = " " end
    end
end

local function depthStep(v, depth)
    if v == "(" or v == "{" or v == "[" or v == "<" then
        depth = depth + 1
    elseif v == ")" or v == "}" or v == "]" or v == ">" then
        depth = math.max(0, depth - 1)
    end
    return depth
end

local function typeEnd(tokens, startIndex, mode)
    local paren, brace, bracket, angle = 0, 0, 0, 0
    local last = startIndex - 1
    local saw = false
    local previous = ""
    local continuation = { ["|"] = true, ["&"] = true, ["->"] = true, [","] = true, ["="] = true }
    local stopWords = { ["return"] = true, ["local"] = true, ["if"] = true, ["for"] = true,
        ["while"] = true, ["repeat"] = true, ["break"] = true, ["continue"] = true,
        ["do"] = true, ["end"] = true, ["else"] = true, ["elseif"] = true }
    local startLine = tokens[startIndex] and tokens[startIndex].line or 0
    local lastLine = startLine
    for i = startIndex, #tokens do
        local t = tokens[i]
        local v = tokenText(t)
        local top = paren == 0 and brace == 0 and bracket == 0 and angle == 0
        if saw and top then
            if mode == "annotation" and (v == "," or v == ")" or v == "=" or v == ";" or v == "in" or v == "do") then
                break
            end
            if mode == "cast" and (v == "," or v == ")" or v == "]" or v == "}" or v == ";"
                or v == "+" or v == "-" or v == "*" or v == "/" or v == "%" or v == "^"
                or v == "and" or v == "or" or v == "==" or v == "~=" or v == "<" or v == ">"
                or v == "<=" or v == ">=") then
                break
            end
            if mode == "return" and (v == ";" or stopWords[v]) then break end
            if t.line > lastLine and not continuation[previous] and not continuation[v] then break end
        end
        if v == "(" then paren = paren + 1
        elseif v == ")" then if paren == 0 and mode == "annotation" then break else paren = math.max(0, paren - 1) end
        elseif v == "{" then brace = brace + 1
        elseif v == "}" then if brace == 0 then break else brace = brace - 1 end
        elseif v == "[" then bracket = bracket + 1
        elseif v == "]" then if bracket == 0 then break else bracket = bracket - 1 end
        elseif v == "<" then angle = angle + 1
        elseif v == ">" then if angle > 0 then angle = angle - 1 end
        elseif v == ";" and top then break end
        saw = true
        last = i
        lastLine = t.line
        previous = v
    end
    return last
end

local function eraseTypeSyntax(src)
    local tokenizer = Tokenizer:new({ LuaVersion = Enums.LuaVersion.LuaU })
    tokenizer:append(src)
    local tokens = tokenizer:scanAll()
    local n = #tokens - 1
    local chars = {}
    for i = 1, #src do chars[i] = src:sub(i, i) end
    local removed = {}
    local function mark(firstToken, lastToken)
        if not firstToken or not lastToken or lastToken < firstToken then return end
        local first = tokens[firstToken].startPos + 1
        local last = tokens[lastToken].endPos
        if first >= 1 and last >= first then
            blankRange(chars, first, math.min(last, #chars))
            for j = firstToken, lastToken do removed[j] = true end
        end
    end

    -- Lower Luau attributes in both forms: @name and @[name, other(args)].
    -- Attribute arguments are compile-time metadata and have no runtime form.
    for i = 1, n do
        if not removed[i] and tokenText(tokens[i]) == "@" and tokens[i + 1] then
            local finish = i
            if tokenText(tokens[i + 1]) == "[" then
                local depth, j = 1, i + 2
                while j <= n and depth > 0 do
                    local value = tokenText(tokens[j])
                    if value == "[" then depth = depth + 1
                    elseif value == "]" then depth = depth - 1 end
                    finish = j
                    j = j + 1
                end
                if depth ~= 0 then error("Luau attribute: missing closing ']'", 0) end
            elseif tokens[i + 1].kind == Tokenizer.TokenKind.Ident then
                finish = i + 1
                if tokenText(tokens[i + 2]) == "(" then
                    local depth, j = 1, i + 3
                    finish = i + 2
                    while j <= n and depth > 0 do
                        local value = tokenText(tokens[j])
                        if value == "(" then depth = depth + 1
                        elseif value == ")" then depth = depth - 1 end
                        finish = j
                        j = j + 1
                    end
                    if depth ~= 0 then error("Luau attribute: missing closing ')'", 0) end
                end
            end
            if finish > i then mark(i, finish) end
        end
    end

    -- Erase type-function declarations. These are evaluated by the type
    -- checker and are not part of runtime Luau code.
    local function findTypeFunctionEnd(bodyStart)
        local stack = { "end" }
        local i = bodyStart
        while i <= n do
            local value = tokenText(tokens[i])
            local top = stack[#stack]
            if value == "function" or value == "if" then
                stack[#stack + 1] = "end"
            elseif value == "for" or value == "while" then
                stack[#stack + 1] = "do"
            elseif value == "repeat" then
                stack[#stack + 1] = "until"
            elseif value == "do" then
                if top == "do" then
                    stack[#stack] = "end"
                else
                    stack[#stack + 1] = "end"
                end
            elseif value == "end" then
                if top ~= "until" then
                    table.remove(stack)
                    if #stack == 0 then return i end
                end
            elseif value == "until" and top == "until" then
                table.remove(stack)
                if #stack == 0 then return i end
            end
            i = i + 1
        end
        return nil
    end

    for i = 1, n do
        if tokenText(tokens[i]) == "type" and tokenText(tokens[i + 1]) == "function" then
            local previous = tokenText(tokens[i - 1])
            local atStatementStart = i == 1 or tokens[i - 1].line < tokens[i].line
                or previous == ";" or previous == "export"
            if atStatementStart then
                local j = i + 2
                -- Skip function name and optional generic list until parameter list.
                while j <= n and tokenText(tokens[j]) ~= "(" and tokenText(tokens[j]) ~= ";" do j = j + 1 end
                if tokenText(tokens[j]) == "(" then
                    local depth = 1
                    j = j + 1
                    while j <= n and depth > 0 do
                        local value = tokenText(tokens[j])
                        if value == "(" then depth = depth + 1 elseif value == ")" then depth = depth - 1 end
                        j = j + 1
                    end
                    if depth == 0 then
                        -- Skip optional return annotation up to the first body line.
                        if tokenText(tokens[j]) == ":" then
                            local returnLine = tokens[j].line
                            j = j + 1
                            while j <= n and tokens[j].line == returnLine
                                and tokenText(tokens[j]) ~= "local" and tokenText(tokens[j]) ~= "return"
                                and tokenText(tokens[j]) ~= "if" and tokenText(tokens[j]) ~= "for"
                                and tokenText(tokens[j]) ~= "while" do
                                j = j + 1
                            end
                        end
                        local finish = findTypeFunctionEnd(j)
                        if finish then mark(previous == "export" and (i - 1) or i, finish) end
                    end
                end
            end
        end
    end

    -- Erase `type Name<...> = ...` and `export type ...` declarations.
    for i = 1, n do
        local v = tokenText(tokens[i])
        if v == "type" then
            local previous = tokenText(tokens[i - 1])
            local atStatementStart = i == 1 or tokens[i - 1].line < tokens[i].line or previous == ";" or previous == "export"
            if atStatementStart and tokens[i + 1] and tokens[i + 1].kind == Tokenizer.TokenKind.Ident then
                local j = i + 2
                if tokenText(tokens[j]) == "<" then
                    local d = 1; j = j + 1
                    while j <= n and d > 0 do
                        local x = tokenText(tokens[j])
                        if x == "<" then d = d + 1 elseif x == ">" then d = d - 1 end
                        j = j + 1
                    end
                end
                if tokenText(tokens[j]) == "=" then
                    local finish = typeEnd(tokens, j + 1, "alias")
                    if finish >= j + 1 then mark(previous == "export" and (i - 1) or i, finish) end
                end
            end
        end
    end

    -- Identify function parameter lists so `obj:Method()` is not mistaken for
    -- a parameter annotation.
    local functionParens = {}
    for i = 1, n do
        if tokenText(tokens[i]) == "function" then
            local j = i + 1
            while j <= n do
                local v = tokenText(tokens[j])
                if v == "(" then functionParens[j] = true; break end
                if v == ";" or v == "=" or v == "return" or v == "then" or v == "do" then break end
                j = j + 1
            end
        end
    end
    local parenStack, functionDepth = {}, {}
    for i = 1, n do
        local v = tokenText(tokens[i])
        if v == "(" then
            parenStack[#parenStack + 1] = i
        elseif v == ")" then
            local open = table.remove(parenStack)
            if open and functionParens[open] then functionDepth[i] = open end
        end
    end

    -- Erase parameter, local-variable, loop-variable and return annotations.
    for i = 1, n do
        if not removed[i] and tokenText(tokens[i]) == ":" then
            local prev = tokenText(tokens[i - 1])
            local prev2 = tokenText(tokens[i - 2])
            local isParam = false
            -- Function argument annotations are enclosed by a known function
            -- parameter paren. The binding before ':' can be an identifier or
            -- the vararg token (`...`) for generic/variadic type packs.
            for open in pairs(functionParens) do
                if open < i then
                    local close
                    for ci, oi in pairs(functionDepth) do
                        if oi == open then close = ci; break end
                    end
                    if close and open < i and i < close then isParam = true; break end
                end
            end
            local isLocal = prev2 == "local" or prev2 == "for" or prev2 == "const"
            if prev2 == "," then
                -- A comma in a function parameter list is covered by isParam;
                -- otherwise allow comma-separated local/for declarations.
                local k = i - 2
                while k > 0 and tokens[k].line == tokens[i].line and tokenText(tokens[k]) ~= "local" and tokenText(tokens[k]) ~= "for" and tokenText(tokens[k]) ~= "const" and tokenText(tokens[k]) ~= "=" do k = k - 1 end
                if tokenText(tokens[k]) == "local" or tokenText(tokens[k]) == "for" then isLocal = true end
            end
            local isReturn = functionDepth[i - 1] ~= nil
            if isParam or isLocal or isReturn then
                local mode = isReturn and "return" or "annotation"
                local finish = typeEnd(tokens, i + 1, mode)
                if finish >= i + 1 then mark(i, finish) end
            end
        end
    end

    -- Erase generic type argument lists on call sites, e.g. `identity<T>(x)`.
    for i = 2, n do
        if not removed[i] and tokenText(tokens[i]) == "<" then
            local previous = tokenText(tokens[i - 1])
            local canBeGenericCall = tokens[i - 1].kind == Tokenizer.TokenKind.Ident
                or previous == ")" or previous == "]" or previous == "." or previous == ":"
            if canBeGenericCall then
                local depth, j = 1, i + 1
                while j <= n and depth > 0 do
                    local value = tokenText(tokens[j])
                    if value == "<" then depth = depth + 1
                    elseif value == ">" then depth = depth - 1 end
                    j = j + 1
                end
                if depth == 0 and tokenText(tokens[j]) == "(" then
                    mark(i, j - 1)
                end
            end
        end
    end

    -- Erase type casts: expression :: Type.
    for i = 1, n do
        if not removed[i] and tokenText(tokens[i]) == "::" then
            local finish = typeEnd(tokens, i + 1, "cast")
            if finish >= i + 1 then mark(i, finish) end
        end
    end

    -- Erase generic parameter lists on function declarations.
    for i = 1, n do
        if tokenText(tokens[i]) == "function" then
            local j = i + 1
            while j <= n and tokenText(tokens[j]) ~= "(" and tokenText(tokens[j]) ~= "=" and tokenText(tokens[j]) ~= ";" do
                if tokenText(tokens[j]) == "<" then
                    local d, k = 1, j + 1
                    while k <= n and d > 0 do
                        local v = tokenText(tokens[k])
                        if v == "<" then d = d + 1 elseif v == ">" then d = d - 1 end
                        k = k + 1
                    end
                    if d == 0 then mark(j, k - 1) end
                    break
                end
                j = j + 1
            end
        end
    end

    return table.concat(chars)
end

function M.process(source)
    if type(source) ~= "string" then error("Luau source must be a string", 2) end
    local lowered = lowerInterpolatedStrings(source)
    return eraseTypeSyntax(lowered)
end

return M
