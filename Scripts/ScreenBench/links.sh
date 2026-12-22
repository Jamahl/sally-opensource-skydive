#!/bin/zsh
set -euo pipefail
cd "${0:A:h:h:h}"
mkdir -p work/linkcheck
swift build
cat Sources/Sally/{ScreenRegion,MacControls,TextSpan,AppCommand,SpatialClick,IconGlyph}.swift Scripts/ScreenBench/LinkCheck.swift >work/linkcheck/verify.swift
swiftc -parse-as-library -I .build/debug/Modules .build/debug/SallyCore.build/*.swift.o \
  Sources/Sally/{LocalVoice,GemmaSpeech,SpeechEngine,Session,LocalModel,MouseGrid,Keyboard,Target,PageOverlay,WindowFocus,VisualLookup,NotificationControls,SystemControls,ObservedWindow,DesktopControls,LiveWindow,SpeechPreview,MacGoal,AdaptiveTask}.swift \
  work/linkcheck/verify.swift -o work/linkcheck/verify
if ioreg -n Root -d 1 | grep -q '"CGSSessionScreenIsLocked"=Yes'; then echo 'Session locked'; exit 2; fi
chrome="/Applications/Google Chrome.app/Contents/MacOS/Google Chrome"
dir=$(mktemp -d -t sally-search-test)
cat > "$dir/input.html" <<'HTML'
<meta charset="utf-8"><title>Link test</title><input aria-label="Find" value="🙂 Tuesday and Tuesday" autofocus>
<main><h2><a href="/one">First article price one</a></h2>
<h2><a id="two" href="/story-two">Second article price two</a></h2></main>
<script>
const link = document.getElementById('two')
link.onmouseenter = () => document.title = 'HoverOK'
link.oncontextmenu = event => { event.preventDefault(); document.title = 'ContextOK' }
</script>
HTML
python3 Scripts/ScreenBench/link_server.py "$dir/input.html" "$dir/url" >work/linkcheck/server.log 2>&1 &
server=$!
trap 'kill -TERM $server 2>/dev/null || true' EXIT
for _ in {1..100}; do [[ -s "$dir/url" ]] && break; sleep 0.05; done
url=$(<"$dir/url")
"$chrome" --user-data-dir="$dir" --no-first-run --no-default-browser-check --disable-background-networking \
  --disable-sync --disable-component-update --disable-quic --disable-extensions --host-resolver-rules="MAP * ~NOTFOUND, EXCLUDE 127.0.0.1" \
  --proxy-server="http://127.0.0.1:1" --force-renderer-accessibility --window-size=1050,720 "$url" >work/linkcheck/chrome.log 2>&1 &
pid=$!
trap 'kill -TERM $server $pid 2>/dev/null || true' EXIT
sleep 2
work/linkcheck/verify "$pid" "$url"
