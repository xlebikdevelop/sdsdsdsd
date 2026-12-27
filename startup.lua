-- Pixel Chromium Entry Point
-- Run directly on CC:Tweaked computer with an attached 4x2 Advanced Monitor.

local baseDir = fs.getDir(shell.getRunningProgram())
if baseDir ~= "" then
    package.path = "/" .. baseDir .. "/?.lua;/" .. baseDir .. "/?/init.lua;" .. package.path
else
    package.path = "/?.lua;/?/init.lua;" .. package.path
end

local config = require("config")
config.loadOverrides()

-- Utility: find Advanced Monitor
local function acquireDisplay()
    if config.monitorSide and peripheral.isPresent(config.monitorSide) then
        local m = peripheral.wrap(config.monitorSide)
        if m and m.setTextScale then
            return m, config.monitorSide, true
        end
    end

    local names = peripheral.getNames()
    local bestMon, bestSide, bestArea = nil, nil, -1
    for _, name in ipairs(names) do
        if peripheral.getType(name) == "monitor" then
            local m = peripheral.wrap(name)
            if m and m.isColor and m.isColor() then
                m.setTextScale(config.textScale)
                local w, h = m.getSize()
                local area = w * h
                if area > bestArea then
                    bestArea = area
                    bestMon = m
                    bestSide = name
                end
            end
        end
    end

    if bestMon then
        return bestMon, bestSide, true
    end

    if config.useComputerFallback then
        return term.current(), nil, false
    end

    error("No color Advanced Monitor attached. Attach a 4x2 Advanced Monitor and restart.", 0)
end

local display, monitorSide, isMonitor = acquireDisplay()
if isMonitor then
    display.setTextScale(config.textScale)
end

-- Apply Chromium Dark Theme 16-color palette
if display.setPaletteColor then
    for col, rgb in pairs(config.themePalette) do
        display.setPaletteColor(col, rgb)
    end
end

-- Clear terminal status on the computer itself
if isMonitor then
    term.clear()
    term.setCursorPos(1, 1)
    term.setTextColor(colors.lightBlue)
    print("Pixel Chromium v" .. config.version)
    term.setTextColor(colors.lightGray)
    local mw, mh = display.getSize()
    print(string.format("Display: %s (%dx%d cells, ~%dx%d sub-px)", monitorSide, mw, mh, mw * 2, mh * 3))
    print("HTTP API: " .. (http and "enabled" or "DISABLED"))
    print("Touch monitor to browse. Type here when editing URL or forms.")
    print("Press Ctrl+T to terminate or use Menu -> Quit.")
end

local Browser = require("core.browser")
local browser = Browser.new(display, monitorSide, isMonitor, config)

-- Start at home page or CLI argument URL
local args = { ... }
local startUrl = args[1] or config.homeUrl
browser:start(startUrl)

-- Restore default palette on exit
if display.setPaletteColor then
    for col, _ in pairs(config.themePalette) do
        local r, g, b = term.nativePaletteColor(col)
        display.setPaletteColor(col, r, g, b)
    end
end
display.setBackgroundColor(colors.black)
display.setTextColor(colors.white)
display.clear()
display.setCursorPos(1, 1)
if isMonitor then
    display.write("Pixel Chromium closed.")
end
