#!/bin/bash
# Build a universal (Apple Silicon + Intel) app and zip it into dist/.
set -euo pipefail
cd "$(dirname "$0")"

APP="dist/Agent Done Ping.app"
rm -rf dist
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"
for arch in arm64 x86_64; do
    swiftc -O -target "$arch-apple-macos13.0" main.swift -o "dist/agent-done-ping-$arch"
done
lipo -create dist/agent-done-ping-arm64 dist/agent-done-ping-x86_64 -output "$APP/Contents/MacOS/agent-done-ping"
rm dist/agent-done-ping-arm64 dist/agent-done-ping-x86_64
cp Info.plist "$APP/Contents/Info.plist"
cp AppIcon.icns "$APP/Contents/Resources/"
codesign --force --sign - "$APP"
ditto -c -k --keepParent "$APP" dist/AgentDonePing.zip
echo "Built $APP and dist/AgentDonePing.zip"
