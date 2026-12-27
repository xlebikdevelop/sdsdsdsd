-- core/browser.lua
-- Main Pixel Chromium browser controller: tabs, async networking, HTML/CSS/JS
-- pipeline, touch/keyboard input loop, and dirty-row framebuffer rendering.

local Url        = require("network.url")
local HttpClient = require("network.http")
local Html       = require("engine.html")
local Css        = require("engine.css")
local Layout     = require("engine.layout")
local Renderer   = require("engine.renderer")
local Images     = require("engine.images")
local MiniJS     = require("engine.javascript")
local TabMgr     = require("core.tabs")
local History    = require("core.history")
local Bookmarks  = require("core.bookmarks")
local Pages      = require("core.pages")
local Interface  = require("ui.interface")

local browser = {}
browser.__index = browser

function browser.new(display, monitorSide, isMonitor, config)
    local self = setmetatable({
        display = display,
        monitorSide = monitorSide,
        isMonitor = isMonitor,
        config = config,
        running = true,
        renderer = Renderer.new(display, config.enableSubpixels),
        http = HttpClient.new(config),
        tabs = TabMgr.new(config.maxTabs),
        history = History.new(config.historyFile),
        bookmarks = Bookmarks.new(config.bookmarksFile),
        menuOpen = false,
        inputMode = nil, -- nil | "omnibox" | "form"
        inputBuffer = "",
        activeInputNode = nil,
        toast = nil,
        toastTimer = nil,
        animTimer = nil,
        animTick = 0,
        lastRender = nil,
        needsRedraw = true,
    }, browser)

    self.images = Images.new(self.http, config)
    return self
end

function browser:showToast(text, color, duration)
    self.toast = { text = tostring(text), color = color or self.config.ui.accent }
    self.toastTimer = os.startTimer(duration or 3)
    self.needsRedraw = true
end

function browser:log(msg)
    if not self.config.debug then return end
    local h = fs.open(self.config.logFile, "a")
    if h then
        h.writeLine("[" .. os.clock() .. "] " .. tostring(msg))
        h.close()
    end
end

