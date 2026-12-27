-- core/bookmarks.lua
-- Persistent bookmarks manager with sensible defaults.

local bookmarks = {}
bookmarks.__index = bookmarks

local DEFAULT_BOOKMARKS = {
    { title = "Pixel Demo", url = "pixel://demo" },
    { title = "Example.com", url = "https://example.com" },
    { title = "Wikipedia", url = "https://en.m.wikipedia.org/wiki/ComputerCraft" },
    { title = "CC:Tweaked", url = "https://tweaked.cc" },
    { title = "Settings", url = "pixel://settings" },
}

function bookmarks.new(filePath)
    local self = setmetatable({
        filePath = filePath or "pixel_chromium/data/bookmarks.tbl",
        items = {},
    }, bookmarks)
    self:load()
    if #self.items == 0 then
        for _, b in ipairs(DEFAULT_BOOKMARKS) do
            self.items[#self.items + 1] = { title = b.title, url = b.url }
        end
    end
    return self
end

function bookmarks:load()
    if not fs.exists(self.filePath) then return end
    local h = fs.open(self.filePath, "r")
    if not h then return end
    local raw = h.readAll()
    h.close()
    local ok, data = pcall(textutils.unserialize, raw)
    if ok and type(data) == "table" then
        self.items = data
    end
end

function bookmarks:save()
    local dir = fs.getDir(self.filePath)
    if dir ~= "" and not fs.exists(dir) then fs.makeDir(dir) end
    local h = fs.open(self.filePath, "w")
    if h then
        h.write(textutils.serialize(self.items))
        h.close()
    end
end

function bookmarks:has(url)
    for _, b in ipairs(self.items) do
        if b.url == url then return true end
    end
    return false
end

function bookmarks:add(url, title)
    if not url or url == "" or self:has(url) then return false end
    self.items[#self.items + 1] = { title = (title and title ~= "" and title) or url, url = url }
    self:save()
    return true
end

function bookmarks:remove(url)
    for i, b in ipairs(self.items) do
        if b.url == url then
            table.remove(self.items, i)
            self:save()
            return true
        end
    end
    return false
end

function bookmarks:toggle(url, title)
    if self:has(url) then
        self:remove(url)
        return false
    else
        self:add(url, title)
        return true
    end
end

function bookmarks:list()
    return self.items
end

return bookmarks
