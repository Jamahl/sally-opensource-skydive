#!/bin/zsh
set -euo pipefail
cd "${0:A:h:h:h}"
mkdir -p work/search
swift build -c release
cat Sources/Sally/{ScreenRegion,MacControls,TextSpan,AppCommand,SpatialClick,IconGlyph}.swift Scripts/ScreenBench/SearchCheck.swift >work/search/verify.swift
swiftc -O -whole-module-optimization -parse-as-library -I .build/release/Modules .build/release/SallyCore.build/*.swift.o \
  Sources/Sally/{SpeechEngine,Session,LocalModel,MouseGrid,Keyboard,Target,PageOverlay,WindowFocus,VisualLookup,NotificationControls,SystemControls,ObservedWindow,LiveWindow,SpeechPreview,MacGoal,AdaptiveTask}.swift \
  work/search/verify.swift -o work/search/verify
if ioreg -n Root -d 1 | grep -q '"CGSSessionScreenIsLocked"=Yes'; then echo 'Session locked'; exit 2; fi
chrome="/Applications/Google Chrome.app/Contents/MacOS/Google Chrome"
dir=$(mktemp -d -t sally-search-test)
echo '<title>Sally search check</title><input aria-label="Address and search bar" value="untouched" autofocus>' > "$dir/input.html"
url="file://$dir/input.html"
"$chrome" --user-data-dir="$dir" --no-first-run --no-default-browser-check --disable-background-networking \
  --disable-sync --disable-component-update --disable-quic --disable-extensions --host-resolver-rules="MAP * ~NOTFOUND" \
  --proxy-server="http://127.0.0.1:1" --force-renderer-accessibility --window-size=1050,720 "$url" >work/search/chrome.log 2>&1 &
pid=$!
trap 'kill -TERM $pid 2>/dev/null || true' EXIT
sleep 2
work/search/verify "$pid" "$url"
