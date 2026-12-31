// Serves a small made-up playlist with a TV guide, for trying the app in the simulator.
// Only "Test Pattern" and "Sample Film" play: they forward to Apple's public test stream.
// "Expired Channel", "Web Page Channel" and "Silent Channel" fail in their own way.
// Every other stream link answers 404. Usage: node tools/demo-server.mjs [port]
import { readFileSync } from "node:fs";
import { createServer } from "node:http";

const port = Number(process.argv[2] ?? 8000);
const host = `http://localhost:${port}`;
const poster = readFileSync(new URL("../TVStreamOne/Assets.xcassets/AppIconPhone.appiconset/icon-1024.png", import.meta.url));

const entries = [];
const add = (group, name, path, id) => entries.push({ group, name, path, id });
const live = { News: ["World News", "Haber Türk", "City 24"], Sports: ["Sports One", "Goal TV", "Racing Live"], Kids: ["Cartoon Box", "Minik TV"] };
let n = 100;
for (const [group, names] of Object.entries(live)) for (const name of names) add(group, name, `/live/u/p/${++n}.ts`, `ch${n}`);
const films = { Action: ["Night Run", "Steel Harbor", "Last Signal", "Kırmızı Hat"], Comedy: ["Two Left Feet", "Office Party", "Komşular"], Drama: ["Quiet Rooms", "The Long Winter", "Yağmur Sonrası"] };
for (const [group, names] of Object.entries(films)) for (const name of names) add(group, name, `/movie/u/p/${++n}.mkv`);
// Two entries that really play, for checking the player.
const sample = "https://devstreaming-cdn.apple.com/videos/streaming/examples/img_bipbop_adv_example_ts/master.m3u8";
add("News", "Test Pattern", "/live/u/p/900.m3u8", "ch900");
add("Action", "Sample Film", "/movie/u/p/901.m3u8");
// Entries that fail in different ways, for checking the reasons the app gives.
add("News", "Expired Channel", "/live/ended/p/910.ts", "ch910");
add("News", "Web Page Channel", "/live/u/p/911.ts", "ch911");
add("News", "Silent Channel", "/live/u/p/912.ts", "ch912");
for (const season of [1, 2]) for (const episode of [1, 2, 3]) add("Series", `Demo Show S0${season}E0${episode}`, `/series/u/p/${++n}.mkv`);
for (const episode of [1, 2, 3, 4]) add("Diziler", `Çırak Bölüm ${episode}`, `/series/u/p/${++n}.mkv`);
for (const episode of [1, 2]) add("Diziler", `Kuzey Yıldızı 1. Sezon ${episode}. Bölüm`, `/series/u/p/${++n}.mkv`);

const playlist = () =>
  `#EXTM3U x-tvg-url="${host}/guide.xml"\n` +
  entries.map((e, i) => `#EXTINF:${e.path.startsWith("/live/") ? -1 : 2400 + (i % 5) * 1650}${e.id ? ` tvg-id="${e.id}"` : ""} tvg-logo="${host}/poster.png" group-title="${e.group}",${e.name}\n${host}${e.path}\n`).join("");

const stamp = (date) => date.toISOString().replace(/[-:T]/g, "").slice(0, 14) + " +0000";
const shows = ["Morning Report", "Studio Talk", "The Big Match", "Documentary Hour", "Evening News", "Late Film"];
const guide = () => {
  const start = Date.now() - 45 * 60000;
  let xml = `<?xml version="1.0" encoding="UTF-8"?>\n<tv>\n`;
  for (const e of entries.filter((e) => e.id)) xml += `<channel id="${e.id}"><display-name>${e.name}</display-name></channel>\n`;
  entries.filter((e) => e.id).forEach((e, index) => {
    for (let slot = 0; slot < 8; slot++) {
      const from = new Date(start + slot * 90 * 60000);
      const to = new Date(start + (slot + 1) * 90 * 60000);
      xml += `<programme start="${stamp(from)}" stop="${stamp(to)}" channel="${e.id}"><title>${shows[(index + slot) % shows.length]}</title></programme>\n`;
    }
  });
  return xml + "</tv>\n";
};

createServer((request, response) => {
  const path = new URL(request.url, host).pathname;
  if (path === "/list.m3u") return response.writeHead(200, { "Content-Type": "audio/x-mpegurl; charset=utf-8" }).end(playlist());
  if (path === "/guide.xml") return response.writeHead(200, { "Content-Type": "application/xml; charset=utf-8" }).end(guide());
  if (path === "/poster.png") return response.writeHead(200, { "Content-Type": "image/png", "Content-Length": poster.length }).end(poster);
  if (path === "/live/u/p/900.m3u8" || path === "/movie/u/p/901.m3u8") return response.writeHead(302, { Location: sample }).end();
  if (path === "/live/ended/p/910.ts") return response.writeHead(403).end();
  if (path === "/live/u/p/911.ts") return response.writeHead(200, { "Content-Type": "text/html" }).end("<html><body><h1>Service moved</h1></body></html>");
  if (path === "/live/u/p/912.ts") return; // never answers
  if (path === "/player_api.php") {
    const ended = new URL(request.url, host).searchParams.get("username") === "ended";
    const info = { auth: 1, status: ended ? "Expired" : "Active", exp_date: ended ? "1735689600" : null, active_cons: "0", max_connections: "1" };
    return response.writeHead(200, { "Content-Type": "application/json" }).end(JSON.stringify({ user_info: info }));
  }
  response.writeHead(404).end();
}).listen(port, () => console.log(`Demo playlist: ${host}/list.m3u (${entries.length} entries)`));
