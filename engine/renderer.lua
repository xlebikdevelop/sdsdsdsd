-- engine/renderer.lua
-- Double-buffered, dirty-row framebuffer renderer using CC:Tweaked blit()
-- and teletext (\128-\159) sub-pixel characters for crisp Chromium visuals.

local renderer = {}
renderer.__index = renderer

local BLIT_HEX = {}
local HEX_CHARS = "0123456789abcdef"
for i = 0, 15 do
    BLIT_HEX[2 ^ i] = HEX_CHARS:sub(i + 1, i + 1)
end

local function toHex(col, fallback)
    if type(col) == "string" and #col == 1 then return col end
    return BLIT_HEX[col] or BLIT_HEX[fallback or colors.black] or "f"
end

function renderer.new(display, enableSubpixels)
    local w, h = display.getSize()
    local self = setmetatable({
        display = display,
        w = w,
        h = h,
        subpixels = enableSubpixels ~= false,
        curText = {},
        curFg = {},
        curBg = {},
        prevText = {},
        prevFg = {},
        prevBg = {},
        dirty = {},
    }, renderer)
    self:resetBuffers()
    return self
end

function renderer:resize(w, h)
    self.w = w
    self.h = h
    self:resetBuffers()
end

function renderer:resetBuffers()
    local blankT = string.rep(" ", self.w)
    local blankF = string.rep(toHex(colors.white), self.w)
    local blankB = string.rep(toHex(colors.black), self.w)
    self.curText, self.curFg, self.curBg = {}, {}, {}
    self.prevText, self.prevFg, self.prevBg = {}, {}, {}
    self.dirty = {}
    for y = 1, self.h do
        self.curText[y] = blankT
        self.curFg[y] = blankF
        self.curBg[y] = blankB
        self.prevText[y] = nil
        self.prevFg[y] = nil
        self.prevBg[y] = nil
        self.dirty[y] = true
    end
end

function renderer:invalidateAll()
    for y = 1, self.h do
        self.prevText[y] = nil
        self.dirty[y] = true
    end
end

function renderer:clear(bgColor)
    local bh = toHex(bgColor or colors.black)
    local fh = toHex(colors.white)
    local tRow = string.rep(" ", self.w)
    local fRow = string.rep(fh, self.w)
    local bRow = string.rep(bh, self.w)
    for y = 1, self.h do
        self.curText[y] = tRow
        self.curFg[y] = fRow
        self.curBg[y] = bRow
        self.dirty[y] = true
    end
end

-- Write a raw blit span onto row y starting at column x
function renderer:blitSpan(x, y, text, fgHex, bgHex)
    if y < 1 or y > self.h then return end
    local len = #text
    if len == 0 then return end

    if x < 1 then
        local skip = 1 - x
        if skip >= len then return end
        text = text:sub(skip + 1)
        fgHex = fgHex:sub(skip + 1)
        bgHex = bgHex:sub(skip + 1)
        x = 1
        len = #text
    end
    if x > self.w then return end
    if x + len - 1 > self.w then
        local keep = self.w - x + 1
        text = text:sub(1, keep)
        fgHex = fgHex:sub(1, keep)
        bgHex = bgHex:sub(1, keep)
        len = keep
    end

    local rt = self.curText[y]
    local rf = self.curFg[y]
    local rb = self.curBg[y]
    local endCol = x + len

    self.curText[y] = rt:sub(1, x - 1) .. text .. rt:sub(endCol)
    self.curFg[y] = rf:sub(1, x - 1) .. fgHex .. rf:sub(endCol)
    self.curBg[y] = rb:sub(1, x - 1) .. bgHex .. rb:sub(endCol)
    self.dirty[y] = true
end

function renderer:setCell(x, y, ch, fg, bg)
    if x < 1 or x > self.w or y < 1 or y > self.h then return end
    local fh = toHex(fg, colors.white)
    local bh = bg and toHex(bg, colors.black) or self.curBg[y]:sub(x, x)
    self:blitSpan(x, y, ch:sub(1, 1), fh, bh)
end

