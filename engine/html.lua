-- engine/html.lua
-- HTML tokenizer and DOM tree builder for Pixel Chromium.

local dom = require("engine.dom")

local html = {}

local VOID_TAGS = {
    area = true, base = true, br = true, col = true, embed = true,
    hr = true, img = true, input = true, link = true, meta = true,
    param = true, source = true, track = true, wbr = true,
}

local RAW_TEXT_TAGS = {
    script = true, style = true, textarea = true,
}

local AUTO_CLOSE_P = {
    address = true, article = true, aside = true, blockquote = true,
    div = true, dl = true, fieldset = true, footer = true, form = true,
    h1 = true, h2 = true, h3 = true, h4 = true, h5 = true, h6 = true,
    header = true, hr = true, main = true, nav = true, ol = true, p = true,
    pre = true, section = true, table = true, ul = true,
}

local NAMED_ENTITIES = {
    amp = "&", lt = "<", gt = ">", quot = '"', apos = "'",
    nbsp = " ", copy = "(c)", reg = "(R)", trade = "TM",
    mdash = "-", ndash = "-", hellip = "...", bull = "*",
    laquo = "<<", raquo = ">>", times = "x", divide = "/",
    euro = "EUR", pound = "GBP", yen = "JPY", cent = "c",
    larr = "<-", rarr = "->", uarr = "^", darr = "v",
    heart = "<3", deg = "deg", middot = ".",
}

function html.decodeEntities(str)
    if not str or not str:find("&", 1, true) then return str or "" end
    return (str:gsub("&(#?[%w]+);", function(ent)
        if ent:sub(1, 1) == "#" then
            local num
            if ent:sub(2, 2):lower() == "x" then
                num = tonumber(ent:sub(3), 16)
            else
                num = tonumber(ent:sub(2), 10)
            end
            if num and num >= 32 and num <= 126 then
                return string.char(num)
            elseif num == 160 then
                return " "
            elseif num == 8211 or num == 8212 then
                return "-"
            elseif num == 8226 then
                return "*"
            elseif num == 8230 then
                return "..."
            elseif num == 169 then
                return "(c)"
            end
            return ""
        end
        return NAMED_ENTITIES[ent:lower()] or ("&" .. ent .. ";")
    end))
end

