-- install.lua — One-command CC:Tweaked installer for Pixel Chromium
-- Usage on a CC:Tweaked computer:
--   wget run https://raw.githubusercontent.com/<USER>/<REPO>/<BRANCH>/install.lua <USER>/<REPO> [BRANCH]
-- Or edit DEFAULT_REPO below after uploading to GitHub.

local DEFAULT_REPO = "xlebikdevelop/sdsdsdsd"
local DEFAULT_BRANCH = "main"
local TARGET_DIR = "pixel_chromium"

local args = { ... }
local repo = args[1] or DEFAULT_REPO
local branch = args[2] or DEFAULT_BRANCH

if not http then
    error("HTTP API is disabled. Enable [http] enabled = true in computercraft-server.toml", 0)
end

local baseUrl = string.format("https://raw.githubusercontent.com/%s/%s/", repo, branch)

local FILES = {
    "startup.lua",
    "config.lua",
    "README.md",
    "core/browser.lua",
    "core/tabs.lua",
    "core/navigation.lua",
    "core/history.lua",
    "core/bookmarks.lua",
    "core/pages.lua",
    "engine/dom.lua",
    "engine/html.lua",
    "engine/css.lua",
    "engine/layout.lua",
    "engine/renderer.lua",
    "engine/images.lua",
    "engine/javascript.lua",
    "ui/interface.lua",
    "ui/tabs.lua",
    "ui/toolbar.lua",
    "ui/context_menu.lua",
    "ui/icons.lua",
    "network/http.lua",
    "network/cache.lua",
    "network/url.lua",
    "tests/test_showcase.html",
}

term.setTextColor(colors.lightBlue)
print("Pixel Chromium Installer")
term.setTextColor(colors.lightGray)
print("Source: " .. repo .. " (" .. branch .. ")")
print("Target: /" .. TARGET_DIR)
print("")

local okCount = 0
local failCount = 0

for i, relPath in ipairs(FILES) do
    local url = baseUrl .. relPath
    local dest = TARGET_DIR .. "/" .. relPath
    local dir = fs.getDir(dest)
    if dir ~= "" and not fs.exists(dir) then
        fs.makeDir(dir)
    end

    term.setTextColor(colors.white)
    write(string.format("[%2d/%d] %s ... ", i, #FILES, relPath))

    local res, err = http.get(url)
    if res then
        local content = res.readAll()
        res.close()
        local h = fs.open(dest, "w")
        if h then
            h.write(content)
            h.close()
            okCount = okCount + 1
            term.setTextColor(colors.lime)
            print("OK")
        else
            failCount = failCount + 1
            term.setTextColor(colors.red)
            print("WRITE FAIL")
        end
    else
        failCount = failCount + 1
        term.setTextColor(colors.red)
        print("FAIL (" .. tostring(err or "HTTP error") .. ")")
    end
end

print("")
term.setTextColor(failCount == 0 and colors.lime or colors.orange)
print(string.format("Done: %d installed, %d failed.", okCount, failCount))
term.setTextColor(colors.white)

if failCount == 0 then
    print("Run: " .. TARGET_DIR .. "/startup.lua")
end