function renderer:drawText(x, y, text, fg, bg)
    if y < 1 or y > self.h or not text or text == "" then return end
    text = tostring(text)
    local len = #text
    local fh = string.rep(toHex(fg, colors.white), len)
    local bh
    if bg then
        bh = string.rep(toHex(bg, colors.black), len)
    else
        -- Preserve existing background cells
        local s = math.max(1, x)
        local e = math.min(self.w, x + len - 1)
        if e < s then return end
        local rowBg = self.curBg[y]
        local prefix = x < 1 and string.rep("f", 1 - x) or ""
        local suffix = (x + len - 1) > self.w and string.rep("f", (x + len - 1) - self.w) or ""
        bh = prefix .. rowBg:sub(s, e) .. suffix
    end
    self:blitSpan(x, y, text, fh, bh)
end

function renderer:fillRect(x, y, w, h, bg, ch, fg)
    if w <= 0 or h <= 0 then return end
    ch = ch or " "
    local text = string.rep(ch, w)
    local bh = string.rep(toHex(bg, colors.black), w)
    local fh = string.rep(toHex(fg or colors.white), w)
    local y1 = math.max(1, y)
    local y2 = math.min(self.h, y + h - 1)
    for row = y1, y2 do
        self:blitSpan(x, row, text, fh, bh)
    end
end

-- Draw a box with optional background and border (uses crisp teletext edges when enabled)
function renderer:drawBox(x, y, w, h, bg, border, borderColor, outerBg)
    if w <= 0 or h <= 0 then return end
    if bg then
        self:fillRect(x, y, w, h, bg)
    end
    if not border then return end

    local bc = borderColor or colors.brown
    local inner = bg or outerBg or colors.black
    local outer = outerBg or colors.black

    if h == 1 then
        if self.subpixels and w >= 2 then
            self:setCell(x, y, "\149", bc, inner)
            self:setCell(x + w - 1, y, "\149", inner, bc)
        end
        return
    end

    if self.subpixels then
        -- Top border line using lower-half blocks (\143)
        for col = x + 1, x + w - 2 do
            self:setCell(col, y, "\140", bc, inner)
        end
        -- Bottom border line
        for col = x + 1, x + w - 2 do
            self:setCell(col, y + h - 1, "\140", bc, inner)
        end
        -- Left & right edges using thin vertical teletext bars (\149)
        for row = y + 1, y + h - 2 do
            self:setCell(x, row, "\149", bc, inner)
            self:setCell(x + w - 1, row, "\149", inner, bc)
        end
        -- Corners
        self:setCell(x, y, "\151", bc, inner)
        self:setCell(x + w - 1, y, "\148", bc, outer)
        self:setCell(x, y + h - 1, "\138", bc, outer)
        self:setCell(x + w - 1, y + h - 1, "\133", bc, outer)
    else
        self:drawText(x, y, "+" .. string.rep("-", math.max(0, w - 2)) .. "+", bc, inner)
        self:drawText(x, y + h - 1, "+" .. string.rep("-", math.max(0, w - 2)) .. "+", bc, inner)
        for row = y + 1, y + h - 2 do
            self:setCell(x, row, "|", bc, inner)
            self:setCell(x + w - 1, row, "|", bc, inner)
        end
    end
end

