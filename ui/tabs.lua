-- ui/tabs.lua
-- Chromium dark-mode tab strip rendered on row 1 of the Advanced Monitor.

local icons = require("ui.icons")

local tabsUI = {}

-- Render tab bar onto row 1 and return clickable hit regions
function tabsUI.render(r, tabMgr, uiColors)
    local w = r.w
    local hits = {}
    local list = tabMgr.list
    local count = #list
    local activeIdx = tabMgr.activeIndex

    -- Frame background
    r:fillRect(1, 1, w, 1, uiColors.frameBg)

    -- Reserve space for '+' new tab button on right
    local rightPad = 4
    local availW = math.max(8, w - rightPad)
    local tabW = math.max(8, math.min(20, math.floor(availW / math.max(1, count))))

    local x = 2
    for i = 1, count do
        if x + 4 > availW + 1 then break end
        local actualW = math.min(tabW, availW + 1 - x)
        local t = list[i]
        local isActive = (i == activeIdx)
        local bg = isActive and uiColors.tabActiveBg or uiColors.tabInactiveBg
        local fg = isActive and uiColors.textPrimary or uiColors.textMuted

        -- Subtle rounded tab divider using teletext left/right edge bars
        if r.subpixels then
            if isActive then
                r:setCell(x - 1, 1, "\149", uiColors.frameBg, bg)
            else
                r:setCell(x, 1, "\149", uiColors.border, bg)
            end
        end

        r:fillRect(x, 1, actualW, 1, bg)

        -- Favicon / loading indicator
        local icon = t.loading and "~" or (t.url:sub(1, 8) == "https://" and "S" or "P")
        local iconCol = t.loading and uiColors.accent or (t.url:sub(1, 8) == "https://" and uiColors.secure or uiColors.accent)
        r:drawText(x + 1, 1, icon, isActive and iconCol or uiColors.textMuted, bg)

        -- Truncated tab title
        local titleMax = math.max(1, actualW - 5)
        local title = tostring(t.title or "Tab")
        if #title > titleMax then
            title = title:sub(1, math.max(1, titleMax - 1)) .. "\183"
        end
        r:drawText(x + 3, 1, title, fg, bg)

        -- Close button 'x'
        local closeX = x + actualW - 2
        if closeX > x + 2 then
            r:drawText(closeX, 1, icons.close, isActive and uiColors.textMuted or uiColors.border, bg)
            hits[#hits + 1] = { x = closeX, y = 1, w = 2, h = 1, action = "close_tab", index = i }
        end

        -- Tab select hit region (excluding close button)
        hits[#hits + 1] = { x = x, y = 1, w = math.max(1, closeX - x), h = 1, action = "switch_tab", index = i }

        -- Active right edge seam
        if isActive and r.subpixels then
            r:setCell(x + actualW, 1, "\149", bg, uiColors.frameBg)
        end

        x = x + actualW
    end

    -- '+' New Tab button
    local plusX = math.min(w - 2, x + 1)
    r:drawText(plusX, 1, " " .. icons.newTab .. " ", uiColors.textPrimary, uiColors.frameBg)
    hits[#hits + 1] = { x = plusX, y = 1, w = 3, h = 1, action = "new_tab" }

    return hits
end

return tabsUI
