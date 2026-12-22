#!/bin/zsh
set -euo pipefail
cd "${0:A:h:h:h}"
mkdir -p work/finder
swift build
cat Sources/Sally/{ScreenRegion,MacControls,TextSpan,AppCommand,SpatialClick,IconGlyph,Session}.swift Scripts/ScreenBench/FinderCheck.swift >work/finder/verify.swift
swiftc -parse-as-library -I .build/debug/Modules .build/debug/SallyCore.build/*.swift.o \
  Sources/Sally/{LocalVoice,GemmaSpeech,SpeechEngine,LocalModel,MouseGrid,Keyboard,Target,PageOverlay,WindowFocus,VisualLookup,NotificationControls,SystemControls,ObservedWindow,DesktopControls,LiveWindow,SpeechPreview,MacGoal,AdaptiveTask}.swift \
  work/finder/verify.swift -o work/finder/verify
if ioreg -n Root -d 1 | grep -q '"CGSSessionScreenIsLocked"=Yes'; then echo 'Session locked'; exit 2; fi
work/finder/verify "$@"
