// Serves test streams with range support, which seeking needs, plus playlists for
// the Recently Added and startup tests. Usage: node test-server.mjs <directory>
import { createReadStream, statSync } from "node:fs";
import { createServer } from "node:http";
import { join, normalize } from "node:path";

const root = process.argv[2];
const day = 86400;
const now = Math.floor(Date.now() / 1000);
const host = "http://localhost:8000";

const playlist = (entries) =>
  "#EXTM3U\n" + entries.map(([name, path]) => `#EXTINF:-1,${name}\n${host}${path}\n`).join("");

// A provider with an Xtream Codes API. IDs and dates mix numbers and strings on purpose.
const xtream = playlist([
  ["Old Movie", "/movie/u/p/101.mkv"],
  ["New Movie", "/movie/u/p/102.mkv"],
  ["Dated Series S01 E01", "/series/u/p/201.mkv"],
  ["Dated Series S01 E02", "/series/u/p/202.mkv"],
  ["New Channel", "/live/u/p/301.ts"],
]);
const api = {
  get_live_streams: [{ stream_id: 301, name: "New Channel", added: String(now - day) }],
  get_vod_streams: [
    { stream_id: 101, name: "Old Movie", added: String(now - 90 * day) },
    { stream_id: "102", name: "New Movie", added: now - 3 * day },
  ],
  get_vod_info: {
    101: { info: { duration: "02:30:00" } },
    102: { info: { duration_secs: 2400 } },
  },
  get_series_info: { 9: { episodes: { 1: [{ id: "202", info: { duration_secs: "3120" } }] } } },
  get_series: [{ series_id: 9, name: "Dated Series", last_modified: String(now - 2 * day) }],
};

// A plain playlist that gains an entry after it is first loaded.
let growingRequests = 0;
const growing = () => {
  const entries = [
    ["First Movie", "/a/movie.mkv"],
    ["Second Movie", "/b/movie.mp4"],
    ["Third Movie", "/c/movie.mp4"],
  ];
  if (++growingRequests > 1) entries.push(["Fresh Movie", "/d/fresh.mkv"]);
  return playlist(entries);
};

// Answers at once the first time, then takes 15 seconds and has one more entry.
const slowRequests = {};
const slow = async (path, response) => {
  slowRequests[path] = (slowRequests[path] ?? 0) + 1;
  const entries = Array.from({ length: 30 }, (_, i) => [`Movie ${String(i + 1).padStart(2, "0")}`, `/movie.mp4?${i}`]);
  const isFast = slowRequests[path] === 1 && !path.includes("always");
  if (isFast) return response.writeHead(200).end(playlist(entries));
  const body = Buffer.from(playlist([["Added Later", "/movie.mp4?later"], ...entries]));
  response.writeHead(200, { "Content-Length": body.length });
  const steps = 30;
  for (let i = 0; i < steps && !response.destroyed; i++) {
    response.write(body.subarray((body.length * i) / steps, (body.length * (i + 1)) / steps));
    await new Promise((resolve) => setTimeout(resolve, 500));
  }
  response.end();
};

createServer((request, response) => {
  const url = new URL(request.url, host);
  const send = (body) => response.writeHead(200).end(body);
  if (url.pathname === "/get.php") return send(xtream);
  if (url.pathname === "/player_api.php") {
    const answer = api[url.searchParams.get("action")] ?? {};
    const id = url.searchParams.get("vod_id") ?? url.searchParams.get("series_id");
    return send(JSON.stringify(id ? (answer[id] ?? {}) : answer));
  }
  if (url.pathname.startsWith("/slow/")) return slow(url.pathname, response);
  if (url.pathname === "/growing.m3u") return send(growing());

  const file = join(root, normalize(url.pathname));
  let size;
  try {
    size = statSync(file).size;
  } catch {
    return response.writeHead(404).end();
  }
  const range = /^bytes=(\d+)-(\d*)$/.exec(request.headers.range ?? "");
  const start = range ? Number(range[1]) : 0;
  const end = range?.[2] ? Math.min(Number(range[2]), size - 1) : size - 1;
  if (start > end) return response.writeHead(416, { "Content-Range": `bytes */${size}` }).end();
  const headers = { "Accept-Ranges": "bytes", "Content-Length": end - start + 1 };
  if (range) headers["Content-Range"] = `bytes ${start}-${end}/${size}`;
  response.writeHead(range ? 206 : 200, headers);
  if (request.method === "HEAD") return response.end();
  const stream = createReadStream(file, { start, end });
  response.on("close", () => stream.destroy());
  stream.pipe(response);
}).listen(8000);
