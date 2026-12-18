#!/bin/bash
# draw-widgets.sh <simulator UDID> <folder for the pictures> [apps folder]
# Draws widgets with the app's own code (app/MiniAppWidgetKit) on a booted simulator, the sample ones
# (engine/test/fixtures/widgets) by default: each at three phone widths, in light, in dark, and with
# large letters, with what has too little room. What a widget looks like must not change under the
# people who have it (docs/mini-app-widgets.md): run this before and after a change to how they are
# drawn, and compare.
set -euo pipefail
cd "$(dirname "$0")/.."
udid="${1:?simulator UDID}"; out="${2:?folder for the pictures}"; apps="${3:-engine/test/fixtures/widgets}"
mkdir -p "$out"; out="$(cd "$out" && pwd)"
tmp="$(mktemp -d)"; trap 'rm -rf "$tmp"' EXIT
node scripts/draw-widgets/samples.mjs "$apps" "$tmp/samples.json" "$tmp/boot.json"
# Its resources lie beside it: that is where a program without a bundle looks.
cp app/DshIOS/MiniApps/SDK/*.js engine/skills/mini-apps/widget-api.json "$tmp/"
xcrun -sdk iphonesimulator swiftc -parse-as-library -target "$(uname -m)-apple-ios17.0-simulator" -o "$tmp/draw" \
  scripts/draw-widgets/main.swift app/MiniAppWidgetKit/*.swift app/Shared/DshLink.swift app/DshIOS/Core/JSON.swift
xcrun simctl spawn "$udid" "$tmp/draw" "$tmp/samples.json" "$out" "$tmp/boot.json" 2> >(grep -v '^objc\|CoreUI' >&2)
