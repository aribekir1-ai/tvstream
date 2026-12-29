import assert from "node:assert/strict";

// Mirrors M3UParser.swift line-for-line so the parsing rules can be exercised
// on this machine, where no Swift toolchain exists.

const STREAM_SCHEMES = new Set(["http", "https", "rtmp", "rtsp", "udp", "rtp"]);

function streamURL(line) {
  let url;
  try {
    url = new URL(line);
  } catch {
    return null;
  }
  if (!STREAM_SCHEMES.has(url.protocol.replace(":", ""))) return null;
  if (!url.hostname) return null;
  return url;
}

function parseAttributes(text) {
  const result = {};
  const re = /([A-Za-z0-9_-]+)="([^"]*)"/g;
  let m;
  while ((m = re.exec(text)) !== null) {
    result[m[1].toLowerCase()] = m[2];
  }
  return result;
}

function parseExtInf(line, fallbackGroup) {
  const body = line.slice("#EXTINF:".length);

  let inQuotes = false;
  let splitIndex = -1;
  for (let i = 0; i < body.length; i++) {
    const c = body[i];
    if (c === '"') inQuotes = !inQuotes;
    else if (c === "," && !inQuotes) {
      splitIndex = i;
      break;
    }
  }

  let attributePart, namePart;
  if (splitIndex >= 0) {
    attributePart = body.slice(0, splitIndex);
    namePart = body.slice(splitIndex + 1).trim();
  } else {
    attributePart = body;
    namePart = "";
  }

  const attrs = parseAttributes(attributePart);

  const name = namePart || attrs["tvg-name"] || "Unnamed";
  const group = attrs["group-title"] || fallbackGroup;
  const logo = attrs["tvg-logo"] || null;

  return { name, group, logo };
}

function parse(text) {
  const channels = [];
  let pending = null;
  const seenIDs = new Map();
  let currentGroup = "Ungrouped";

  for (const rawLine of text.split(/\r?\n/)) {
    const line = rawLine.trim();
    if (!line) continue;

    if (line.startsWith("#EXTINF:")) {
      pending = parseExtInf(line, currentGroup);
    } else if (line.startsWith("#EXTGRP:")) {
      const group = line.slice("#EXTGRP:".length).trim();
      if (group) {
        currentGroup = group;
        if (pending) pending.group = group;
      }
    } else if (line.startsWith("#")) {
      continue;
    } else if (streamURL(line) && pending) {
      const baseID = `${pending.name}|${line}`;
      const repeats = seenIDs.get(baseID) ?? 0;
      seenIDs.set(baseID, repeats + 1);
      channels.push({
        id: repeats === 0 ? baseID : `${baseID}|${repeats}`,
        name: pending.name,
        url: line,
        group: pending.group,
        logo: pending.logo,
      });
      pending = null;
    }
  }

  return channels;
}

const results = [];
function check(label, fn) {
  try {
    fn();
    results.push(["PASS", label]);
  } catch (error) {
    results.push(["FAIL", `${label} -> ${error.message}`]);
  }
}

// 1. Standard extended M3U with attributes.
check("standard EXTINF attributes", () => {
  const out = parse(`#EXTM3U
#EXTINF:-1 tvg-id="cnn.us" tvg-name="CNN" tvg-logo="http://logo/cnn.png" group-title="News",CNN HD
http://stream/cnn.m3u8`);
  assert.equal(out.length, 1);
  assert.equal(out[0].name, "CNN HD");
  assert.equal(out[0].group, "News");
  assert.equal(out[0].logo, "http://logo/cnn.png");
  assert.equal(out[0].url, "http://stream/cnn.m3u8");
});

// 2. Comma inside a quoted attribute must not split the name.
check("comma inside quoted attribute", () => {
  const out = parse(`#EXTINF:-1 group-title="News, World",BBC
http://stream/bbc.m3u8`);
  assert.equal(out.length, 1);
  assert.equal(out[0].group, "News, World");
  assert.equal(out[0].name, "BBC");
});

