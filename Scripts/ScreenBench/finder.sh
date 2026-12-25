#!/bin/zsh
set -euo pipefail
setopt extendedglob
cd "${0:A:h:h:h}"
mkdir -p work/finder
swift build
cat Sources/Sally/{ScreenRegion,MacControls,TextSpan,AppCommand,SpatialClick,IconGlyph,Session}.swift Scripts/ScreenBench/FinderCheck.swift >work/finder/verify.swift
swiftc -parse-as-library -I .build/debug/Modules .build/debug/SallyCore.build/*.swift.o \
  -F .build/debug -framework CTranscribe -Xlinker -rpath -Xlinker "$PWD/.build/debug" \
  Sources/Sally/*.swift~Sources/Sally/(SallyApp|ScreenRegion|MacControls|TextSpan|AppCommand|SpatialClick|IconGlyph|Session).swift \
  work/finder/verify.swift -o work/finder/verify
if ioreg -n Root -d 1 | grep -q '"CGSSessionScreenIsLocked"=Yes'; then echo 'Session locked'; exit 2; fi
work/finder/verify "$@"
