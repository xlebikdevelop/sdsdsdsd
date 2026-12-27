# Pixel Chromium — CC:Tweaked Browser for Advanced Monitor 4×2

Graphical dark-mode web browser for **Minecraft ComputerCraft / CC:Tweaked** targeting an **Advanced Monitor 4×2** (82×26 character cells, ~164×78 teletext sub-pixels via custom 16-color Chromium palette).

## Project Structure

```text
pixel_chromium/
  startup.lua             # Entry point, monitor detection, palette setup
  config.lua              # Settings & 16-color Chromium dark palette
  core/
    browser.lua           # Main event loop, tabs, networking, touch/keys
    tabs.lua              # Multi-tab manager
    navigation.lua        # Per-tab back/forward stack
    history.lua           # Persistent browsing history
    bookmarks.lua         # Persistent bookmarks
    pages.lua             # Built-in pixel:// HTML/CSS/JS pages
  engine/
    dom.lua               # DOM tree & querySelector API
    html.lua              # HTML tokenizer & tree builder
    css.lua               # CSS parser, specificity, inheritance, RGB quantization
    layout.lua            # Box model, flexbox row, tables, inline wrap, hit-testing
    renderer.lua          # Dirty-row blit() framebuffer + teletext sub-pixels
    images.lua            # NFP / PCIMG1 / PCIMG2 loader + optional PNG/JPEG bridge
    javascript.lua        # Pure-Lua mini-JS subset interpreter
  ui/
    interface.lua         # Chrome assembly, scrollbar, toast/status bar
    tabs.lua              # Chromium tab strip
    toolbar.lua           # Nav buttons, omnibox pill, loading progress bar
    context_menu.lua      # Three-dots browser menu
    icons.lua             # Minimal UI icons
  network/
    http.lua              # Async HTTP queue, timeouts, caching, redirects
    cache.lua             # Memory LRU + disk cache
    url.lua               # URL parser, resolver, normalization
  bridge/
    server.js             # Optional Node.js PNG/JPEG converter & JS sandbox
  tests/
    test_showcase.html    # Local HTML/CSS/JS test page
```

## Installation (CC:Tweaked)

1. Copy the `pixel_chromium/` folder into your CC:Tweaked computer directory (e.g. `saves/<world>/computercraft/computer/<id>/pixel_chromium`).
2. Attach a **4×2 Advanced Monitor** directly to any side of the computer (it auto-detects the largest color monitor).
3. Run:
   ```
   pixel_chromium/startup.lua
   ```
   Or pass an initial URL:
   ```
   pixel_chromium/startup.lua https://example.com
   ```
   Or open the local showcase test page:
   ```
   pixel_chromium/startup.lua file://pixel_chromium/tests/test_showcase.html
   ```

## HTTP API Configuration

In your Minecraft server/world config (`computercraft-server.toml`):

```toml
[http]
enabled = true
max_requests = 16
```

To allow local companion bridge requests (`127.0.0.1`), add a rule under `[[http.rules]]` allowing `$private` or `127.0.0.1` only if you trust the host.

## Optional Companion Bridge (PNG/JPEG & Sandbox JS)

CC:Tweaked Lua cannot natively decode PNG/JPEG/WebP or run full V8 JavaScript. If you want real web images converted to `PCIMG1`:

```bash
cd pixel_chromium/bridge
npm install sharp
node server.js
```

Then enable **Companion Bridge** in `pixel://settings` (default `http://127.0.0.1:8765`).

## Controls

- **Monitor Touch**: tap tabs, `+`, `x`, Back/Forward/Reload/Home, Omnibox, Star, Menu `:`, scrollbar, links, buttons, checkboxes, form inputs.
- **Computer Keyboard**:
  - When editing Omnibox or form input: type text, `Enter` to submit, `Backspace`, `Esc` to cancel.
  - Otherwise: `Up`/`Down`/`PgUp`/`PgDn`/`Home` scroll, `/` or `l` focuses Omnibox, `r` reloads, `t` new tab, `q` quits.

## Supported Features (Honest Matrix)

- **UI**: Dark Chromium palette, multi-tab bar, omnibox with HTTPS/HTTP/internal badge, loading animation bar, scrollbar, bookmarks, history, settings, dropdown menu, toasts.
- **HTML**: Nested tags, attributes, entities, `h1–h6`, `p`, `div`, `span`, `a`, `img`, `ul`/`ol`/`li`, `table`/`tr`/`th`/`td`, `form`/`input`/`button`, `pre`/`code`, `hr`, `br`, `style`, `script`, comments.
- **CSS**: Tag, `.class`, `#id`, compound & descendant selectors, specificity, inheritance, inline `style`, `#rgb`/`#rrggbb`/`rgb()`/named colors quantized to 16-color palette, `color`, `background-color`, `padding`, `margin`, `border`, `border-radius`, `display` (`block`/`inline`/`none`/`flex`), `flex-direction`, `gap`, `text-align`, `font-weight`, `position: relative`, `width`/`height`.
- **Images**: Procedural Chromium logo (`pixel://logo`), `.nfp`, `.pcimg` (`PCIMG1` & `PCIMG2`), plus PNG/JPEG/WebP via optional `bridge/server.js`.
- **JavaScript**: Practical mini-JS subset (`var`/`let`/`const`, `if`/`else`, `function`, `document.getElementById`/`querySelector`/`querySelectorAll`, `textContent`/`innerHTML`, `style.*`, `classList`, `addEventListener("click", ...)`, `alert`, `console.log`, `onclick`).

## Real Limitations

- Advanced Monitor 4×2 is 82×26 characters (~164×78 sub-pixels) with a **16-color** palette; complex modern SPAs (YouTube, Discord, etc.) cannot render pixel-identically to desktop Chrome.
- Pure CC:Tweaked Lua cannot run V8/WebAssembly or decode arbitrary compressed PNG/JPEG directly; those require the optional companion bridge.
- CC:Tweaked enforces HTTP domain/private-IP rules and request caps configured by the server administrator.
- Monitor touch has no on-screen keyboard, so text entry uses the attached computer keyboard.
