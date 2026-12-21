#!/bin/zsh
set -euo pipefail
cd "${0:A:h:h:h}"
mkdir -p work/banner
cat Sources/Sally/{ScreenRegion,MacControls,AppCommand,SpatialClick,IconGlyph,PageOverlay,TextSpan}.swift Scripts/ScreenBench/OverlayCheck.swift > work/banner/main.swift
swiftc work/banner/main.swift Sources/SallyCore/*.swift -o work/banner/overlay
if ioreg -n Root -d 1 | grep -q '"CGSSessionScreenIsLocked"=Yes'; then echo 'Session locked'; exit 2; fi
dir=$(mktemp -d -t sally-overlay)
chrome="/Applications/Google Chrome.app/Contents/MacOS/Google Chrome"
url="file://$PWD/Scripts/ScreenBench/overlays.html"
"$chrome" --user-data-dir="$dir" --no-first-run --no-default-browser-check --disable-sync --disable-background-networking --disable-component-update --window-size=1120,810 "$url" >work/banner/chrome.log 2>&1 &
pid=$!
trap 'kill -TERM $pid 2>/dev/null || true' EXIT
sleep 1.6
work/banner/overlay "$pid" "$url"