-- Render a decoded image ({ w, h, pixels = { {col,...}, ... } } or teletext cells)
function renderer:drawImage(x, y, w, h, imgData, alt, fallbackBg)
    local bg = fallbackBg or colors.cyan
    if not imgData or (not imgData.cells and not imgData.pixels) then
        -- Clean image placeholder card with icon and alt label
        self:fillRect(x, y, w, h, bg)
        if w >= 3 and h >= 2 then
            self:drawBox(x, y, w, h, bg, true, colors.brown, colors.black)
        end
        local label = "[IMG] " .. (alt or "image")
        if #label > w - 2 then label = label:sub(1, math.max(1, w - 2)) end
        local ly = y + math.floor(h / 2)
        local lx = x + math.max(0, math.floor((w - #label) / 2))
        self:drawText(lx, ly, label, colors.lightGray, bg)
        return
    end

    -- Pre-baked teletext cell grid (e.g. from bridge server / PCIMG v2)
    if imgData.cells then
        for row = 0, math.min(h - 1, imgData.h - 1) do
            local srcY = math.floor(row * imgData.h / h) + 1
            local line = imgData.cells[srcY]
            if line and (y + row) >= 1 and (y + row) <= self.h then
                local t = line.t:sub(1, w)
                local f = line.f:sub(1, w)
                local b = line.b:sub(1, w)
                self:blitSpan(x, y + row, t, f, b)
            end
        end
        return
    end

    -- Raw 16-color pixel grid (e.g. NFP or PCIMG v1) -> pack 1x2 vertical pixels with '\131' / '\143'
    local px = imgData.pixels
    local iw, ih = imgData.w, imgData.h
    if iw <= 0 or ih <= 0 then return end

    for row = 0, h - 1 do
        local dy = y + row
        if dy >= 1 and dy <= self.h then
            local syTop = math.min(ih, math.floor((row * 2) * ih / (h * 2)) + 1)
            local syBot = math.min(ih, math.floor((row * 2 + 1) * ih / (h * 2)) + 1)
            local topRow = px[syTop] or {}
            local botRow = px[syBot] or {}
            local chars, fgs, bgs = {}, {}, {}
            for col = 0, w - 1 do
                local sx = math.min(iw, math.floor(col * iw / w) + 1)
                local ct = topRow[sx] or bg
                local cb = botRow[sx] or ct
                if ct == cb then
                    chars[col + 1] = " "
                    fgs[col + 1] = toHex(ct)
                    bgs[col + 1] = toHex(ct)
                else
                    -- '\131' = top-left + top-right pixels (upper 1/3) or '\143' = top 2/3
                    chars[col + 1] = "\143"
                    fgs[col + 1] = toHex(ct)
                    bgs[col + 1] = toHex(cb)
                end
            end
            self:blitSpan(x, dy, table.concat(chars), table.concat(fgs), table.concat(bgs))
        end
    end
end

-- Flush only dirty/changed rows to the CC:Tweaked monitor
function renderer:present()
    local d = self.display
    local setPos = d.setCursorPos
    local blit = d.blit
    for y = 1, self.h do
        if self.dirty[y] then
            local t = self.curText[y]
            local f = self.curFg[y]
            local b = self.curBg[y]
            if t ~= self.prevText[y] or f ~= self.prevFg[y] or b ~= self.prevBg[y] then
                setPos(1, y)
                blit(t, f, b)
                self.prevText[y] = t
                self.prevFg[y] = f
                self.prevBg[y] = b
            end
            self.dirty[y] = false
        end
    end
end

-- Render a laid-out page inside a viewport rectangle (x, y, w, h) scrolled by scrollY
function renderer:renderDocument(layoutRes, vx, vy, vw, vh, scrollY)
    if not layoutRes then return end
    local bg = layoutRes.bg or colors.black
    self:fillRect(vx, vy, vw, vh, bg)

    local cmds = layoutRes.commands or {}
    local minVisY = scrollY + 1
    local maxVisY = scrollY + vh

    for i = 1, #cmds do
        local c = cmds[i]
        local docTop = c.y
        local docBot = c.y + (c.h or 1) - 1
        if docBot >= minVisY and docTop <= maxVisY then
            local sx = vx + c.x - 1
            local sy = vy + c.y - scrollY - 1
            if c.kind == "box" then
                local drawTop = math.max(vy, sy)
                local drawBot = math.min(vy + vh - 1, sy + c.h - 1)
                if drawBot >= drawTop then
                    if c.bg then
                        self:fillRect(sx, drawTop, c.w, drawBot - drawTop + 1, c.bg)
                    end
                    if c.border then
                        self:drawBox(sx, sy, c.w, c.h, nil, true, c.borderColor, bg)
                    end
                end
            elseif c.kind == "text" then
                if sy >= vy and sy <= vy + vh - 1 then
                    local tx = c.text
                    local xOffset = 0
                    if sx < vx then
                        xOffset = vx - sx
                        tx = tx:sub(xOffset + 1)
                        sx = vx
                    end
                    if sx + #tx - 1 > vx + vw - 1 then
                        tx = tx:sub(1, vx + vw - sx)
                    end
                    if tx ~= "" then
                        self:drawText(sx, sy, tx, c.fg, c.bg)
                    end
                end
            elseif c.kind == "image" then
                local clipTop = math.max(0, vy - sy)
                local drawH = math.min(c.h - clipTop, (vy + vh) - (sy + clipTop))
                if drawH > 0 then
                    self:drawImage(sx, sy + clipTop, c.w, drawH, c.image, c.alt, colors.cyan)
                end
            end
        end
    end
end

return renderer
