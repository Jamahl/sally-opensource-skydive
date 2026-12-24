#!/bin/zsh
# Start one temporary local benchmark process, then close it even on a failed request.
set -eu
cd "${0:A:h:h:h}/work/asr"
bench=../../Scripts/SpeechBench
engine=$1
case "$engine" in
    liquid)
        port=18764
        suffix=LFM2.5-Audio-1.5B-Q4_0.gguf
        run=(liquid/runner/llama-liquid-audio-macos-arm64/llama-liquid-audio-server
             -m liquid/$suffix -mm liquid/mmproj-$suffix -mv liquid/vocoder-$suffix
             --tts-speaker-file liquid/tokenizer-$suffix) ;;
    gemma)
        port=18765
        models="$HOME/Library/Application Support/Sally/Models/Gemma"
        run=("$models"/runner/llama-server -m "$models"/gemma-4-E2B_q4_0-it.gguf
             --mmproj "$models"/gemma-4-E2B-it-mmproj.gguf --no-webui --reasoning off -np 1) ;;
    *) exit 2 ;;
esac
if nc -z 127.0.0.1 "$port"; then echo "Port already in use"; exit 1; fi
"${run[@]}" --host 127.0.0.1 --port "$port" -c 4096 --seed 42 --temp 0 >"$engine-server.log" 2>&1 &
pid=$!
trap 'kill "$pid" 2>/dev/null || true; wait "$pid" 2>/dev/null || true' EXIT
for i in {1..180}; do
    kill -0 "$pid" || { tail -10 "$engine-server.log"; exit 1; }
    if nc -z 127.0.0.1 "$port"; then
        if [[ "$engine" == liquid ]] || curl -fs --max-time 2 "http://127.0.0.1:$port/health" >/dev/null; then break; fi
    fi
    sleep 1
done
sleep 1
if [[ ${2:-} == phrases ]]; then
    cd phrases
    for mode in plain context; do
        out="$engine-$mode.tsv"
        python3 "../$bench/local.py" "$engine" "$mode" >"$out"
        python3 "../$bench/score.py" "$out"
    done
    exit 0
fi
for mode in plain context intent; do
    out="$engine-$mode.tsv"
    python3 "$bench/local.py" "$engine" "$mode" > "$out"
    ./actions "$out" | tail -1
    python3 "$bench/score.py" "$out" | head -4
    if [[ -f controls/cases.tsv ]]; then
        (cd controls && python3 "../$bench/local.py" "$engine" "$mode" > "$out" && ../actions --controls "$out" | tail -2)
    fi
done
