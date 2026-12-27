// bridge/server.js
// Optional companion server for Pixel Chromium (CC:Tweaked).
// Features:
//   1. GET /health       -> health check JSON
//   2. GET /img?url=...&w=24&h=10 -> downloads PNG/JPEG/WebP, resizes & quantizes to PCIMG1 (16-color Chromium palette)
//   3. POST /js          -> optional sandboxed JS evaluation endpoint (node:vm)
//
// Requirements for image conversion: npm install sharp
// Start: node bridge/server.js

const http = require("http");
const vm = require("vm");
const { URL } = require("url");

const PORT = Number(process.env.PORT || 8765);

// Must match config.lua -> themePalette (indices 0..15 -> hex '0'..'f')
const PALETTE = [
  [0xe8, 0xea, 0xed], // 0 white
  [0xfd, 0xd6, 0x63], // 1 orange
  [0xc5, 0x8a, 0xf9], // 2 magenta
  [0x8a, 0xb4, 0xf8], // 3 lightBlue
  [0xfb, 0xbc, 0x04], // 4 yellow
  [0x81, 0xc9, 0x95], // 5 lime
  [0xf2, 0x8b, 0x82], // 6 pink
  [0x20, 0x21, 0x24], // 7 gray
  [0x9a, 0xa0, 0xa6], // 8 lightGray
  [0x29, 0x2a, 0x2d], // 9 cyan
  [0x35, 0x36, 0x3a], // a purple
  [0x1a, 0x73, 0xe8], // b blue
  [0x3c, 0x40, 0x43], // c brown
  [0x13, 0x73, 0x33], // d green
  [0xc5, 0x22, 0x1f], // e red
  [0x12, 0x13, 0x16], // f black
];
const HEX = "0123456789abcdef";

function nearestHex(r, g, b) {
  let best = 15;
  let bestDist = Infinity;
  for (let i = 0; i < PALETTE.length; i++) {
    const [pr, pg, pb] = PALETTE[i];
    const dr = r - pr;
    const dg = g - pg;
    const db = b - pb;
    const d = dr * dr * 0.3 + dg * dg * 0.59 + db * db * 0.11;
    if (d < bestDist) {
      bestDist = d;
      best = i;
    }
  }
  return HEX[best];
}

let sharp = null;
try {
  sharp = require("sharp");
} catch {
  console.warn("[bridge] 'sharp' not installed. Run 'npm install sharp' to enable PNG/JPEG -> PCIMG conversion.");
}

async function handleImage(reqUrl, res) {
  if (!sharp) {
    res.writeHead(501, { "Content-Type": "text/plain" });
    res.end("Install sharp (npm install sharp) on the bridge host to enable image conversion.");
    return;
  }
  const target = reqUrl.searchParams.get("url");
  const w = Math.max(4, Math.min(80, Number(reqUrl.searchParams.get("w") || 24)));
  const h = Math.max(4, Math.min(60, Number(reqUrl.searchParams.get("h") || 12) * 2));
  if (!target || !/^https?:\/\//i.test(target)) {
    res.writeHead(400, { "Content-Type": "text/plain" });
    res.end("Missing or invalid url parameter");
    return;
  }

  try {
    const resp = await fetch(target, { signal: AbortSignal.timeout(10000) });
    if (!resp.ok) {
      res.writeHead(502, { "Content-Type": "text/plain" });
      res.end("Upstream image HTTP " + resp.status);
      return;
    }
    const buf = Buffer.from(await resp.arrayBuffer());
    const { data, info } = await sharp(buf)
      .resize(w, h, { fit: "cover" })
      .removeAlpha()
      .raw()
      .toBuffer({ resolveWithObject: true });

    const lines = [`PCIMG1 ${info.width} ${info.height}`];
    for (let y = 0; y < info.height; y++) {
      let row = "";
      for (let x = 0; x < info.width; x++) {
        const idx = (y * info.width + x) * info.channels;
        row += nearestHex(data[idx], data[idx + 1], data[idx + 2]);
      }
      lines.push(row);
    }
    res.writeHead(200, { "Content-Type": "text/plain; charset=utf-8" });
    res.end(lines.join("\n"));
  } catch (err) {
    res.writeHead(500, { "Content-Type": "text/plain" });
    res.end("Image convert error: " + err.message);
  }
}

function handleJs(req, res) {
  let body = "";
  req.on("data", (chunk) => {
    body += chunk;
    if (body.length > 65536) req.destroy();
  });
  req.on("end", () => {
    try {
      const payload = JSON.parse(body || "{}");
      const code = String(payload.code || "");
      const logs = [];
      const sandbox = {
        console: { log: (...a) => logs.push(a.join(" ")) },
        Math,
        JSON,
        Date,
      };
      const result = vm.runInNewContext(code, sandbox, { timeout: 250 });
      res.writeHead(200, { "Content-Type": "application/json" });
      res.end(JSON.stringify({ ok: true, result: result === undefined ? null : String(result), logs }));
    } catch (err) {
      res.writeHead(400, { "Content-Type": "application/json" });
      res.end(JSON.stringify({ ok: false, error: err.message }));
    }
  });
}

const server = http.createServer((req, res) => {
  const reqUrl = new URL(req.url, `http://127.0.0.1:${PORT}`);
  if (reqUrl.pathname === "/health") {
    res.writeHead(200, { "Content-Type": "application/json" });
    res.end(JSON.stringify({ ok: true, sharp: Boolean(sharp), port: PORT }));
  } else if (reqUrl.pathname === "/img" && req.method === "GET") {
    handleImage(reqUrl, res);
  } else if (reqUrl.pathname === "/js" && req.method === "POST") {
    handleJs(req, res);
  } else {
    res.writeHead(404, { "Content-Type": "text/plain" });
    res.end("Pixel Chromium Bridge");
  }
});

server.listen(PORT, "127.0.0.1", () => {
  console.log(`[Pixel Chromium Bridge] listening on http://127.0.0.1:${PORT}`);
});
