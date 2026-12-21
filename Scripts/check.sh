#!/bin/zsh
set -euo pipefail
cd "${0:A:h:h}"
mkdir -p work/checks
swift test
if [[ "${1:-}" == --prompt ]]; then
    swiftc -parse-as-library -I .build/debug/Modules .build/debug/SallyCore.build/*.swift.o \
      Sources/Sally/{ScreenRegion,MacControls,TextSpan,AppCommand,SpatialClick,IconGlyph,NotificationControls}.swift \
      Scripts/PromptCheck.swift -o work/checks/prompt-check
    work/checks/prompt-check
    exit 0
fi
swiftc -parse-as-library Sources/Sally/SpeechEngine.swift Scripts/SpeechEndpointCheck.swift -o work/checks/endpoint
work/checks/endpoint
swiftc -parse-as-library Sources/SallyCore/*.swift Scripts/ScenarioAudit.swift -o work/checks/scenarios
work/checks/scenarios --strict
cat Sources/Sally/{ScreenRegion,MacControls,TextSpan,AppCommand,SpatialClick,IconGlyph}.swift Scripts/AXFixture.swift > work/checks/main.swift
swiftc work/checks/main.swift -o work/checks/ax
work/checks/ax
cat Sources/Sally/{ScreenRegion,MacControls,TextSpan,AppCommand,SpatialClick,IconGlyph,AdaptiveTask}.swift Scripts/{AXFixture,AdaptiveCheck}.swift > work/checks/main.swift
swiftc work/checks/main.swift Sources/SallyCore/*.swift -o work/checks/adaptive
work/checks/adaptive
say -v Samantha -o work/checks/voice.aiff "Open Safari. [[slnc 1000]] Scroll down. [[slnc 1000]] Type a quick note for me. [[slnc 1100]] Stop listening. [[slnc 1700]]"
swiftc -parse-as-library Sources/Sally/SpeechEngine.swift Scripts/SpeechCheck.swift -o work/checks/speech
work/checks/speech work/checks/voice.aiff
say -v Samantha -o work/checks/residual.aiff "Open a new tab. [[slnc 1200]]"
swiftc -parse-as-library Sources/Sally/SpeechEngine.swift Scripts/PlaybackCheck.swift -o work/checks/playback
work/checks/playback work/checks/voice.aiff work/checks/residual.aiff
say -v Samantha -o work/checks/browser.aiff "Open Google Chrome. [[slnc 500]] Open a new tab. [[slnc 500]] Next tab. [[slnc 500]] Open a new tab. [[slnc 500]] Scroll down. [[slnc 500]] Stop listening. [[slnc 1500]]"
work/checks/speech work/checks/browser.aiff
say -v Samantha -o work/checks/search.aiff "Search for the best decision models. [[slnc 1500]]"
work/checks/speech work/checks/search.aiff
say -v Samantha -o work/checks/paragraph.aiff "Highlight the first paragraph. [[slnc 1100]] Highlight the second paragraph. [[slnc 1100]] Highlight the second sentence in the third paragraph. [[slnc 1100]] Can you get rid of that banner? [[slnc 1600]]"
work/checks/speech work/checks/paragraph.aiff
say -v Samantha -o work/checks/section.aiff "Click on the first article in the newest section. [[slnc 1200]] Click the first article [[slnc 280]] in the newest section. [[slnc 1600]]"
work/checks/speech work/checks/section.aiff
say -v Samantha -o work/checks/spatial.aiff "Click Alpha. [[slnc 1000]] The one underneath that. [[slnc 1000]] Click the magnifying glass. [[slnc 1500]]"
work/checks/speech work/checks/spatial.aiff
say -v Samantha -o work/checks/desktop.aiff "Close the Settings notification. [[slnc 1000]] Read that notification. [[slnc 1000]] Close it. [[slnc 1700]]"
work/checks/speech work/checks/desktop.aiff
swiftc -parse-as-library Sources/SallyCore/*.swift Scripts/VisualCheck.swift -o work/checks/visual
work/checks/visual
if [[ "${1:-}" == --model ]]; then
    swiftc -parse-as-library Sources/SallyCore/*.swift Scripts/ModelCheck.swift -o work/checks/model
    work/checks/model work/Sally.iconset/icon_256x256.png
    cat Sources/Sally/{ScreenRegion,MacControls,TextSpan,AppCommand,SpatialClick,IconGlyph,AdaptiveTask,ObservedWindow}.swift Scripts/{AXFixture,AdaptiveCheck,GoalCheck}.swift > work/checks/main.swift
    swiftc work/checks/main.swift Sources/SallyCore/*.swift -o work/checks/reason
    NSUnbufferedIO=YES work/checks/reason
fi
say -v Samantha -o work/checks/form.aiff "Type blue shoes into the search box and then fill username with Sam underscore Lee. [[slnc 1000]] Fill email with Sam at example dot com. [[slnc 1000]] Click preview. [[slnc 1100]] Click show more in the side bar. [[slnc 1700]]"
cat Sources/Sally/{ScreenRegion,MacControls,TextSpan,AppCommand,SpatialClick,IconGlyph}.swift Scripts/AXFixture.swift Scripts/FormCheck.swift > work/checks/main.swift
swiftc work/checks/main.swift Sources/SallyCore/{Command,Parser,Plan,SystemCommands,DesktopCommands,Navigation}.swift Sources/Sally/SpeechEngine.swift -o work/checks/form
work/checks/form work/checks/form.aiff
