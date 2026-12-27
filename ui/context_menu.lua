-- ui/context_menu.lua
-- Chromium dropdown menu (three-dots menu).

local contextMenu = {}

contextMenu.ITEMS = {
    { label = "New tab",          action = "new_tab" },
    { label = "Engine demo",      action = "open_demo" },
    { label = "Bookmarks",        action = "open_bookmarks" },
    { label = "History",          action = "open_history" },
    { label = "Settings",         action = "open_settings" },
    { label = "----------------", action = nil },
    { label = "Toggle subpixels", action = "toggle_subpixels" },
    { label = "Clear cache",      action = "clear_cache" },
    { label = "Quit browser",     action = "quit" },
}

function contextMenu.render(r, uiColors)
    local items = contextMenu.ITEMS
    local menuW = 20
    local menuH = #items + 2
    local mx = math.max(1, r.w - menuW)
    local my = 3
    local hits = {}

    r:drawBox(mx, my, menuW, menuH, uiColors.menuBg, true, uiColors.border, uiColors.canvasBg)

    for i, item in ipairs(items) do
        local ry = my + i
        if item.action then
            local fg = item.action == "quit" and uiColors.dangerText or uiColors.textPrimary
            r:drawText(mx + 2, ry, item.label, fg, uiColors.menuBg)
            hits[#hits + 1] = {
                x = mx, y = ry, w = menuW, h = 1,
                action = item.action,
            }
        else
            r:drawText(mx + 1, ry, string.rep("\140", menuW - 2), uiColors.border, uiColors.menuBg)
        end
    end

    return hits, { x = mx, y = my, w = menuW, h = menuH }
end

return contextMenu
