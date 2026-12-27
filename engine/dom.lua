-- engine/dom.lua
-- Lightweight DOM tree representation & query API for Pixel Chromium.

local dom = {}

local Node = {}
Node.__index = Node

function dom.createDocument()
    return dom.createElement("#document", {}, nil)
end

function dom.createElement(tag, attrs, parent)
    local node = setmetatable({
        type = (tag == "#text") and "text" or (tag == "#document" and "document" or "element"),
        tag = tag:lower(),
        attrs = attrs or {},
        text = "",
        children = {},
        parent = parent,
        -- Computed style & inline overrides populated by css.lua / js
        style = {},
        inlineStyle = {},
        computedStyle = nil,
        -- Layout box populated by layout.lua
        box = nil,
        -- Event listeners populated by javascript.lua
        listeners = nil,
        -- Form control runtime value
        value = nil,
        checked = nil,
    }, Node)

    if node.attrs.value ~= nil then
        node.value = tostring(node.attrs.value)
    end
    if node.attrs.checked ~= nil then
        node.checked = true
    end
    return node
end

function dom.createText(text, parent)
    local node = setmetatable({
        type = "text",
        tag = "#text",
        attrs = {},
        text = text or "",
        children = {},
        parent = parent,
        style = {},
        inlineStyle = {},
        computedStyle = nil,
        box = nil,
    }, Node)
    return node
end

