#!/bin/zsh
set -euo pipefail
setopt extendedglob
cd "${0:A:h:h:h}"
mkdir -p work/liquid
swift build -c release
say -v Samantha -o work/liquid/sidebar.aiff 'Click Show more in the side bar. [[slnc 1600]]'
check=ChromeCheck
accessibility=(--force-renderer-accessibility)
if [[ "${1:-}" == --paragraphs ]]; then check=ParagraphCheck; fi
if [[ "${1:-}" == --articles ]]; then check=ArticleCheck; accessibility=(); fi
if [[ "${1:-}" == --spatial ]]; then check=SpatialCheck; fi
own=SallyApp
if [[ "${1:-}" == --sections ]]; then check=SectionCheck; own="SallyApp|LocalModel"; accessibility=(); fi
cat Sources/Sally/{ScreenRegion,MacControls,TextSpan,AppCommand,SpatialClick,IconGlyph,Session}.swift Scripts/ScreenBench/$check.swift >work/liquid/verify.swift
swiftc -O -whole-module-optimization -parse-as-library -I .build/release/Modules .build/release/SallyCore.build/*.swift.o \
  -F .build/release -framework CTranscribe -Xlinker -rpath -Xlinker "$PWD/.build/release" \
  Sources/Sally/*.swift~Sources/Sally/(ScreenRegion|MacControls|TextSpan|AppCommand|SpatialClick|IconGlyph|Session|${~own}).swift \
  work/liquid/verify.swift -o work/liquid/verify
if ioreg -n Root -d 1 | grep -q '"CGSSessionScreenIsLocked"=Yes'; then echo 'Session locked'; exit 2; fi
chrome="/Applications/Google Chrome.app/Contents/MacOS/Google Chrome"
dir=$(mktemp -d -t sally-screen-test)
url="file://$PWD/outputs/Sally-Target-Practice.html"
if [[ "$check" == ParagraphCheck ]]; then
  url="file://$PWD/outputs/Sally-Paragraph-Practice.html"
  accessibility=()
fi
if [[ "$check" == SpatialCheck ]]; then url="file://$PWD/outputs/Sally-Spatial-Practice.html"; fi
if [[ "$check" == SectionCheck ]]; then url="file://$PWD/outputs/Sally-Section-Practice.html"; fi
if [[ "$check" == ArticleCheck ]]; then url="file://$PWD/Scripts/ScreenBench/articles.html"; fi
"$chrome" --user-data-dir="$dir" --no-first-run --disable-background-networking --disable-sync --no-default-browser-check --disable-component-update "$accessibility[@]" --window-size=1200,920 "$url" > work/liquid/chrome.log 2>&1 &
pid=$!
trap 'kill -TERM $pid 2>/dev/null || true' EXIT
# Start speech as Chrome launches. Wait for its process to register.
sleep 0.6
work/liquid/verify "$pid" "$url" "${1:-1}"
