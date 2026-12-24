#!/bin/zsh
set -euo pipefail
cd "${0:A:h:h}"
# Pin the local identity outside source control. Never silently revert to ad-hoc signing.
if [[ -z "${SALLY_SIGN_ID:-}" && -f work/signing-identity ]]; then
    SALLY_SIGN_ID=$(<work/signing-identity)
    [[ -n "$SALLY_SIGN_ID" ]] || { echo "Empty signing identity" >&2; exit 1; }
fi
swift build -c release
# File Provider attaches Finder metadata to app bundles in Documents.
# Sign in a local staging directory, then copy just the signed contents.
stage=$(mktemp -d -t sally-build)
trap 'rm -rf -- "$stage"' EXIT
app="$stage/Sally.app"
mkdir -p "$app/Contents/MacOS" "$app/Contents/Resources" work/Sally.iconset
swift Scripts/Icon.swift
iconutil -c icns work/Sally.iconset -o "$app/Contents/Resources/Sally.icns"
cp Resources/Info.plist "$app/Contents/"
cp Resources/Practice.html Resources/Approvals.md "$app/Contents/Resources/"
products=$(swift build -c release --show-bin-path)
cp "$products/Sally" "$app/Contents/MacOS/Sally"
mkdir -p "$app/Contents/Frameworks"
ditto --noextattr --norsrc "$products/CTranscribe.framework" "$app/Contents/Frameworks/CTranscribe.framework"
codesign --force --sign "${SALLY_SIGN_ID:--}" "$app/Contents/Frameworks/CTranscribe.framework"
if [[ -z "${SALLY_GEMMA:-}" && -x "$HOME/Library/Application Support/Sally/Models/Gemma/runner/llama-server" ]]; then
    SALLY_GEMMA=1
fi
if [[ "${SALLY_GEMMA:-0}" == 1 ]]; then
    zsh Scripts/SpeechBench/package-gemma.sh "$app"
fi
codesign --force --sign "${SALLY_SIGN_ID:--}" --identifier local.sally.voice "$app"
codesign --verify --strict "$app"
# Package a candidate without disturbing the running app's macOS approvals.
if [[ "${1:-}" == --archive-only ]]; then
    version=$(plutil -extract CFBundleShortVersionString raw "$app/Contents/Info.plist")
    mkdir -p outputs
    if [[ "${SALLY_GEMMA:-0}" == 1 ]]; then
        version="$version-Gemma"
        (cd "$stage" && zip -0 -X -y -q -r Sally.zip Sally.app)
        mv "$stage/Sally.zip" "outputs/Sally-$version.zip"
    else
        ditto -c -k --keepParent --noextattr "$app" "outputs/Sally-$version.zip"
    fi
    unzip -tq "outputs/Sally-$version.zip"
    exit 0
fi
# An ad-hoc rebuild can leave Settings showing an enabled but unusable grant.
if [[ -d outputs/Sally.app ]]; then
    if diff -qr outputs/Sally.app/Contents "$app/Contents" >/dev/null; then
        echo "Sally is unchanged. Keeping the installed copy."
        exit 0
    fi
    requirement=$(codesign -dr - outputs/Sally.app 2>&1 | sed -n 's/^#\{0,1\} *designated => //p')
    if [[ "${1:-}" != --replace-identity ]] && ! codesign --verify -R="$requirement" "$app" 2>/dev/null; then
        echo "Sally's signing identity changed. The installed app was left intact." >&2
        echo "Use the original SALLY_SIGN_ID or run Scripts/build.sh --replace-identity and reauthorize Sally. See project_overview.md." >&2
        exit 1
    fi
fi
mkdir -p outputs/Sally.app
ditto --noextattr "$app/Contents" outputs/Sally.app/Contents
codesign --verify outputs/Sally.app
echo "$PWD/outputs/Sally.app"