function browser:loadHtmlIntoTab(tab, rawHtml, pageUrl, statusCode)
    tab.rawHtml = rawHtml
    tab.url = pageUrl
    tab.statusCode = statusCode
    tab.error = nil
    tab.loading = false
    tab.progress = 1
    tab.scrollY = 0

    local doc, styles, scripts = Html.parse(rawHtml)
    tab.doc = doc
    tab.styles = styles
    tab.scripts = scripts
    tab.title = doc:getTitle() or Url.shortDisplay(pageUrl, 24)

    -- Record history for non-internal pages
    if pageUrl:sub(1, 8) ~= "pixel://" then
        self.history:add(pageUrl, tab.title)
    end

    -- Fetch external <link rel="stylesheet"> asynchronously
    for _, linkEl in ipairs(doc:getElementsByTagName("link")) do
        local rel = (linkEl.attrs.rel or ""):lower()
        local href = linkEl.attrs.href
        if rel:find("stylesheet", 1, true) and href and href ~= "" then
            local cssUrl = Url.resolve(pageUrl, href)
            if cssUrl:match("^https?://") then
                self.http:get(cssUrl, { useCache = true }, function(cssBody)
                    tab.styles[#tab.styles + 1] = cssBody
                    tab.dirtyLayout = true
                    self.needsRedraw = true
                end, function() end)
            end
        end
    end

    -- Queue images referenced by <img src="...">
    for _, imgEl in ipairs(doc:getElementsByTagName("img")) do
        local src = imgEl.attrs.src
        if src and src ~= "" then
            local resolved = Url.resolve(pageUrl, src)
            imgEl.attrs.src = resolved
            self.images:request(resolved, function()
                tab.dirtyLayout = true
                self.needsRedraw = true
            end)
        end
    end

    -- Initialize mini-JS runtime & execute inline scripts
    local runtime = MiniJS.new(doc, {
        onAlert = function(msg) self:showToast("Alert: " .. msg, self.config.ui.insecure, 4) end,
        onLog = function(line) self:log("JS: " .. line) end,
        onMutate = function()
            tab.dirtyLayout = true
            self.needsRedraw = true
        end,
    })
    tab.js = runtime
    for _, sc in ipairs(scripts) do
        if sc.code and sc.code:match("%S") then
            runtime:run(sc.code)
        end
    end

    tab.dirtyLayout = true
    self.needsRedraw = true
end

function browser:relayoutTab(tab, vpW)
    if not tab or not tab.doc then return end
    Css.computeTree(tab.doc, tab.styles, self.config.themePalette)
    local res = Layout.compute(tab.doc, vpW, function(src)
        return self.images:get(src)
    end)
    tab.layout = res
    tab.layoutWidth = vpW
    tab.dirtyLayout = false
end

function browser:handleInternalAction(urlStr, tab)
    if urlStr == "pixel://newtab" then
        self:loadHtmlIntoTab(tab, Pages.newtab(self), urlStr, nil)
        return true
    elseif urlStr == "pixel://demo" then
        self:loadHtmlIntoTab(tab, Pages.demo(), urlStr, nil)
        return true
    elseif urlStr == "pixel://bookmarks" then
        self:loadHtmlIntoTab(tab, Pages.bookmarks(self), urlStr, nil)
        return true
    elseif urlStr == "pixel://history" then
        self:loadHtmlIntoTab(tab, Pages.history(self), urlStr, nil)
        return true
    elseif urlStr == "pixel://settings" then
        self:loadHtmlIntoTab(tab, Pages.settings(self), urlStr, nil)
        return true
    elseif urlStr == "pixel://clear-history" then
        self.history:clear()
        self:showToast("History cleared", self.config.ui.secure, 2)
        self:loadHtmlIntoTab(tab, Pages.history(self), "pixel://history", nil)
        return true
    elseif urlStr == "pixel://clear-cache" then
        self.http.cache:clear()
        self.images:clear()
        self:showToast("Cache cleared", self.config.ui.secure, 2)
        self:loadHtmlIntoTab(tab, Pages.settings(self), "pixel://settings", nil)
        return true
    elseif urlStr == "pixel://toggle-subpixels" then
        self.config.enableSubpixels = not self.config.enableSubpixels
        self.renderer.subpixels = self.config.enableSubpixels
        self.renderer:invalidateAll()
        self.config.saveOverrides()
        self:showToast("Sub-pixels: " .. (self.config.enableSubpixels and "ON" or "OFF"), self.config.ui.accent, 2)
        self:loadHtmlIntoTab(tab, Pages.settings(self), "pixel://settings", nil)
        return true
    elseif urlStr == "pixel://toggle-animations" then
        self.config.enableAnimations = not self.config.enableAnimations
        self.config.saveOverrides()
        self:showToast("Animations: " .. (self.config.enableAnimations and "ON" or "OFF"), self.config.ui.accent, 2)
        self:loadHtmlIntoTab(tab, Pages.settings(self), "pixel://settings", nil)
        return true
    elseif urlStr == "pixel://toggle-bridge" then
        self.config.bridge.enabled = not self.config.bridge.enabled
        self.config.saveOverrides()
        self:showToast("Bridge: " .. (self.config.bridge.enabled and "ON" or "OFF"), self.config.ui.accent, 2)
        self:loadHtmlIntoTab(tab, Pages.settings(self), "pixel://settings", nil)
        return true
    elseif urlStr:sub(1, 15) == "pixel://search?" then
        local q = urlStr:match("[?&]q=([^&]*)") or ""
        local decoded = Url.decode(q)
        local target = Url.normalizeInput(decoded, self.config.searchEngine)
        self:navigate(target, tab, true)
        return true
    elseif urlStr:sub(1, 12) == "pixel://echo" then
        local q = urlStr:match("%?(.*)$") or ""
        self:loadHtmlIntoTab(tab, Pages.echo(Url.decode(q)), urlStr, nil)
        return true
    end
    return false
end

function browser:navigate(rawUrl, tab, pushHistory)
    tab = tab or self.tabs:active()
    if not tab then return end
    local target = Url.normalizeInput(rawUrl, self.config.searchEngine)

    self.menuOpen = false
    self.inputMode = nil
    self.activeInputNode = nil

    if pushHistory ~= false then
        tab.nav:push(target)
    end

    -- Internal pixel:// page
    if target:sub(1, 8) == "pixel://" then
        if self:handleInternalAction(target, tab) then return end
        self:loadHtmlIntoTab(tab, Pages.error(target, "Unknown internal page", 404), target, 404)
        return
    end

    -- Local file:// page (great for testing HTML files directly in CC)
    if target:sub(1, 7) == "file://" then
        local path = target:sub(8)
        if fs.exists(path) then
            local h = fs.open(path, "r")
            local body = h and h.readAll() or ""
            if h then h.close() end
            self:loadHtmlIntoTab(tab, body, target, 200)
        else
            self:loadHtmlIntoTab(tab, Pages.error(target, "Local file not found", 404), target, 404)
        end
        return
    end

    -- Remote HTTP/HTTPS request
    tab.url = target
    tab.title = Url.shortDisplay(target, 18)
    tab.loading = true
    tab.progress = 0.25
    tab.error = nil
    self.needsRedraw = true

    if self.config.enableAnimations and not self.animTimer then
        self.animTimer = os.startTimer(0.15)
    end

    local ok, status = self.http:get(target, { useCache = true }, function(body, headers, code, finalUrl, fromCache)
        if tab.url ~= target and tab.url ~= finalUrl then return end
        local ct = (headers and headers["content-type"] or ""):lower()
        local isHtml = ct:find("html", 1, true) or body:sub(1, 200):lower():find("<html", 1, true) or body:sub(1, 200):lower():find("<!doctype", 1, true)
        if not isHtml and not ct:find("xml", 1, true) then
            -- Wrap plain text / JSON cleanly so it renders inside the engine
            local esc = body:gsub("&", "&amp;"):gsub("<", "&lt;"):gsub(">", "&gt;")
            body = "<html><head><title>" .. Url.shortDisplay(target, 20) .. "</title></head><body><pre>" .. esc .. "</pre></body></html>"
        end
        self:loadHtmlIntoTab(tab, body, target, code)
        if fromCache then
            self:showToast("Loaded from cache", self.config.ui.secure, 1.8)
        end
    end, function(errMsg, code)
        if tab.url ~= target then return end
        tab.loading = false
        tab.error = errMsg
        tab.statusCode = code
        self:loadHtmlIntoTab(tab, Pages.error(target, errMsg, code), target, code)
    end)

    if ok and status == "queued" then
        tab.progress = 0.45
    end
end

function browser:submitForm(controlNode, tab)
    local form = controlNode:findAncestor("form")
    local action = form and form.attrs.action or tab.url
    local method = (form and form.attrs.method or "GET"):upper()
    local pairsOut = {}

    if form then
        form:walk(function(n)
            if n.type == "element" and (n.tag == "input" or n.tag == "textarea" or n.tag == "select") then
                local name = n.attrs.name
                local itype = (n.attrs.type or "text"):lower()
                if name and name ~= "" and itype ~= "submit" and itype ~= "button" then
                    if itype == "checkbox" or itype == "radio" then
                        if n.checked then
                            pairsOut[#pairsOut + 1] = Url.encode(name) .. "=" .. Url.encode(n.value or "on")
                        end
                    else
                        pairsOut[#pairsOut + 1] = Url.encode(name) .. "=" .. Url.encode(n.value or "")
                    end
                end
            end
        end)
    end

    local query = table.concat(pairsOut, "&")
    local resolved = Url.resolve(tab.url, action)

    if resolved:sub(1, 8) == "pixel://" then
        local sep = resolved:find("?", 1, true) and "&" or "?"
        self:navigate(resolved .. (query ~= "" and (sep .. query) or ""), tab, true)
    elseif method == "POST" then
        tab.loading = true
        tab.progress = 0.4
        self.needsRedraw = true
        self.http:post(resolved, query, {}, function(body, _, code)
            self:loadHtmlIntoTab(tab, body, resolved, code)
        end, function(errMsg, code)
            self:loadHtmlIntoTab(tab, Pages.error(resolved, errMsg, code), resolved, code)
        end)
    else
        local sep = resolved:find("?", 1, true) and "&" or "?"
        self:navigate(resolved .. (query ~= "" and (sep .. query) or ""), tab, true)
    end
end

function browser:handleAction(action, hit)
    local tab = self.tabs:active()
    if action == "new_tab" then
        local t = self.tabs:create(self.config.homeUrl)
        self:navigate(self.config.homeUrl, t, true)
    elseif action == "close_tab" then
        local _, resetOnly = self.tabs:close(hit.index)
        if resetOnly then
            self:navigate(self.config.homeUrl, self.tabs:active(), true)
        end
    elseif action == "switch_tab" then
        self.tabs:switchTo(hit.index)
        self.menuOpen = false
    elseif action == "back" and tab then
        local prev = tab.nav:back()
        if prev then self:navigate(prev, tab, false) end
    elseif action == "forward" and tab then
        local nxt = tab.nav:forward()
        if nxt then self:navigate(nxt, tab, false) end
    elseif action == "reload" and tab then
        self.http.cache:clear()
        self:navigate(tab.url, tab, false)
    elseif action == "stop" and tab then
        self.http:cancelAll()
        tab.loading = false
        self:showToast("Stopped loading", self.config.ui.textMuted, 2)
    elseif action == "home" then
        self:navigate(self.config.homeUrl, tab, true)
    elseif action == "toggle_bookmark" and tab then
        local added = self.bookmarks:toggle(tab.url, tab.title)
        self:showToast(added and "Bookmark added" or "Bookmark removed", self.config.ui.star, 2)
    elseif action == "toggle_menu" then
        self.menuOpen = not self.menuOpen
    elseif action == "focus_omnibox" and tab then
        self.menuOpen = false
        self.inputMode = "omnibox"
        self.inputBuffer = (tab.url == "pixel://newtab") and "" or tab.url
        self:showToast("Type URL on computer keyboard, Enter to go", self.config.ui.accent, 3)
    elseif action == "open_demo" then
        self.menuOpen = false
        self:navigate("pixel://demo", tab, true)
    elseif action == "open_bookmarks" then
        self.menuOpen = false
        self:navigate("pixel://bookmarks", tab, true)
    elseif action == "open_history" then
        self.menuOpen = false
        self:navigate("pixel://history", tab, true)
    elseif action == "open_settings" then
        self.menuOpen = false
        self:navigate("pixel://settings", tab, true)
    elseif action == "toggle_subpixels" then
        self.menuOpen = false
        self:handleInternalAction("pixel://toggle-subpixels", tab)
    elseif action == "clear_cache" then
        self.menuOpen = false
        self:handleInternalAction("pixel://clear-cache", tab)
    elseif action == "scroll_up" and tab then
        tab.scrollY = math.max(0, tab.scrollY - self.config.scrollStep)
    elseif action == "scroll_down" and tab then
        tab.scrollY = tab.scrollY + self.config.scrollStep
    elseif action == "scroll_track" and tab and tab.layout and self.lastRender then
        local rel = (hit.clickY - hit.trackY) / math.max(1, hit.trackH - 1)
        local maxScroll = math.max(0, (tab.layout.height or 1) - self.lastRender.vpH)
        tab.scrollY = math.floor(rel * maxScroll + 0.5)
    elseif action == "quit" then
        self.running = false
    end
    self.needsRedraw = true
end

local function pointInRect(x, y, r)
    return x >= r.x and x <= r.x + r.w - 1 and y >= r.y and y <= r.y + r.h - 1
end

function browser:handlePointer(x, y)
    local lr = self.lastRender
    if not lr then return end

    -- 1. Menu overlay intercepts clicks first
    if self.menuOpen and lr.menuHits then
        for _, hit in ipairs(lr.menuHits) do
            if pointInRect(x, y, hit) then
                self:handleAction(hit.action, hit)
                return
            end
        end
        self.menuOpen = false
        self.needsRedraw = true
        return
    end

    -- 2. Chrome UI (tabs, toolbar, scrollbar)
    for _, hit in ipairs(lr.uiHits or {}) do
        if pointInRect(x, y, hit) then
            hit.clickX = x
            hit.clickY = y
            self:handleAction(hit.action, hit)
            return
        end
    end

    -- Exit edit mode if clicking outside omnibox
    if self.inputMode then
        self.inputMode = nil
        self.activeInputNode = nil
        self.needsRedraw = true
    end

    -- 3. Viewport content hit-testing
    local tab = self.tabs:active()
    if tab and tab.layout and x >= lr.vpX and x < lr.vpX + lr.vpW and y >= lr.vpY and y < lr.vpY + lr.vpH then
        local docX = x - lr.vpX + 1
        local docY = y - lr.vpY + 1 + tab.scrollY
        local hits = tab.layout.hits or {}
        -- Search in reverse so topmost elements win
        for i = #hits, 1, -1 do
            local h = hits[i]
            if docX >= h.x and docX < h.x + h.w and docY >= h.y and docY < h.y + h.h then
                if h.type == "link" and h.extra and h.extra.href then
                    local resolved = Url.resolve(tab.url, h.extra.href)
                    self:navigate(resolved, tab, true)
                    return
                elseif h.type == "button" then
                    if h.node and (h.node.attrs.type or ""):lower() == "submit" then
                        self:submitForm(h.node, tab)
                    elseif h.node and h.node.attrs.onclick and tab.js then
                        tab.js:run(h.node.attrs.onclick)
                    end
                    if h.node then h.node:dispatchEvent("click") end
                    tab.dirtyLayout = true
                    self.needsRedraw = true
                    return
                elseif h.type == "submit" then
                    self:submitForm(h.node, tab)
                    return
                elseif h.type == "checkbox" then
                    h.node.checked = not h.node.checked
                    h.node:dispatchEvent("click")
                    tab.dirtyLayout = true
                    self.needsRedraw = true
                    return
                elseif h.type == "input" then
                    self.inputMode = "form"
                    self.activeInputNode = h.node
                    self.inputBuffer = h.node.value or ""
                    self:showToast("Editing field. Enter to save, Esc to cancel.", self.config.ui.accent, 3)
                    self.needsRedraw = true
                    return
                elseif h.type == "element" and h.node then
                    h.node:dispatchEvent("click")
                    tab.dirtyLayout = true
                    self.needsRedraw = true
                    return
                end
            end
        end
    end
end

function browser:handleChar(ch)
    if self.inputMode then
        self.inputBuffer = (self.inputBuffer or "") .. ch
        if self.inputMode == "form" and self.activeInputNode then
            self.activeInputNode.value = self.inputBuffer
            local tab = self.tabs:active()
            if tab then tab.dirtyLayout = true end
        end
        self.needsRedraw = true
    elseif ch == "/" or ch == "l" then
        self:handleAction("focus_omnibox", {})
    end
end

function browser:handleKey(key)
    local tab = self.tabs:active()
    if self.inputMode then
        if key == keys.enter then
            if self.inputMode == "omnibox" then
                local val = self.inputBuffer
                self.inputMode = nil
                self:navigate(val, tab, true)
            elseif self.inputMode == "form" then
                if self.activeInputNode then
                    self.activeInputNode.value = self.inputBuffer
                end
                self.inputMode = nil
                self.activeInputNode = nil
                if tab then tab.dirtyLayout = true end
            end
            self.needsRedraw = true
        elseif key == keys.backspace then
            if #self.inputBuffer > 0 then
                self.inputBuffer = self.inputBuffer:sub(1, -2)
                if self.inputMode == "form" and self.activeInputNode then
                    self.activeInputNode.value = self.inputBuffer
                    if tab then tab.dirtyLayout = true end
                end
                self.needsRedraw = true
            end
        elseif key == keys.escape then
            self.inputMode = nil
            self.activeInputNode = nil
            self.needsRedraw = true
        end
        return
    end

    if key == keys.up and tab then
        tab.scrollY = math.max(0, tab.scrollY - 1)
        self.needsRedraw = true
    elseif key == keys.down and tab then
        tab.scrollY = tab.scrollY + 1
        self.needsRedraw = true
    elseif key == keys.pageUp and tab then
        tab.scrollY = math.max(0, tab.scrollY - 10)
        self.needsRedraw = true
    elseif key == keys.pageDown and tab then
        tab.scrollY = tab.scrollY + 10
        self.needsRedraw = true
    elseif key == keys.home and tab then
        tab.scrollY = 0
        self.needsRedraw = true
    elseif key == keys.r then
        self:handleAction("reload", {})
    elseif key == keys.t then
        self:handleAction("new_tab", {})
    elseif key == keys.q then
        self.running = false
    end
end

function browser:start(initialUrl)
    local firstTab = self.tabs:create(initialUrl)
    self:navigate(initialUrl, firstTab, true)

    while self.running do
        if self.needsRedraw then
            self.lastRender = Interface.render(self)
            self.needsRedraw = false
        end

        local ev = { os.pullEventRaw() }
        local event = ev[1]

        if event == "terminate" then
            self.running = false

        elseif event == "monitor_touch" then
            if not self.monitorSide or ev[2] == self.monitorSide then
                self:handlePointer(ev[3], ev[4])
            end

        elseif event == "mouse_click" and not self.isMonitor then
            self:handlePointer(ev[3], ev[4])

        elseif event == "mouse_scroll" then
            local dir = ev[2]
            local tab = self.tabs:active()
            if tab then
                tab.scrollY = math.max(0, tab.scrollY + dir * self.config.scrollStep)
                self.needsRedraw = true
            end

        elseif event == "char" then
            self:handleChar(ev[2])

        elseif event == "key" then
            self:handleKey(ev[2])

        elseif event == "paste" and self.inputMode then
            self.inputBuffer = (self.inputBuffer or "") .. tostring(ev[2] or "")
            self.needsRedraw = true

        elseif event == "monitor_resize" or event == "term_resize" then
            local nw, nh = self.display.getSize()
            self.renderer:resize(nw, nh)
            local tab = self.tabs:active()
            if tab then tab.dirtyLayout = true end
            self.needsRedraw = true

        elseif event == "http_success" or event == "http_failure" then
            self.http:handleEvent(event, ev[2], ev[3], ev[4])
            self.needsRedraw = true

        elseif event == "timer" then
            local tid = ev[2]
            if tid == self.toastTimer then
                self.toast = nil
                self.toastTimer = nil
                self.needsRedraw = true
            elseif tid == self.animTimer then
                self.animTimer = nil
                local tab = self.tabs:active()
                if tab and tab.loading and self.config.enableAnimations then
                    self.animTick = self.animTick + 3
                    tab.progress = math.min(0.92, (tab.progress or 0.25) + 0.04)
                    self.animTimer = os.startTimer(0.15)
                    self.needsRedraw = true
                end
            else
                self.http:handleEvent(event, tid)
            end
        end
    end
end

return browser
