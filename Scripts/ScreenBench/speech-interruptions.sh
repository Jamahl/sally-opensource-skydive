#!/bin/zsh
# Reuse the file-only probe from speech-timing.sh. Never send commands to the Mac.
set -euo pipefail
cd "${0:A:h:h:h}"
probe="${1:-work/parity/voice}"
if [[ ! -x "$probe" ]]; then
    echo 'Run zsh Scripts/ScreenBench/speech-timing.sh first to build the timing probe.' >&2
    exit 1
fi
mkdir -p work/speech-next
say -v Samantha -o work/speech-next/hesitations.aiff "Open a new [[slnc 180]] tab. [[slnc 700]] Click send [[slnc 320]] actually don't. [[slnc 700]] Type blue [[slnc 320]] shoes into the search box. [[slnc 700]] Scroll [[slnc 180]] down. [[slnc 700]] Click preview [[slnc 320]] next to invoice. [[slnc 700]] Open Google [[slnc 210]] Chrome. [[slnc 700]] Click delete [[slnc 360]] actually don't. [[slnc 700]] Scroll down [[slnc 240]] actually don't. [[slnc 900]]"
"$probe" work/speech-next/hesitations.aiff | tee work/speech-next/hesitations.tsv
awk -F '\t' '
    $1 ~ /^[0-9]+$/ {
        count++
        if ($8 != "true" || $1 != count) failed = 1
        if ((count == 2 || count == 7 || count == 8) && $9 !~ /Action.cancel/) failed = 1
        if (count == 3 && $9 !~ /Action.fill\("search", "blue shoes"\)/) failed = 1
    }
    END {
        if (count != 8 || failed) {
            print "Expected eight intact requests including three cancellations and a search-field fill."
            exit 1
        }
    }
' work/speech-next/hesitations.tsv
