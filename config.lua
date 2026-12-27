-- Pixel Chromium Configuration
-- Target: CC:Tweaked Advanced Monitor 4x2 (recommended text scale 0.5 -> ~82x26 chars, 164x78 sub-pixels)

local config = {
    appName = "Pixel Chromium",
    version = "1.0.0",

    -- Monitor settings
    monitorSide = nil,        -- nil = auto-detect first attached monitor (e.g. "top", "left", "right", "back", "bottom", "front")
    textScale = 0.5,          -- 0.5 gives highest resolution on 4x2 Advanced Monitor
    useComputerFallback = true, -- If no monitor is found, render on computer terminal

    -- Browser defaults
    homeUrl = "pixel://newtab",
    searchEngine = "https://lite.duckduckgo.com/lite/?q=",
    userAgent = "PixelChromium/1.0 (CC:Tweaked; AdvancedMonitor)",

    -- Networking
    httpTimeout = 12,         -- seconds
    maxConcurrentRequests = 3,
    maxRedirects = 5,
    maxResponseBytes = 256 * 1024, -- 256 KB safety cap for CC RAM
    allowHttps = true,

    -- Optional companion bridge (Node.js) for PNG/JPEG conversion and real JS execution
    bridge = {
        enabled = false,
        url = "http://127.0.0.1:8765",
        imageProxy = true,
        jsEval = false,
    },

    -- Caching
    cache = {
        enabled = true,
        dir = "pixel_chromium/cache",
        maxMemoryEntries = 24,
        maxDiskEntries = 64,
        defaultTTL = 300, -- seconds
    },

    -- Persistence
    dataDir = "pixel_chromium/data",
    historyFile = "pixel_chromium/data/history.tbl",
    bookmarksFile = "pixel_chromium/data/bookmarks.tbl",
    settingsFile = "pixel_chromium/data/settings.tbl",

    -- Rendering & Performance
    enableSubpixels = true,   -- Use CC:Tweaked teletext (\128-\159) 2x3 pixels
    enableAnimations = true,  -- Loading bar shimmer / subtle progress animation
    maxTabs = 8,
    scrollStep = 3,
    debug = false,
    logFile = "pixel_chromium/debug.log",

    -- Active palette using exact 16 CC:Tweaked color indices (0x1..0x8000)
    -- This table is strictly 16 entries with no collisions.
    themePalette = {
        [colors.white]     = 0xE8EAED, -- 0: Primary text / crisp white
        [colors.orange]    = 0xFDD663, -- 1: Amber / caution / warm UI
        [colors.magenta]   = 0xC58AF9, -- 2: Purple / visited links / accent
        [colors.lightBlue] = 0x8AB4F8, -- 3: Chromium Blue (links, active tab indicator)
        [colors.yellow]    = 0xFBBC04, -- 4: Bookmark star / highlight
        [colors.lime]      = 0x81C995, -- 5: HTTPS padlock / success green
        [colors.pink]      = 0xF28B82, -- 6: Soft red / error text
        [colors.gray]      = 0x202124, -- 7: Frame / inactive tab bar bg
        [colors.lightGray] = 0x9AA0A6, -- 8: Muted text / secondary icons
        [colors.cyan]      = 0x292A2D, -- 9: Toolbar / active tab surface
        [colors.purple]    = 0x35363A, -- 10: Omnibox / input / card bg
        [colors.blue]      = 0x1A73E8, -- 11: Solid Chromium Blue button
        [colors.brown]     = 0x3C4043, -- 12: Border / divider / hairline
        [colors.green]     = 0x137333, -- 13: Dark success badge
        [colors.red]       = 0xC5221F, -- 14: Close / alert / HTTP error badge
        [colors.black]     = 0x121316, -- 15: Deep page canvas / darkest surface
    },

    -- Semantic color roles (referencing the 16 CC colors above)
    ui = {
        frameBg       = colors.gray,
        tabInactiveBg = colors.gray,
        tabActiveBg   = colors.cyan,
        tabHoverBg    = colors.purple,
        toolbarBg     = colors.cyan,
        omniboxBg     = colors.purple,
        omniboxFocus  = colors.black,
        border        = colors.brown,
        divider       = colors.brown,
        textPrimary   = colors.white,
        textMuted     = colors.lightGray,
        accent        = colors.lightBlue,
        accentSolid   = colors.blue,
        secure        = colors.lime,
        insecure      = colors.orange,
        danger        = colors.red,
        dangerText    = colors.pink,
        star          = colors.yellow,
        canvasBg      = colors.black,
        scrollbarBg   = colors.gray,
        scrollbarFg   = colors.brown,
        menuBg        = colors.purple,
    },
}

-- Resolve persistent settings overrides if file exists
function config.loadOverrides()
    if not fs.exists(config.settingsFile) then return end
    local h = fs.open(config.settingsFile, "r")
    if not h then return end
    local raw = h.readAll()
    h.close()
    local ok, data = pcall(textutils.unserialize, raw)
    if ok and type(data) == "table" then
        if type(data.homeUrl) == "string" and data.homeUrl ~= "" then
            config.homeUrl = data.homeUrl
        end
        if type(data.searchEngine) == "string" and data.searchEngine ~= "" then
            config.searchEngine = data.searchEngine
        end
        if type(data.textScale) == "number" then
            config.textScale = math.max(0.5, math.min(5.0, data.textScale))
        end
        if type(data.enableSubpixels) == "boolean" then
            config.enableSubpixels = data.enableSubpixels
        end
        if type(data.enableAnimations) == "boolean" then
            config.enableAnimations = data.enableAnimations
        end
        if type(data.bridge) == "table" then
            config.bridge.enabled = data.bridge.enabled == true
            if type(data.bridge.url) == "string" then
                config.bridge.url = data.bridge.url
            end
            config.bridge.imageProxy = data.bridge.imageProxy ~= false
            config.bridge.jsEval = data.bridge.jsEval == true
        end
    end
end

function config.saveOverrides()
    local dir = fs.getDir(config.settingsFile)
    if dir ~= "" and not fs.exists(dir) then
        fs.makeDir(dir)
    end
    local data = {
        homeUrl = config.homeUrl,
        searchEngine = config.searchEngine,
        textScale = config.textScale,
        enableSubpixels = config.enableSubpixels,
        enableAnimations = config.enableAnimations,
        bridge = {
            enabled = config.bridge.enabled,
            url = config.bridge.url,
            imageProxy = config.bridge.imageProxy,
            jsEval = config.bridge.jsEval,
        },
    }
    local h = fs.open(config.settingsFile, "w")
    if h then
        h.write(textutils.serialize(data))
        h.close()
    end
end

return config
