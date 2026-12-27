-- engine/css.lua
-- CSS parser, selector specificity engine, inheritance, and RGB->palette quantizer.

local css = {}

-- Common CSS named colors (RGB 0xRRGGBB)
local NAMED_COLORS = {
    black = 0x121316, white = 0xE8EAED, red = 0xF28B82, green = 0x81C995,
    blue = 0x8AB4F8, yellow = 0xFBBC04, orange = 0xFDD663, purple = 0xC58AF9,
    magenta = 0xC58AF9, pink = 0xF28B82, cyan = 0x8AB4F8, aqua = 0x8AB4F8,
    gray = 0x9AA0A6, grey = 0x9AA0A6, darkgray = 0x35363A, darkgrey = 0x35363A,
    lightgray = 0xDADCE0, lightgrey = 0xDADCE0, silver = 0x9AA0A6,
    lime = 0x81C995, navy = 0x1A73E8, teal = 0x292A2D, maroon = 0xC5221F,
    olive = 0x81C995, brown = 0x3C4043, gold = 0xFBBC04, coral = 0xF28B82,
    royalblue = 0x1A73E8, dodgerblue = 0x1A73E8, skyblue = 0x8AB4F8,
    steelblue = 0x3C4043, slategray = 0x35363A, crimson = 0xC5221F,
    tomato = 0xF28B82, indigo = 0x35363A, violet = 0xC58AF9,
    transparent = "transparent", inherit = "inherit",
}

local INHERITED_PROPS = {
    color = true,
    ["text-align"] = true,
    ["font-weight"] = true,
    ["text-decoration"] = true,
}

-- Split 0xRRGGBB into r, g, b
local function hexToRgb(n)
    local r = math.floor(n / 65536) % 256
    local g = math.floor(n / 256) % 256
    local b = n % 256
    return r, g, b
end

-- Find nearest CC:Tweaked color from active palette
function css.nearestPaletteColor(rgb, palette)
    if rgb == "transparent" or rgb == nil then return nil end
    if type(rgb) == "number" and palette[rgb] then
        -- Already a palette power-of-two? Only treat values <= 0x8000 as CC color if exact match
        return rgb
    end
    local tr, tg, tb = hexToRgb(rgb)
    local bestCol, bestDist = colors.white, math.huge
    for col, prgb in pairs(palette) do
        local pr, pg, pb = hexToRgb(prgb)
        local dr, dg, db = tr - pr, tg - pg, tb - pb
        -- Perceptually weighted squared distance
        local d = dr * dr * 0.30 + dg * dg * 0.59 + db * db * 0.11
        if d < bestDist then
            bestDist = d
            bestCol = col
        end
    end
    return bestCol
end

-- Parse a CSS color value to a CC color index (or "transparent" / nil)
function css.parseColor(val, palette)
    if val == nil then return nil end
    if type(val) == "number" then
        if palette and palette[val] then return val end
        return nil
    end
    if type(val) ~= "string" then return nil end
    val = val:match("^%s*(.-)%s*$"):lower()
    if val == "" or val == "inherit" then return nil end
    if val == "transparent" or val == "none" then return "transparent" end

    -- CC named shortcut (e.g. cc-blue)
    if val:sub(1, 3) == "cc-" then
        local c = colors[val:sub(4)]
        if c and palette[c] then return c end
    end

    local named = NAMED_COLORS[val]
    if named then
        if named == "transparent" then return "transparent" end
        if named == "inherit" then return nil end
        return css.nearestPaletteColor(named, palette)
    end

    -- #RRGGBB
    local hex6 = val:match("^#([0-9a-f][0-9a-f][0-9a-f][0-9a-f][0-9a-f][0-9a-f])$")
    if hex6 then
        return css.nearestPaletteColor(tonumber(hex6, 16), palette)
    end

    -- #RGB
    local hex3 = val:match("^#([0-9a-f])([0-9a-f])([0-9a-f])$")
    if hex3 then
        local r, g, b = val:match("^#([0-9a-f])([0-9a-f])([0-9a-f])$")
        local full = r .. r .. g .. g .. b .. b
        return css.nearestPaletteColor(tonumber(full, 16), palette)
    end

    -- rgb(r, g, b) / rgba(r, g, b, a)
    local r, g, b = val:match("^rgba?%s*%(%s*(%d+)%s*,%s*(%d+)%s*,%s*(%d+)")
    if r then
        r = math.min(255, tonumber(r) or 0)
        g = math.min(255, tonumber(g) or 0)
        b = math.min(255, tonumber(b) or 0)
        return css.nearestPaletteColor(r * 65536 + g * 256 + b, palette)
    end

    return nil
