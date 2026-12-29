#!/bin/bash
# Generates and serves the streams used by TVStreamUITests. Needs ffmpeg and npx.
set -euo pipefail
dir="$(mktemp -d)"
cd "$dir"

ffmpeg -v error -f lavfi -i testsrc2=size=1280x720:rate=25 -f lavfi -i sine=frequency=440 \
  -t 300 -c:v libx264 -preset ultrafast -g 50 -pix_fmt yuv420p -c:a aac movie.mkv
ffmpeg -v error -i movie.mkv -c copy -movflags +faststart movie.mp4
ffmpeg -v error -i movie.mkv -c copy -f mpegts live.ts

cat > list.m3u <<'M3U'
#EXTM3U
#EXTINF:-1 group-title="Movies",Movie MKV
http://localhost:8000/movie.mkv
#EXTINF:-1 group-title="Movies",Movie MP4
http://localhost:8000/movie.mp4
#EXTINF:-1 group-title="Live",Live TS
http://localhost:8001/live/1.ts
#EXTINF:-1 group-title="Live",Broken
http://localhost:8000/live/missing.ts
M3U

# http-server supports range requests, which seeking needs.
npx --yes http-server@14 . -p 8000 --silent &
# Endless real-time MPEG-TS, restarted after each client.
while true; do
  ffmpeg -v error -re -stream_loop -1 -i live.ts -c copy -f mpegts -listen 1 http://127.0.0.1:8001/live/1.ts || true
  sleep 0.2
done
