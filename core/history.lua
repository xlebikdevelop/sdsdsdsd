-- core/history.lua
-- Persistent browsing history manager.

local history = {}
history.__index = history

function history.new(filePath, maxEntries)
    local self = setmetatable({
        filePath = filePath or "pixel_chromium/data/history.tbl",
        maxEntries = maxEntries or 100,
        entries = {},
    }, history)
    self:load()
    return self
end

function history:load()
    if not fs.exists(self.filePath) then return end
    local h = fs.open(self.filePath, "r")
    if not h then return end
    local raw = h.readAll()
    h.close()
    local ok, data = pcall(textutils.unserialize, raw)
    if ok and type(data) == "table" then
        self.entries = data
    end
end

function history:save()
    local dir = fs.getDir(self.filePath)
    if dir ~= "" and not fs.exists(dir) then fs.makeDir(dir) end
    local h = fs.open(self.filePath, "w")
    if h then
        h.write(textutils.serialize(self.entries))
        h.close()
    end
end

function history:add(url, title)
    if not url or url == "" or url == "pixel://history" or url == "pixel://newtab" then return end
    -- Remove duplicate if same URL was just visited
    if self.entries[1] and self.entries[1].url == url then
        if title and title ~= "" then self.entries[1].title = title end
        self:save()
        return
    end
    local stamp = textutils.formatTime and textutils.formatTime(os.time(), true) or ""
    table.insert(self.entries, 1, {
        url = url,
        title = title or url,
        time = stamp,
    })
    while #self.entries > self.maxEntries do
        table.remove(self.entries)
    end
    self:save()
end

function history:clear()
    self.entries = {}
    self:save()
end

function history:list()
    return self.entries
end

return history
