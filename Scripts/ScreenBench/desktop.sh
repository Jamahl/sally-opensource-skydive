#!/bin/zsh
set -euo pipefail
cd "${0:A:h:h:h}"
mkdir -p work/desktop
swift build
swiftc -parse-as-library -I .build/debug/Modules .build/debug/SallyCore.build/*.swift.o \
  Sources/Sally/{ScreenRegion,MacControls,TextSpan,AppCommand,SpatialClick,IconGlyph,MouseGrid,Keyboard,Target,ScreenMap,PageOverlay,WindowFocus,VisualLookup,NotificationControls,SystemControls,ObservedWindow,DesktopControls,LiveWindow,MacGoal,AdaptiveTask}.swift \
  Scripts/ScreenBench/DesktopCheck.swift -o work/desktop/ui
if ioreg -n Root -d 1 | grep -q '"CGSSessionScreenIsLocked"=Yes'; then echo 'Session locked'; exit 2; fi
dir=$(mktemp -d -t sally-ui)
url="file://$PWD/Scripts/ScreenBench/desktop.html"
"/Applications/Google Chrome.app/Contents/MacOS/Google Chrome" --user-data-dir="$dir" --no-first-run --disable-search-engine-choice-screen --disable-features=ChromeWhatsNewUI,DefaultBrowserPrompt,SigninPromo --disable-background-networking --disable-sync --no-default-browser-check --disable-component-update --force-renderer-accessibility --window-size=960,720 --host-resolver-rules='MAP * ~NOTFOUND' "$url" >work/desktop/chrome.log 2>&1 &
pid=$!
trap 'kill -TERM $pid 2>/dev/null || true' EXIT
sleep 2
work/desktop/ui "$pid" "$url" "$@"
