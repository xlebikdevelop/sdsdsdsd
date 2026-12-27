-- network/cache.lua
-- Two-tier (in-memory LRU + optional disk) cache for HTTP responses & decoded images.

local cache = {}
cache.__index = cache

-- Lightweight deterministic hash for safe disk filenames (DJB2)
local function hashKey(str)
    local h = 5381
    for i = 1, #str do
        h = (h * 33 + str:byte(i)) % 0x100000000
    end
    return string.format("%08x", h)
end

function cache.new(opts)
    opts = opts or {}
    local self = setmetatable({
        enabled = opts.enabled ~= false,
        dir = opts.dir or "pixel_chromium/cache",
        maxMemoryEntries = opts.maxMemoryEntries or 24,
        maxDiskEntries = opts.maxDiskEntries or 64,
        defaultTTL = opts.defaultTTL or 300,
        mem = {},
        order = {}, -- LRU list: front = oldest, back = newest
    }, cache)

    if self.enabled and self.dir ~= "" and not fs.exists(self.dir) then
        pcall(fs.makeDir, self.dir)
    end
    return self
end

local function touchOrder(self, key)
    for i = 1, #self.order do
        if self.order[i] == key then
            table.remove(self.order, i)
            break
        end
    end
    self.order[#self.order + 1] = key
end

local function nowSeconds()
    if os.epoch then
        return os.epoch("utc") / 1000
    end
    return os.clock()
end

function cache:get(key)
    if not self.enabled or not key then return nil end
    local t = nowSeconds()

    -- 1. Check memory
    local entry = self.mem[key]
    if entry then
        if entry.expires and entry.expires > 0 and t > entry.expires then
            self.mem[key] = nil
        else
            touchOrder(self, key)
            return entry.value
        end
    end

    -- 2. Check disk (string/table payloads only)
    local path = self.dir .. "/" .. hashKey(key) .. ".cch"
    if fs.exists(path) then
        local h = fs.open(path, "r")
        if h then
            local raw = h.readAll()
            h.close()
            local ok, record = pcall(textutils.unserialize, raw)
            if ok and type(record) == "table" and record.key == key then
                if not record.expires or record.expires == 0 or t <= record.expires then
                    self:_putMemory(key, record.value, record.expires)
                    return record.value
                else
                    pcall(fs.delete, path)
                end
            end
        end
    end

    return nil
end

function cache:_putMemory(key, value, expires)
    self.mem[key] = { value = value, expires = expires }
    touchOrder(self, key)
    while #self.order > self.maxMemoryEntries do
        local oldest = table.remove(self.order, 1)
        if oldest then self.mem[oldest] = nil end
    end
end

function cache:set(key, value, ttl, persistDisk)
    if not self.enabled or not key then return end
    ttl = ttl or self.defaultTTL
    local expires = ttl > 0 and (nowSeconds() + ttl) or 0
    self:_putMemory(key, value, expires)

    if persistDisk then
        local path = self.dir .. "/" .. hashKey(key) .. ".cch"
        local record = { key = key, expires = expires, value = value }
        local ok, encoded = pcall(textutils.serialize, record)
        if ok and encoded and #encoded < 131072 then
            if not fs.exists(self.dir) then pcall(fs.makeDir, self.dir) end
            local h = fs.open(path, "w")
            if h then
                h.write(encoded)
                h.close()
            end
            self:_trimDisk()
        end
    end
end

function cache:_trimDisk()
    if not fs.exists(self.dir) then return end
    local files = fs.list(self.dir)
    if #files <= self.maxDiskEntries then return end
    local removeCount = #files - self.maxDiskEntries
    for i = 1, removeCount do
        pcall(fs.delete, self.dir .. "/" .. files[i])
    end
end

function cache:clear()
    self.mem = {}
    self.order = {}
    if fs.exists(self.dir) then
        for _, f in ipairs(fs.list(self.dir)) do
            pcall(fs.delete, self.dir .. "/" .. f)
        end
    end
end

function cache:stats()
    local diskCount = 0
    if fs.exists(self.dir) then
        diskCount = #fs.list(self.dir)
    end
    return {
        memory = #self.order,
        disk = diskCount,
    }
end

return cache
