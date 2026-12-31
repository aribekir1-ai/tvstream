#!/bin/bash
# Runs the app in a simulator with the demo playlist, opens the welcome screen, every tab and
# the player, checks the app keeps running, and saves a picture of each.
# Usage: bash tools/ci-screens.sh tvOS "Apple TV" | iOS iPhone   (needs tools/demo-server.mjs running)
set -uo pipefail
PLATFORM="$1"
DEVICE="$2"
BUNDLE="com.example.tvstream.one"
LOG="sim-$PLATFORM.log"
RESULT="result-$PLATFORM.txt"
: > "$RESULT"
notice() { echo "::notice title=$PLATFORM screens::$(sed -e 's/%/%25/g' "$RESULT" | awk '{printf "%s%%0A", $0}')"; }

if ! xcodebuild -project TVStreamOne.xcodeproj -scheme TVStreamOne -configuration Debug \
  -destination "generic/platform=$PLATFORM Simulator" -derivedDataPath "build/sim-$PLATFORM" \
  ARCHS=arm64 ONLY_ACTIVE_ARCH=NO CODE_SIGNING_ALLOWED=NO -skipPackagePluginValidation build > "$LOG" 2>&1; then
  echo "simulator build failed" > "$RESULT"
  grep -E "error:" "$LOG" | sed -E "s#^.*/TVStreamOne/TVStreamOne/##" | cut -c1-300 | awk '!seen[$0]++' | head -n 30 >> "$RESULT"
  tail -n 30 "$LOG"
  notice
  exit 1
fi

UDID=$(xcrun simctl list devices available -j | jq -r --arg rt "$PLATFORM" --arg dev "$DEVICE" \
  '[.devices | to_entries[] | select(.key | contains("SimRuntime." + $rt)) | .value[] | select(.name | startswith($dev))] | last | .udid')
APP=$(find "build/sim-$PLATFORM/Build/Products" -maxdepth 2 -type d -name '*.app' | head -n 1)
echo "Simulator: $UDID   App: $APP"
if [ -z "$UDID" ] || [ "$UDID" = "null" ] || [ -z "$APP" ]; then
  echo "no simulator or no app" > "$RESULT"; notice; exit 1
fi
xcrun simctl boot "$UDID" || true
xcrun simctl bootstatus "$UDID" -b
xcrun simctl install "$UDID" "$APP"

DIR="shots/$PLATFORM/${GITHUB_SHA::7}"
mkdir -p "$DIR"
shot() {
  local name="$1"; shift
  xcrun simctl terminate "$UDID" "$BUNDLE" > /dev/null 2>&1 || true
  xcrun simctl launch "$UDID" "$BUNDLE" "$@" > /dev/null
  sleep "${WAIT:-9}"
  local state=CRASHED
  # Not piped into grep -q: that closes the pipe early, which pipefail reports as a failure.
  local jobs
  jobs=$(xcrun simctl spawn "$UDID" launchctl list || true)
  if [[ "$jobs" == *"$BUNDLE"* ]]; then state=running; fi
  xcrun simctl io "$UDID" screenshot shot.png > /dev/null 2>&1 || true
  sips -s format jpeg -s formatOptions 70 -Z 1400 shot.png --out "$DIR/$PLATFORM-$name.jpg" > /dev/null 2>&1 || true
  echo "$name: $state" | tee -a "$RESULT"
}
LIST="http://localhost:8000/list.m3u"
WAIT=13 shot welcome
for tab in home live movies series search settings; do
  shot "$tab" -playlistURL "$LIST" -startupTab "$tab"
done
WAIT=24 shot player-live -playlistURL "$LIST" -startupTab live -debugPlay "Test Pattern"
WAIT=24 shot player-film -playlistURL "$LIST" -startupTab movies -debugPlay "Sample Film"
# Streams that fail, to see that the app names the right reason.
WAIT=20 shot fail-missing -playlistURL "$LIST" -startupTab live -debugPlay "World News"
WAIT=20 shot fail-expired -playlistURL "$LIST" -startupTab live -debugPlay "Expired Channel"
WAIT=20 shot fail-details -playlistURL "$LIST" -startupTab live -debugPlay "Web Page Channel" -debugDetails YES
WAIT=65 shot fail-silent -playlistURL "$LIST" -startupTab live -debugPlay "Silent Channel"
xcrun simctl terminate "$UDID" "$BUNDLE" > /dev/null 2>&1 || true
xcrun simctl shutdown "$UDID" > /dev/null 2>&1 || true

if grep -q CRASHED "$RESULT"; then
  REPORT=$(ls -t ~/Library/Logs/DiagnosticReports/TVStreamOne* 2>/dev/null | head -n 1 || true)
  if [ -n "$REPORT" ]; then
    grep -E '"(type|signal|subtype)"|"symbol"' "$REPORT" | head -n 40 | cut -c1-200 >> "$RESULT" || true
  fi
fi
notice

# Publish the pictures on their own branch, so they can be looked at without downloading an artifact.
if [ -n "${PUSH_TOKEN:-}" ]; then
  (
    cd "shots/$PLATFORM" || exit 0
    git init -q -b pictures
    git config user.name "github-actions[bot]"
    git config user.email "41898282+github-actions[bot]@users.noreply.github.com"
    git add -A
    git commit -q -m "Screens of ${GITHUB_SHA::7} ($PLATFORM)"
    git push -q --force "https://x-access-token:${PUSH_TOKEN}@github.com/${GITHUB_REPOSITORY}.git" "HEAD:refs/heads/tvstream-one-screens-$PLATFORM"
  ) || echo "could not publish the pictures"
fi
! grep -q CRASHED "$RESULT"
