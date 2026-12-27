-- Expression engine of the calculator: tokenizer, recursive descent parser and evaluator.
--
--   local expr = mosaic.lib("expr")
--   local ctx = { vars = {}, deg = false }
--   local v, err, col = expr.eval("2(3+4)!", ctx)
--
-- Why not `load("return " .. text)`: it has no implicit multiplication (`2pi`), no factorial, no
-- degree mode, does not take `x = 5`, and its errors talk about Lua syntax, not about the math the
-- person typed. Here the error comes with its column.
--
-- Precedence, weakest to strongest:
--   =            assignment, only at the top
--   + -
--   * / %        and implicit multiplication, at the same level (so 1/2x is (1/2)*x)
--   - unary
--   ^            right associative, and -2^2 is -(2^2)
--   !            postfix
local expr = {}

-- ---------------------------------------------------------------- constants and functions

expr.constants = { pi = math.pi, e = math.exp(1) }

local function toRad(ctx, a) return ctx.deg and a * math.pi / 180 or a end
local function fromRad(ctx, a) return ctx.deg and a * 180 / math.pi or a end

local function checkInt(a, who)
    if a ~= math.floor(a) then error(who .. " only accepts whole numbers", 0) end
    return a
end

-- n = number of arguments; -1 is variadic. `f` gets the context first because the angle functions
-- need to know whether we are in degrees.
expr.functions = {
    sqrt  = { n = 1, help = "square root", f = function(_, a)
        if a < 0 then error("root of a negative number", 0) end
        return math.sqrt(a)
    end },
    abs   = { n = 1, help = "absolute value", f = function(_, a) return math.abs(a) end },
    floor = { n = 1, help = "rounds down", f = function(_, a) return math.floor(a) end },
    ceil  = { n = 1, help = "rounds up", f = function(_, a) return math.ceil(a) end },
    round = { n = -1, help = "rounds (places optional)", f = function(_, a, places)
        local m = 10 ^ (places or 0)
        return math.floor(a * m + 0.5) / m
    end },
    min   = { n = -1, help = "smallest value", f = function(_, ...) return math.min(...) end },
    max   = { n = -1, help = "largest value", f = function(_, ...) return math.max(...) end },
    sin   = { n = 1, help = "sine", f = function(c, a) return math.sin(toRad(c, a)) end },
    cos   = { n = 1, help = "cosine", f = function(c, a) return math.cos(toRad(c, a)) end },
    tan   = { n = 1, help = "tangent", f = function(c, a) return math.tan(toRad(c, a)) end },
    asin  = { n = 1, help = "arc sine", f = function(c, a)
        if a < -1 or a > 1 then error("asin only accepts -1 to 1", 0) end
        return fromRad(c, math.asin(a))
    end },
    acos  = { n = 1, help = "arc cosine", f = function(c, a)
        if a < -1 or a > 1 then error("acos only accepts -1 to 1", 0) end
        return fromRad(c, math.acos(a))
    end },
    atan  = { n = -1, help = "arc tangent (y, x optional)", f = function(c, a, b)
        -- math.atan2 left in Lua 5.4; there math.atan itself takes both arguments.
        if b then return fromRad(c, (math.atan2 or math.atan)(a, b)) end
        return fromRad(c, math.atan(a))
    end },
    ln    = { n = 1, help = "natural logarithm", f = function(_, a)
        if a <= 0 then error("logarithm of a non-positive number", 0) end
        return math.log(a)
    end },
    log   = { n = -1, help = "logarithm (base 10, or log(x, base))", f = function(_, a, base)
        if a <= 0 then error("logarithm of a non-positive number", 0) end
        return math.log(a) / math.log(base or 10)
    end },
    exp   = { n = 1, help = "e to the power of x", f = function(_, a) return math.exp(a) end },
    hypot = { n = 2, help = "hypotenuse", f = function(_, a, b) return math.sqrt(a * a + b * b) end },
    gcd   = { n = 2, help = "greatest common divisor", f = function(_, a, b)
        a, b = math.abs(checkInt(a, "gcd")), math.abs(checkInt(b, "gcd"))
        while b > 0 do a, b = b, a % b end
        return a
    end },
    lcm   = { n = 2, help = "least common multiple", f = function(_, a, b)
        a, b = math.abs(checkInt(a, "lcm")), math.abs(checkInt(b, "lcm"))
        if a == 0 or b == 0 then return 0 end
        local x, y = a, b
        while y > 0 do x, y = y, x % y end
        return a / x * b
    end },
}

-- ---------------------------------------------------------------- tokenizer

local SYMBOLS = { ["+"] = true, ["-"] = true, ["*"] = true, ["/"] = true, ["%"] = true,
    ["^"] = true, ["!"] = true, ["("] = true, [")"] = true, [","] = true, ["="] = true }

