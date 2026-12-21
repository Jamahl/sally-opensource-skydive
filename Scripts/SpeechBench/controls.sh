#!/bin/zsh
set -eu
cd "${0:A:h:h:h}/work/asr"
mkdir -p controls
cd controls
: >cases.tsv
n=0
for phrase in 'Type stream' 'Type alarm' 'Type open a new tab' 'Type a live stream' 'Search for alarm clocks' 'Open Safari' 'Open Finder' 'Scroll down' 'I was talking about Google Chrome' 'The stream is running' 'I saw the second link' 'We could try opening a tab later'; do
    n=$((n+1))
    say -v Karen -o sample.aiff "$phrase. [[slnc 1100]]"
    ffmpeg -loglevel error -y -i sample.aiff -ar 16000 -ac 1 "Karen-$n.wav"
    printf '%s\t%s\n' "Karen-$n.wav" "$phrase" >>cases.tsv
done
../compare > apple.tsv
../actions --controls apple.tsv
