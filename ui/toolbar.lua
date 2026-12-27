-- ui/toolbar.lua
-- Chromium navigation bar & omnibox (row 2), plus divider / loading bar (row 3).

local icons = require("ui.icons")
local Url = require("network.url")

local toolbarUI = {}

function toolbarUI.render(r, tab, browser, uiColors)
    local w = r.w
    local hits = {}

    -- Toolbar background (row 2)
    r:fillRect(1, 2, w, 1, uiColors.toolbarBg)

    -- Left navigation buttons: Back, Forward, Reload/Stop, Home
    local canBack = tab.nav and tab.nav:canBack()
    local canFwd = tab.nav and tab.nav:canForward()

    r:drawText(2, 2, icons.back, canBack and uiColors.textPrimary or uiColors.border, uiColors.toolbarBg)
    hits[#hits + 1] = { x = 1, y = 2, w = 3, h = 1, action = "back" }

    r:drawText(5, 2, icons.forward, canFwd and uiColors.textPrimary or uiColors.border, uiColors.toolbarBg)
    hits[#hits + 1] = { x = 4, y = 2, w = 3, h = 1, action = "forward" }

    local relIcon = tab.loading and icons.stop or icons.reload
    local relCol = tab.loading and uiColors.dangerText or uiColors.textPrimary
    r:drawText(8, 2, relIcon, relCol, uiColors.toolbarBg)
    hits[#hits + 1] = { x = 7, y = 2, w = 3, h = 1, action = tab.loading and "stop" or "reload" }

    r:drawText(11, 2, icons.home, uiColors.textPrimary, uiColors.toolbarBg)
    hits[#hits + 1] = { x = 10, y = 2, w = 3, h = 1, action = "home" }

    -- Right buttons: Bookmark star & Menu ':'
    local menuX = w - 2
    local starX = w - 5
    local isBm = browser.bookmarks:has(tab.url)
    r:drawText(starX, 2, icons.starOn, isBm and uiColors.star or uiColors.textMuted, uiColors.toolbarBg)
    hits[#hits + 1] = { x = starX - 1, y = 2, w = 3, h = 1, action = "toggle_bookmark" }

    local menuBg = browser.menuOpen and uiColors.omniboxBg or uiColors.toolbarBg
    r:drawText(menuX - 1, 2, " " .. icons.menu .. " ", browser.menuOpen and uiColors.accent or uiColors.textPrimary, menuBg)
    hits[#hits + 1] = { x = menuX - 1, y = 2, w = 3, h = 1, action = "toggle_menu" }

    -- Omnibox pill
    local omniX = 14
    local omniEnd = starX - 2
    local omniW = math.max(10, omniEnd - omniX + 1)
    local isEditing = (browser.inputMode == "omnibox")
    local omniBg = isEditing and uiColors.omniboxFocus or uiColors.omniboxBg

    if r.subpixels then
        r:setCell(omniX - 1, 2, "\149", uiColors.toolbarBg, omniBg)
        r:setCell(omniX + omniW, 2, "\149", omniBg, uiColors.toolbarBg)
    end
    r:fillRect(omniX, 2, omniW, 1, omniBg)

    -- Security indicator inside omnibox
    local sec = Url.security(tab.url)
    local secIcon = icons.internal
    local secCol = uiColors.accent
    if sec == "secure" then
        secIcon = icons.lock
        secCol = uiColors.secure
    elseif sec == "insecure" then
        secIcon = icons.insecure
        secCol = uiColors.insecure
    end
    r:drawText(omniX + 1, 2, secIcon, secCol, omniBg)

    -- URL text (or live edit buffer)
    local textX = omniX + 3
    local maxTextW = math.max(1, omniW - 4)
    local displayText
    local textCol = uiColors.textPrimary
    if isEditing then
        local buf = browser.inputBuffer or ""
        if #buf > maxTextW - 1 then
            buf = buf:sub(#buf - maxTextW + 2)
        end
        displayText = buf .. "_"
        textCol = uiColors.accent
    else
        displayText = Url.shortDisplay(tab.url, maxTextW)
        if tab.url == "pixel://newtab" then
            displayText = "Search or type a URL"
            textCol = uiColors.textMuted
        end
    end
    r:drawText(textX, 2, displayText, textCol, omniBg)
    hits[#hits + 1] = { x = omniX, y = 2, w = omniW, h = 1, action = "focus_omnibox" }

    -- Row 3: subtle hairline divider + animated loading bar
    local divBg = uiColors.toolbarBg
    r:fillRect(1, 3, w, 1, divBg)
    if tab.loading then
        local p = math.max(0.08, math.min(1, tab.progress or 0.35))
        local barW = math.max(2, math.floor(w * p))
        local offset = browser.animTick % w
        r:drawText(1, 3, string.rep("\140", w), uiColors.border, uiColors.canvasBg)
        r:drawText(1, 3, string.rep("\140", barW), uiColors.accent, uiColors.canvasBg)
        if browser.config.enableAnimations and offset + 4 <= w then
            r:drawText(offset + 1, 3, string.rep("\140", 4), uiColors.textPrimary, uiColors.canvasBg)
        end
    else
        r:drawText(1, 3, string.rep("\140", w), uiColors.border, uiColors.canvasBg)
    end

    return hits
end

return toolbarUI
