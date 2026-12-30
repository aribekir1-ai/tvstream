#!/bin/bash
# Builds the unsigned app for one platform and packs it into an .ipa.
# Usage: bash tools/ci-build.sh tvOS|iOS   (run from the project folder, on a Mac)
set -uo pipefail
PLATFORM="$1"
LOG="build-$PLATFORM.log"
xcodebuild -project TVStreamOne.xcodeproj -scheme TVStreamOne -configuration Release \
  -destination "generic/platform=$PLATFORM" -derivedDataPath "build/$PLATFORM" \
  CODE_SIGNING_ALLOWED=NO CODE_SIGNING_REQUIRED=NO CODE_SIGN_IDENTITY="" \
  -skipPackagePluginValidation build > "$LOG" 2>&1
STATUS=$?
tail -n 15 "$LOG"
if [ $STATUS -ne 0 ]; then
  grep -E "error:|BUILD FAILED|xcodebuild: error|Could not resolve|Undefined symbol|ld: " "$LOG" \
    | sed -E "s#^.*/TVStreamOne/TVStreamOne/##" | cut -c1-320 | awk '!seen[$0]++' | head -320 > errors.txt
  [ -s errors.txt ] || tail -n 40 "$LOG" | cut -c1-320 > errors.txt
  echo "==================== unique error lines ===================="
  cat errors.txt
  # Also as notices, so the errors can be read from the run page without signing in.
  rm -f chunk-*
  split -l 40 errors.txt chunk-
  for f in chunk-*; do
    echo "::notice title=$PLATFORM errors $f::$(sed -e 's/%/%25/g' "$f" | awk '{printf "%s%%0A", $0}')"
  done
  exit 1
fi
APP="$(find "build/$PLATFORM/Build/Products" -maxdepth 2 -type d -name '*.app' | head -n 1)"
[ -n "$APP" ] || { echo "No .app bundle was produced."; exit 1; }
rm -rf Payload
mkdir Payload
cp -R "$APP" Payload/
zip -qry "TVStreamOne-$PLATFORM.ipa" Payload
rm -rf Payload
ls -lh "TVStreamOne-$PLATFORM.ipa"
echo "::notice title=$PLATFORM build::Built TVStreamOne-$PLATFORM.ipa ($(du -h "TVStreamOne-$PLATFORM.ipa" | cut -f1 | tr -d ' '))"
