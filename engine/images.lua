-- engine/images.lua
-- Image loader, decoder (NFP + PCIMG + optional Node.js PNG/JPEG bridge), and cache.

local images = {}
images.__index = images

local HEX_TO_COLOR = {}
local HEX_CHARS = "0123456789abcdef"
for i = 0, 15 do
    HEX_TO_COLOR[HEX_CHARS:sub(i + 1, i + 1)] = 2 ^ i
end

function images.new(httpClient, config)
    return setmetatable({
        http = httpClient,
        config = config,
        loaded = {},   -- url -> decoded image object
        pending = {},  -- url -> true
        failed = {},   -- url -> error string
    }, images)
end

-- Parse CC:Tweaked NFP paint format into { w, h, pixels }
function images.decodeNFP(raw)
    if type(raw) ~= "string" or raw == "" then return nil end
    local pixels = {}
    local maxW = 0
    for line in (raw .. "\n"):gmatch("([^\r\n]*)\r?\n") do
        if line ~= "" then
            local row = {}
            for i = 1, #line do
                local ch = line:sub(i, i):lower()
                row[i] = HEX_TO_COLOR[ch] or colors.black
            end
            if #row > maxW then maxW = #row end
            pixels[#pixels + 1] = row
        end
    end
    if #pixels == 0 or maxW == 0 then return nil end
    return { w = maxW, h = #pixels, pixels = pixels, format = "nfp" }
end

-- Parse PCIMG format:
--   Header: PCIMG1 <w> <h>\n followed by <h> rows of hex palette indices
--   or      PCIMG2 <w> <h>\n followed by <h>*3 lines (text, fgHex, bgHex) for teletext blit
function images.decodePCIMG(raw)
    if type(raw) ~= "string" then return nil end
    local ver, w, h, rest = raw:match("^PCIMG([12])%s+(%d+)%s+(%d+)%s*\r?\n(.*)$")
    if not ver then return nil end
    w, h = tonumber(w) or 0, tonumber(h) or 0
    if w <= 0 or h <= 0 or w > 160 or h > 100 then return nil end

    if ver == "1" then
        local pixels = {}
        local rowIdx = 0
        for line in (rest .. "\n"):gmatch("([^\r\n]*)\r?\n") do
            if rowIdx >= h then break end
            if line ~= "" then
                rowIdx = rowIdx + 1
                local row = {}
                for i = 1, math.min(w, #line) do
                    row[i] = HEX_TO_COLOR[line:sub(i, i):lower()] or colors.black
                end
                pixels[rowIdx] = row
            end
        end
        return { w = w, h = #pixels, pixels = pixels, format = "pcimg1" }
    else
        local lines = {}
        for line in (rest .. "\n"):gmatch("([^\r\n]*)\r?\n") do
            lines[#lines + 1] = line
        end
        local cells = {}
        for r = 1, h do
            local base = (r - 1) * 3
            local t = lines[base + 1]
            local f = lines[base + 2]
            local b = lines[base + 3]
            if not t or not f or not b then break end
            cells[r] = { t = t, f = f, b = b }
        end
        return { w = w, h = #cells, cells = cells, format = "pcimg2" }
    end
end

-- Create a built-in procedural Chromium logo image (for New Tab page!)
function images.createChromiumLogo(w, h)
    w, h = w or 12, h or 6
    local pixels = {}
    local cx, cy = (w + 1) / 2, (h * 2 + 1) / 2
    local rx, ry = w / 2, h
    for py = 1, h * 2 do
        local row = {}
        for px = 1, w do
            local dx = (px - cx) / rx
            local dy = (py - cy) / ry
            local d = dx * dx + dy * dy
            if d > 1.0 then
                row[px] = colors.black
            elseif d < 0.14 then
                row[px] = colors.lightBlue
            elseif d < 0.24 then
                row[px] = colors.white
            else
                local angle = math.atan2(dy, dx)
                if angle < -0.52 then
                    row[px] = colors.blue
                elseif angle < 1.57 then
                    row[px] = colors.lightBlue
                else
                    row[px] = colors.lime
                end
            end
        end
        pixels[py] = row
    end
    return { w = w, h = h * 2, pixels = pixels, format = "procedural" }
end

function images:get(src)
    if not src or src == "" then return nil end
    if src == "pixel://logo" then
        if not self.loaded[src] then
            self.loaded[src] = images.createChromiumLogo(14, 6)
        end
        return self.loaded[src]
    end
    return self.loaded[src]
end

-- Request an image asynchronously if not yet cached/pending
function images:request(src, onReady)
    if not src or src == "" or src:sub(1, 8) == "pixel://" then return end
    if self.loaded[src] or self.pending[src] or self.failed[src] then return end

    local fetchUrl = src
    local lower = src:lower()
    local isRaster = lower:match("%.png") or lower:match("%.jpe?g") or lower:match("%.webp") or lower:match("%.gif")

    -- Route PNG/JPEG/WebP through optional companion bridge converter
    if isRaster then
        local b = self.config and self.config.bridge
        if b and b.enabled and b.imageProxy and b.url then
            local enc = require("network.url").encode(src)
            fetchUrl = b.url:gsub("/+$", "") .. "/img?url=" .. enc .. "&w=24&h=10"
        else
            -- Direct PNG/JPEG decoding is unsupported in pure CC:Tweaked Lua
            self.failed[src] = "Requires bridge for PNG/JPEG"
            return
        end
    end

    self.pending[src] = true
    self.http:get(fetchUrl, { useCache = true, cacheTTL = 600, persistCache = false }, function(body)
        self.pending[src] = nil
        local img = images.decodePCIMG(body) or images.decodeNFP(body)
        if img then
            self.loaded[src] = img
            if onReady then onReady(src, img) end
        else
            self.failed[src] = "Unsupported image format"
        end
    end, function(err)
        self.pending[src] = nil
        self.failed[src] = tostring(err)
    end)
end

function images:clear()
    self.loaded = {}
    self.pending = {}
    self.failed = {}
end

return images
