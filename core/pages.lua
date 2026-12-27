-- core/pages.lua
-- Built-in HTML/CSS/JS internal pages (pixel://...) rendered by the real engine.

local pages = {}

local function escapeHtml(s)
    return (tostring(s or "")
        :gsub("&", "&amp;")
        :gsub("<", "&lt;")
        :gsub(">", "&gt;")
        :gsub('"', "&quot;"))
end

function pages.newtab(browser)
    local bms = browser.bookmarks:list()
    local cards = {}
    for i = 1, math.min(4, #bms) do
        local b = bms[i]
        cards[#cards + 1] = string.format(
            '<div class="shortcut"><a href="%s">%s</a></div>',
            escapeHtml(b.url),
            escapeHtml(b.title:sub(1, 14))
        )
    end
    local shortcutsHtml = table.concat(cards, "\n")

    return [[<!DOCTYPE html>
<html>
<head>
<title>New Tab</title>
<style>
  body { background-color: #121316; color: #E8EAED; padding: 1; }
  .hero { text-align: center; margin-bottom: 1; }
  .brand { color: #8AB4F8; font-weight: bold; text-align: center; }
  .sub { color: #9AA0A6; text-align: center; margin-bottom: 1; }
  .searchbox { text-align: center; margin-bottom: 1; }
  .grid { display: flex; flex-direction: row; gap: 1; margin-top: 1; margin-bottom: 1; }
  .shortcut { background-color: #292A2D; border: 1px solid #3C4043; padding: 0 1; text-align: center; }
  .hint { color: #9AA0A6; text-align: center; }
  .status { background-color: #202124; color: #81C995; padding: 0 1; margin-top: 1; text-align: center; }
</style>
</head>
<body>
  <div class="hero">
    <img src="pixel://logo" width="14" height="5" alt="Pixel Chromium">
    <p class="brand">PIXEL CHROMIUM</p>
    <p class="sub">Advanced Monitor 4x2 Web Engine</p>
  </div>
  <div class="searchbox">
    <form action="pixel://search" method="GET">
      <input type="text" name="q" placeholder="Search web or enter URL..." width="36">
      <button type="submit">Go</button>
    </form>
  </div>
  <div class="grid">
    ]] .. shortcutsHtml .. [[
  </div>
  <div class="grid">
    <div class="shortcut"><a href="pixel://demo">Engine Demo</a></div>
    <div class="shortcut"><a href="pixel://bookmarks">Bookmarks</a></div>
    <div class="shortcut"><a href="pixel://history">History</a></div>
    <div class="shortcut"><a href="pixel://settings">Settings</a></div>
  </div>
  <p class="hint">Tap links/buttons on monitor. Type on computer keyboard for URL &amp; forms.</p>
  <div class="status">HTTP API: ]] .. (http and "ONLINE" or "DISABLED") .. [[ | Sub-pixels: ]] .. (browser.config.enableSubpixels and "ON" or "OFF") .. [[ | Bridge: ]] .. (browser.config.bridge.enabled and "ON" or "OFF") .. [[</div>
</body>
</html>]]
end

function pages.demo()
    return [[<!DOCTYPE html>
<html>
<head>
<title>Engine Demo</title>
<style>
  body { background-color: #121316; color: #E8EAED; padding: 1; }
  .hero { background-color: #292A2D; border: 1px solid #3C4043; padding: 1; margin-bottom: 1; }
  .row { display: flex; flex-direction: row; gap: 1; margin-bottom: 1; }
  .card { background-color: #202124; border: 1px solid #3C4043; padding: 0 1; }
  .accent { color: #8AB4F8; font-weight: bold; }
  .ok { color: #81C995; }
  .warn { color: #FDD663; }
  .btn-row { margin-top: 1; margin-bottom: 1; }
  .primary { background-color: #1A73E8; color: #E8EAED; }
  .alt { background-color: #137333; color: #E8EAED; }
  .log { background-color: #35363A; color: #E8EAED; padding: 0 1; margin-top: 1; }
</style>
</head>
<body>
  <div class="hero">
    <h1>Pixel Chromium Engine Demo</h1>
    <p>Real HTML parser, DOM tree, CSS cascade, Flexbox layout, tables, forms &amp; mini-JS.</p>
  </div>

  <div class="row">
    <div class="card">
      <h3>CSS Flexbox</h3>
      <p class="ok">Cards flow side-by-side with borders, padding &amp; custom palette colors.</p>
    </div>
    <div class="card">
      <h3>Mini-JS DOM</h3>
      <p id="counter">Clicks: 0</p>
      <button id="incBtn" class="primary">Click +1</button>
    </div>
    <div class="card">
      <h3>Status</h3>
      <p id="mood" class="warn">Ready to test!</p>
      <button id="themeBtn" class="alt">Toggle Text</button>
    </div>
  </div>

  <h2>Sample Table</h2>
  <table>
    <tr><th>Component</th><th>Status</th><th>Notes</th></tr>
    <tr><td>HTML/DOM</td><td>Active</td><td>Nested tags, entities, attrs</td></tr>
    <tr><td>CSS Engine</td><td>Active</td><td>Selectors, specificity, flex</td></tr>
    <tr><td>Images</td><td>NFP/PCIMG</td><td>PNG/JPEG via optional bridge</td></tr>
    <tr><td>JavaScript</td><td>Subset</td><td>DOM events &amp; style mutations</td></tr>
  </table>

  <h2>Interactive Form</h2>
  <form action="pixel://echo" method="GET">
    <p>Name: <input type="text" name="name" placeholder="Type name..." width="24"> <button type="submit">Submit</button></p>
  </form>

  <p><a href="pixel://newtab">Back to New Tab</a> | <a href="pixel://settings">Open Settings</a></p>

  <script>
    var count = 0;
    var active = false;
    var btn = document.getElementById("incBtn");
    var counter = document.getElementById("counter");
    btn.addEventListener("click", function() {
      count++;
      counter.textContent = "Clicks: " + count;
      console.log("Counter updated to " + count);
    });
    var tbtn = document.getElementById("themeBtn");
    var mood = document.getElementById("mood");
    tbtn.addEventListener("click", function() {
      if (active == false) {
        active = true;
        mood.textContent = "JS Event Fired!";
        mood.style.color = "#81C995";
      } else {
        active = false;
        mood.textContent = "Ready to test!";
        mood.style.color = "#FDD663";
      }
    });
  </script>
</body>
</html>]]
end

function pages.bookmarks(browser)
    local rows = {}
    for _, b in ipairs(browser.bookmarks:list()) do
        rows[#rows + 1] = string.format(
            '<tr><td><a href="%s">%s</a></td><td><small>%s</small></td></tr>',
            escapeHtml(b.url),
            escapeHtml(b.title),
            escapeHtml(b.url)
        )
    end
    return [[<!DOCTYPE html>
<html>
<head><title>Bookmarks</title></head>
<body style="padding:1;">
  <h1>Bookmarks</h1>
  <p><small>Tap the star icon in the toolbar to bookmark the current page.</small></p>
  <table>
    <tr><th>Title</th><th>URL</th></tr>
    ]] .. table.concat(rows, "\n") .. [[
  </table>
  <p><a href="pixel://newtab">Back to New Tab</a></p>
</body>
</html>]]
end

function pages.history(browser)
    local rows = {}
    local list = browser.history:list()
    if #list == 0 then
        rows[#rows + 1] = '<tr><td colspan="2">No browsing history yet.</td></tr>'
    else
        for i = 1, math.min(25, #list) do
            local e = list[i]
            rows[#rows + 1] = string.format(
                '<tr><td>%s</td><td><a href="%s">%s</a></td></tr>',
                escapeHtml(e.time or ""),
                escapeHtml(e.url),
                escapeHtml(e.title or e.url)
            )
        end
    end
    return [[<!DOCTYPE html>
<html>
<head><title>History</title></head>
<body style="padding:1;">
  <h1>Browsing History</h1>
  <p><a href="pixel://clear-history">Clear History</a> | <a href="pixel://newtab">New Tab</a></p>
  <table>
    <tr><th>Time</th><th>Page</th></tr>
    ]] .. table.concat(rows, "\n") .. [[
  </table>
</body>
</html>]]
end

function pages.settings(browser)
    local c = browser.config
    local cacheStats = browser.http.cache:stats()
    return [[<!DOCTYPE html>
<html>
<head>
<title>Settings</title>
<style>
  body { background-color: #121316; color: #E8EAED; padding: 1; }
  .card { background-color: #292A2D; border: 1px solid #3C4043; padding: 1; margin-bottom: 1; }
</style>
</head>
<body>
  <h1>Pixel Chromium Settings</h1>
  <div class="card">
    <p><strong>Version:</strong> ]] .. escapeHtml(c.version) .. [[</p>
    <p><strong>Home URL:</strong> ]] .. escapeHtml(c.homeUrl) .. [[</p>
    <p><strong>Sub-pixel Rendering:</strong> ]] .. (c.enableSubpixels and "Enabled" or "Disabled") .. [[ &nbsp; <a href="pixel://toggle-subpixels">[Toggle]</a></p>
    <p><strong>Animations:</strong> ]] .. (c.enableAnimations and "Enabled" or "Disabled") .. [[ &nbsp; <a href="pixel://toggle-animations">[Toggle]</a></p>
    <p><strong>Companion Bridge:</strong> ]] .. (c.bridge.enabled and "Enabled" or "Disabled") .. [[ (]] .. escapeHtml(c.bridge.url) .. [[) &nbsp; <a href="pixel://toggle-bridge">[Toggle]</a></p>
    <p><strong>Cache:</strong> ]] .. tostring(cacheStats.memory) .. [[ mem / ]] .. tostring(cacheStats.disk) .. [[ disk &nbsp; <a href="pixel://clear-cache">[Clear Cache]</a></p>
  </div>
  <div class="card">
    <h3>CC:Tweaked Capabilities</h3>
    <p>HTTP API: ]] .. (http and "Available" or "Disabled (enable http in server config)") .. [[</p>
    <p>Monitor Resolution: ]] .. tostring(browser.renderer.w) .. [[x]] .. tostring(browser.renderer.h) .. [[ chars (~]] .. tostring(browser.renderer.w * 2) .. [[x]] .. tostring(browser.renderer.h * 3) .. [[ sub-pixels)</p>
  </div>
  <p><a href="pixel://newtab">Back to New Tab</a> | <a href="pixel://demo">Open Demo</a></p>
</body>
</html>]]
end

function pages.error(urlStr, errMsg, code)
    return [[<!DOCTYPE html>
<html>
<head>
<title>Page Error</title>
<style>
  body { background-color: #121316; color: #E8EAED; padding: 1; }
  .errbox { background-color: #292A2D; border: 1px solid #C5221F; padding: 1; margin-top: 1; }
  h1 { color: #F28B82; }
</style>
</head>
<body>
  <div class="errbox">
    <h1>This site can't be reached</h1>
    <p><strong>URL:</strong> ]] .. escapeHtml(urlStr) .. [[</p>
    <p><strong>Error:</strong> ]] .. escapeHtml(errMsg or "Unknown error") .. (code and code > 0 and (" (HTTP " .. tostring(code) .. ")") or "") .. [[</p>
    <hr>
    <p>Check that CC:Tweaked HTTP API is enabled, the URL is valid, and the domain is not blocked.</p>
    <p><a href="]] .. escapeHtml(urlStr) .. [[">Retry</a> &nbsp;|&nbsp; <a href="pixel://newtab">New Tab</a> &nbsp;|&nbsp; <a href="pixel://settings">Settings</a></p>
  </div>
</body>
</html>]]
end

function pages.echo(query)
    return [[<!DOCTYPE html>
<html>
<head><title>Form Submitted</title></head>
<body style="padding:1;">
  <h1>Form Submitted</h1>
  <p>Query payload received:</p>
  <pre>]] .. escapeHtml(query or "(empty)") .. [[</pre>
  <p><a href="pixel://demo">Back to Demo</a> | <a href="pixel://newtab">New Tab</a></p>
</body>
</html>]]
end

return pages
