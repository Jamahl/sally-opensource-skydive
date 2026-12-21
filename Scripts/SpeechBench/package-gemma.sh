#!/bin/zsh
set -eu
cd "${0:A:h:h:h}"
app=$1
(cd work/asr/google && shasum -a 256 -c <<'CHECK'
021059cce659fe7f9170d5599761d7bbaf644b798dab9503aca30dc43e6beb14  gemma-4-E2B-it-mmproj.gguf
fa401b55b07ee70a54c6dae3903c783a6e65064312529ea57175cb5f8dec6634  gemma-4-E2B_q4_0-it.gguf
CHECK
)
gemma="$app/Contents/Resources/Gemma"
mkdir -p "$gemma/runner"
cp -c work/asr/google/{gemma-4-E2B_q4_0-it,gemma-4-E2B-it-mmproj}.gguf "$gemma/"
cp -pP work/asr/google/llama-b13563/{llama-server,*.dylib,LICENSE} "$gemma/runner/"
