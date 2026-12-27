-- engine/layout.lua
-- Box-model, flexbox, table, inline-flow, and hit-test layout engine.
-- Outputs draw commands and interactive hit regions in document coordinates.

local css = require("engine.css")

local layout = {}

local function collapseWhitespace(s)
    return (tostring(s or ""):gsub("%s+", " "))
end

local function wrapWords(text, maxWidth)
    maxWidth = math.max(1, maxWidth)
    local lines = {}
    local line = ""
    for word in text:gmatch("%S+") do
        if line == "" then
            if #word > maxWidth then
                local pos = 1
                while pos <= #word do
                    lines[#lines + 1] = word:sub(pos, pos + maxWidth - 1)
                    pos = pos + maxWidth
                end
            else
                line = word
            end
        elseif #line + 1 + #word <= maxWidth then
            line = line .. " " .. word
        else
            lines[#lines + 1] = line
            if #word > maxWidth then
                local pos = 1
                while pos <= #word do
                    local chunk = word:sub(pos, pos + maxWidth - 1)
                    if pos + maxWidth - 1 < #word then
                        lines[#lines + 1] = chunk
                    else
                        line = chunk
                    end
                    pos = pos + maxWidth
                end
            else
                line = word
            end
        end
    end
    if line ~= "" then
        lines[#lines + 1] = line
    end
    return lines
end

-- Check if a DOM node should be treated as a block-level container
local function isBlockElement(node)
    if node.type ~= "element" then return false end
    local d = node.computedStyle and node.computedStyle.display or "block"
    return d == "block" or d == "flex" or d == "list-item" or d == "table" or d == "table-row"
end

-- Compute full layout for a DOM document inside `viewportWidth`
-- Returns { commands = {...}, hits = {...}, height = totalHeight, bg = pageBg }
function layout.compute(doc, viewportWidth, imageProvider)
    viewportWidth = math.max(16, viewportWidth or 80)
    local commands = {}
    local hits = {}
    local body = doc:getBody()
    local pageBg = (body and body.computedStyle and body.computedStyle.bg) or colors.black

    local function pushBox(x, y, w, h, bg, border, borderColor, borderRadius)
        if w <= 0 or h <= 0 then return end
        commands[#commands + 1] = {
            kind = "box",
            x = x, y = y, w = w, h = h,
            bg = bg,
            border = border,
            borderColor = borderColor,
            borderRadius = borderRadius or 0,
        }
    end

    local function pushText(x, y, text, fg, bg, bold, underline)
        if not text or text == "" then return end
        commands[#commands + 1] = {
            kind = "text",
            x = x, y = y,
            text = text,
            fg = fg or colors.white,
            bg = bg,
            bold = bold,
            underline = underline,
        }
    end

    local function pushImage(x, y, w, h, imgData, alt, src)
        commands[#commands + 1] = {
            kind = "image",
            x = x, y = y, w = w, h = h,
            image = imgData,
            alt = alt or "img",
            src = src,
        }
    end

    local function pushHit(x, y, w, h, hitType, node, extra)
        if w <= 0 or h <= 0 then return end
        hits[#hits + 1] = {
            x = x, y = y, w = w, h = h,
            type = hitType,
            node = node,
            extra = extra,
        }
    end

    -- Collect inline tokens (text runs, links, buttons, inputs, images) until next block
    local function collectInlineTokens(children, startIdx, baseStyle, linkNode)
        local tokens = {}
        local i = startIdx
        local function flatten(node, inheritedStyle, curLink)
            if node.type == "text" then
                local txt = collapseWhitespace(node.text)
                if txt ~= "" and txt ~= " " then
                    local words = {}
                    for w in txt:gmatch("%S+") do words[#words + 1] = w end
                    for wi, w in ipairs(words) do
                        tokens[#tokens + 1] = {
                            kind = "word",
                            text = w,
                            spaceBefore = (wi > 1) or (txt:sub(1, 1) == " "),
                            style = inheritedStyle,
                            link = curLink,
                            node = node,
                        }
                    end
                end
                return
            end
            local st = node.computedStyle or inheritedStyle
            if st.display == "none" then return end

            if node.tag == "br" then
                tokens[#tokens + 1] = { kind = "br" }
                return
            elseif node.tag == "button" then
                local label = collapseWhitespace(node:getTextContent()):match("^%s*(.-)%s*$")
                if label == "" then label = "Button" end
                tokens[#tokens + 1] = {
                    kind = "button",
                    text = label,
                    style = st,
                    node = node,
                }
                return
            elseif node.tag == "input" then
                local itype = (node.attrs.type or "text"):lower()
                if itype == "hidden" then return end
                tokens[#tokens + 1] = {
                    kind = "input",
                    inputType = itype,
                    node = node,
                    style = st,
                }
                return
            elseif node.tag == "img" then
                tokens[#tokens + 1] = {
                    kind = "img",
                    node = node,
                    style = st,
                }
                return
            end

            local nextLink = curLink
            if node.tag == "a" and node.attrs.href then
                nextLink = node
            end
            for ci = 1, #node.children do
                flatten(node.children[ci], st, nextLink)
            end
        end

        while i <= #children do
            local child = children[i]
            if child.type == "element" and isBlockElement(child) then
                break
            end
            flatten(child, baseStyle, linkNode)
            i = i + 1
        end
        return tokens, i
    end

    -- Lay out a sequence of inline tokens inside [x, y, maxW]
    local function layoutInline(tokens, x, y, maxW, containerBg, align)
        if #tokens == 0 then return y end
        local curX = x
        local curY = y
        local lineItems = {}

        local function flushLine()
            if #lineItems == 0 then return end
            local lineW = 0
            local lineH = 1
            for _, it in ipairs(lineItems) do
                lineW = math.max(lineW, it.endX - x)
                if it.h and it.h > lineH then lineH = it.h end
            end
            local offsetX = 0
            if align == "center" then
                offsetX = math.max(0, math.floor((maxW - lineW) / 2))
            elseif align == "right" then
                offsetX = math.max(0, maxW - lineW)
            end

            for _, it in ipairs(lineItems) do
                local dx = it.x + offsetX
                if it.kind == "word" then
                    local fg = it.style.color or colors.white
                    local bg = it.style.bg or containerBg
                    pushText(dx, curY, it.text, fg, bg, it.style.fontWeight == "bold", it.style.textDecoration == "underline")
                    if it.link then
                        pushHit(dx, curY, #it.text, 1, "link", it.link, { href = it.link.attrs.href })
                    end
                elseif it.kind == "button" then
                    local btnW = #it.text + 2
                    local btnBg = it.style.bg or colors.blue
                    local btnFg = it.style.color or colors.white
                    pushBox(dx, curY, btnW, 1, btnBg, false, nil, 0)
                    pushText(dx + 1, curY, it.text, btnFg, btnBg, true, false)
                    pushHit(dx, curY, btnW, 1, "button", it.node, { onclick = it.node.attrs.onclick })
                elseif it.kind == "input" then
                    local itype = it.inputType
                    local bg = it.style.bg or colors.purple
                    local fg = it.style.color or colors.white
                    if itype == "submit" or itype == "button" then
                        local label = it.node.value or it.node.attrs.value or "Submit"
                        local bw = #label + 2
                        pushBox(dx, curY, bw, 1, colors.blue, false, nil, 0)
                        pushText(dx + 1, curY, label, colors.white, colors.blue, true, false)
                        pushHit(dx, curY, bw, 1, "submit", it.node, {})
                    elseif itype == "checkbox" or itype == "radio" then
                        local mark = it.node.checked and "[x]" or "[ ]"
                        pushText(dx, curY, mark, it.node.checked and colors.lightBlue or colors.lightGray, containerBg)
                        pushHit(dx, curY, 3, 1, "checkbox", it.node, {})
                    else
                        local val = it.node.value or ""
                        local ph = it.node.attrs.placeholder or ""
                        local display = val ~= "" and val or ph
                        local textColor = val ~= "" and fg or colors.lightGray
                        if itype == "password" and val ~= "" then
                            display = string.rep("*", #val)
                        end
                        local iw = it.w
                        if #display > iw - 2 then display = display:sub(1, math.max(1, iw - 2)) end
                        local padded = " " .. display .. string.rep(" ", math.max(0, iw - 1 - #display))
                        pushText(dx, curY, padded, textColor, bg)
                        pushHit(dx, curY, iw, 1, "input", it.node, {})
                    end
                elseif it.kind == "img" then
                    local src = it.node.attrs.src or ""
                    local alt = it.node.attrs.alt or "Image"
                    local imgObj = imageProvider and imageProvider(src) or nil
                    pushImage(dx, curY, it.w, it.h, imgObj, alt, src)
                    if it.link then
                        pushHit(dx, curY, it.w, it.h, "link", it.link, { href = it.link.attrs.href })
                    else
                        pushHit(dx, curY, it.w, it.h, "image", it.node, { src = src, alt = alt })
                    end
                end
            end

            curY = curY + lineH
            curX = x
            lineItems = {}
        end

        for _, tok in ipairs(tokens) do
            if tok.kind == "br" then
                flushLine()
                if curY == y then curY = curY + 1 end
            elseif tok.kind == "word" then
                local needSpace = (#lineItems > 0) and 1 or 0
                local wordLen = #tok.text
                if #lineItems > 0 and (curX - x + needSpace + wordLen > maxW) then
                    flushLine()
                    needSpace = 0
                end
                if wordLen > maxW then
                    -- Hard-break very long words
                    local chunks = wrapWords(tok.text, maxW)
                    for ci, chunk in ipairs(chunks) do
                        lineItems[#lineItems + 1] = {
                            kind = "word", x = curX, endX = curX + #chunk, h = 1,
                            text = chunk, style = tok.style, link = tok.link,
                        }
                        curX = curX + #chunk
                        if ci < #chunks then flushLine() end
                    end
                else
                    curX = curX + needSpace
                    lineItems[#lineItems + 1] = {
                        kind = "word", x = curX, endX = curX + wordLen, h = 1,
                        text = tok.text, style = tok.style, link = tok.link,
                    }
                    curX = curX + wordLen
                end
            elseif tok.kind == "button" then
                local bw = #tok.text + 2
                local sp = (#lineItems > 0) and 1 or 0
                if #lineItems > 0 and (curX - x + sp + bw > maxW) then flushLine() sp = 0 end
                curX = curX + sp
                lineItems[#lineItems + 1] = {
                    kind = "button", x = curX, endX = curX + bw, h = 1,
                    text = tok.text, style = tok.style, node = tok.node,
                }
                curX = curX + bw
            elseif tok.kind == "input" then
                local itype = tok.inputType
                local iw
                if itype == "submit" or itype == "button" then
                    iw = #(tok.node.value or tok.node.attrs.value or "Submit") + 2
                elseif itype == "checkbox" or itype == "radio" then
                    iw = 3
                else
                    iw = math.min(maxW, math.max(10, css.parseLength(tok.style.width, maxW) or 22))
                end
                local sp = (#lineItems > 0) and 1 or 0
                if #lineItems > 0 and (curX - x + sp + iw > maxW) then flushLine() sp = 0 end
                curX = curX + sp
                lineItems[#lineItems + 1] = {
                    kind = "input", inputType = itype, x = curX, endX = curX + iw, h = 1, w = iw,
                    style = tok.style, node = tok.node,
                }
                curX = curX + iw
            elseif tok.kind == "img" then
                local reqW = css.parseLength(tok.node.attrs.width or tok.style.width, maxW)
                local reqH = css.parseLength(tok.node.attrs.height or tok.style.height, 12)
                local iw = math.min(maxW, math.max(4, reqW or math.min(18, maxW)))
                local ih = math.max(2, math.min(14, reqH or 5))
                if #lineItems > 0 and (curX - x + iw > maxW) then flushLine() end
                lineItems[#lineItems + 1] = {
                    kind = "img", x = curX, endX = curX + iw, h = ih, w = iw,
                    style = tok.style, node = tok.node,
                }
                curX = curX + iw + 1
            end
        end

        flushLine()
        return curY
    end

    -- Recursive block layout
    local function layoutBlock(node, x, y, availW, parentBg, listIndex)
        local st = node.computedStyle
        if not st or st.display == "none" then return y end

        local mTop, mRight, mBottom, mLeft = st.marginTop, st.marginRight, st.marginBottom, st.marginLeft
        local pTop, pRight, pBottom, pLeft = st.paddingTop, st.paddingRight, st.paddingBottom, st.paddingLeft

        local bx = x + mLeft + (st.position == "relative" and st.left or 0)
        local by = y + mTop + (st.position == "relative" and st.top or 0)
        local bw = math.max(1, availW - mLeft - mRight)
        if st.width then
            local fixedW = css.parseLength(st.width, availW)
            if fixedW and fixedW > 0 then bw = math.min(bw, fixedW) end
        end

        local bg = st.bg or parentBg
        local borderPad = st.border and 1 or 0
        local boxCmdIndex = nil

        -- Reserve background/border draw command before children so children render on top
        if st.bg or st.border then
            boxCmdIndex = #commands + 1
            commands[boxCmdIndex] = {
                kind = "box",
                x = bx, y = by, w = bw, h = 1,
                bg = st.bg,
                border = st.border,
                borderColor = st.borderColor,
                borderRadius = st.borderRadius,
            }
        end

        -- Special elements
        if node.tag == "hr" then
            pushText(bx, by, string.rep("\140", bw), st.color or colors.brown, parentBg)
            return by + 1 + mBottom
        end

        if node.tag == "pre" then
            local raw = node:getTextContent()
            local cx = bx + pLeft + borderPad
            local cy = by + pTop + borderPad
            local cw = math.max(1, bw - pLeft - pRight - borderPad * 2)
            for line in (raw .. "\n"):gmatch("([^\n]*)\n") do
                local cleaned = line:gsub("\r", "")
                if cleaned == "" then
                    cy = cy + 1
                else
                    local pos = 1
                    while pos <= #cleaned do
                        pushText(cx, cy, cleaned:sub(pos, pos + cw - 1), st.color, bg)
                        cy = cy + 1
                        pos = pos + cw
                    end
                end
            end
            local totalH = math.max(1, cy - by + pBottom + borderPad)
            if boxCmdIndex then commands[boxCmdIndex].h = totalH end
            return by + totalH + mBottom
        end

        local innerX = bx + pLeft + borderPad
        local innerY = by + pTop + borderPad
        local innerW = math.max(1, bw - pLeft - pRight - borderPad * 2)
        local curY = innerY

        -- List item bullet/number
        if node.tag == "li" then
            local marker = listIndex and (tostring(listIndex) .. ". ") or "\7 "
            pushText(innerX, curY, marker, colors.lightBlue, bg)
            innerX = innerX + #marker
            innerW = math.max(1, innerW - #marker)
        end

        -- Table layout
        if node.tag == "table" then
            local rows = {}
            node:walk(function(n)
                if n ~= node and n.type == "element" and n.tag == "tr" then
                    local cells = {}
                    for _, c in ipairs(n.children) do
                        if c.type == "element" and (c.tag == "td" or c.tag == "th") then
                            cells[#cells + 1] = c
                        end
                    end
                    if #cells > 0 then rows[#rows + 1] = cells end
                end
            end)
            local maxCols = 0
            for _, r in ipairs(rows) do
                if #r > maxCols then maxCols = #r end
            end
            if maxCols > 0 then
                local colW = math.max(3, math.floor((innerW - (maxCols - 1)) / maxCols))
                for ri, row in ipairs(rows) do
                    local rowH = 1
                    local rowStartY = curY
                    for ci, cell in ipairs(row) do
                        local cx = innerX + (ci - 1) * (colW + 1)
                        local cs = cell.computedStyle
                        local cellBg = (cs and cs.bg) or (ri == 1 and cell.tag == "th" and colors.cyan) or bg
                        local text = collapseWhitespace(cell:getTextContent()):match("^%s*(.-)%s*$")
                        local lines = wrapWords(text, math.max(1, colW - 1))
                        if #lines == 0 then lines = { "" } end
                        if #lines > rowH then rowH = #lines end
                        for li, ln in ipairs(lines) do
                            local pad = string.rep(" ", math.max(0, colW - #ln))
                            pushText(cx, rowStartY + li - 1, ln .. pad, cs and cs.color or colors.white, cellBg, cell.tag == "th")
                        end
                    end
                    curY = curY + rowH
                    if ri < #rows then
                        pushText(innerX, curY, string.rep("\140", innerW), colors.brown, bg)
                        curY = curY + 1
                    end
                end
            end

        -- Flexbox row layout
        elseif st.display == "flex" and st.flexDirection == "row" then
            local flexKids = {}
            for _, c in ipairs(node.children) do
                if c.type == "element" and c.computedStyle and c.computedStyle.display ~= "none" then
                    flexKids[#flexKids + 1] = c
                end
            end
            local count = #flexKids
            if count > 0 then
                local gap = st.gap or 1
                local totalGap = gap * (count - 1)
                local childW = math.max(4, math.floor((innerW - totalGap) / count))
                local maxChildEnd = curY
                local fx = innerX
                for _, kid in ipairs(flexKids) do
                    local kEnd = layoutBlock(kid, fx, curY, childW, bg)
                    if kEnd > maxChildEnd then maxChildEnd = kEnd end
                    fx = fx + childW + gap
                end
                curY = maxChildEnd
            end

        -- Regular block flow
        else
            local idx = 1
            local olCount = 0
            while idx <= #node.children do
                local child = node.children[idx]
                if child.type == "element" and isBlockElement(child) then
                    if child.tag == "li" and node.tag == "ol" then
                        olCount = olCount + 1
                        curY = layoutBlock(child, innerX, curY, innerW, bg, olCount)
                    else
                        curY = layoutBlock(child, innerX, curY, innerW, bg)
                    end
                    idx = idx + 1
                else
                    local tokens, nextIdx = collectInlineTokens(node.children, idx, st, node.tag == "a" and node or nil)
                    if #tokens > 0 then
                        curY = layoutInline(tokens, innerX, curY, innerW, bg, st.textAlign)
                    end
                    idx = nextIdx
                end
            end
        end

        local totalH = math.max(1, curY - by + pBottom + borderPad)
        if st.height then
            local fixedH = css.parseLength(st.height, 24)
            if fixedH and fixedH > totalH then totalH = fixedH end
        end

        if boxCmdIndex then
            commands[boxCmdIndex].h = totalH
        end

        -- Record element bounding box for JS/inspection
        node.box = { x = bx, y = by, w = bw, h = totalH }

        -- Allow click events attached to blocks
        if node.listeners and node.listeners["click"] then
            pushHit(bx, by, bw, totalH, "element", node, {})
        end

        return by + totalH + mBottom
    end

    local totalHeight = 0
    if body then
        totalHeight = layoutBlock(body, 1, 1, viewportWidth, pageBg)
    end

    return {
        commands = commands,
        hits = hits,
        height = math.max(1, totalHeight),
        bg = pageBg,
    }
end

return layout
