-- engine/javascript.lua
-- Lightweight, honest mini-JavaScript subset interpreter for Pixel Chromium.
-- Supports basic DOM manipulation, event listeners, style/class updates, variables,
-- conditionals, string/number expressions, console.log, and alert() toast notifications.
-- For full ES202x websites, connect the optional Node.js bridge (bridge/server.js).

local js = {}
js.__index = js

local function trim(s)
    return (tostring(s or ""):match("^%s*(.-)%s*$"))
end

-- Convert JS camelCase style property to CSS kebab-case
local function toKebab(prop)
    return (prop:gsub("(%u)", function(c) return "-" .. c:lower() end))
end

-- Strip JS comments (// and /* */) while respecting quotes
local function stripComments(code)
    local out = {}
    local i, len = 1, #code
    local quote = nil
    while i <= len do
        local ch = code:sub(i, i)
        if quote then
            out[#out + 1] = ch
            if ch == "\\" and i < len then
                i = i + 1
                out[#out + 1] = code:sub(i, i)
            elseif ch == quote then
                quote = nil
            end
            i = i + 1
        else
            if ch == '"' or ch == "'" or ch == "`" then
                quote = ch
                out[#out + 1] = ch
                i = i + 1
            elseif code:sub(i, i + 1) == "//" then
                local nl = code:find("\n", i + 2, true)
                i = nl and nl or (len + 1)
            elseif code:sub(i, i + 1) == "/*" then
                local ec = code:find("*/", i + 2, true)
                i = ec and (ec + 2) or (len + 1)
            else
                out[#out + 1] = ch
                i = i + 1
            end
        end
    end
    return table.concat(out)
end

-- Wrap a DOM node as a JS-like element proxy
local function wrapElement(node, onMutate)
    if not node then return nil end
    local styleProxy = setmetatable({}, {
        __index = function(_, k)
            return node.inlineStyle and node.inlineStyle[toKebab(k)] or ""
        end,
        __newindex = function(_, k, v)
            if not node.inlineStyle then node.inlineStyle = {} end
            node.inlineStyle[toKebab(k)] = tostring(v)
            if onMutate then onMutate() end
        end,
    })

    local classListProxy = {
        add = function(c) node:addClass(tostring(c)); if onMutate then onMutate() end end,
        remove = function(c) node:removeClass(tostring(c)); if onMutate then onMutate() end end,
        toggle = function(c) local r = node:toggleClass(tostring(c)); if onMutate then onMutate() end; return r end,
        contains = function(c) return node:hasClass(tostring(c)) end,
    }

    local proxy = {
        _node = node,
        style = styleProxy,
        classList = classListProxy,
        addEventListener = function(evt, fn)
            if type(fn) == "function" then
                node:addEventListener(tostring(evt), function()
                    fn()
                    if onMutate then onMutate() end
                end)
            end
        end,
        setAttribute = function(k, v)
            node:setAttribute(tostring(k), tostring(v))
            if onMutate then onMutate() end
        end,
        getAttribute = function(k)
            return node:getAttribute(tostring(k))
        end,
        click = function()
            node:dispatchEvent("click")
            if onMutate then onMutate() end
        end,
    }

    return setmetatable(proxy, {
        __index = function(t, k)
            if rawget(t, k) ~= nil then return rawget(t, k) end
            if k == "textContent" or k == "innerText" or k == "innerHTML" then
                return node:getTextContent()
            elseif k == "value" then
                return node.value or ""
            elseif k == "id" then
                return node.attrs.id or ""
            elseif k == "className" then
                return node.attrs["class"] or ""
            end
            return nil
        end,
        __newindex = function(t, k, v)
            if k == "textContent" or k == "innerText" or k == "innerHTML" then
                node:setTextContent(tostring(v))
                if onMutate then onMutate() end
            elseif k == "value" then
                node.value = tostring(v)
                if onMutate then onMutate() end
            elseif k == "className" then
                node.attrs["class"] = tostring(v)
                if onMutate then onMutate() end
            else
                rawset(t, k, v)
            end
        end,
    })
end

function js.new(doc, hooks)
    hooks = hooks or {}
    local self = setmetatable({
        doc = doc,
        hooks = hooks, -- { onAlert, onLog, onMutate, onNavigate }
        env = {},
        logs = {},
        errors = {},
        functions = {},
    }, js)

    local mutate = function()
        if self.hooks.onMutate then self.hooks.onMutate() end
    end

    self.document = {
        getElementById = function(id)
            local n = self.doc:getElementById(tostring(id))
            return wrapElement(n, mutate)
        end,
        querySelector = function(sel)
            local n = self.doc:querySelector(tostring(sel))
            return wrapElement(n, mutate)
        end,
        querySelectorAll = function(sel)
            local list = self.doc:querySelectorAll(tostring(sel))
            local out = {}
            for i, n in ipairs(list) do out[i] = wrapElement(n, mutate) end
            return out
        end,
    }

    self.env.document = self.document
    self.env.alert = function(msg)
        if self.hooks.onAlert then self.hooks.onAlert(tostring(msg or "")) end
    end
    self.env.console = {
        log = function(...)
            local parts = {}
            for i = 1, select("#", ...) do
                parts[#parts + 1] = tostring(select(i, ...))
            end
            local line = table.concat(parts, " ")
            self.logs[#self.logs + 1] = line
            if self.hooks.onLog then self.hooks.onLog(line) end
        end,
    }
    return self
end

-- Unquote a string literal
local function unquote(s)
    local q = s:sub(1, 1)
    if (q == '"' or q == "'" or q == "`") and s:sub(-1) == q and #s >= 2 then
        local inner = s:sub(2, -2)
        inner = inner:gsub("\\n", "\n"):gsub('\\"', '"'):gsub("\\'", "'")
        return true, inner
    end
    return false, s
end

-- Evaluate a simple JS expression (literals, vars, property access, +, -, *, /, ==, !=, calls)
function js:evalExpr(expr, locals)
    expr = trim(expr)
    if expr == "" then return nil end

    -- Boolean / null
    if expr == "true" then return true end
    if expr == "false" then return false end
    if expr == "null" or expr == "undefined" then return nil end

    -- Number literal
    local num = tonumber(expr)
    if num ~= nil and expr:match("^%-?%d+%.?%d*$") then return num end

    -- String literal
    local isStr, strVal = unquote(expr)
    if isStr then return strVal end

    -- Parenthesized expression
    if expr:sub(1, 1) == "(" and expr:sub(-1) == ")" then
        return self:evalExpr(expr:sub(2, -2), locals)
    end

    -- Binary comparisons (lowest precedence)
    for _, op in ipairs({ "===", "!==", "==", "!=", ">=", "<=", ">", "<" }) do
        local pos = expr:find(op, 1, true)
        if pos then
            local left = self:evalExpr(expr:sub(1, pos - 1), locals)
            local right = self:evalExpr(expr:sub(pos + #op), locals)
            if op == "===" or op == "==" then return left == right end
            if op == "!==" or op == "!=" then return left ~= right end
            if op == ">=" then return (tonumber(left) or 0) >= (tonumber(right) or 0) end
            if op == "<=" then return (tonumber(left) or 0) <= (tonumber(right) or 0) end
            if op == ">" then return (tonumber(left) or 0) > (tonumber(right) or 0) end
            if op == "<" then return (tonumber(left) or 0) < (tonumber(right) or 0) end
        end
    end

    -- Addition / string concatenation (outside quotes)
    local quote = nil
    local depth = 0
    for i = #expr, 1, -1 do
        local ch = expr:sub(i, i)
        if quote then
            if ch == quote then quote = nil end
        else
            if ch == '"' or ch == "'" then quote = ch
            elseif ch == ")" then depth = depth + 1
            elseif ch == "(" then depth = math.max(0, depth - 1)
            elseif depth == 0 and (ch == "+" or ch == "-") and i > 1 then
                local prev = expr:sub(i - 1, i - 1)
                if prev ~= "e" and prev ~= "E" then
                    local lv = self:evalExpr(expr:sub(1, i - 1), locals)
                    local rv = self:evalExpr(expr:sub(i + 1), locals)
                    if ch == "+" then
                        if type(lv) == "number" and type(rv) == "number" then
                            return lv + rv
                        end
                        return tostring(lv or "") .. tostring(rv or "")
                    else
                        return (tonumber(lv) or 0) - (tonumber(rv) or 0)
                    end
                end
            end
        end
    end

    -- Multiplication / division
    for i = #expr, 1, -1 do
        local ch = expr:sub(i, i)
        if ch == "*" or ch == "/" then
            local lv = tonumber(self:evalExpr(expr:sub(1, i - 1), locals)) or 0
            local rv = tonumber(self:evalExpr(expr:sub(i + 1), locals)) or 1
            return ch == "*" and (lv * rv) or (rv ~= 0 and lv / rv or 0)
        end
    end

    -- Function / method call: foo.bar(arg1, arg2)
    local callee, argStr = expr:match("^([%w_%.%$]+)%s*%((.*)%)$")
    if callee then
        local args = {}
        local trimmedArgs = trim(argStr)
        if trimmedArgs ~= "" then
            -- Split top-level args respecting quotes and braces
            local cur = {}
            local q, d = nil, 0
            for i = 1, #trimmedArgs do
                local ch = trimmedArgs:sub(i, i)
                if q then
                    cur[#cur + 1] = ch
                    if ch == q then q = nil end
                else
                    if ch == '"' or ch == "'" then
                        q = ch; cur[#cur + 1] = ch
                    elseif ch == "(" or ch == "{" then
                        d = d + 1; cur[#cur + 1] = ch
                    elseif ch == ")" or ch == "}" then
                        d = math.max(0, d - 1); cur[#cur + 1] = ch
                    elseif ch == "," and d == 0 then
                        args[#args + 1] = self:evalExpr(table.concat(cur), locals)
                        cur = {}
                    else
                        cur[#cur + 1] = ch
                    end
                end
            end
            if #cur > 0 then
                local lastRaw = trim(table.concat(cur))
                -- Support anonymous function() { ... } callback in addEventListener
                local cbBody = lastRaw:match("^function%s*%b()%s*{(.*)}%s*$")
                    or lastRaw:match("^%(%s*%)%s*=>%s*{(.*)}%s*$")
                if cbBody then
                    args[#args + 1] = function()
                        self:execBlock(cbBody, locals)
                    end
                else
                    args[#args + 1] = self:evalExpr(lastRaw, locals)
                end
            end
        end

        local fn = self:resolvePath(callee, locals)
        if type(fn) == "function" then
            local ok, res = pcall(fn, table.unpack(args))
            if ok then return res end
            self.errors[#self.errors + 1] = tostring(res)
            return nil
        end
        return nil
    end

    -- Variable or dotted path lookup
    return self:resolvePath(expr, locals)
end

function js:resolvePath(path, locals)
    local parts = {}
    for p in path:gmatch("[^%.]+") do parts[#parts + 1] = p end
    if #parts == 0 then return nil end

    local cur = (locals and locals[parts[1]] ~= nil) and locals[parts[1]] or self.env[parts[1]]
    if cur == nil then cur = self.functions[parts[1]] end
    for i = 2, #parts do
        if type(cur) ~= "table" then return nil end
        cur = cur[parts[i]]
    end
    return cur
end

function js:assignPath(path, value, locals)
    local parts = {}
    for p in path:gmatch("[^%.]+") do parts[#parts + 1] = p end
    if #parts == 0 then return end
    if #parts == 1 then
        if locals and locals[parts[1]] ~= nil then
            locals[parts[1]] = value
        else
            self.env[parts[1]] = value
        end
        return
    end
    local cur = (locals and locals[parts[1]] ~= nil) and locals[parts[1]] or self.env[parts[1]]
    for i = 2, #parts - 1 do
        if type(cur) ~= "table" then return end
        cur = cur[parts[i]]
    end
    if type(cur) == "table" then
        cur[parts[#parts]] = value
    end
end

-- Split a block into top-level statements respecting braces and quotes
local function splitStatements(code)
    local stmts = {}
    local cur = {}
    local depth = 0
    local quote = nil
    local i, len = 1, #code
    while i <= len do
        local ch = code:sub(i, i)
        if quote then
            cur[#cur + 1] = ch
            if ch == "\\" and i < len then
                i = i + 1; cur[#cur + 1] = code:sub(i, i)
            elseif ch == quote then
                quote = nil
            end
        else
            if ch == '"' or ch == "'" or ch == "`" then
                quote = ch; cur[#cur + 1] = ch
            elseif ch == "{" or ch == "(" then
                depth = depth + 1; cur[#cur + 1] = ch
            elseif ch == "}" or ch == ")" then
                depth = math.max(0, depth - 1); cur[#cur + 1] = ch
                if ch == "}" and depth == 0 then
                    local s = trim(table.concat(cur))
                    if s ~= "" then stmts[#stmts + 1] = s end
                    cur = {}
                end
            elseif ch == ";" and depth == 0 then
                local s = trim(table.concat(cur))
                if s ~= "" then stmts[#stmts + 1] = s end
                cur = {}
            else
                cur[#cur + 1] = ch
            end
        end
        i = i + 1
    end
    local tail = trim(table.concat(cur))
    if tail ~= "" then stmts[#stmts + 1] = tail end
    return stmts
end

function js:execBlock(code, locals)
    code = stripComments(code or "")
    local stmts = splitStatements(code)
    local idx = 1
    while idx <= #stmts do
        local stmt = stmts[idx]

        -- Function declaration: function name() { ... }
        local fnName, fnBody = stmt:match("^function%s+([%w_]+)%s*%b()%s*{(.*)}%s*$")
        if fnName then
            self.functions[fnName] = function()
                self:execBlock(fnBody, locals)
            end

        -- if (...) { ... } [else { ... }]
        elseif stmt:match("^if%s*%(") then
            local cond, body = stmt:match("^if%s*(%b())%s*(%b{})$")
            local elseBody = nil
            if idx < #stmts and stmts[idx + 1]:match("^else%s*{") then
                elseBody = stmts[idx + 1]:match("^else%s*(%b{})$")
                idx = idx + 1
            end
            if cond and body then
                local val = self:evalExpr(cond:sub(2, -2), locals)
                if val and val ~= false and val ~= 0 and val ~= "" then
                    self:execBlock(body:sub(2, -2), locals)
                elseif elseBody then
                    self:execBlock(elseBody:sub(2, -2), locals)
                end
            end

        -- var/let/const x = expr
        elseif stmt:match("^var%s+") or stmt:match("^let%s+") or stmt:match("^const%s+") then
            local name, rhs = stmt:match("^[%a]+%s+([%w_]+)%s*=%s*(.+)$")
            if name then
                self.env[name] = self:evalExpr(rhs, locals)
            end

        -- x++ / x--
        elseif stmt:match("^([%w_%.]+)%+%+$") then
            local target = stmt:match("^([%w_%.]+)%+%+$")
            local cur = tonumber(self:resolvePath(target, locals)) or 0
            self:assignPath(target, cur + 1, locals)
        elseif stmt:match("^([%w_%.]+)%-%-$") then
            local target = stmt:match("^([%w_%.]+)%-%-$")
            local cur = tonumber(self:resolvePath(target, locals)) or 0
            self:assignPath(target, cur - 1, locals)

        -- Compound assignment += / -=
        elseif stmt:match("^([%w_%.]+)%s*%+=%s*(.+)$") then
            local target, rhs = stmt:match("^([%w_%.]+)%s*%+=%s*(.+)$")
            local cur = self:resolvePath(target, locals)
            local add = self:evalExpr(rhs, locals)
            if type(cur) == "number" and type(add) == "number" then
                self:assignPath(target, cur + add, locals)
            else
                self:assignPath(target, tostring(cur or "") .. tostring(add or ""), locals)
            end

        -- Assignment: target = expr (avoid ==)
        elseif stmt:match("^([%w_%.]+)%s*=[^=]") then
            local target, rhs = stmt:match("^([%w_%.]+)%s*=%s*(.+)$")
            if target then
                local val = self:evalExpr(rhs, locals)
                self:assignPath(target, val, locals)
            end

        -- Expression statement (e.g. function call)
        else
            self:evalExpr(stmt, locals)
        end

        idx = idx + 1
    end
end

function js:run(code)
    if type(code) ~= "string" or trim(code) == "" then return end
    local ok, err = pcall(function()
        self:execBlock(code, nil)
    end)
    if not ok then
        self.errors[#self.errors + 1] = tostring(err)
    end
end

return js
