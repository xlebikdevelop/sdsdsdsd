-- core/tabs.lua
-- Multi-tab state manager for Pixel Chromium.

local Navigation = require("core.navigation")

local tabs = {}
tabs.__index = tabs

function tabs.new(maxTabs)
    return setmetatable({
        maxTabs = maxTabs or 8,
        list = {},
        activeIndex = 0,
        nextId = 1,
    }, tabs)
end

function tabs:create(url)
    if #self.list >= self.maxTabs then
        return self:active(), false
    end
    local tab = {
        id = self.nextId,
        url = url or "pixel://newtab",
        title = "New Tab",
        loading = false,
        progress = 0,
        error = nil,
        statusCode = nil,
        scrollY = 0,
        nav = Navigation.new(),
        doc = nil,
        styles = {},
        scripts = {},
        js = nil,
        layout = nil,
        layoutWidth = 0,
        dirtyLayout = true,
        rawHtml = nil,
    }
    self.nextId = self.nextId + 1
    self.list[#self.list + 1] = tab
    self.activeIndex = #self.list
    return tab, true
end

function tabs:active()
    return self.list[self.activeIndex]
end

function tabs:switchTo(index)
    if index >= 1 and index <= #self.list then
        self.activeIndex = index
        return self.list[index]
    end
    return nil
end

function tabs:close(index)
    if #self.list <= 1 then
        -- Always keep at least one tab; reset it to newtab
        local t = self.list[1]
        if t then
            t.url = "pixel://newtab"
            t.title = "New Tab"
            t.scrollY = 0
            t.loading = false
            t.error = nil
            t.dirtyLayout = true
            return t, true
        end
    end
    if index >= 1 and index <= #self.list then
        table.remove(self.list, index)
        if self.activeIndex > #self.list then
            self.activeIndex = #self.list
        elseif self.activeIndex > index then
            self.activeIndex = self.activeIndex - 1
        end
        return self.list[self.activeIndex], false
    end
    return self:active(), false
end

function tabs:count()
    return #self.list
end

return tabs