function Node:appendChild(child)
    if not child then return nil end
    if child.parent and child.parent ~= self then
        child.parent:removeChild(child)
    end
    child.parent = self
    self.children[#self.children + 1] = child
    return child
end

function Node:removeChild(child)
    for i = 1, #self.children do
        if self.children[i] == child then
            table.remove(self.children, i)
            child.parent = nil
            return child
        end
    end
    return nil
end

function Node:clearChildren()
    for i = 1, #self.children do
        self.children[i].parent = nil
    end
    self.children = {}
end

function Node:getAttribute(name)
    if not name then return nil end
    return self.attrs[name:lower()]
end

function Node:setAttribute(name, val)
    if not name then return end
    local k = name:lower()
    self.attrs[k] = val ~= nil and tostring(val) or ""
    if k == "value" then
        self.value = self.attrs[k]
    elseif k == "checked" then
        self.checked = (val ~= nil and val ~= false and val ~= "false")
    end
end

function Node:hasAttribute(name)
    return self.attrs[name:lower()] ~= nil
end

function Node:getClasses()
    local cls = self.attrs["class"]
    if not cls or cls == "" then return {} end
    local out = {}
    for c in cls:gmatch("%S+") do
        out[#out + 1] = c
    end
    return out
end

function Node:hasClass(name)
    if not name or name == "" then return false end
    local cls = self.attrs["class"]
    if not cls or cls == "" then return false end
    for c in cls:gmatch("%S+") do
        if c == name then return true end
    end
    return false
end

function Node:addClass(name)
    if not name or name == "" or self:hasClass(name) then return end
    local cls = self.attrs["class"]
    if not cls or cls == "" then
        self.attrs["class"] = name
    else
        self.attrs["class"] = cls .. " " .. name
    end
end

function Node:removeClass(name)
    local cls = self.attrs["class"]
    if not cls or cls == "" then return end
    local kept = {}
    for c in cls:gmatch("%S+") do
        if c ~= name then kept[#kept + 1] = c end
    end
    self.attrs["class"] = table.concat(kept, " ")
end

function Node:toggleClass(name)
    if self:hasClass(name) then
        self:removeClass(name)
        return false
    else
        self:addClass(name)
        return true
    end
end

function Node:getTextContent()
    if self.type == "text" then
        return self.text or ""
    end
    local parts = {}
    for i = 1, #self.children do
        parts[#parts + 1] = self.children[i]:getTextContent()
    end
    return table.concat(parts, "")
end

function Node:setTextContent(str)
    self:clearChildren()
    if str ~= nil and tostring(str) ~= "" then
        self:appendChild(dom.createText(tostring(str), self))
    end
end

-- Depth-first traversal
function Node:walk(fn)
    local stop = fn(self)
    if stop then return true end
    for i = 1, #self.children do
        if self.children[i]:walk(fn) then return true end
    end
    return false
end

function Node:getElementById(id)
    if not id or id == "" then return nil end
    local found = nil
    self:walk(function(n)
        if n.type == "element" and n.attrs["id"] == id then
            found = n
            return true
        end
    end)
    return found
end

function Node:getElementsByTagName(tag)
    tag = (tag or ""):lower()
    local out = {}
    self:walk(function(n)
        if n.type == "element" and (tag == "*" or n.tag == tag) then
            out[#out + 1] = n
        end
    end)
    return out
end

function Node:getElementsByClassName(cls)
    local out = {}
    self:walk(function(n)
        if n.type == "element" and n:hasClass(cls) then
            out[#out + 1] = n
        end
    end)
    return out
end

-- Simple CSS selector matcher for a single compound selector (e.g. "div.card#main")
local function matchesSimple(node, sel)
    if node.type ~= "element" then return false end
    if sel == "*" then return true end

    local tag = sel:match("^([%a][%w%-]*)")
    if tag and node.tag ~= tag:lower() then
        return false
    end

    for id in sel:gmatch("#([%w_%-]+)") do
        if node.attrs["id"] ~= id then return false end
    end

    for cls in sel:gmatch("%.([%w_%-]+)") do
        if not node:hasClass(cls) then return false end
    end

    return true
end

-- Descendant selector query (e.g. ".card p", "#nav a", "div")
function Node:querySelectorAll(selector)
    if not selector or selector == "" then return {} end
    local out = {}
    for part in selector:gmatch("[^,]+") do
        part = part:match("^%s*(.-)%s*$")
        local tokens = {}
        for tok in part:gmatch("%S+") do
            tokens[#tokens + 1] = tok
        end
        if #tokens > 0 then
            self:walk(function(n)
                if n.type == "element" and matchesSimple(n, tokens[#tokens]) then
                    local ok = true
                    local cur = n.parent
                    for i = #tokens - 1, 1, -1 do
                        local matched = false
                        while cur do
                            if matchesSimple(cur, tokens[i]) then
                                matched = true
                                cur = cur.parent
                                break
                            end
                            cur = cur.parent
                        end
                        if not matched then
                            ok = false
                            break
                        end
                    end
                    if ok then out[#out + 1] = n end
                end
            end)
        end
    end
    return out
end

function Node:querySelector(selector)
    local all = self:querySelectorAll(selector)
    return all[1]
end

function Node:getTitle()
    local t = self:getElementsByTagName("title")[1]
    if t then
        local txt = t:getTextContent():gsub("%s+", " "):match("^%s*(.-)%s*$")
        if txt and txt ~= "" then return txt end
    end
    return nil
end

function Node:getBody()
    local b = self:getElementsByTagName("body")[1]
    return b or self
end

function Node:addEventListener(evt, fn)
    if not self.listeners then self.listeners = {} end
    evt = evt:lower()
    if not self.listeners[evt] then self.listeners[evt] = {} end
    self.listeners[evt][#self.listeners[evt] + 1] = fn
end

function Node:dispatchEvent(evt, eventObj)
    evt = evt:lower()
    local handled = false
    local cur = self
    while cur do
        if cur.listeners and cur.listeners[evt] then
            for _, fn in ipairs(cur.listeners[evt]) do
                pcall(fn, eventObj or { type = evt, target = self, currentTarget = cur })
                handled = true
            end
        end
        cur = cur.parent
    end
    return handled
end

function Node:findAncestor(tag)
    tag = tag:lower()
    local cur = self
    while cur do
        if cur.type == "element" and cur.tag == tag then
            return cur
        end
        cur = cur.parent
    end
    return nil
end

return dom
