#!/bin/bash
# Generates and serves the streams used by TVStreamUITests. Needs ffmpeg and npx.
set -euo pipefail
dir="$(mktemp -d)"
cd "$dir"

ffmpeg -v error -f lavfi -i testsrc2=size=1280x720:rate=25 -f lavfi -i sine=frequency=440 \
  -t 300 -c:v libx264 -preset ultrafast -g 50 -pix_fmt yuv420p -c:a aac movie.mkv
ffmpeg -v error -i movie.mkv -c copy -movflags +faststart movie.mp4
ffmpeg -v error -i movie.mkv -c copy -f mpegts live.ts
ffmpeg -v error -i movie.mkv -t 6 -c copy episode1.mkv
ffmpeg -v error -i movie.mkv -t 60 -c copy episode2.mkv

day() { date -u -v"$1" +%Y%m%d%H%M%S; }
cat > guide.xml <<XML
<?xml version="1.0" encoding="UTF-8"?>
<tv>
<channel id="live.one"><display-name>Live TS</display-name></channel>
<programme start="$(day -1H) +0000" stop="$(day +3H) +0000" channel="live.one"><title>Evening News</title></programme>
<programme start="$(day +3H) +0000" stop="$(day +4H) +0000" channel="live.one"><title>Late Film</title></programme>
</tv>
XML
gzip -k guide.xml

# Windows-1254, like many Turkish playlists.
iconv -f UTF-8 -t WINDOWS-1254 > list.m3u <<'M3U'
#EXTM3U x-tvg-url="http://localhost:8000/guide.xml.gz"
#EXTINF:-1 group-title="Movies",Movie MKV
http://localhost:8000/movie.mkv
#EXTINF:-1 group-title="Movies",Movie MP4
http://localhost:8000/movie.mp4
#EXTINF:-1 tvg-id="live.one" group-title="Live",Live TS
http://localhost:8001/live/1.ts
#EXTINF:-1 group-title="Live",Live Two
http://localhost:8002/live/2.ts
#EXTINF:-1 group-title="Series",Demo Show S01E02
http://localhost:8000/episode2.mkv
#EXTINF:-1 group-title="Series",Demo Show S01E01
http://localhost:8000/episode1.mkv
#EXTINF:-1 group-title="Diziler",Çırak Bölüm 2
http://localhost:8000/episode2.mkv?cirak
#EXTINF:-1 group-title="Diziler",Çırak Bölüm 1
http://localhost:8000/episode1.mkv?cirak
#EXTINF:-1 group-title="Live",Broken
http://localhost:8000/live/missing.ts
M3U

# http-server supports range requests, which seeking needs.
npx --yes http-server@14 . -p 8000 --silent &
# Endless real-time MPEG-TS, restarted after each client.
serve_live() {
  while true; do
    ffmpeg -v error -re -stream_loop -1 -i live.ts -c copy -f mpegts -listen 1 "http://127.0.0.1:800$1/live/$1.ts" || true
    sleep 0.2
  done
}
serve_live 1 &
serve_live 2 &
wait
