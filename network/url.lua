-- network/url.lua
-- URL parsing, normalization, relative resolution, and encoding helpers.

local url = {}

function url.trim(s)
    return (s or ""):match("^%s*(.-)%s*$")
end

function url.encode(str)
    str = tostring(str or "")
    str = str:gsub("\n", "\r\n")
    str = str:gsub("([^%w%-_%.~])", function(c)
        return string.format("%%%02X", string.byte(c))
    end)
    return str
end

function url.decode(str)
    str = tostring(str or "")
    str = str:gsub("+", " ")
    str = str:gsub("%%(%x%x)", function(hex)
        return string.char(tonumber(hex, 16))
    end)
    return str
end

-- Parse a URL string into structured components
function url.parse(raw)
    if type(raw) ~= "string" then return nil end
    raw = url.trim(raw)
    if raw == "" then return nil end

    local parsed = {
        raw = raw,
        scheme = nil,
        host = nil,
        port = nil,
        path = "/",
        query = nil,
        fragment = nil,
    }

    local rest = raw

    -- Fragment
    local hashPos = rest:find("#", 1, true)
    if hashPos then
        parsed.fragment = rest:sub(hashPos + 1)
        rest = rest:sub(1, hashPos - 1)
    end

    -- Query
    local qPos = rest:find("?", 1, true)
    if qPos then
        parsed.query = rest:sub(qPos + 1)
        rest = rest:sub(1, qPos - 1)
    end

    -- Scheme
    local scheme, afterScheme = rest:match("^([%a][%w%+%-%.]*):(.*)$")
    if scheme then
        parsed.scheme = scheme:lower()
        rest = afterScheme
    end

    -- Authority (//host:port)
    if rest:sub(1, 2) == "//" then
        rest = rest:sub(3)
        local slashPos = rest:find("/", 1, true)
        local authority
        if slashPos then
            authority = rest:sub(1, slashPos - 1)
            parsed.path = rest:sub(slashPos)
        else
            authority = rest
            parsed.path = "/"
        end

        -- Strip userinfo if present
        local atPos = authority:find("@", 1, true)
        if atPos then
            authority = authority:sub(atPos + 1)
        end

        local host, port = authority:match("^([^:]+):(%d+)$")
        if host then
            parsed.host = host:lower()
            parsed.port = tonumber(port)
        else
            parsed.host = authority:lower()
        end
    else
        parsed.path = rest ~= "" and rest or "/"
    end

    if parsed.path == "" then parsed.path = "/" end
    return parsed
end

-- Serialize a parsed URL back into a string
function url.build(p)
    if not p then return "" end
    local out = ""
    if p.scheme then
        out = out .. p.scheme .. "://"
    end
    if p.host then
        out = out .. p.host
        if p.port then
            out = out .. ":" .. tostring(p.port)
        end
    end
    out = out .. (p.path or "/")
    if p.query and p.query ~= "" then
        out = out .. "?" .. p.query
    end
    if p.fragment and p.fragment ~= "" then
        out = out .. "#" .. p.fragment
    end
    return out
end

-- Normalize dot-segments in a path (/a/b/../c -> /a/c)
local function normalizePath(path)
    if not path or path == "" then return "/" end
    local isAbs = path:sub(1, 1) == "/"
    local trailingSlash = path:sub(-1) == "/"
    local parts = {}
    for seg in path:gmatch("[^/]+") do
        if seg == ".." then
            if #parts > 0 then table.remove(parts) end
        elseif seg ~= "." then
            parts[#parts + 1] = seg
        end
    end
    local res = (isAbs and "/" or "") .. table.concat(parts, "/")
    if trailingSlash and res:sub(-1) ~= "/" then
        res = res .. "/"
    end
    if res == "" then res = "/" end
    return res
end

-- Resolve a relative or protocol-relative URL against a base URL
function url.resolve(base, target)
    target = url.trim(target or "")
    if target == "" then return base or "" end

    -- Internal / data / javascript / mailto schemes
    local lower = target:lower()
    if lower:match("^javascript:") or lower:match("^mailto:") or lower:match("^data:") then
        return target
    end
    if lower:match("^pixel://") or lower:match("^https?://") then
        return target
    end

    local b = url.parse(base or "")
    if not b or not b.scheme then
        return target
    end

    -- Fragment-only
    if target:sub(1, 1) == "#" then
        local c = {
            scheme = b.scheme, host = b.host, port = b.port,
            path = b.path, query = b.query, fragment = target:sub(2),
        }
        return url.build(c)
    end

    -- Protocol-relative (//cdn.example.com/...)
    if target:sub(1, 2) == "//" then
        return b.scheme .. ":" .. target
    end

    -- Query-only
    if target:sub(1, 1) == "?" then
        return url.build({
            scheme = b.scheme, host = b.host, port = b.port,
            path = b.path, query = target:sub(2),
        })
    end

    local t = url.parse(target)
    if not t then return target end

    local newPath
    if t.path:sub(1, 1) == "/" then
        newPath = normalizePath(t.path)
    else
        local baseDir = (b.path or "/"):match("^(.*)/") or ""
        newPath = normalizePath(baseDir .. "/" .. t.path)
    end

    return url.build({
        scheme = b.scheme,
        host = b.host,
        port = b.port,
        path = newPath,
        query = t.query,
        fragment = t.fragment,
    })
end

-- Normalize user omnibox input into a full URL or search query
function url.normalizeInput(input, searchEngine)
    input = url.trim(input or "")
    if input == "" then return "pixel://newtab" end

    local lower = input:lower()
    if lower:match("^pixel://") or lower:match("^https?://") or lower:match("^file://") then
        return input
    end

    -- Looks like a domain or localhost (no spaces, has dot or starts with localhost)
    if not input:find("%s") then
        if lower:match("^localhost[:/]") or lower == "localhost" or input:match("^%d+%.%d+%.%d+%.%d+") then
            return "http://" .. input
        end
        if input:find("%.") and input:match("^[%w%-%.]+%.[%a][%a]+") then
            return "https://" .. input
        end
    end

    -- Otherwise treat as search query
    local engine = searchEngine or "https://lite.duckduckgo.com/lite/?q="
    return engine .. url.encode(input)
end

-- Return security classification: "secure", "insecure", "internal", "local"
function url.security(raw)
    local p = url.parse(raw or "")
    if not p or not p.scheme then return "insecure" end
    if p.scheme == "https" then return "secure" end
    if p.scheme == "pixel" then return "internal" end
    if p.scheme == "file" then return "local" end
    return "insecure"
end

function url.shortDisplay(raw, maxLen)
    maxLen = maxLen or 40
    local s = tostring(raw or "")
    if s:sub(1, 8) == "https://" then
        s = s:sub(9)
    elseif s:sub(1, 7) == "http://" then
        s = s:sub(8)
    end
    if #s > maxLen then
        return s:sub(1, math.max(1, maxLen - 1)) .. "\183"
    end
    return s
end

function url.origin(raw)
    local p = url.parse(raw or "")
    if not p or not p.host then return "" end
    local port = p.port and (":" .. p.port) or ""
    return (p.scheme or "http") .. "://" .. p.host .. port
end

return url