-- Parse attribute string inside an opening tag
local function parseAttrs(raw)
    local attrs = {}
    if not raw or raw == "" then return attrs end
    local i, len = 1, #raw
    while i <= len do
        -- Skip whitespace
        local ws = raw:match("^%s+", i)
        if ws then i = i + #ws end
        if i > len then break end

        -- Read attribute name
        local name = raw:match("^([%w_%-:%./]+)", i)
        if not name then
            i = i + 1
        else
            i = i + #name
            local lname = name:lower()
            ws = raw:match("^%s*", i)
            i = i + (ws and #ws or 0)
            if raw:sub(i, i) == "=" then
                i = i + 1
                ws = raw:match("^%s*", i)
                i = i + (ws and #ws or 0)
                local quote = raw:sub(i, i)
                if quote == '"' or quote == "'" then
                    local endQ = raw:find(quote, i + 1, true)
                    if endQ then
                        attrs[lname] = html.decodeEntities(raw:sub(i + 1, endQ - 1))
                        i = endQ + 1
                    else
                        attrs[lname] = html.decodeEntities(raw:sub(i + 1))
                        i = len + 1
                    end
                else
                    local val = raw:match("^([^%s>]+)", i) or ""
                    attrs[lname] = html.decodeEntities(val)
                    i = i + #val
                end
            else
                attrs[lname] = ""
            end
        end
    end
    return attrs
end

-- Parse HTML string into a DOM document
-- Also returns extracted lists: styles (array of CSS strings), scripts (array of {src, code})
function html.parse(src)
    local doc = dom.createDocument()
    if type(src) ~= "string" or src == "" then
        return doc, {}, {}
    end

    local styles = {}
    local scripts = {}
    local stack = { doc }
    local i, len = 1, #src

    local function current()
        return stack[#stack]
    end

    local function popTo(tag)
        for idx = #stack, 2, -1 do
            if stack[idx].tag == tag then
                for k = #stack, idx, -1 do
                    table.remove(stack, k)
                end
                return true
            end
        end
        return false
    end

    while i <= len do
        local lt = src:find("<", i, true)
        if not lt then
            local tail = src:sub(i)
            if tail ~= "" then
                current():appendChild(dom.createText(html.decodeEntities(tail), current()))
            end
            break
        end

        -- Text before '<'
        if lt > i then
            local txt = src:sub(i, lt - 1)
            current():appendChild(dom.createText(html.decodeEntities(txt), current()))
        end

        -- Comment <!-- ... -->
        if src:sub(lt, lt + 3) == "<!--" then
            local endC = src:find("-->", lt + 4, true)
            i = endC and (endC + 3) or (len + 1)

        -- DOCTYPE or CDATA/declaration
        elseif src:sub(lt, lt + 1) == "<!" or src:sub(lt, lt + 1) == "<?" then
            local endD = src:find(">", lt + 2, true)
            i = endD and (endD + 1) or (len + 1)

        -- Closing tag </tag>
        elseif src:sub(lt, lt + 1) == "</" then
            local gt = src:find(">", lt + 2, true)
            if not gt then break end
            local closeTag = src:sub(lt + 2, gt - 1):match("^%s*([%a][%w%-]*)")
            if closeTag then
                popTo(closeTag:lower())
            end
            i = gt + 1

        -- Opening tag <tag ...>
        else
            local tagStart = src:sub(lt + 1, lt + 1)
            if not tagStart:match("[%a]") then
                -- Stray '<' character
                current():appendChild(dom.createText("<", current()))
                i = lt + 1
            else
                -- Find matching '>' respecting quotes
                local j = lt + 1
                local quote = nil
                while j <= len do
                    local ch = src:sub(j, j)
                    if quote then
                        if ch == quote then quote = nil end
                    else
                        if ch == '"' or ch == "'" then
                            quote = ch
                        elseif ch == ">" then
                            break
                        end
                    end
                    j = j + 1
                end
                if j > len then break end

                local inside = src:sub(lt + 1, j - 1)
                local selfClosing = false
                if inside:sub(-1) == "/" then
                    selfClosing = true
                    inside = inside:sub(1, -2)
                end

                local tagName, restAttrs = inside:match("^([%a][%w%-]*)%s*(.*)$")
                if not tagName then
                    i = j + 1
                else
                    tagName = tagName:lower()
                    local attrs = parseAttrs(restAttrs)

                    -- Implicit closing rules
                    local top = current()
                    if AUTO_CLOSE_P[tagName] and top.tag == "p" then
                        popTo("p")
                    elseif tagName == "li" and top.tag == "li" then
                        popTo("li")
                    elseif (tagName == "td" or tagName == "th") and (top.tag == "td" or top.tag == "th") then
                        popTo(top.tag)
                    elseif tagName == "tr" and top.tag == "tr" then
                        popTo("tr")
                    elseif tagName == "option" and top.tag == "option" then
                        popTo("option")
                    end

                    local el = dom.createElement(tagName, attrs, current())
                    current():appendChild(el)

                    i = j + 1

                    if RAW_TEXT_TAGS[tagName] and not selfClosing then
                        local lowerRest = src:sub(i):lower()
                        local closePat = "</" .. tagName
                        local closeRel = lowerRest:find(closePat, 1, true)
                        local rawContent
                        if closeRel then
                            rawContent = src:sub(i, i + closeRel - 2)
                            local closeGt = src:find(">", i + closeRel - 1, true)
                            i = closeGt and (closeGt + 1) or (len + 1)
                        else
                            rawContent = src:sub(i)
                            i = len + 1
                        end

                        el:appendChild(dom.createText(rawContent, el))

                        if tagName == "style" and rawContent ~= "" then
                            styles[#styles + 1] = rawContent
                        elseif tagName == "script" then
                            scripts[#scripts + 1] = {
                                src = attrs.src,
                                code = rawContent,
                            }
                        end
                    elseif not VOID_TAGS[tagName] and not selfClosing then
                        stack[#stack + 1] = el
                    end
                end
            end
        end
    end

    return doc, styles, scripts
end

return html