-- Returns the token list, or nil, message, column.
local function tokenize(s)
    local out, i, n = {}, 1, #s
    while i <= n do
        local c = s:sub(i, i)
        if c:match("%s") then
            i = i + 1
        elseif c:match("%d") or (c == "." and s:sub(i + 1, i + 1):match("%d")) then
            local j = i
            while s:sub(j, j):match("[%d.]") do j = j + 1 end
            -- Scientific notation only when a digit follows the e: "2e3" is 2000, but "2e" is 2
            -- times Euler's constant.
            local ec = s:sub(j, j)
            if ec == "e" or ec == "E" then
                local k = j + 1
                if s:sub(k, k) == "+" or s:sub(k, k) == "-" then k = k + 1 end
                if s:sub(k, k):match("%d") then
                    while s:sub(k, k):match("%d") do k = k + 1 end
                    j = k
                end
            end
            local text = s:sub(i, j - 1)
            local v = tonumber(text)
            if not v then return nil, "invalid number: " .. text, i end
            out[#out + 1] = { kind = "num", value = v, col = i }
            i = j
        elseif c:match("[%a_]") then
            local j = i
            while s:sub(j, j):match("[%w_]") do j = j + 1 end
            out[#out + 1] = { kind = "name", value = s:sub(i, j - 1), col = i }
            i = j
        elseif SYMBOLS[c] then
            out[#out + 1] = { kind = c, col = i }
            i = i + 1
        else
            return nil, "unexpected character '" .. c .. "'", i
        end
    end
    out[#out + 1] = { kind = "eof", col = n + 1 }
    return out
end

-- ---------------------------------------------------------------- parser

local Parser = {}
Parser.__index = Parser

local function fail(p, msg, col)
    error({ expr = true, msg = msg, col = col or p:peek().col }, 0)
end

function Parser:peek(off) return self.toks[self.i + (off or 0)] end
function Parser:next() local t = self.toks[self.i] self.i = self.i + 1 return t end
function Parser:accept(kind)
    if self:peek().kind == kind then return self:next() end
    return nil
end
function Parser:expect(kind, what)
    local t = self:accept(kind)
    if not t then fail(self, "expected " .. (what or kind)) end
    return t
end

local function factorial(a, col, p)
    if a < 0 or a ~= math.floor(a) then fail(p, "factorial only works for non-negative whole numbers", col) end
    if a > 170 then fail(p, "factorial too large", col) end
    local r = 1
    for k = 2, a do r = r * k end
    return r
end

function Parser:primary()
    local t = self:peek()
    if t.kind == "num" then
        self:next()
        return t.value
    elseif t.kind == "(" then
        self:next()
        local v = self:addsub()
        self:expect(")", "a closing )")
        return v
    elseif t.kind == "name" then
        self:next()
        local fn = expr.functions[t.value]
        if fn and self:peek().kind == "(" then
            self:next()
            local args = {}
            if self:peek().kind ~= ")" then
                repeat args[#args + 1] = self:addsub() until not self:accept(",")
            end
            self:expect(")", "a closing ) for " .. t.value)
            if fn.n >= 0 and #args ~= fn.n then
                fail(self, t.value .. " expects " .. fn.n .. " argument(s), got " .. #args, t.col)
            end
            if fn.n < 0 and #args == 0 then
                fail(self, t.value .. " needs at least one argument", t.col)
            end
            local ok, v = pcall(fn.f, self.ctx, table.unpack(args))
            if not ok then fail(self, tostring(v), t.col) end
            return v
        end
        if fn then fail(self, t.value .. " is a function, use " .. t.value .. "(...)", t.col) end
        if expr.constants[t.value] then return expr.constants[t.value] end
        local v = self.ctx.vars and self.ctx.vars[t.value]
        if v == nil then fail(self, "unknown name '" .. t.value .. "'", t.col) end
        return v
    elseif t.kind == "eof" then
        fail(self, "the expression ended too soon")
    end
    fail(self, "did not expect '" .. t.kind .. "' here")
end

function Parser:postfix()
    local col = self:peek().col
    local v = self:primary()
    while self:accept("!") do v = factorial(v, col, self) end
    return v
end

function Parser:power()
    local base = self:postfix()
    if self:accept("^") then
        local e = self:unary()          -- right associative, and accepts 2^-1
        return base ^ e
    end
    return base
end

function Parser:unary()
    if self:accept("-") then return -self:unary() end
    if self:accept("+") then return self:unary() end
    return self:power()
end

-- A token that can start a new value stuck to the previous one: 2pi, 2(3), (1)(2).
local function startsValue(t)
    return t.kind == "num" or t.kind == "name" or t.kind == "("
end

function Parser:muldiv()
    local v = self:unary()
    while true do
        local t = self:peek()
        if t.kind == "*" then self:next() v = v * self:unary()
        elseif t.kind == "/" then
            self:next()
            local d = self:unary()
            if d == 0 then fail(self, "division by zero", t.col) end
            v = v / d
        elseif t.kind == "%" then
            self:next()
            local d = self:unary()
            if d == 0 then fail(self, "remainder of a division by zero", t.col) end
            v = v % d
        elseif startsValue(t) then
            v = v * self:unary()        -- implicit multiplication
        else
            return v
        end
    end
end

function Parser:addsub()
    local v = self:muldiv()
    while true do
        if self:accept("+") then v = v + self:muldiv()
        elseif self:accept("-") then v = v - self:muldiv()
        else return v end
    end
end

-- ---------------------------------------------------------------- entry point

-- Runs the parser over a ready token list. Separate from eval because the graph evaluates the same
-- expression once per screen column: parsing the text again at each point would cost twice the
-- whole drawing.
local function run(toks, ctx, start)
    local p = setmetatable({ toks = toks, i = start or 1, ctx = ctx }, Parser)
    local ok, v = pcall(function()
        local r = p:addsub()
        if p:peek().kind ~= "eof" then fail(p, "left over '" .. p:peek().kind .. "' at the end") end
        return r
    end)
    if not ok then
        if type(v) == "table" and v.expr then return nil, v.msg, v.col end
        return nil, tostring(v), 1
    end
    if type(v) ~= "number" then return nil, "that did not give a number", 1 end
    if v ~= v then return nil, "undefined result", 1 end
    return v
end

-- Prepares the expression once and returns a function that only evaluates. For the graph. Takes no
-- assignments: whoever draws a curve does not change variables.
function expr.compile(text)
    local toks, err, col = tokenize(tostring(text or ""))
    if not toks then return nil, err, col end
    if toks[1].kind == "eof" then return nil, "nothing to calculate", 1 end
    return function(ctx)
        ctx = ctx or {}
        ctx.vars = ctx.vars or {}
        return run(toks, ctx)
    end
end

-- Returns the value, or nil, message, column. The fourth return is the variable name when the
-- expression was an assignment.
function expr.eval(text, ctx)
    ctx = ctx or {}
    ctx.vars = ctx.vars or {}
    text = tostring(text or "")
    if text:match("^%s*$") then return nil, "nothing to calculate", 1 end

    local toks, err, col = tokenize(text)
    if not toks then return nil, err, col end

    -- Assignment: only when the whole expression is `name = ...`.
    local name, start = nil, 1
    if toks[1].kind == "name" and toks[2] and toks[2].kind == "=" then
        name = toks[1].value
        if expr.functions[name] or expr.constants[name] then
            return nil, "'" .. name .. "' belongs to the system, choose another name", toks[1].col
        end
        start = 3
    end

    local v, msg, c = run(toks, ctx, start)
    if v == nil then return nil, msg, c end
    if name then ctx.vars[name] = v end
    return v, nil, nil, name
end

-- Scientific notation by hand. C's `%g` would switch to exponential by itself, but fengari (the JS
-- emulator) writes the whole number out: three Lua implementations run this code, so the decision
-- is ours and not string.format's.
local function sci(v)
    local expo = math.floor(math.log(math.abs(v)) / math.log(10))
    local mant = v / (10 ^ expo)
    if math.abs(mant) >= 10 then mant, expo = mant / 10, expo + 1 end
    if math.abs(mant) < 1 then mant, expo = mant * 10, expo - 1 end
    local m = string.format("%.6f", mant)
    m = (m:gsub("0+$", ""))
    m = (m:gsub("%.$", ""))
    return m .. "e" .. expo
end

-- Number to text, the way a calculator shows it.
function expr.format(v)
    if type(v) ~= "number" then return tostring(v) end
    if v ~= v then return "undefined" end
    if v == math.huge then return "infinity" end
    if v == -math.huge then return "-infinity" end
    local a = math.abs(v)
    -- %d breaks with fractions on CraftOS-PC's Lua 5.3; %.0f never does.
    if v == math.floor(v) and a < 1e15 then return string.format("%.0f", v) end
    if a ~= 0 and (a >= 1e15 or a < 1e-5) then return sci(v) end
    local s = string.format("%.10f", v)
    s = (s:gsub("0+$", ""))
    s = (s:gsub("%.$", ""))
    return s
end

-- Function names in order, for the app menu.
function expr.functionNames()
    local out = {}
    for name in pairs(expr.functions) do out[#out + 1] = name end
    table.sort(out)
    return out
end

function expr.demo()
    local ctx = { vars = {}, deg = false }
    local function v(s)
        local r, err, col = expr.eval(s, ctx)
        assert(r ~= nil, s .. " should give a number, gave an error: " .. tostring(err) .. " col " .. tostring(col))
        return r
    end
    local function near(s, expected)
        local r = v(s)
        assert(math.abs(r - expected) < 1e-9, s .. " gave " .. tostring(r) .. ", expected " .. tostring(expected))
    end
    local function refuses(s)
        local r, err = expr.eval(s, ctx)
        assert(r == nil and err, s .. " should be refused")
    end

    -- basics and precedence
    near("2+2", 4)
    near("2+3*4", 14)
    near("(2+3)*4", 20)
    near("10/4", 2.5)
    near("10%3", 1)
    near("2^3^2", 512)            -- right associative
    near("-2^2", -4)              -- the minus comes after the power
    near("2^-1", 0.5)
    near("-(3)", -3)
    near("--3", 3)

    -- implicit multiplication
    near("2(3+4)", 14)
    near("(1+1)(2+2)", 8)
    near("3pi", 3 * math.pi)
    near("1/2pi", 0.5 * math.pi)  -- same level as *, so left to right

    -- factorial
    near("5!", 120)
    near("0!", 1)
    near("3!+1", 7)
    refuses("(-1)!")
    refuses("1.5!")

    -- functions
    near("sqrt(16)", 4)
    near("max(1,7,3)", 7)
    near("min(1,7,3)", 1)
    near("round(2.567, 2)", 2.57)
    near("round(2.5)", 3)
    near("gcd(12, 18)", 6)
    near("lcm(4, 6)", 12)
    near("log(1000)", 3)
    near("log(8, 2)", 3)
    near("ln(exp(1))", 1)
    near("hypot(3,4)", 5)
    near("abs(-3)+floor(1.9)+ceil(1.1)", 3 + 1 + 2)

    -- degrees against radians
    near("sin(0)", 0)
    ctx.deg = true
    near("sin(90)", 1)
    near("cos(180)", -1)
    near("asin(1)", 90)
    ctx.deg = false
    near("sin(pi/2)", 1)

    -- scientific notation, and a lone `e` staying a constant
    near("2e3", 2000)
    near("1.5e-2", 0.015)
    near("2e", 2 * math.exp(1))

    -- variables
    local r, err, _, name = expr.eval("x = 12", ctx)
    assert(r == 12 and name == "x", "an assignment should return the value and the name")
    assert(err == nil, "an assignment should not fail")
    near("x*3", 36)
    ctx.vars.ans = 36
    near("ans+4", 40)
    refuses("pi = 3")               -- the system cannot be patched
    refuses("sqrt = 2")

    -- errors that must be refused, with their column
    refuses("")
    refuses("2+")
    refuses("(2")
    refuses("2)")
    refuses("1/0")
    refuses("5%0")
    refuses("missing")
    refuses("sqrt(-1)")
    refuses("ln(0)")
    refuses("sqrt")                 -- function without parentheses
    refuses("sqrt(1,2)")            -- wrong number of arguments
    refuses("2 $ 3")
    local _, msg, col = expr.eval("2 + missing", ctx)
    assert(col == 5, "the error column should be 5, got " .. tostring(col))
    assert(msg:find("missing"), "the message should mention the unknown name")

    -- compile evaluates many times without parsing the text again
    local fn = assert(expr.compile("x^2 + 1"))
    local c2 = { vars = {}, deg = false }
    c2.vars.x = 3
    assert(fn(c2) == 10, "compile should give 10 for x = 3")
    c2.vars.x = 0
    assert(fn(c2) == 1, "compile should give 1 for x = 0")
    assert(select(1, fn({ vars = {} })) == nil, "without the variable, compile must refuse")
    assert(expr.compile("2 +") ~= nil, "a syntax error only shows up at evaluation time")
    assert(select(1, expr.compile("2 +")({ vars = {} })) == nil, "a broken expression should fail")
    assert(expr.compile("") == nil, "empty text does not compile")

    -- formatting
    assert(expr.format(4) == "4", "a whole number should not gain decimals")
    assert(expr.format(2.5) == "2.5", "wrong fraction: " .. expr.format(2.5))
    assert(expr.format(1 / 0) == "infinity", "wrong infinity")
    assert(expr.format(1e20) == "1e20", "large number came out as [" .. expr.format(1e20) .. "]")
    assert(expr.format(0.0000001) == "1e-7", "small number came out as [" .. expr.format(0.0000001) .. "]")
    assert(expr.format(1/3):sub(1, 6) == "0.3333", "fraction came out as [" .. expr.format(1/3) .. "]")
    assert(expr.format(0) == "0", "wrong zero")
    assert(expr.format(-2.5) == "-2.5", "wrong negative")

    return true
end

return expr
