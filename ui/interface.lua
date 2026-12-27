-- ui/interface.lua
-- Assembles Chromium chrome (tabs, toolbar, divider, scrollbar, toast, menu)
-- and renders the active page viewport with dirty-row framebuffer output.

local tabsUI = require("ui.tabs")
local toolbarUI = require("ui.toolbar")
local contextMenu = require("ui.context_menu")
local icons = require("ui.icons")

local interface = {}

-- Render full frame and return { uiHits, menuHits, menuRect, vpX, vpY, vpW, vpH, scrollHits }
function interface.render(browser)
    local r = browser.renderer
    local uiColors = browser.config.ui
    local tab = browser.tabs:active()
    local w, h = r.w, r.h

    local vpX = 1
    local vpY = 4
    local vpW = math.max(10, w - 1) -- reserve rightmost column for scrollbar
    local vpH = math.max(4, h - 4)  -- leave bottom row for status/toast bar

    -- 1. Ensure layout is up-to-date for active tab
    if tab and (tab.dirtyLayout or tab.layoutWidth ~= vpW) and tab.doc then
        browser:relayoutTab(tab, vpW)
    end

    -- 2. Render document viewport
    if tab and tab.layout then
        local maxScroll = math.max(0, (tab.layout.height or vpH) - vpH)
        if tab.scrollY > maxScroll then tab.scrollY = maxScroll end
        if tab.scrollY < 0 then tab.scrollY = 0 end
        r:renderDocument(tab.layout, vpX, vpY, vpW, vpH, tab.scrollY)
    else
        r:fillRect(vpX, vpY, vpW, vpH, uiColors.canvasBg)
        local msg = tab and tab.loading and "Loading page..." or "Blank page"
        r:drawText(vpX + math.max(0, math.floor((vpW - #msg) / 2)), vpY + math.floor(vpH / 2), msg, uiColors.textMuted, uiColors.canvasBg)
    end

    -- 3. Scrollbar (rightmost column)
    local sbX = w
    local scrollHits = {}
    r:fillRect(sbX, vpY, 1, vpH, uiColors.scrollbarBg)
    r:drawText(sbX, vpY, icons.scrollUp, uiColors.textMuted, uiColors.scrollbarBg)
    r:drawText(sbX, vpY + vpH - 1, icons.scrollDn, uiColors.textMuted, uiColors.scrollbarBg)
    scrollHits[#scrollHits + 1] = { x = sbX, y = vpY, w = 1, h = 1, action = "scroll_up" }
    scrollHits[#scrollHits + 1] = { x = sbX, y = vpY + vpH - 1, w = 1, h = 1, action = "scroll_down" }

    if tab and tab.layout and vpH > 2 then
        local docH = math.max(vpH, tab.layout.height or vpH)
        local trackH = vpH - 2
        if docH > vpH then
            local thumbH = math.max(1, math.floor(trackH * (vpH / docH)))
            local maxScroll = math.max(1, docH - vpH)
            local thumbPos = math.floor((tab.scrollY / maxScroll) * (trackH - thumbH))
            for row = 0, trackH - 1 do
                local isThumb = (row >= thumbPos and row < thumbPos + thumbH)
                r:setCell(sbX, vpY + 1 + row, isThumb and " " or "\127", uiColors.border, isThumb and uiColors.accent or uiColors.scrollbarBg)
            end
            scrollHits[#scrollHits + 1] = { x = sbX, y = vpY + 1, w = 1, h = trackH, action = "scroll_track", trackY = vpY + 1, trackH = trackH }
        end
    end

    -- 4. Bottom status / input / toast bar (row h)
    r:fillRect(1, h, w, 1, uiColors.frameBg)
    local statusText
    local statusCol = uiColors.textMuted
    if browser.inputMode == "form" and browser.activeInputNode then
        local buf = browser.inputBuffer or ""
        local lbl = "Edit [" .. (browser.activeInputNode.attrs.name or "input") .. "]: "
        local maxB = math.max(4, w - #lbl - 2)
        if #buf > maxB then buf = buf:sub(#buf - maxB + 1) end
        statusText = lbl .. buf .. "_"
        statusCol = uiColors.accent
    elseif browser.toast and browser.toast.text then
        statusText = browser.toast.text
        statusCol = browser.toast.color or uiColors.accent
    elseif tab then
        if tab.loading then
            statusText = "Loading " .. tostring(tab.url)
            statusCol = uiColors.accent
        elseif tab.error then
            statusText = "Error: " .. tostring(tab.error)
            statusCol = uiColors.dangerText
        else
            local docH = (tab.layout and tab.layout.height) or 0
            local pct = docH > vpH and math.floor((tab.scrollY / math.max(1, docH - vpH)) * 100) or 100
            statusText = string.format("Ready | %s | %d%% | %dx%d", tab.statusCode and ("HTTP " .. tab.statusCode) or "LOCAL", pct, w, h)
        end
    else
        statusText = "Ready"
    end
    if #statusText > w - 2 then statusText = statusText:sub(1, w - 2) end
    r:drawText(2, h, statusText, statusCol, uiColors.frameBg)

    -- 5. Tab bar (row 1) & Toolbar (row 2-3)
    local tabHits = tabsUI.render(r, browser.tabs, uiColors)
    local toolHits = toolbarUI.render(r, tab, browser, uiColors)

    -- Combine chrome hits
    local uiHits = {}
    for _, hit in ipairs(tabHits) do uiHits[#uiHits + 1] = hit end
    for _, hit in ipairs(toolHits) do uiHits[#uiHits + 1] = hit end
    for _, hit in ipairs(scrollHits) do uiHits[#uiHits + 1] = hit end

    -- 6. Optional dropdown menu overlay
    local menuHits, menuRect = nil, nil
    if browser.menuOpen then
        menuHits, menuRect = contextMenu.render(r, uiColors)
    end

    -- 7. Flush dirty rows to monitor
    r:present()

    return {
        uiHits = uiHits,
        menuHits = menuHits,
        menuRect = menuRect,
        vpX = vpX, vpY = vpY, vpW = vpW, vpH = vpH,
    }
end

return interface