end

-- Convert CSS length to character cells (approximate 1 cell ~ 6-8px)
function css.parseLength(val, refSize)
    if not val then return nil end
    val = tostring(val):match("^%s*(.-)%s*$"):lower()
    if val == "auto" or val == "" then return nil end
    local num, unit = val:match("^([%-]?%d+%.?%d*)([%a%%]*)$")
    if not num then return nil end
    num = tonumber(num) or 0
    if unit == "%" and refSize then
        return math.floor(refSize * (num / 100) + 0.5)
    elseif unit == "px" then
        if num == 0 then return 0 end
        return math.max(1, math.floor(num / 8 + 0.5))
    elseif unit == "em" or unit == "rem" then
        return math.floor(num + 0.5)
    elseif unit == "ch" then
        return math.floor(num + 0.5)
    else
        return math.floor(num + 0.5)
    end
end

-- Parse shorthand 1-4 value padding/margin into top, right, bottom, left (in cells)
local function parseBoxShorthand(val)
    local nums = {}
    for tok in tostring(val):gmatch("%S+") do
        local n = css.parseLength(tok)
        if n ~= nil then nums[#nums + 1] = math.max(0, n) end
    end
    if #nums == 0 then return nil end
    if #nums == 1 then return nums[1], nums[1], nums[1], nums[1] end
    if #nums == 2 then return nums[1], nums[2], nums[1], nums[2] end
    if #nums == 3 then return nums[1], nums[2], nums[3], nums[2] end
    return nums[1], nums[2], nums[3], nums[4]
end

-- Parse CSS declaration block ("color: red; padding: 4px 8px")
function css.parseDeclarations(raw)
    local decls = {}
    if not raw or raw == "" then return decls end
    for entry in raw:gmatch("[^;]+") do
        local k, v = entry:match("^%s*([%w%-]+)%s*:%s*(.-)%s*$")
        if k and v and v ~= "" then
            -- Strip !important flag if present
            v = v:gsub("%s*!important%s*$", "")
            decls[k:lower()] = v
        end
    end
    return decls
end

-- Parse a CSS stylesheet string into a list of rules: { selector, tokens, specificity, decls, order }
function css.parseStylesheet(raw, startOrder)
    local rules = {}
    if not raw or raw == "" then return rules end
    local order = startOrder or 0

    -- Strip comments
    raw = raw:gsub("/%*.-%*/", "")
    -- Strip @media/@import/@keyframes wrappers crudely so inner rules aren't lost
    raw = raw:gsub("@media[^{]+{(.*)}", "%1")
    raw = raw:gsub("@import[^;]+;", "")

    for selGroup, body in raw:gmatch("([^{}]+)%s*{([^{}]*)}") do
        local decls = css.parseDeclarations(body)
        if next(decls) then
            for sel in selGroup:gmatch("[^,]+") do
                sel = sel:match("^%s*(.-)%s*$")
                if sel ~= "" then
                    -- Remove pseudo-classes for basic matching (keep base selector)
                    local cleanSel = sel:gsub(":hover", ""):gsub(":focus", ""):gsub(":active", "")
                    cleanSel = cleanSel:gsub(":visited", ""):gsub("::before", ""):gsub("::after", "")
                    cleanSel = cleanSel:match("^%s*(.-)%s*$")
                    if cleanSel ~= "" then
                        local tokens = {}
                        local ids, classes, tags = 0, 0, 0
                        for tok in cleanSel:gmatch("%S+") do
                            if tok ~= ">" and tok ~= "+" and tok ~= "~" then
                                tokens[#tokens + 1] = tok
                                local t = tok:match("^([%a][%w%-]*)")
                                if t then tags = tags + 1 end
                                for _ in tok:gmatch("#[%w_%-]+") do ids = ids + 1 end
                                for _ in tok:gmatch("%.[%w_%-]+") do classes = classes + 1 end
                            end
                        end
                        if #tokens > 0 then
                            order = order + 1
                            rules[#rules + 1] = {
                                selector = cleanSel,
                                tokens = tokens,
                                specificity = ids * 10000 + classes * 100 + tags,
                                order = order,
                                decls = decls,
                            }
                        end
                    end
                end
            end
        end
    end
    return rules
end

local function matchesSimple(node, sel)
    if node.type ~= "element" then return false end
    if sel == "*" then return true end
    local tag = sel:match("^([%a][%w%-]*)")
    if tag and node.tag ~= tag:lower() then return false end
    for id in sel:gmatch("#([%w_%-]+)") do
        if node.attrs["id"] ~= id then return false end
    end
    for cls in sel:gmatch("%.([%w_%-]+)") do
        if not node:hasClass(cls) then return false end
    end
    return true
end

local function matchesRule(node, rule)
    local tokens = rule.tokens
    if not matchesSimple(node, tokens[#tokens]) then return false end
    local cur = node.parent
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
        if not matched then return false end
    end
    return true
end

-- Default User-Agent styles (Chromium dark-mode friendly)
css.USER_AGENT_CSS = [[
    body { color: #E8EAED; background-color: #121316; display: block; margin: 0; padding: 1; }
    head, title, meta, link, style, script, noscript { display: none; }
    div, section, article, main, header, footer, nav, aside, form, ul, ol, li, blockquote, pre { display: block; }
    p { display: block; margin-bottom: 1; }
    h1 { display: block; color: #8AB4F8; font-weight: bold; margin-bottom: 1; }
    h2 { display: block; color: #E8EAED; font-weight: bold; margin-top: 1; margin-bottom: 0; }
    h3 { display: block; color: #81C995; font-weight: bold; }
    h4, h5, h6 { display: block; color: #FDD663; font-weight: bold; }
    a { display: inline; color: #8AB4F8; text-decoration: underline; }
    strong, b { display: inline; font-weight: bold; color: #E8EAED; }
    em, i { display: inline; color: #C58AF9; }
    code, pre { background-color: #292A2D; color: #81C995; }
    span, small, label { display: inline; }
    small { color: #9AA0A6; }
    hr { display: block; color: #3C4043; margin-top: 1; margin-bottom: 1; }
    br { display: block; }
    button { display: inline-block; background-color: #1A73E8; color: #E8EAED; padding: 0 1; border-radius: 1; }
    input, textarea, select { display: inline-block; background-color: #35363A; color: #E8EAED; border: 1px solid #3C4043; }
    table { display: table; margin-bottom: 1; }
    tr { display: table-row; }
    th { display: table-cell; background-color: #292A2D; color: #8AB4F8; font-weight: bold; padding: 0 1; }
    td { display: table-cell; padding: 0 1; }
    li { display: list-item; }
    img { display: inline-block; background-color: #292A2D; color: #9AA0A6; }
]]

-- Compute styles for an entire DOM tree
function css.computeTree(doc, stylesheetTexts, palette)
    local rules = css.parseStylesheet(css.USER_AGENT_CSS, 0)
    local order = #rules
    for _, text in ipairs(stylesheetTexts or {}) do
        local parsed = css.parseStylesheet(text, order)
        for _, r in ipairs(parsed) do
            rules[#rules + 1] = r
            if r.order > order then order = r.order end
        end
    end

    local function applyNode(node, parentStyle)
        local raw = {}

        -- 1. Inheritance
        for prop, _ in pairs(INHERITED_PROPS) do
            if parentStyle and parentStyle[prop] ~= nil then
                raw[prop] = parentStyle[prop]
            end
        end

        if node.type == "element" then
            -- 2. Match stylesheet rules sorted by specificity then source order
            local matched = {}
            for i = 1, #rules do
                local r = rules[i]
                if matchesRule(node, r) then
                    matched[#matched + 1] = r
                end
            end
            table.sort(matched, function(a, b)
                if a.specificity ~= b.specificity then
                    return a.specificity < b.specificity
                end
                return a.order < b.order
            end)
            for i = 1, #matched do
                for k, v in pairs(matched[i].decls) do
                    raw[k] = v
                end
            end

            -- 3. Inline style attribute
            if node.attrs["style"] and node.attrs["style"] ~= "" then
                local inlineDecls = css.parseDeclarations(node.attrs["style"])
                for k, v in pairs(inlineDecls) do
                    raw[k] = v
                end
            end

            -- 4. JS-mutated inline style table (highest priority)
            if node.inlineStyle then
                for k, v in pairs(node.inlineStyle) do
                    raw[k] = v
                end
            end
        end

        -- Resolve parsed style struct
        local s = {
            display = (raw["display"] or (node.type == "text" and "inline" or "block")):lower(),
            color = css.parseColor(raw["color"], palette) or (parentStyle and parentStyle.color) or colors.white,
            bg = nil,
            textAlign = (raw["text-align"] or (parentStyle and parentStyle.textAlign) or "left"):lower(),
            fontWeight = (raw["font-weight"] or (parentStyle and parentStyle.fontWeight) or "normal"):lower(),
            textDecoration = (raw["text-decoration"] or (parentStyle and parentStyle.textDecoration) or "none"):lower(),
            flexDirection = (raw["flex-direction"] or "row"):lower(),
            justifyContent = (raw["justify-content"] or "flex-start"):lower(),
            gap = math.max(0, css.parseLength(raw["gap"]) or 1),
            marginTop = 0, marginRight = 0, marginBottom = 0, marginLeft = 0,
            paddingTop = 0, paddingRight = 0, paddingBottom = 0, paddingLeft = 0,
            border = false,
            borderColor = colors.brown,
            borderRadius = 0,
            width = raw["width"],
            height = raw["height"],
            overflow = (raw["overflow"] or "visible"):lower(),
            position = (raw["position"] or "static"):lower(),
            top = css.parseLength(raw["top"]) or 0,
            left = css.parseLength(raw["left"]) or 0,
        }

        -- Background (accepts background or background-color)
        local bgRaw = raw["background-color"]
        if not bgRaw and raw["background"] then
            -- Ignore url(...) gradients crudely, extract color token
            local b = raw["background"]:lower()
            local hex = b:match("#[0-9a-f]+") or b:match("rgba?%b()")
            if hex then
                bgRaw = hex
            else
                bgRaw = b:match("^([%a%-]+)")
            end
        end
        local bgCol = css.parseColor(bgRaw, palette)
        if bgCol and bgCol ~= "transparent" then
            s.bg = bgCol
        end

        -- Keep color inheritance consistent
        if s.color == "transparent" then s.color = colors.white end

        -- Margin shorthand + longhand
        if raw["margin"] then
            local t, r, b, l = parseBoxShorthand(raw["margin"])
            if t then s.marginTop, s.marginRight, s.marginBottom, s.marginLeft = t, r, b, l end
        end
        if raw["margin-top"] then s.marginTop = math.max(0, css.parseLength(raw["margin-top"]) or 0) end
        if raw["margin-right"] then s.marginRight = math.max(0, css.parseLength(raw["margin-right"]) or 0) end
        if raw["margin-bottom"] then s.marginBottom = math.max(0, css.parseLength(raw["margin-bottom"]) or 0) end
        if raw["margin-left"] then s.marginLeft = math.max(0, css.parseLength(raw["margin-left"]) or 0) end

        -- Padding shorthand + longhand
        if raw["padding"] then
            local t, r, b, l = parseBoxShorthand(raw["padding"])
            if t then s.paddingTop, s.paddingRight, s.paddingBottom, s.paddingLeft = t, r, b, l end
        end
        if raw["padding-top"] then s.paddingTop = math.max(0, css.parseLength(raw["padding-top"]) or 0) end
        if raw["padding-right"] then s.paddingRight = math.max(0, css.parseLength(raw["padding-right"]) or 0) end
        if raw["padding-bottom"] then s.paddingBottom = math.max(0, css.parseLength(raw["padding-bottom"]) or 0) end
        if raw["padding-left"] then s.paddingLeft = math.max(0, css.parseLength(raw["padding-left"]) or 0) end

        -- Border
        local bRaw = raw["border"]
        if bRaw and bRaw:lower() ~= "none" and bRaw ~= "0" then
            s.border = true
            local bc = bRaw:match("#[0-9a-fA-F]+") or bRaw:match("rgba?%b()")
            if bc then
                local parsed = css.parseColor(bc, palette)
                if parsed and parsed ~= "transparent" then s.borderColor = parsed end
            else
                for tok in bRaw:gmatch("%S+") do
                    local parsed = css.parseColor(tok, palette)
                    if parsed and parsed ~= "transparent" then
                        s.borderColor = parsed
                        break
                    end
                end
            end
        end
        if raw["border-color"] then
            local parsed = css.parseColor(raw["border-color"], palette)
            if parsed and parsed ~= "transparent" then s.borderColor = parsed end
        end
        if raw["border-radius"] then
            s.borderRadius = math.max(0, css.parseLength(raw["border-radius"]) or 0)
        end

        node.computedStyle = s

        for i = 1, #node.children do
            applyNode(node.children[i], s)
        end
    end

    applyNode(doc, { color = colors.white, textAlign = "left", fontWeight = "normal", textDecoration = "none" })
end

return css