// 3. No attributes at all.
check("bare EXTINF", () => {
  const out = parse(`#EXTINF:-1,Plain Channel
http://stream/plain.ts`);
  assert.equal(out[0].name, "Plain Channel");
  assert.equal(out[0].group, "Ungrouped");
});

// 4. #EXTGRP supplies the group when group-title is absent.
check("EXTGRP fallback", () => {
  const out = parse(`#EXTINF:-1,Chan A
#EXTGRP:Sports
http://stream/a.ts`);
  assert.equal(out[0].group, "Sports");
});

// 5. VLC/Kodi directives between EXTINF and URL are skipped.
check("EXTVLCOPT and KODIPROP skipped", () => {
  const out = parse(`#EXTINF:-1,Chan B
#EXTVLCOPT:http-user-agent=Mozilla
#KODIPROP:inputstream=adaptive
http://stream/b.m3u8`);
  assert.equal(out.length, 1);
  assert.equal(out[0].url, "http://stream/b.m3u8");
});

// 6. Query strings and ports survive intact.
check("query string preserved", () => {
  const out = parse(`#EXTINF:-1,Chan C
http://host:8080/live/user/pass/123.ts?token=abc&x=1`);
  assert.equal(out[0].url, "http://host:8080/live/user/pass/123.ts?token=abc&x=1");
});

// 7. CRLF line endings.
check("CRLF endings", () => {
  const out = parse(`#EXTM3U\r\n#EXTINF:-1,Chan D\r\nhttp://stream/d.ts\r\n`);
  assert.equal(out.length, 1);
  assert.equal(out[0].name, "Chan D");
});

// 8. A URL with no preceding EXTINF is ignored.
check("orphan URL ignored", () => {
  const out = parse(`#EXTM3U
http://stream/orphan.ts
#EXTINF:-1,Chan E
http://stream/e.ts`);
  assert.equal(out.length, 1);
  assert.equal(out[0].name, "Chan E");
});

// 9. Non-stream schemes are rejected.
check("non-stream scheme rejected", () => {
  const out = parse(`#EXTINF:-1,Chan F
file:///etc/passwd`);
  assert.equal(out.length, 0);
});

// 10. tvg-name used when the display name is empty.
check("tvg-name fallback", () => {
  const out = parse(`#EXTINF:-1 tvg-name="Fallback Name",
http://stream/g.ts`);
  assert.equal(out[0].name, "Fallback Name");
});

// 11. Multiple channels keep order and grouping.
check("multi-channel ordering", () => {
  const out = parse(`#EXTM3U
#EXTINF:-1 group-title="A",One
http://s/1.ts
#EXTINF:-1 group-title="B",Two
http://s/2.ts
#EXTINF:-1 group-title="A",Three
http://s/3.ts`);
  assert.deepEqual(out.map((c) => c.name), ["One", "Two", "Three"]);
  assert.deepEqual(out.map((c) => c.group), ["A", "B", "A"]);
});

// 12. Blank lines and stray whitespace tolerated.
check("blank lines and indentation", () => {
  const out = parse(`#EXTM3U

   #EXTINF:-1 ,  Spaced Name
   http://stream/h.ts
`);
  assert.equal(out.length, 1);
  assert.equal(out[0].name, "Spaced Name");
});

// 13. Repeated entries still get unique IDs.
check("duplicate entries get unique IDs", () => {
  const entry = "#EXTINF:-1,Same\nhttp://stream/same.ts\n";
  const out = parse(entry + entry + entry);
  assert.equal(new Set(out.map((c) => c.id)).size, 3);
});

for (const [status, label] of results) {
  console.log(`${status}  ${label}`);
}

const failed = results.filter(([s]) => s === "FAIL").length;
console.log(`\n${results.length - failed}/${results.length} passed`);
process.exit(failed === 0 ? 0 : 1);
