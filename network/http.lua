-- network/http.lua
-- Non-blocking async HTTP client wrapper around CC:Tweaked's http API.
-- Supports GET/POST, headers, redirects, timeouts, concurrency limit, and caching.

local Cache = require("network.cache")

local httpClient = {}
httpClient.__index = httpClient

function httpClient.new(config)
    config = config or {}
    local self = setmetatable({
        config = config,
        timeout = config.httpTimeout or 12,
        maxConcurrent = config.maxConcurrentRequests or 3,
        maxBytes = config.maxResponseBytes or (256 * 1024),
        userAgent = config.userAgent or "PixelChromium/1.0 (CC:Tweaked)",
        cache = Cache.new(config.cache),
        queue = {},     -- pending request objects
        active = {},    -- url -> request object
        timers = {},    -- timerId -> url
    }, httpClient)
    return self
end

function httpClient:isAvailable()
    return http ~= nil and type(http.request) == "function"
end

-- Extract lowercased header lookup helper
local function normalizeHeaders(hdrs)
    local out = {}
    if type(hdrs) == "table" then
        for k, v in pairs(hdrs) do
            out[tostring(k):lower()] = tostring(v)
        end
    end
    return out
end

-- Enqueue an async HTTP request.
-- opts: { url, method, headers, body, binary, useCache, cacheTTL, persistCache, onSuccess, onError }
function httpClient:request(opts)
    if not opts or not opts.url then return false, "Missing URL" end
    local reqUrl = opts.url
    local method = (opts.method or "GET"):upper()

    if not self:isAvailable() then
        if opts.onError then
            opts.onError("HTTP API is disabled in CC:Tweaked config", 0, reqUrl)
        end
        return false, "HTTP disabled"
    end

    -- Check cache for GET requests
    if method == "GET" and opts.useCache ~= false then
        local cached = self.cache:get(reqUrl)
        if cached then
            if opts.onSuccess then
                opts.onSuccess(cached.body, cached.headers, cached.code, reqUrl, true)
            end
            return true, "cache"
        end
    end

    -- Deduplicate if same URL is already active with same method
    if method == "GET" and self.active[reqUrl] then
        local existing = self.active[reqUrl]
        existing.callbacks[#existing.callbacks + 1] = {
            onSuccess = opts.onSuccess,
            onError = opts.onError,
            useCache = opts.useCache ~= false,
            cacheTTL = opts.cacheTTL,
            persistCache = opts.persistCache,
        }
        return true, "merged"
    end

    local req = {
        url = reqUrl,
        method = method,
        headers = opts.headers or {},
        body = opts.body,
        binary = opts.binary == true,
        redirect = opts.redirect ~= false,
        callbacks = {
            {
                onSuccess = opts.onSuccess,
                onError = opts.onError,
                useCache = opts.useCache ~= false,
                cacheTTL = opts.cacheTTL,
                persistCache = opts.persistCache,
            }
        },
        startedAt = nil,
    }

    -- Always add User-Agent unless specified
    if not req.headers["User-Agent"] and not req.headers["user-agent"] then
        req.headers["User-Agent"] = self.userAgent
    end
    if not req.headers["Accept"] and not req.headers["accept"] then
        req.headers["Accept"] = "text/html,application/xhtml+xml,text/css,text/plain,*/*;q=0.8"
    end

    self.queue[#self.queue + 1] = req
    self:_pump()
    return true, "queued"
end

function httpClient:get(urlStr, opts, onSuccess, onError)
    opts = opts or {}
    opts.url = urlStr
    opts.method = "GET"
    opts.onSuccess = onSuccess or opts.onSuccess
    opts.onError = onError or opts.onError
    return self:request(opts)
end

function httpClient:post(urlStr, body, opts, onSuccess, onError)
    opts = opts or {}
    opts.url = urlStr
    opts.method = "POST"
    opts.body = body or ""
    opts.useCache = false
    opts.onSuccess = onSuccess or opts.onSuccess
    opts.onError = onError or opts.onError
    if not opts.headers then opts.headers = {} end
    if not opts.headers["Content-Type"] and not opts.headers["content-type"] then
        opts.headers["Content-Type"] = "application/x-www-form-urlencoded"
    end
    return self:request(opts)
end

function httpClient:activeCount()
    local n = 0
    for _ in pairs(self.active) do n = n + 1 end
    return n + #self.queue
end

function httpClient:cancelAll()
    self.queue = {}
    self.active = {}
    self.timers = {}
end

function httpClient:_activeRunningCount()
    local n = 0
    for _ in pairs(self.active) do n = n + 1 end
    return n
end

function httpClient:_pump()
    while self:_activeRunningCount() < self.maxConcurrent and #self.queue > 0 do
        local req = table.remove(self.queue, 1)
        if not self.active[req.url] then
            self.active[req.url] = req
            req.startedAt = os.clock()
            local timerId = os.startTimer(self.timeout)
            req.timerId = timerId
            self.timers[timerId] = req.url

            local ok, err = pcall(http.request, {
                url = req.url,
                body = req.body,
                headers = req.headers,
                binary = req.binary,
                method = req.method,
                redirect = req.redirect,
            })

            if not ok then
                self:_finishError(req.url, tostring(err or "Request failed"), 0)
            end
        else
            -- Put back to end so it runs after current identical URL completes
            self.queue[#self.queue + 1] = req
            break
        end
    end
end

function httpClient:_finishError(reqUrl, errMsg, code)
    local req = self.active[reqUrl]
    if not req then return end
    self.active[reqUrl] = nil
    if req.timerId then self.timers[req.timerId] = nil end

    for _, cb in ipairs(req.callbacks) do
        if cb.onError then
            pcall(cb.onError, errMsg, code or 0, reqUrl)
        end
    end
    self:_pump()
end

-- Dispatch CC:Tweaked events ("http_success", "http_failure", "timer")
-- Returns true if the event was handled by the HTTP client.
function httpClient:handleEvent(event, p1, p2, p3)
    if event == "http_success" then
        local reqUrl, handle = p1, p2
        local req = self.active[reqUrl]
        if not req then
            if handle and handle.close then pcall(handle.close) end
            return false
        end
        self.active[reqUrl] = nil
        if req.timerId then self.timers[req.timerId] = nil end

        local code = handle.getResponseCode and handle.getResponseCode() or 200
        local headers = normalizeHeaders(handle.getResponseHeaders and handle.getResponseHeaders() or {})
        local body = ""
        if handle.readAll then
            body = handle.readAll() or ""
        end
        if handle.close then pcall(handle.close) end

        if #body > self.maxBytes then
            body = body:sub(1, self.maxBytes)
        end

        -- Cache GET responses
        local firstCb = req.callbacks[1]
        if req.method == "GET" and firstCb and firstCb.useCache and code >= 200 and code < 400 then
            self.cache:set(reqUrl, {
                body = body,
                headers = headers,
                code = code,
            }, firstCb.cacheTTL, firstCb.persistCache)
        end

        for _, cb in ipairs(req.callbacks) do
            if cb.onSuccess then
                pcall(cb.onSuccess, body, headers, code, reqUrl, false)
            end
        end
        self:_pump()
        return true

    elseif event == "http_failure" then
        local reqUrl, errMsg, handle = p1, p2, p3
        if not self.active[reqUrl] then
            if handle and handle.close then pcall(handle.close) end
            return false
        end
        local code = 0
        local body = nil
        if handle then
            if handle.getResponseCode then code = handle.getResponseCode() or 0 end
            if handle.readAll then body = handle.readAll() end
            if handle.close then pcall(handle.close) end
        end
        local msg = tostring(errMsg or "Connection failed")
        if code > 0 then
            msg = string.format("HTTP %d: %s", code, msg)
        end
        self:_finishError(reqUrl, msg, code)
        return true

    elseif event == "timer" then
        local timerId = p1
        local reqUrl = self.timers[timerId]
        if reqUrl then
            self.timers[timerId] = nil
            self:_finishError(reqUrl, "Request timed out (" .. self.timeout .. "s)", 408)
            return true
        end
    end

    return false
end

return httpClient
